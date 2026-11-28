#!/data/data/com.termux/files/usr/bin/bash
# tests/manifest_zip_audit_test.sh -- runs manifest_zip_audit.sh on tests/fixtures/manifest_zip/ against a scratch archives dir and checks exit code, output and report.
# Usage: bash tests/manifest_zip_audit_test.sh
# Exit 0: every case passes. Exit 1: any case fails.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$(realpath "$0")")/.." && pwd)"
AUDIT="$SCRIPT_DIR/tests/diagnostics/manifest_zip_audit.sh"
FX="$SCRIPT_DIR/tests/fixtures/manifest_zip"
SCRATCH="$SCRIPT_DIR/tests/.scratch/zip_audit_$$"
STATE="$FX/state_log.tsv"
ARCH="$SCRATCH/arch"

trap 'rm -rf "$SCRATCH"' EXIT

# Scratch device: January zip from the entry list, garbage March zip, two files that exist on disk.
mkdir -p "$ARCH" "$SCRATCH/dev"
python3 - "$SCRATCH" "$FX" << 'ZIP_PY_EOF'
import sys, zipfile
s, fx = sys.argv[1:3]
with zipfile.ZipFile(f"{s}/arch/January-2026.zip", "w") as z:
    for name in open(f"{fx}/zip_2026-01.txt").read().split("\n"):
        if name:
            z.writestr(name, "x")
open(f"{s}/arch/March-2026.zip", "wb").write(b"not a zip")
for n in ("UNPROC", "PENDING"):
    open(f"{s}/dev/{n}.jpg", "w").write("x")
ZIP_PY_EOF

# Swap the @SCRATCH@ placeholder for the scratch device directory.
for m in mixed ok; do
  sed "s|@SCRATCH@|$SCRATCH/dev|" "$FX/manifest_$m.tsv" > "$SCRATCH/m_$m.tsv"
done

MIXED=(-m "$SCRATCH/m_mixed.tsv" -s "$STATE" -a "$ARCH" -o "$SCRATCH/r_mixed.tsv")
OK=(-m "$SCRATCH/m_ok.tsv" -s "$STATE" -a "$ARCH" -o "$SCRATCH/r_ok.tsv")
GARBAGE=(-m "$FX/manifest_garbage.tsv" -s "$STATE" -a "$ARCH" -o "$SCRATCH/r_garbage.tsv")

pass=0
fail=0

ok_case() { echo "PASS  $1"; pass=$((pass + 1)); }
bad_case() { echo "FAIL  $1"; fail=$((fail + 1)); }

# check NAME WANT_EXIT WANT_TEXT AUDIT_ARGS...
check() {
  local name="$1" want_rc="$2" want_text="$3"
  shift 3
  local out rc
  out="$(bash "$AUDIT" "$@" 2>&1)"
  rc=$?
  if [ "$rc" -eq "$want_rc" ] && printf '%s\n' "$out" | grep -qF -- "$want_text"; then
    ok_case "$name"
  else
    bad_case "$name (exit $rc, want $want_rc; want text: $want_text)"
    printf '%s\n' "$out" | sed 's/^/        /'
  fi
}

# check_report NAME REPORT_FILE WANT_TEXT
check_report() {
  if grep -qF -- "$3" "$2"; then
    ok_case "$1"
  else
    bad_case "$1 (want text: $3)"
    sed 's/^/        /' "$2"
  fi
}

check "mixed: exit 1 and fail count" 1 "FAIL: 8 manifest paths not accounted for (1 under /WhatsApp/)" "${MIXED[@]}"
check "mixed: 2026-01 counts" 1 "2026-01: 8 total | DELETED_NOT_IN_ZIP 1 | GONE 2 | IN_ZIP 3 | STATE_COMPRESSED 1 | UNPROCESSED 1" "${MIXED[@]}"
check "mixed: 2026-02 counts" 1 "2026-02: 3 total | DELETED_ZIP_MISSING 1 | NO_ZIP_GONE 1 | NO_ZIP_YET 1" "${MIXED[@]}"
check "mixed: 2026-03 counts" 1 "2026-03: 1 total | ZIP_UNREADABLE 1" "${MIXED[@]}"
check "mixed: legend explains NO_ZIP_GONE" 1 "NO_ZIP_GONE: month has no zip, no DELETED entry, original not on disk" "${MIXED[@]}"
check "mixed: uses the fixture state log" 1 "(3 urls)" "${MIXED[@]}"
check "mixed: uses the scratch archives dir" 1 "archives:  $ARCH" "${MIXED[@]}"

check_report "report: header has msg column" "$SCRATCH/r_mixed.tsv" "$(printf 'month\tclass\tpath\tmsg')"
check_report "report: NO_ZIP_GONE row carries its msg" "$SCRATCH/r_mixed.tsv" "$(printf '2026-02\tNO_ZIP_GONE\t/storage/emulated/0/DCIM/Camera/I.jpg\tmonth has no zip, no DELETED entry')"
if [ "$(( $(wc -l < "$SCRATCH/r_mixed.tsv") ))" -eq 10 ]; then
  ok_case "report: header + 9 non-IN_ZIP rows"
else
  bad_case "report: header + 9 non-IN_ZIP rows (got $(wc -l < "$SCRATCH/r_mixed.tsv") lines)"
fi

check "ok manifest: exit 0" 0 "OK: every manifest path is IN_ZIP, or in a month with no zip and its original still on disk" "${OK[@]}"
check "garbage manifest: exit 2" 2 "0 usable lines" "${GARBAGE[@]}"
check "missing manifest: exit 2" 2 "manifest not found" -m "$SCRATCH/none.tsv" -s "$STATE" -a "$ARCH" -o "$SCRATCH/r_none.tsv"
check "unknown flag: exit 2" 2 "usage:" -z

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
exit $?
