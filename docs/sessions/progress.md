# progress.md — Phone Archive Pipeline

## 2026-07-29
- Backed up `/storage/emulated/0` to Backblaze B2 via rclone. Verified
  with `rclone check` — 2958 matched, 22 diffs. Re-synced 5 missing
  files, re-checked clean (17 remaining diffs were already-deleted
  local files, expected).
- Found 1 duplicate file group (3 copies of one WhatsApp image),
  confirmed by hash, resolved — kept 1.
- Benchmarked compression on real device:
  - Photos → WebP q80: ~74% reduction
  - Screenshots → WebP lossless: ~46% reduction (even from JPEG source)
  - Video → H.264 CRF30 software encode: 72-90% reduction depending on
    content (daylight footage compresses less than night/noisy footage)
  - Encode rate: ~1.6x realtime at 720p, ~3.1x realtime at 1080p
- Scanned DCIM + Movies + Pictures, files 90+ days old: 1733 files,
  37.9GB, across 5 months (2025-12 through 2026-04).
- First real run (2026-04) died overnight — Termux killed by Android,
  no wake lock held. 41/152 files staged, zero data loss (deletion
  step was never reached).

## 2026-07-30
- Root-caused the crash: no `termux-wake-lock`, no `tmux`. Added both.
- Added resumability (skip already-staged files), then found device
  storage at 94% (120.8GB/128GB) — added disk-safety abort checks.
- Redesigned deletion: was "zip whole month → verify → batch delete."
  Changed to per-file delete-after-verify (compress → decode-check
  output → delete original only if verified). Removes the disk-order
  constraint entirely — space frees up continuously per file.
- Refactored from one script into modules:
  `lib/common.sh`, `lib/compress.sh`, `archive_compress.sh`,
  `archive_run_all.sh`. All four written and delivered.
- Chose processing order: oldest month first (2025-12 → 2026-04) —
  least-critical data touched first.
- Session closed with docs written (this file, architecture.md,
  session summary). Next step: run `archive_run_all.sh 2026-04` as
  first test of the full modular pipeline against the partially-staged
  month, then run the rest.

## 2026-07-31
- Recovered from missing `archive_compress.sh` (never actually delivered
  to device last session despite docs saying so) — rebuilt from
  `common.sh`/`compress.sh`/`architecture.md`, confirmed consistent.
- Fixed two bugs found on first real run: `df -m` unsupported on
  Termux's `df` (switched to `df -k` + arithmetic), and `zip` binary
  missing (`pkg install zip`).
- 2026-04 completed end-to-end: compressed, zipped (564MB from
  4511MB, ~87.5% reduction), verified, staging cleared.
- Found and fixed `SKIP_RESUME` bug: resume check returned before the
  verify+delete step, so resumed files' originals were never deleted.
  41 stuck originals from 2026-04 manually cleaned up after confirming
  they were already safely zipped.
- Added `set_state()` to `common.sh` (single-line overwrite status
  file at `~/archive_scripts/.state`) for crash/kill recovery, in
  place of relying on tmux session names or scrollback.
- Decided against a dedicated "months done" tracking file — the zip
  files in `/storage/emulated/0/Archives/` already serve as the
  ground-truth completion marker.
- Started 2026-03 as second test (chosen as smallest remaining month,
  ~4.1GB). Crashed early both times: first attempt died before any
  file processed, second attempt lost the whole tmux server mid-run
  despite Termux battery already set to Unrestricted — cause
  unresolved. Also logged spurious "missing on disk" entries for files
  manually confirmed to still exist. Both logged in new `issues.md`.
- Created `docs/issues.md` for this project (didn't exist before).
- Session closed with SKIP_RESUME fix applied but not yet exercised
  live (2026-03 never got far enough to test it). Next session: resolve
  the two 2026-03 mysteries before re-attempting, or route around them
  if a device-level cause is found (e.g. checking load average during
  a live run, or logcat around the kill time).

## 2026-08-02
- Long session: full pipeline rewrite, from monolithic per-file script
  to a state-tracked, multi-pass architecture.
- Root cause of the naming confusion (`compress.sh` secretly containing
  `process_month()`) diagnosed via a fresh architecture diagram, then
  split into single-responsibility files.
- Designed and built `track.py`: append-only per-url state log
  (`PENDING/COMPRESSED/VERIFIED/DELETED/FAILED/MISSING`), replacing
  ad-hoc log strings with a queryable single source of truth. Added a
  `note` field after realizing FAILED states carried no diagnostic
  info — now captures real tool stderr + which check failed, the
  practical equivalent of a traceback in bash.
- Split the pipeline into: `single_file_compressor.sh` (one file in,
  one file out), `verify.sh` (decode-check + reason), `delete.sh`
  (remove original iff verified), `multi_file_pipeline.sh`
  (orchestration only — three passes with a hard `wait` barrier
  between compress and verify, to prevent a real race condition with
  backgrounded video jobs).
- Replaced incrementally-written `files.tsv` with `summary.py` — a
  pure query over `state_log.tsv`, removing a second source of truth
  that could silently drift from the real state on a crash.
- Found and fixed three real bugs during testing (see `issues.md` for
  detail): a video/verify race, a DELETED-file-misread-as-MISSING
  resume bug, and missing `source` lines that would have failed at
  runtime on the very first real invocation.
- Full rename pass for clarity: `archive_run_all.sh` →
  `multi_month_zipper.sh`, `archive_compress.sh` →
  `single_month_zipper.sh`, `lib/compress.sh` →
  `lib/single_file_compressor.sh`, `lib/process_month.sh` →
  `lib/multi_file_pipeline.sh`. Removed dead `compress_one.sh` and
  `file_log()`.
- Created `docs/CONTRACTS.txt` — explicit map of every cross-file
  reference (by-name vs by-path), specifically to catch the class of
  bug that caused the missing-source-lines issue above.
- Rewrote `architecture.md` and the architecture diagram fresh against
  the final structure (both were badly stale mid-session).
- Migrated the old backlog note (tiered compression, preview+link
  architecture, semantic search, dedup-by-hash) into `ideas.md`.
- Everything proven in a sandbox against synthetic files, NOT yet run
  on-device. Next session: on-device smoke test with disposable files,
  then a monitored real retry of 2026-03.

## 2026-08-03
- On-device smoke test, first real run of the rewritten pipeline: 6
  disposable files (3 video, 3 photo/screenshot) under a fake month
  `2099-01`, added directly to `archive_manifest.tsv` by hand (bypassing
  whatever normally builds it). Clean pass — 68MB → 9.9MB (~85%
  reduction), zip verified, staging cleared, `track.py get` confirmed
  state matched `files.tsv`. One non-bug surfaced: WhatsApp-path files
  get `OK_STORED_DELETED` (copied, not compressed) by design — WhatsApp
  already compresses on send.
- Everything below was written *after* that smoke test and is still
  UNTESTED on-device — this is the key thing session 5 needs to verify
  before trusting a real month:
  - Preflight checks in both entry scripts: hard-fail immediately if
    any required lib/code file is missing, instead of a confusing
    mid-run "command not found" crash (the same bug class as the
    missing-`source`-lines issue from 2026-08-02).
  - Zip-list fix: `single_month_zipper.sh` used to `zip -rq` the whole
    staging directory. Now it builds the zip's file list from
    `track.py`'s `DELETED` (terminal success) state only — a corrupt
    or leftover file physically sitting in staging can no longer
    silently ride into the archive.
  - `ANOMALY_MODE` (wait/cancel/skip): prompted once at launch (outer,
    pre-tmux invocation, while attended), passed via env var into the
    detached tmux session and through to any `single_month_zipper.sh`
    calls `multi_month_zipper.sh` makes. Governs what happens when a
    reconciliation anomaly is found.
  - Three-way reconciliation check before zipping, using per-file state
    from `track.py` rather than filename-diffing: `STUCK` (never
    reached a terminal state), `GHOST` (state says `DELETED` but the
    staged file is physically gone), `ORPHAN` (physical file in staging
    with no confirmed `DELETED` entry backing it — supersedes the
    narrower staging-vs-zip-count check from earlier the same session).
    Any of the three trips the same wait/cancel/skip gate; `cancel`
    exits 3, `skip` proceeds with only the confirmed files.
  - `multi_month_zipper.sh` now recognizes exit code 3 distinctly (was
    falling into the generic "exit 1 = zip problem" message).
- Decided against running the full 5-month batch immediately. Plan
  instead: a deliberate mixed trust test — `2026-04` (already archived,
  tests the orchestrator's skip-existing-zip path), `2026-01` (clean,
  untouched), `2026-03` (the messy half-crashed-under-the-old-pipeline
  one) — each run individually via `single_month_zipper.sh` before
  trusting `multi_month_zipper.sh` unattended on everything.
- Added a documentation convention to `tone.md`: patch-script output
  (`SKIPPED`/`WRITTEN`/`ABORT`) must name the change it belongs to,
  not just print the bare status word — several one-off patch scripts
  piling up in `$HOME` made scrollback untraceable otherwise.
- Session closed here on token-budget grounds (this chat had grown
  very long) rather than a natural stopping point in the work. Next
  session starts by re-verifying the 2099-01 test data note below,
  then proceeding to the mixed trust test.

## 2026-08-06
- Ran the mixed trust test planned last session: `2026-04`, `2026-01`,
  `2026-03`, each via `single_month_zipper.sh` individually.
- `2026-04` hung indefinitely with 0 files to process. Root cause: a
  bare `wait` in `multi_file_pipeline.sh`'s Pass 1 barrier waits on
  *every* background job in the shell, not just the video compress
  jobs it was meant for — including the `tee` process substitution
  `single_month_zipper.sh` uses for logging, which never exits until
  the script's own stdout closes. Deadlock, even with zero video jobs
  spawned. Fixed by tracking video job PIDs in an array and waiting
  only on those.
- `2026-01` (212 files, ~6.4GB) ran clean end-to-end after the fix,
  confirming it holds under real multi-hour load, not just the
  instant-exit case.
- `2026-03`: Pass 2 correctly caught 2 real `ffprobe` verify failures.
  Reconciliation then flagged 28 `ORPHAN` files. Investigated by hand
  rather than trusting `[s]kip` blind — found 26 genuine orphans,
  `.webp`/`.mp4` outputs from an earlier abandoned March run (staged
  2026-07-31, three days before the current manifest was rebuilt).
  Originals no longer exist in `DCIM` — these staged files are the
  only surviving copies. Chose `[c]ancel`: reversible, leaves staging
  untouched, versus an unverified `[s]kip` behavior on untracked files
  with irreplaceable data at stake.
- Logged an idea to `ideas.md`: throttling the pipeline to spread
  work over time and compete less with other apps running
  concurrently.
- Trust test: 2/3 months clean (`2026-04`, `2026-01`). `2026-03`
  passed for the tooling (anomaly detection worked as designed) but
  the month itself is blocked pending a manual fix.

## Open items
- Apps+System storage (~45GB) not addressable by this pipeline —
  needs manual `Settings → Apps → clear cache` pass.
- (2026-07-31 backlog items migrated into `ideas.md` on 2026-08-02.)
- **2026-03 unblocked (2026-08-08):** all 75 true orphans folded into
  manifest + track.py. Ready for `single_month_zipper.sh 2026-03`.

## 2026-08-07
- Diagnosed the 2 `ffprobe`-failed files from 2026-08-06: checked the
  real originals in `DCIM` directly with `ffprobe` — both decode
  clean. Root cause isolated to the staged compressor output, not the
  source: `moov atom not found` (truncated write), consistent with the
  abandoned 2026-07-31 pre-rewrite run.
- Decided to use the two broken files as real regression-test fixture
  data rather than just fixing them by hand — copied the broken staged
  copies to `tests/fixtures/moov-atom-missing/` before touching
  anything, so the specimens survive the fix.
- Built retry-on-`FAILED` logic: `track.py count <url> <STATE>` (log
  scan, no schema change) for attempt counting, plus a Pass 1
  extension in `multi_file_pipeline.sh` — a `FAILED` file under
  `RETRY_MAX` attempts gets its stale staged output cleared and falls
  through to reprocess; at the cap it's skipped with a clear log
  instead of looping. Found along the way that clearing the stale
  output isn't optional cleanup — `compressor_process()` skips
  recompression if the output file already exists non-empty, so
  without the delete the retry would silently no-op.
- Test isolation went through two real mistakes before landing
  correctly: first seeded fixture `FAILED` entries directly into
  production `.state_log.tsv` (should have used an isolated log from
  the start — caught after the fact, left the accidental rows in place
  per the append-only convention rather than editing history, noted in
  the fixtures README instead). Second, a manual isolated-log test
  silently fell back to production because `STATE_LOG`'s export didn't
  survive between shell commands — no error, just a wrong-looking
  right answer. Fixed by writing `tests/run_retry_test.sh`, a
  self-contained script that sets `STATE_LOG` and sources everything
  itself rather than depending on caller-shell state.
- With retry logic validated in isolation, re-ran it against
  production `track.py` (bypassing the automated retry-count guard
  once, deliberately and knowingly, since the count was inflated by
  the earlier accidental seed rather than reflecting a real second
  failure) — both files recompressed clean and reached `VERIFIED`.
  `bugQueue.md` entry closed.
- Surfaced two related deferred gaps while debugging test isolation:
  reconciliation only counts orphans, never inspects them (why the 2
  corrupted files needed a manual `ffprobe` sweep instead of being
  auto-flagged); and hardcoded paths/config (`STATE_LOG`, `SCRIPT_DIR`,
  Termux-specific shebangs) causing confusing silent failures when a
  shell's environment doesn't carry what every script assumes it will
  — both logged to `issues.md`/`ideas.md` as follow-ups, not built
  this session.
- Adopted git: project had outgrown the "3 simple scripts" assumption
  it started under. Initialized, `.gitignore` for runtime state and
  binary fixtures, baseline commit pushed to GitHub.

## 2026-08-08
- Verified `orphan_status.sh` output against last session's narrative and
  found a mismatch: only 3 of the 26 "orphans" were true orphans (original
  gone, no manifest row) — the other 2 flagged as corrupted last session
  actually still had real originals in `DCIM` and were `VERIFIED`, not
  orphaned. They need normal Pass 3 delete, not manual state writes.
- Integrity-checked all 75 true orphans (72 `.webp` via `dwebp`, 3 `.mp4`
  via `ffprobe`) — all clean.
- Folded all 75 into `archive_manifest.tsv` (2026-03) and `track.py`
  (`DELETED` state, staged path as sole surviving copy) — idempotent
  append loop, verified independently after: `PASS=75 FAIL=0`.
- Hit the Termux `/tmp` permission wall twice more (dwebp error redirect,
  orphan_status.sh output) — same fix as before, redirect to `./`.
  Heredoc paste also proved unreliable mid-session; switched to
  base64+python3 for the data file transfer, which held up clean.
- `2026-03` is now unblocked: manifest has all 84 rows it needs. Next
  `single_month_zipper.sh 2026-03` run zips everything and resolves the
  2 pending Pass-3 deletes.

## 2026-08-09
- Verified the 2 pending `VERIFIED` mp4s (`20260324_080113.mp4`,
  `20260324_080046.mp4`) before running -- both confirmed `VERIFIED` in
  `track.py` (key is full manifest path, not bare filename).
- Ran `single_month_zipper.sh 2026-03`: zipped 84 files (12
  `OK_H264_DELETED` + 72 `OK_WEBP_DELETED`) to
  `/storage/emulated/0/Archives/March-2026.zip` (254M), zip verified,
  staging cleared. `2026-03` complete.
- Ran it a second time deliberately, to see anomaly-gate behavior on
  an already-completed month: all 84 files correctly flagged `GHOST`
  (state `DELETED`, staged file already cleared by run 1) -- not a
  bug, staging just doesn't exist anymore. Chose `[c]ancel`; exited
  clean, no side effects, originals untouched (there were none left
  to touch).
- **Trust test: 3/3** (`2026-04`, `2026-01`, `2026-03` all clean).
  `multi_month_zipper.sh` unattended is now viable for the remaining
  months (`2025-12`, `2026-02`).

## 2026-08-10
- Built `run_overnight.sh`: unattended wrapper — wake-lock, detached
  `tmux`, self-cleanup (releases wake-lock, kills its own `tmux`
  server) and a completion notification on finish.
- Added a circuit-breaker to `multi_month_zipper.sh`: skip an isolated
  per-month failure and continue; still hard-stop on a systemic one
  (low disk, anomaly-cancel). New exit code 4 = "completed with
  skips," distinct from clean success or a real stop.
- Ran `run_overnight.sh` for real across `2025-12` and `2026-02`,
  phone locked overnight: 6h59m, both months succeeded, no skips.
  **Original backlog is now fully archived** (all 5 months).
- Investigated an apparent process-tree anomaly mid-run (stacked
  `single_month_zipper.sh` PIDs, 2 concurrent `ffmpeg` jobs) — false
  alarm, confirmed as intended `MAX_PARALLEL_VIDEO` backgrounding, not
  a bug.
- Parallelized Pass 2 (verify) across files, capped by new
  `MAX_PARALLEL_VERIFY` — same pattern as Pass 1. Real bottleneck was
  serial process-spawn overhead, not per-file I/O; a proposed
  intra-file threaded-verification design was correctly rejected
  before being built, for adding real complexity to solve a problem
  that didn't exist here.
- Session-mechanics fixes folded into `tone.md` (both projects):
  verify-path-before-patching rule, heredoc-delimiter-collision
  lesson, file-delivery convention rewritten as a literal code
  template instead of prose. `.patches/` created in `Ledger`,
  `.gitignore`d in both.
- `README.md` and `architecture.md` refreshed: usage/status sections
  corrected, `run_overnight.sh` documented, new storage + notification
  screenshots.

## 2026-08-13
- Added `.env` support: `lib/config.sh` reads `.env` (template at
  `.env.example`), exports every config var with its prior hardcoded
  value as the fallback, so nothing breaks with no `.env` present.
  `common.sh` now sources `config.sh` for config instead of inlining
  it -- kept to logging/disk-safety functions only, on request (config
  reading is its own concern, not `common.sh`'s).
- Built two standalone preflight diagnostics: `check_deps.sh`
  (external binaries on PATH, interactive y/n install prompts) and
  `check_files.sh` (required repo files present, prints
  git checkout/git status recovery steps if not). Deliberately
  separate scripts -- dependency drift and code drift fail differently
  and want different fixes.
- `build_manifest.sh`: added `--exclude PATH` (repeatable) and
  `INCLUDE_DIRS`/`EXCLUDE_DIRS` in `.env` as the default when no
  positional DIR args are given. Motivated by a real gap: WhatsApp
  media saved into `DCIM/Camera` would get swept into the manifest
  despite intent to skip WhatsApp entirely, since only directory
  inclusion existed, no exclusion. Local sandbox testing caught a real
  bug before it shipped -- --exclude silently no-op'd when given an
  absolute path against a relative-path directory scan (or vice
  versa); fixed by resolving both to absolute paths before matching,
  which also fixed a latent dedup inconsistency for re-scanning the
  same directory in different relative/absolute forms.
- File-hash integrity checking (open item since 2026-08-03) scoped in
  detail, then deliberately deferred -- over-engineering for a 2-star
  repo at current risk level. Logged to ideas.md instead of built.
- CONTRACTS.txt/README.md updated same-session for the .env/config.sh
  change; architecture.md and the mermaid diagram found stale during a
  doc-audit pass and queued for next session rather than fixed
  immediately, given .env's two entries were judged higher priority to
  land same-session.
- Delivery-mechanics lesson: a large full-file overwrite embedded as
  one long Python string line corrupted on paste into the Termux
  terminal. Fixed by splitting delivery into a staged multi-line
  heredoc (the actual file content) plus a short Python wrapper doing
  only the SKIPPED/WRITTEN/git logic -- folded into tone.md as the
  standard approach for large file deliveries going forward. Also
  explicitly ruled out base64/encoding workarounds for paste-corruption
  issues (tripped a safety classifier once before, cost a model
  fallback mid-session) -- plain staged text only, even under delivery
  friction.

## 2026-08-15
- Real-device `.env`/`--exclude` sanity test (queued since 2026-08-13)
  found a genuine bug: `build_manifest.sh`'s arg parser stopped
  reading flags at the first positional directory (classic
  strict-`getopts` `*) break` pattern), so `DIR --exclude PATH` errored
  with `not a directory: --exclude` -- `--exclude` only worked if it
  came *before* any positional dirs. Reproduced live in sandbox before
  touching device code.
- Redesigned `--include`/`--exclude` as order-independent mode
  switches rather than single-value flags (Tonny's design): a bare
  positional arg goes to whichever list is currently active; the
  active list starts as `include` and flips every time `--include`/
  `--exclude` appears, any order, any count, no error cases needed.
  Rewrote `build_manifest.sh`'s parser accordingly. Verified against
  the full mixed-order table (six combinations) in sandbox, then
  cases 1-12 all green on real device (`tests/env_sanity_test.sh`,
  extended with cases 9-12 for the new mode-switch behavior).
- `docs/CONTRACTS.txt` redesigned: dropped stale `(was ...)` naming
  history (git log already has that), rewrote the `build_manifest.sh`
  section for the new semantics, added a **Valid calls**/**On
  violation** table per script/file -- exact error messages and exit
  codes pulled from the actual code, not paraphrased. Pure-library
  files now explicitly say "sourced only, no CLI of its own."
- `README.md`'s `build_manifest.sh` usage line updated to match.
- Compared doc conventions across projects: Ledger's `INDEX.md`/
  `rules.md` solve doc-navigation-at-scale, a problem `archive_scripts`
  doesn't have yet (small `docs/` tree) -- correctly not adopted here,
  per `rules.md`'s own "complexity here is earned, not preemptive"
  philosophy. The real gap was a `CLAUDE.md`-equivalent (project
  context for an agent: dev commands, architecture, key files, common
  pitfalls) -- `archive_scripts` had none. Built `AGENTS.md` at repo
  root; moved `tone.md`'s "Per-session mechanics" section into it
  wholesale (not duplicated) plus two cross-pollinated facts from
  Ledger's `QA.md` (`/tmp` not writable in Termux, the 4-backtick-fence
  CommonMark reasoning). `tone.md` now stays purely about
  communication style.
- An outside review (DeepSeek) suggested a CI/CD pipeline. Most of it
  didn't fit a single-maintainer on-device tool (versioning, release
  artifacts, self-update -- solving a distribution problem that
  doesn't exist here) and was declined. Logged the two genuinely
  free-win pieces (shellcheck, a CI run of the already-self-contained
  `run_retry_test.sh`) to `ideas.md` as decided-against-for-now, not
  built -- no bottleneck yet.
- `ideas.md`'s own convention changed from strictly append-only to
  editable: an idea now gets edited or removed once it's implemented
  or fails validation, instead of sitting there looking still-pending
  forever. Applied immediately: removed the now-stale Reddit post
  draft entry, fixed a literal `\n` (not a real newline) sitting in
  the file from an old escaping bug, added the CI/CD entry under the
  new convention.
- Re-added the end-of-session checklist that got silently dropped when
  the `tone.md` mechanics section was condensed into `AGENTS.md`'s
  pitfalls list -- full content now lives in `AGENTS.md`, `tone.md`
  carries a strong pointer to it rather than a duplicate copy.
- Every delivery this session dry-run tested against a scratch clone
  (fresh `git clone` + fake git identity) before handing the patch
  script over -- catches issues like a missing `.patches/` dir (only
  existed on-device from prior sessions, not in a clean clone) and one
  self-inflicted escaping bug in a `WRITTEN` print message, both
  before either reached the real repo.
- Still open, unchanged from 2026-08-13: `docs/architecture.md` +
  `docs/archive-architecture.mermaid` still don't reflect `config.sh`/
  `build_manifest.sh`. Next up.

## 2026-08-16
- Closed out the doc-staleness item flagged 2026-08-13/08-15:
  `docs/architecture.md` and `docs/archive-architecture.mermaid` now
  reflect `lib/config.sh` and `build_manifest.sh`, which both predated
  the docs by two sessions.
- `architecture.md`: added a `build_manifest.sh` bullet under Entry
  points (explicitly *not* part of the tmux/wake-lock self-relaunch
  group -- it's a by-hand step before a run), and rewrote the File
  reference block -- `config.sh` listed with its real job (reads
  `.env`, owns every default), `common.sh` corrected to just
  logging/disk-safety, `build_manifest.sh` added.
- `archive-architecture.mermaid`: split `config.sh` out of the `Common`
  node into its own node feeding `Common`; added a `BuildManifest` node
  (styled distinctly, sourcing `Config`, appending to `Manifest`) to
  show it sits outside the tmux/wake-lock entry group.
- Caught and fixed an unrelated pre-existing bug while in there: the
  `StateFile` node had a malformed cylinder shape (`[(...."]` missing
  its closing paren), which meant the diagram hasn't actually parsed
  in a real mermaid renderer for a while. Confirmed the bug predated
  this session (`git show HEAD~1`) before fixing it as a third edit in
  the same patch, rather than silently expanding scope.
- Both patches dry-run tested against a scratch clone before delivery;
  the mermaid patch was additionally parse-validated with `mermaid.parse()`
  (headless, via `jsdom`) rather than just eyeballed, which is what
  surfaced the `StateFile` bug in the first place.
- Reviewed remaining `issues.md` backlog (orphan-enumeration-through-
  `verify()`, storage reorg out of `$HOME`, tmux/wake-lock relaunch
  dedup across the three entry scripts) -- none picked up this session,
  still open.

## 2026-08-17
- Added the repo URL (`https://github.com/okureanthonytonny-commits/archive_scripts`)
  to `AGENTS.md` -- previously missing, had to be requested mid-session
  before a clone could happen at all.
- Documented the preferred patch-delivery format in `AGENTS.md` as
  pitfall #12: single heredoc-wrapped, self-running `.sh` artifact
  (`mkdir -p .patches` + `cat > .patches/patch_name.py <<'EOF'` +
  the `python3` call, all in one paste-able block) -- supersedes
  delivering the raw `.py` plus separate typed instructions.
- Found and fixed a real bug in that same delivery convention: patch
  scripts were calling `git rm -f` on themselves to self-delete, but
  `.patches/*` is itself gitignored, so the file was never tracked to
  begin with -- `git rm -f` always failed with "pathspec did not match
  any files", aborting before the self-delete push. Two patches landed
  with this bug live before it was caught (repo-URL patch, heredoc-
  format patch); both left an orphaned untracked `.py` behind that
  needed manual `rm`. Fixed going forward: self-delete via plain
  `os.remove()`/`rm`, no git involved. Logged as pitfall #13.
- Added pitfall #14: check `.gitignore` before treating an untracked
  file surfaced by `git status` as a problem needing cleanup -- may
  just be a known-regenerable artifact that belongs ignored instead.
  Prompted by `tests/sanity_manifest.tsv` showing up as untracked;
  confirmed it's `env_sanity_test.sh`'s own throwaway output, added it
  to `.gitignore` rather than treating it as session debris.
- Every patch this session dry-run tested against a scratch clone
  before delivery, same as prior sessions -- this is what caught the
  `git rm -f` bug's *cause* (gitignored `.patches/*`) rather than just
  its symptom, once it surfaced on-device.
- Still open, unchanged: orphan-enumeration-through-`verify()`, storage
  reorg out of `$HOME`, tmux/wake-lock relaunch dedup across the three
  entry scripts. None picked up this session.

## 2026-08-21
- Delivered last night's tested merge bundle for real: new
  lib/orphan_reconcile.sh (bug-fixed -- retry now clears the stale
  staged output and recompresses from source instead of re-checking
  the same broken file), verify_orphan() in verify.sh,
  single_month_zipper.sh switched over, shared url-derivation in
  tests/diagnostics/orphan_status.sh, architecture docs/mermaid
  updated. 5/5 committed and pushed clean on first on-device run.
- Returning to do close-out + branch deletion, found `main` reset to
  a commit from before both the harness session's docs and last
  night's merge -- 7 commits gone. Traced to a `git filter-repo
  --path-glob '*.env*' --invert-paths --force` run in a *reused*
  Codespace whose local clone hadn't synced since before any of that
  work -- filter-repo only rewrites local history, doesn't fetch
  first, and `--force --all` overwrote the remote unconditionally
  with that stale rewrite.
- Confirmed no real secret was ever at risk in this repo -- only
  `.env.example` (harmless template) was ever tracked; the real
  `.env` was always gitignored. The glob match still caught
  `.env.example` itself though, which the reset genuinely dropped
  from the working tree despite being referenced by README.md.
- Recovered everything from a local clone preserved from last night's
  testing (untouched by the remote reset): restored `.env.example`
  as-is, restored the harness session's two doc commits verbatim,
  re-delivered the tested merge bundle unchanged on top.
- Closed out issues.md/progress.md for real against the actual merged
  version (not the simpler one originally drafted against). Added the
  filter-repo incident as its own record. Added on-device orphan test
  as a new open item.
- Deleted `test/orphan-enum-review` on GitHub -- superseded now that
  its design is merged for real, bug fixed, on `main`.
- Still open: on-device orphan test, storage reorg, tmux/wake-lock
  relaunch dedup.

## 2026-08-26
- Session 16 (FUS): assessed remaining backlog against a post-MVP
  framing -- project cleared MVP at the first successful 6-hour
  unattended run; everything since counted as edge-case/refactor work
  blocking the project queue, with zero forks/2 stars (one self-
  starred) showing no external stakes.
- Decision: close storage reorg, tmux/wake-lock relaunch dedup, and
  the on-device orphan test as won't-fix rather than open a
  manufactured-fixture test session -- prior fixture sessions on this
  project have tended to surface a minor adjacent issue that
  reactivates scope creep.
- README.md rewritten: narrative/backstory stripped, orphan
  reconciliation on-device gap documented as an accepted risk. Landed
  as commit 4411bf5 on `test/docs-patches-2026-08-25` (already
  checked out on-device), then cherry-picked directly onto `main`
  (f3625f1) to decouple from that branch's two known unfixed bugs
  (AGENTS.md splice, CONTRACTS.txt formatting) rather than block on
  them.
- docs/architecture.md: matching orphan on-device gap note added to
  `Known gaps` (commit 7318279).
- docs/sessions/issues.md: closed the three items above as won't-fix
  with reasoning (commit 96f6b35).
- `test/docs-patches-2026-08-25` unchanged, still unmerged, still has
  its two known bugs -- untouched this session, separate future work.

## 2026-08-27
- Session 16 (FUS), continued: ran the on-device backlog for
  `2026-05`/`2026-06`/`2026-07` (excluding `2026-08`, current month).
- Hit and fixed a real manifest-path mismatch: `build_manifest.sh`'s
  relative default output vs. `MANIFEST`'s `$HOME`-anchored default
  caused the pipeline to read a stale manifest ("0 files to
  process"). Fixed by rerunning with explicit `-o
  ~/archive_manifest.tsv`.
- Hit and fixed an OOM kill on `2026-05` (unbounded concurrent
  `ffmpeg` on a 4GB device) via `MAX_PARALLEL_VIDEO=1`. Confirmed
  crash-safe: append-only state meant nothing was lost, just redone.
- Orphan reconciliation exercised for real on-device for the first
  time (3 orphans across `2026-05`/`2026-06`, all recovered) —
  supersedes the 2026-08-26 "accepted risk, untested" framing.
- All three months zip-verified OK; manually confirmed and deleted
  the 3 orphan-recovered originals (recovery path zips but doesn't
  auto-delete).
- Confirmed `archive_manifest.tsv` was never actually committed to
  git; added it to `.gitignore` regardless, alongside `.env`.
- Verified final device storage (78% used, down from 82% baseline)
  and confirmed the residual old-dated files in `DCIM/Camera` were
  restored/new arrivals, not a delete-failure bug (zero filename
  overlap with what's already in `January-2026.zip`).
- Deleted the `January-2099.zip` test fixture from the real device
  Archives folder.
- Documented all findings (thumbnail junk, manifest-path trap,
  orphan-recovery no-delete + stale closing `NOTE`) in README.md,
  architecture.md, and issues.md rather than fixing the code —
  consistent with the project's post-MVP won't-fix stance.
- Refreshed README.md screenshots: replaced the mid-run-peak/original
  notification/zips-listing images with the current 78%-storage and
  latest overnight-notification screenshots; moved the rest to a
  `docs/images/` pointer instead of inlining everything.
- Session 16 (FUS) closed. Project parked: on-device goal achieved
  (storage freed through `2026-07`), docs fully caught up. Next up:
  ~/ideas and archive_scripts docs review to set up the next queued
  task.

## 2026-10-16
- Archived `2026-08` on-device via `run_overnight.sh 2026-08` (now a
  completed month): 286 files, 11833 MB of originals into a 1.7 GB
  zip, zip verified, staging cleared, no OOM kill. The state log grew
  by exactly 3 rows per file (858). A before/after snapshot of the
  manifest, pre-August files, trash and Archives showed no other
  change.
- Answered the mtime question from the code instead of a fix:
  `touch -r` after every compress plus zip's per-entry mtimes mean
  dates survive. Originals are deleted after a verified zip by
  design, so date ordering lives inside the zip.
- Documented that resume covers interrupted runs, not lost outputs:
  `DELETED` is terminal and staging is cleared after zipping, so a
  deleted zip is not regenerated (README note, `7002438`). Related
  limit: `multi_month_zipper.sh` skips any month whose zip exists, so
  a partial-month run is never resumed or appended to.
- Set up a gitignored `.env` (none existed): top-level media folders
  included, `.thumbnails` excluded. Rebuilt the manifest fresh because
  `build_manifest.sh` never prunes rows for files that are gone;
  `2026-08` went 652 -> 286 rows (357 of the 392 dropped rows were
  thumbnails).
- 486 pre-August files on disk have manifest rows but no state-log
  rows, consistent with session 16's restored/new-arrival finding.
  Not chased; snapshots taken so any change can be compared later.
- `2026-09` not run yet: its manifest has 97 rows, one of them the
  `DELETED` test file (expect one GHOST anomaly).
- Docs landed so far: README resumability note and the session
  summary (`23b583f`). Still to do: issues.md entries, architecture.md
  rerun-semantics section, README WhatsApp and `INCLUDE_DIRS` fixes,
  bugQueue sweep.

## 2026-10-30
- Storage audit: shared storage is 37G (`Archives` 16G, `DCIM/Camera`
  12G, `Android` 7.4G); the Termux home is 413M. The remaining use
  behind the 85% figure is apps and system data, not visible from
  Termux.
- Found 477 pre-April originals still in `DCIM/Camera` (1 from 2025-12,
  137 from 2026-01, 153 from 2026-02, 186 from 2026-03, ~10.4G), with
  zips already built for those months. Zero filename-stem overlap with
  any zip: these files were never in a run's file list.
- Supersedes the 2026-08-27 and 2026-10-16 "restored/new arrivals"
  framing. Changed time updates on rename on this storage (tested), and
  472 of the 477 files have ctime within 60 s of mtime, so they sat
  untouched on disk during the runs. They were missing from the
  manifest the runs used, not added later. Cause still open: the
  builder of the Aug 3 manifest is not in git (history starts Aug 7).
- Files listed per run vs originals left on disk: 2025-12 628 / 1,
  2026-01 212 / 137, 2026-02 100 / 153. The 2026-03 run logs were not
  compared yet.
- Termux was reinstalled (F-Droid build) from a backup. Verified: repo
  clean at `83b3897`, `.env` and `.state_log.tsv` present, tools installed.
- Open: manifest row-order comparison, the 5 files touched later, how
  to archive the 477 files (undecided; no rerun of 2026-01/02/03
  yet), `2026-09` and `2026-10` not run. Detail in
  `session-2026-10-30-summary.md`.


## 2026-11-28
- WhatsApp is copied and zipped, not skipped (`copy` branch for any
  `/WhatsApp/` path). Zips hold WhatsApp files for April (5 files) and
  August; Jan-Mar and May-Jul have WhatsApp files in the manifest that
  are still on disk, never in a zip. Nothing lost.
- Added `tests/diagnostics/manifest_zip_audit.sh` (read-only, manifest
  vs zips vs state log). On the current manifest: 581 paths not in a
  zip, all still on disk except 2 `GONE` (one 2026-03, one 2026-05).
  The current manifest lacks the archived rows for Dec-Jul, so it only
  sees leftovers there.
- Closed the conventions thread: `AGENTS.md` Working conventions
  section and `tone.md` additions. patchx adjusted, tested and used for
  the first time on a real repo.
- Open: audit `-m` flag and old-manifest comparison, B2 check of the 2
  `GONE` paths, how to archive the leftovers, env var docs. Detail in
  `session-2026-11-28-summary.md`.

## 2026-11-28 (follow-up)
- Ran the audit on older manifests: `manifest_zip_audit.sh -m` plus the
  new `tests/diagnostics/manifest_order_audit.sh`.
  `archive_junk/archive_manifest.tsv` still has the archived rows; its
  477 Camera leftovers are one contiguous run (lines 1241..2635) after
  all archived 2026-01..04 rows, a second scan pass appended later.
  `~/archive_manifest.bak-20261016.tsv` was already rebuilt (no
  `IN_ZIP` rows for 2026-01..04). Why the first pass missed the 477
  files is still open.
- `manifest_zip_audit.sh` gained `-s STATE_LOG` / `-a ARCHIVES_DIR`
  (a `.env` value beats an exported one in `lib/config.sh`) and a
  `NO_ZIP_GONE` failing class; `NO_ZIP_YET` now requires the original
  on disk. Real-data audits not re-run since, so the counts above
  predate it.
- Added hermetic tests `manifest_order_audit_test.sh` (8 cases) and
  `manifest_zip_audit_test.sh` (14 cases), their fixtures, and
  `tests/README.md`. Both tests pass on the device.
- `.env` on the device has no `STATE_LOG` line, so `run_retry_test.sh`
  is isolated today; a `.env` copied from `.env.example` would not be.
- Open items: `session-2026-11-28-summary.md`.

## 2026-12-05
- Rewrote `AGENTS.md` pitfalls 8, 12, 13, 15 for patchx in place
  (numbers kept, other docs cite them) and pointed Working conventions
  item 2 at patchx (`366b9bc`..`a1572f7`). Pitfall 12 notes that heredoc
  `.py` scripts remain for ops patchx lacks (delete, move, symlink
  fixes); pitfalls 7, 9, 11 unchanged.
- Removed that item from the `issues.md` snapshot. Remaining open items
  are still to move to GitHub Issues.

## 2026-12-27
- Moved the repo, manifest, staging, logs and snapshots into `~/AS/` to
  avoid deleting a needed file by accident. This breaks the default
  paths, which point directly under `$HOME`. Not fixed; see #2.
- Decided to rebuild the pipeline: terminal PoC, then a Kotlin Android
  app in its own repo, with the pipeline separated from time
  partitioning (#2). The current pipeline is not expected to run again
  until about March 2027.
- Moved open items to GitHub Issues (#2-#9; #4 closed as a duplicate of
  #3) and pointed the `issues.md` snapshot there.
