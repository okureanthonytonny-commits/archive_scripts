#!/data/data/com.termux/files/usr/bin/bash
# tests/diagnostics/manifest_zip_audit.sh -- read-only audit of every manifest line against its month zip and state_log.tsv.
# Usage: manifest_zip_audit.sh [-m MANIFEST] [-s STATE_LOG] [-a ARCHIVES_DIR] [-o REPORT_TSV]
# Exit 0: all paths IN_ZIP or NO_ZIP_YET (month not zipped yet, original still on disk). Exit 1: anything else. Exit 2: bad input.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$(realpath "$0")")/../.." && pwd)"
source "$SCRIPT_DIR/lib/config.sh"

REPORT="$LOG_DIR/manifest_audit.tsv"
while getopts "m:s:a:o:" opt; do
  case "$opt" in
    m) MANIFEST="$OPTARG" ;;
    s) STATE_LOG="$OPTARG" ;;
    a) ARCHIVES_DIR="$OPTARG" ;;
    o) REPORT="$OPTARG" ;;
    *) echo "usage: manifest_zip_audit.sh [-m MANIFEST] [-s STATE_LOG] [-a ARCHIVES_DIR] [-o REPORT_TSV]" >&2; exit 2 ;;
  esac
done

if [ ! -f "$MANIFEST" ]; then
  echo "ERROR: manifest not found: $MANIFEST" >&2
  exit 2
fi
mkdir -p "$(dirname "$REPORT")" || exit 2

python3 - "$MANIFEST" "$STATE_LOG" "$ARCHIVES_DIR" "$REPORT" << 'AUDIT_PY_EOF'
import os
import re
import sys
import zipfile
from collections import Counter, defaultdict

manifest, state_log, archives, report = sys.argv[1:5]
MONTHS = ["January", "February", "March", "April", "May", "June", "July",
          "August", "September", "October", "November", "December"]
OK = ("IN_ZIP", "NO_ZIP_YET")

# One-line meaning of each class, shown in the output legend and the report.
MSG = {
    "IN_ZIP": "found in the month's zip",
    "NO_ZIP_YET": "month has no zip yet; original still on disk, so not archived yet (OK)",
    "DELETED_ZIP_MISSING": "state log says the original was deleted after archiving, but the month's zip is missing; the zip was the only on-device copy",
    "DELETED_NOT_IN_ZIP": "state log says the original was deleted, but the month's zip has no entry for it",
    "ZIP_UNREADABLE": "month's zip exists but cannot be opened as a zip",
    "UNPROCESSED": "original on disk, no state log entry, not in the zip; never processed",
    "GONE": "original not on disk, no state log entry, not in the zip; removed outside the pipeline or state log lost",
    "NO_ZIP_GONE": "month has no zip, no DELETED entry, original not on disk; removed outside the pipeline or state log lost",
}

def msg(cls):
    if cls.startswith("STATE_"):
        return f"state log's last state is {cls[6:]}, not DELETED, and the file is not in the zip; run interrupted or failed"
    return MSG.get(cls, "")
MONTH_RE = re.compile(r"^\d{4}-(0[1-9]|1[0-2])$")

# Last state row per url (7 tab-separated columns, same as track.py).
last = {}
if os.path.exists(state_log):
    with open(state_log) as fh:
        for line in fh:
            p = line.rstrip("\n").split("\t")
            if len(p) == 7:
                last[p[1]] = p[3]

# Manifest rows: month, size, path.
rows = []
with open(manifest) as fh:
    for line in fh:
        p = line.rstrip("\n").split("\t")
        if len(p) >= 3 and MONTH_RE.match(p[0]):
            rows.append((p[0], p[2]))

if not rows:
    print(f"ERROR: 0 usable lines in {manifest}", file=sys.stderr)
    sys.exit(2)

# Zip entry name the pipeline would have produced for an original path.
def expected_entry(path):
    root = "/storage/emulated/0/"
    rel = path[len(root):] if path.startswith(root) else path.lstrip("/")
    base, ext = os.path.splitext(rel)
    if "/WhatsApp/" not in path and ext.lower() in (".jpg", ".jpeg", ".png"):
        return base + ".webp"
    return rel

# Set of file entries per month zip; None if absent, "BAD" if unreadable.
zips = {}
def load_zip(ym):
    if ym in zips:
        return zips[ym]
    year, mon = ym.split("-")
    zp = os.path.join(archives, f"{MONTHS[int(mon) - 1]}-{year}.zip")
    if not os.path.exists(zp):
        zips[ym] = None
    else:
        try:
            with zipfile.ZipFile(zp) as zf:
                zips[ym] = {n for n in zf.namelist() if not n.endswith("/")}
        except zipfile.BadZipFile:
            zips[ym] = "BAD"
    return zips[ym]

def classify(ym, path):
    z = load_zip(ym)
    st = last.get(path)
    if z is None:
        if st == "DELETED":
            return "DELETED_ZIP_MISSING"
        return "NO_ZIP_YET" if os.path.exists(path) else "NO_ZIP_GONE"
    if z == "BAD":
        return "ZIP_UNREADABLE"
    if expected_entry(path) in z:
        return "IN_ZIP"
    if st == "DELETED":
        return "DELETED_NOT_IN_ZIP"
    if st is not None:
        return "STATE_" + st
    if os.path.exists(path):
        return "UNPROCESSED"
    return "GONE"

counts = defaultdict(Counter)
results = []
for ym, path in rows:
    cls = classify(ym, path)
    counts[ym][cls] += 1
    results.append((ym, cls, path))

print(f"manifest:  {manifest} ({len(rows)} lines)")
print(f"state log: {state_log} ({len(last)} urls)")
print(f"archives:  {archives}")
print()
for ym in sorted(counts):
    c = counts[ym]
    parts = " | ".join(f"{k} {v}" for k, v in sorted(c.items()))
    print(f"{ym}: {sum(c.values())} total | {parts}")

print()
print("classes seen:")
for cls in sorted({r[1] for r in results}):
    print(f"  {cls}: {msg(cls)}")

with open(report, "w") as out:
    out.write("month\tclass\tpath\tmsg\n")
    for ym, cls, path in results:
        if cls != "IN_ZIP":
            out.write(f"{ym}\t{cls}\t{path}\t{msg(cls)}\n")

fails = [r for r in results if r[1] not in OK]
wa = sum(1 for r in fails if "/WhatsApp/" in r[2])
print()
if fails:
    print(f"FAIL: {len(fails)} manifest paths not accounted for ({wa} under /WhatsApp/)")
else:
    print("OK: every manifest path is IN_ZIP, or in a month with no zip and its original still on disk")
print(f"report: {report}")
sys.exit(1 if fails else 0)
AUDIT_PY_EOF
exit $?
