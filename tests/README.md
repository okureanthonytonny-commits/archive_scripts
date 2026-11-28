# tests/

What lives here, how to run each piece, and how to read what it prints.
"Hermetic" means it runs from the repo alone and never touches real device
data. "Device" means it needs the real phone files.

## At a glance

| Script | Kind | Touches real data? | Exit codes |
|---|---|---|---|
| `manifest_order_audit_test.sh` | hermetic test | no | 0 all pass, 1 any fail |
| `manifest_zip_audit_test.sh` | hermetic test | no (scratch dir only) | 0 all pass, 1 any fail |
| `diagnostics/check_files.sh` | preflight | read-only | 0 all present, 1 missing |
| `diagnostics/check_deps.sh` | preflight, interactive | may run `pkg install` if you answer y | 0 required tools present, 1 not |
| `diagnostics/manifest_zip_audit.sh` | audit | read-only | 0 clean, 1 findings, 2 bad input |
| `diagnostics/manifest_order_audit.sh` | audit | read-only | 0 report printed, 2 bad input |
| `diagnostics/orphan_status.sh` | inspection | read-only | 1 if the month has no staging dir |
| `run_retry_test.sh` | device test | yes, see Known limits | none defined, read the output |
| `env_sanity_test.sh` | device test, interactive | throwaway manifest only | 1 if no valid dir given |

## Hermetic tests

```
bash tests/manifest_order_audit_test.sh
bash tests/manifest_zip_audit_test.sh
```

Each case prints `PASS` or `FAIL`. A `FAIL` line shows the exit code it got,
the exit code and text it wanted, and then the audit's own output indented
underneath. The last line is `N passed, M failed`, and the exit code is 1 if
anything failed.

`manifest_zip_audit_test.sh` builds a scratch device in `tests/.scratch/`
(zips, files that exist on disk) and passes every input to the audit with
flags, so it never reads your real manifest, state log or archives. The
scratch directory is removed on exit. If the test is killed with SIGKILL the
trap cannot run, so remove it by hand: `rm -rf tests/.scratch`.

## Preflight

```
bash tests/diagnostics/check_files.sh
bash tests/diagnostics/check_deps.sh
```

`check_files.sh` prints `OK: all required files present (N checked)` or
`MISSING (required): ...` with a `git status` and `git checkout` line for each
missing file. `check_deps.sh` prints `OK` or `MISSING` for required tools
(python3, ffmpeg, cwebp, zip, unzip, tmux) and optional ones
(termux-wake-lock, termux-notification), and asks before installing anything.

## Audits (run against real data)

### manifest_zip_audit.sh

Checks every manifest line against its month zip and the state log.

```
bash tests/diagnostics/manifest_zip_audit.sh [-m MANIFEST] [-s STATE_LOG] [-a ARCHIVES_DIR] [-o REPORT_TSV]
```

Defaults come from `lib/config.sh` (`.env`). Output is one line per month with
a count per class, then a "classes seen:" legend, then `OK:` or
`FAIL: N manifest paths not accounted for (W under /WhatsApp/)`. The report
TSV has the columns `month class path msg` and lists every row that is not
`IN_ZIP`.

`OK` means every path is `IN_ZIP`, or is in a month with no zip yet and its
original is still on disk. It does not mean every file exists somewhere.

| Class | Counts as | Meaning |
|---|---|---|
| `IN_ZIP` | ok | found in the month's zip |
| `NO_ZIP_YET` | ok | month has no zip yet, original still on disk |
| `NO_ZIP_GONE` | fail | no zip, no DELETED row, original not on disk |
| `DELETED_ZIP_MISSING` | fail | state log says archived and deleted, but the zip is missing |
| `DELETED_NOT_IN_ZIP` | fail | state log says deleted, zip exists but has no entry for it |
| `ZIP_UNREADABLE` | fail | the zip exists but does not open as a zip |
| `STATE_<X>` | fail | last state is X (not DELETED) and the file is not in the zip |
| `UNPROCESSED` | fail | original on disk, no state log entry, not in the zip |
| `GONE` | fail | original not on disk, no state log entry, not in the zip |

Older manifests also list Android `.thumbnails` cache files. They show up as
`UNPROCESSED`/`GONE` and are noise, not data loss.

### manifest_order_audit.sh

Answers whether the leftovers were appended after the archived rows or are
interleaved with them. It reads a report from `manifest_zip_audit.sh`.

```
bash tests/diagnostics/manifest_order_audit.sh -m MANIFEST -r AUDIT_REPORT_TSV [-c CLASS] [-p PATH_SUBSTRING]
```

Group A is the report rows of `CLASS` (default `UNPROCESSED`) whose path
contains `PATH_SUBSTRING`. Group B is the manifest rows in A's months that are
not in the report, meaning the archived rows. Reading the output:

- `P(A before B)`: share of A/B pairs where the leftover comes first. 1.0 means
  all leftovers first, 0.0 all last, about 0.5 mixed.
- `A runs`: number of contiguous blocks the leftovers form in manifest order.
  1 means one block.
- `B rows before first A / after last A`: archived rows outside the leftover span.
- `VERDICT`: "one contiguous block", "mostly separated from B", or "interleaved".

`ERROR: group A=N B=0` means the manifest has no archived rows for those
months, usually because it was rebuilt after they ran. Use an older manifest.

### orphan_status.sh

`bash tests/diagnostics/orphan_status.sh YYYY-MM` lists each staged file for
the month with whether the staged file, the original and a track entry exist.

## Device tests

`run_retry_test.sh` exercises the retry-on-FAILED branch and `verify()` on two
fixture mp4s. It prints the state of each file before and after. It does not
call `delete()`. `env_sanity_test.sh` asks for real directories and checks the
`.env`/`--include`/`--exclude` handling against a throwaway manifest.

## Fixtures

| Path | Used by |
|---|---|
| `fixtures/manifest_order/` | `manifest_order_audit_test.sh`: one shared `audit_report.tsv` and four manifests (appended, interleaved, two blocks, leftovers only) |
| `fixtures/manifest_zip/` | `manifest_zip_audit_test.sh`: manifests, a state log and `zip_2026-01.txt` (entry names; the test builds the zip). `@SCRATCH@` in a manifest is replaced by the scratch directory at run time |
| `fixtures/test_state_log.tsv` | `run_retry_test.sh` |
| `fixtures/moov-atom-missing/` | broken staged mp4s, see its README |

## Known limits

- `lib/config.sh` sources `.env` after reading the environment, so a value in
  `.env` beats one the caller exported. The audits take `-m/-s/-a` flags for
  that reason. `run_retry_test.sh` exports `STATE_LOG` instead, so if `.env`
  sets `STATE_LOG` (`.env.example` does) it runs against the production state
  log, not the fixture. Check with `grep STATE_LOG .env`. Not fixed yet.
- `run_retry_test.sh` needs the two originals in `DCIM/Camera`, writes into the
  real `archive_staging/2026-03`, and appends rows to
  `fixtures/test_state_log.tsv`.
- The audits are diagnostics, not pass/fail tests: they exit 1 when they find
  something, which is a finding and not a broken script.
