#!/data/data/com.termux/files/usr/bin/bash
# tests/diagnostics/manifest_order_audit.sh -- read-only: are audit failures appended after the good rows, or interleaved?
# Usage: manifest_order_audit.sh -m MANIFEST -r AUDIT_REPORT_TSV [-c CLASS] [-p PATH_SUBSTRING]
# Group A = report rows of CLASS (default UNPROCESSED) whose path contains PATH_SUBSTRING (default any).
# Group B = manifest rows in A's months that are not in the report at all (i.e. IN_ZIP).
# Exit 0: report printed. Exit 2: bad input.

set -uo pipefail

MANIFEST=""; REPORT=""; CLASS="UNPROCESSED"; PAT=""
while getopts "m:r:c:p:" opt; do
  case "$opt" in
    m) MANIFEST="$OPTARG" ;;
    r) REPORT="$OPTARG" ;;
    c) CLASS="$OPTARG" ;;
    p) PAT="$OPTARG" ;;
    *) echo "usage: manifest_order_audit.sh -m MANIFEST -r AUDIT_REPORT_TSV [-c CLASS] [-p PATH_SUBSTRING]" >&2; exit 2 ;;
  esac
done
if [ ! -f "$MANIFEST" ] || [ ! -f "$REPORT" ]; then
  echo "ERROR: need existing -m MANIFEST and -r AUDIT_REPORT_TSV" >&2
  exit 2
fi

python3 - "$MANIFEST" "$REPORT" "$CLASS" "$PAT" << 'ORDER_PY_EOF'
import sys
from bisect import bisect_right

manifest, report, cls, pat = sys.argv[1:5]

# Report rows: month, class, path (header skipped).
in_report = set()
a_paths = set()
a_months = set()
with open(report) as fh:
    next(fh, None)
    for line in fh:
        p = line.rstrip("\n").split("\t")
        if len(p) < 3:
            continue
        in_report.add(p[2])
        if p[1] == cls and pat in p[2]:
            a_paths.add(p[2])
            a_months.add(p[0])

# Manifest: line number (1-based), month, path. Same filter as the audit.
seq = []   # (line, 'A' or 'B') in manifest order
with open(manifest) as fh:
    for n, line in enumerate(fh, 1):
        p = line.rstrip("\n").split("\t")
        if len(p) < 3:
            continue
        if p[2] in a_paths:
            seq.append((n, "A"))
        elif p[2] not in in_report and p[0] in a_months:
            seq.append((n, "B"))

a = [n for n, g in seq if g == "A"]
b = [n for n, g in seq if g == "B"]
if not a or not b:
    print(f"ERROR: group A={len(a)} B={len(b)}; need both non-empty", file=sys.stderr)
    sys.exit(2)

def med(x):
    return x[len(x) // 2]

# P(A line < B line) over all A,B pairs: 1.0 = all A first, 0.0 = all A last, ~0.5 = mixed.
p_a_first = sum(len(b) - bisect_right(b, x) for x in a) / (len(a) * len(b))

# Runs of A in the A/B sequence: 1 run = one contiguous block.
runs, longest, cur, prev = 0, 0, 0, None
for _, g in seq:
    if g == "A":
        cur = cur + 1 if prev == "A" else 1
        if prev != "A":
            runs += 1
        longest = max(longest, cur)
    prev = g

b_before_first_a = sum(1 for x in b if x < a[0])
b_after_last_a = sum(1 for x in b if x > a[-1])

print(f"filter:   class={cls} path contains '{pat}' months={len(a_months)}")
print(f"A (leftovers): {len(a)} rows, lines {a[0]}..{a[-1]}, median {med(a)}")
print(f"B (archived):  {len(b)} rows, lines {b[0]}..{b[-1]}, median {med(b)}")
print(f"P(A before B): {p_a_first:.3f}   (1.0 = all A first, 0.0 = all A last, ~0.5 = mixed)")
print(f"A runs: {runs} (longest {longest} of {len(a)})   1 run = one contiguous block")
print(f"B rows before first A: {b_before_first_a} | after last A: {b_after_last_a}")
if runs == 1 and b_before_first_a == len(b) - b_after_last_a:
    print("VERDICT: A is one contiguous block")
elif p_a_first > 0.9 or p_a_first < 0.1:
    print("VERDICT: A mostly separated from B (not one block)")
else:
    print("VERDICT: A interleaved with B")
ORDER_PY_EOF
exit $?
