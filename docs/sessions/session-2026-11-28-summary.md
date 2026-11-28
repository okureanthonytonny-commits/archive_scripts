# Session 2026-11-28 -- WhatsApp check, manifest audit, conventions, patchx

## Starting point

- Question: were WhatsApp files actually archived, and which names are
  in the zips?

## What happened

- WhatsApp is not skipped. Any path containing `/WhatsApp/` takes the
  `copy` branch in `single_file_compressor.sh` (plain `cp`, no
  re-encode), then is verified and zipped like the rest. The README's
  "skipped" wording was stale (fixed in `3695b3a`).
- `.env` scans only `DCIM`, `Pictures`, `Movies` (`.thumbnails`
  excluded). `Android/media/com.whatsapp/` and a top-level
  `/storage/emulated/0/WhatsApp/` are never scanned. Manifest WhatsApp
  paths: 17 in `DCIM/WhatsApp`, 16 in `Movies/WhatsApp`, 69 in
  `Pictures/WhatsApp` (102).
- `/WhatsApp/` entries per zip: April 8 (3 directory entries + 5 files,
  original names kept, e.g. `IMG-20260411-WA0027.jpg`), August 8 (not
  split into dirs/files), every other month 0.
- Manifest lines containing `/WhatsApp/` per month: 2026-01 2, 02 25,
  03 13, 05 19, 06 12, 07 17, 08 8, 09 2, 10 4. So Jan-Mar and May-Jul
  have WhatsApp files in the manifest but not in their zips.
- Example: `Pictures/WhatsApp/IMG-20260208-WA0041.jpg` is on disk (mtime
  Feb 9), not in `February-2026.zip`, no `state_log.tsv` row. Not lost.
- `state_log.tsv`: 12,643 rows, by month of timestamp: 2026-08 11,782,
  2026-09 3, 2026-10 858.
- New read-only diagnostic `tests/diagnostics/manifest_zip_audit.sh`:
  every manifest line vs its month zip vs the state log. Classes:
  `IN_ZIP`, `NO_ZIP_YET`, `UNPROCESSED`, `DELETED_NOT_IN_ZIP`,
  `DELETED_ZIP_MISSING`, `GONE`, `STATE_<name>`, `ZIP_UNREADABLE`.
  Report TSV at `$LOG_DIR/manifest_audit.tsv`; exit 1 on any failure.
- Audit output on the current manifest (994 lines): 2025-12 2
  UNPROCESSED; 2026-01 143; 02 183; 03 202 + 1 GONE; 04 2; 05 18 + 1
  GONE; 06 12; 07 17; 08 286 IN_ZIP; 09 97 and 10 30 NO_ZIP_YET.
  581 failing paths, 88 of them under `/WhatsApp/`.
- Reading: matches the 2026-10-30 leftovers (477 pre-April `Camera`
  files). The audit adds non-Camera files and WhatsApp. May-Jul lines
  are almost all WhatsApp. UNPROCESSED means still on disk, not lost.
- Blind spot: none of January's 212 archived files appear in the
  current manifest (0 `IN_ZIP` for Jan-Jul). It looks rebuilt from disk
  after the runs (inferred, not proven), so the audit can only report
  what is still on disk for those months.
- Two `GONE` paths (one 2026-03, one 2026-05): not on disk, not in a
  zip, no state row. Not checked against B2 yet.
- Backup: `rclone copy` to B2 bucket `okureanthonytonny-phone-backup`,
  never deletes at the destination. `DCIM`/`Pictures`/`Movies` were
  never excluded; `Android/**` was excluded until a few weeks ago. B2
  holds originals (`.jpg`), zips hold `.webp`: compare by path/name, not
  size or hash. WhatsApp files are `copy`-kind, so byte-identical.
- Conventions closed: `AGENTS.md` pitfall 14/15 splice fixed and a
  `## Working conventions` section added (`1cf7798`); `docs/tone.md`
  gained three items (`5a0b7b3`).
- patchx (own repo, `d3fdcf7`) adjusted and tested: runs from any
  subdirectory, commits only touched files, `WRITTEN locally ... NOT
  pushed` and `PUSHED (n earlier commit(s))` states, gitignored path is
  an ABORT, UTF-8 I/O, 17 tests in `tests/test_patchx.py`. First real
  use: the `tone.md` patch.

## Follow-up: manifest audit on older manifests

- `manifest_zip_audit.sh` gained `-m MANIFEST`. New read-only
  `tests/diagnostics/manifest_order_audit.sh` (`-m`, `-r`, `-c`, `-p`):
  for failing rows (A) vs archived rows in the same months (B) it
  reports P(A before B), the number of contiguous A runs, and how
  many B rows fall before/after the A span.
- `~/archive_manifest.bak-20261016.tsv` (4880 lines): 1,772 failing
  paths. 1,223 under `.thumbnails`, 477 `DCIM/Camera` UNPROCESSED,
  27 `DCIM/Screenshots` GONE, 8 `DCIM/Camera` GONE, 27 under
  `Pictures/.gs`/`.gs_fs0` GONE. It has no IN_ZIP rows for 2026-01 to
  2026-04, so it was already rebuilt after those runs.
- `~/archive_junk/archive_manifest.tsv` (5910 lines) still has the
  archived rows (2026-01: 212 IN_ZIP, matching the archived count).
  Its 477 Camera leftovers are lines 1241..2635, one contiguous run
  after all 1,024 archived 2026-01..04 rows (lines 1..1030): appended
  later, not interleaved. At line 1241 the Camera listing restarts at
  `20260115`, which looks like a second scan pass. Why the first pass
  missed those files is not determined. `.thumbnails` rows are also
  late (P(A before B) 0.004).
- `archive_junk` has 6 `2099-01` rows (`DELETED_ZIP_MISSING`),
  probably test dummies. Not checked.

## Open items

- Add a zip -> state log direction to the audit (zip entries with no
  `DELETED` row), since the current manifest cannot see archived files.
- Check the 2 `GONE` paths in B2 (`rclone lsf`). B2 commands go in their
  own file behind wrappers.
- Decide how to archive the leftovers (477 Camera files plus WhatsApp
  and other paths). Not decided. No rerun of 2026-01/02/03 until then:
  `multi_month_zipper.sh` skips a month whose zip exists.
- Document every env var with its default and known limitations (e.g.
  the `build_manifest.sh` default output path).
- Rewrite `AGENTS.md` pitfalls 8, 12, 13, 15 for patchx after a few more
  real uses (self-delete, `.patches/`, inline retry no longer apply).
- 2026-09 (97 manifest lines) and 2026-10 (30) not run yet.
