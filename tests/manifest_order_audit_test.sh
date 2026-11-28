#!/data/data/com.termux/files/usr/bin/bash
# tests/manifest_order_audit_test.sh -- runs manifest_order_audit.sh on tests/fixtures/manifest_order/ and checks exit code and output text.
# Usage: bash tests/manifest_order_audit_test.sh
# Exit 0: every case passes. Exit 1: any case fails.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$(realpath "$0")")/.." && pwd)"
AUDIT="$SCRIPT_DIR/tests/diagnostics/manifest_order_audit.sh"
FX="$SCRIPT_DIR/tests/fixtures/manifest_order"
REPORT="$FX/audit_report.tsv"

pass=0
fail=0

# check NAME WANT_EXIT WANT_TEXT AUDIT_ARGS...
check() {
  local name="$1" want_rc="$2" want_text="$3"
  shift 3
  local out rc
  out="$(bash "$AUDIT" "$@" 2>&1)"
  rc=$?
  if [ "$rc" -eq "$want_rc" ] && printf '%s\n' "$out" | grep -qF -- "$want_text"; then
    echo "PASS  $name"
    pass=$((pass + 1))
  else
    echo "FAIL  $name (exit $rc, want $want_rc; want text: $want_text)"
    printf '%s\n' "$out" | sed 's/^/        /'
    fail=$((fail + 1))
  fi
}

check "appended: one contiguous block" 0 "VERDICT: A is one contiguous block" \
  -m "$FX/manifest_appended.tsv" -r "$REPORT" -p DCIM/Camera
check "appended: P(A before B) is 0.000" 0 "P(A before B): 0.000" \
  -m "$FX/manifest_appended.tsv" -r "$REPORT" -p DCIM/Camera
check "interleaved: verdict" 0 "VERDICT: A interleaved with B" \
  -m "$FX/manifest_interleaved.tsv" -r "$REPORT" -p DCIM/Camera
check "interleaved: 6 runs" 0 "A runs: 6 (longest 1 of 6)" \
  -m "$FX/manifest_interleaved.tsv" -r "$REPORT" -p DCIM/Camera
check "two blocks: mostly separated" 0 "VERDICT: A mostly separated from B" \
  -m "$FX/manifest_two_blocks.tsv" -r "$REPORT" -p DCIM/Camera
check "leftovers only: exit 2 (no archived rows)" 2 "group A=6 B=0" \
  -m "$FX/manifest_leftovers_only.tsv" -r "$REPORT" -p DCIM/Camera
check "missing manifest: exit 2" 2 "need existing -m MANIFEST" \
  -m "$FX/no_such_manifest.tsv" -r "$REPORT"
check "unknown flag: exit 2" 2 "usage:" -z

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
exit $?
