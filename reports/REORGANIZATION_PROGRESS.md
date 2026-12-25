# Repository reorganization progress

This is the durable handoff log for the repository/reverse cleanup program.
Every completed point records what changed, what was intentionally not changed,
and the next bounded action.

## P01 — Plan captured

### Done

- Added `docs/REPOSITORY_REORGANIZATION_PROMPT.md` as the governing playbook.
- Defined safety, Git, reverse-index, notes, patch-packet, archive and testing policy.

### Intentionally not done

- No code, generated data, game files or reverse datasets were modified.
- No files were deleted, moved, archived or committed.

### Next

- Audit Git trees and choose canonical baseline.

## P02 — Read-only workspace audit completed

### Done

- Audited active r137 tree and historical 1.3.0 tree.
- Confirmed both use the same `origin` remote.
- Confirmed `4d96a15` is an ancestor of active `265d917`.
- Confirmed `git fsck --no-reflogs` succeeds for both trees.
- Recorded the decision in `reports/repository-audit.md`.

### Intentionally not done

- Did not rename, merge, delete or move either tree.
- Did not change remotes or rewrite history.

### Next

- Create local safety refs, then establish repository foundation documents.

## P03 — Local recovery refs created

### Done

- Created local annotated tag `archive/pre-reorganization-20261225`.
- Created local branch `backup/pre-reorganization-20261225`.
- Both recovery refs target canonical source commit `265d917`.

### Intentionally not done

- Refs were not pushed.
- No branch was renamed or merged.

### Next

- Add minimal repository foundation: status table, reverse contract, packet and archive templates.

## P04 — Foundation documents established

### Done

- Added repository audit and capability status documents.
- Added reverse-index contract, schema, build manifest and note template.
- Added patch-packet and archive-manifest entry points.

### Intentionally not done

- No SQLite index has been generated yet.
- No raw dataset has been copied into Git.
- No `.gitignore` rule has been broadened without an inventory.

### Next

- Inspect raw TSV formats and build a read-only, reproducible index importer on `re/index-foundation`.

## P05 — Foundation verification passed

### Done

- Created and switched to `chore/repository-foundation`.
- Validated `reverse/index.manifest.json` and `archive-manifests/_template.json` with Python JSON parsing.
- Confirmed all planned foundation paths exist.
- Confirmed no trailing whitespace in the newly added documentation and manifests.
- Ran `tests\build_tests.ps1` from the canonical r137 tree.
- `test_core.exe` passed.
- `test_shim.exe` passed with `190 ok, 0 failed`.
- `test_ui.exe` passed with `552 ok, 0 failed`.

### Intentionally not done

- Lua mock tests were not run because `SR4_LUPA_PATH` is not configured.
- No live game, clone, real-install, multiplayer or performance test was run;
  this branch changes only repository documentation and manifests.
- No raw reverse data, screenshots, binaries or runtime logs were added to Git.

### Next

- Commit the isolated repository foundation checkpoint.
- Create `re/index-foundation` from the resulting commit.

## P06 — Foundation checkpoint committed

### Done

- Committed the repository foundation on `chore/repository-foundation`.
- The checkpoint contains only documentation, manifests and templates; it has no
  runtime-code or binary changes.
- Normalized the final newline formatting of new Markdown files after the
  pre-commit whitespace gate identified surplus blank EOF lines.

### Intentionally not done

- The branch has not been merged into `main` or pushed to `origin`.
- Git history outside this newly created local checkpoint was not rewritten.

### Next

- Re-run staged whitespace and JSON validation after the formatting cleanup.
- Start the isolated reverse-index implementation from this checkpoint.

## P07 — Reverse index importer, query CLI and tests completed

### Done

- Implemented `tools/build_reverse_index.py` (read-only TSV importer, exact-build
  verification via `--verify-game-exe`, SHA-256 input provenance, controlled tags,
  conservative `partial` auto-tagging). Fixed default `--manifest` handling so
  fixture runs against a temporary `--output` cannot overwrite the real manifest.
- Implemented `reverse/query.py` (read-only SQLite URI, `--text`, `--import`,
  `--xref`, `--callee`, `--caller`, `--tag`, `--query`, default `--limit 20`,
  `--json`, `--markdown`, `--output` metadata header, deterministic tie-breaking,
  explicit error when an index holds multiple `build_id` values).
- Expanded `tests/test_reverse_index.py` to 8 fixture tests covering manifest
  hashes/counts, text/import/xref/callee queries, default limit cap and tie order,
  multi-build guard, and `--markdown` + `--output` header.
- Verified `D:\sr4-test\r131\sr_hv.exe` SHA-256 matches
  `3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b`.
- Built `reverse/index.sqlite` (41,836,544 bytes; 100,933 functions, 191,868 calls,
  42,827 xrefs, 29,101 strings, 680 imports, 678 auto function tags) and updated
  `reverse/index.manifest.json`.
- Ignored `reverse/index.sqlite` in `.gitignore` with rationale (rebuildable
  ~40 MB binary DB; provenance tracked in `reverse/index.manifest.json`).
- Updated `reverse/README.md` with working example (`SetWindowPos`) and a note
  that COM vtable calls like `SetFullscreenState` are not IAT rows.
- Ran offline test suite: `test_core.exe` passed, `test_shim.exe` `190 ok, 0 failed`,
  `test_ui.exe` `552 ok, 0 failed`, `test_reverse_index.py` `8 ok`.

### Intentionally not done

- `reverse/index.sqlite` is not committed to Git (~40 MB rebuildable artifact).
- Lua mock tests were skipped (`SR4_LUPA_PATH` not configured).
- No runtime/source code or raw reverse datasets were modified.

### Next

- Commit `re/index-foundation` checkpoint.
- Create branch `re/display-focus-notes` and curate high-risk reverse notes
  (display focus/hot-plug thread affinity, Steam Overlay Present ownership).

## P08 — High-risk reverse notes created

### Done

- Committed `re/index-foundation` at `94f88c7`.
- Created branch `re/display-focus-notes` from `94f88c7`.
- Verified exact function ranges, sizes and `full_disasm` chunk locators via
  `reverse/index.sqlite` and `reverse/query.py`.
- Added 3 concise, template-compliant reverse notes:
  - `reverse/notes/display-focus-state.md`
  - `reverse/notes/display-hotplug-thread-affinity.md`
  - `reverse/notes/online-steam-overlay-present.md`
- Recorded an important cross-subsystem question caught during review:
  `sr4_native_font_present()` is called inside `present_hook()`, so skipping
  `present_hook()` under Steam Overlay also skips that live-switch fallback
  hook (needs dedicated verification in `font-vf3-uk-path.md`).

### Intentionally not done

- No runtime code (`src/`) was modified.
- Remaining lower-priority notes (`online-eos-shim-lifecycle.md`,
  `font-vf3-uk-path.md`, `loc-live-language-switch.md`, `captions-hud-audio.md`)
  are left for focused follow-up sessions.

### Next

- Commit `re/display-focus-notes`.
- Run read-only inventory of `D:\sr4-re` and write draft
  `archive-manifests/2026-12-25-sr4-re-inventory.json` (no moves, no deletes).

## P09 — Read-only cleanup inventory manifest and status update

### Done

- Committed `re/display-focus-notes` at `8c4a5b5`.
- Executed read-only inventory of `D:\sr4-re`, `D:\sr4-alttab-fix` and
  `D:\sr4-test\r131` backup files (NO files moved or deleted).
- Wrote draft manifest `archive-manifests/2026-12-25-sr4-re-inventory.json`:
  - `archive-only`: ~1,502.9 MB (5,759 files), led by `D:\sr4-test\r131\*.bak`
    (460.8 MB) and historical screenshot runs (`r131_shots` 252.9 MB,
    `r135_shots` 96.7 MB, `r133_shots` 78.1 MB, `r134_shots` 72.6 MB,
    `r137_diag_bug2` 54.8 MB).
  - `keep-raw-dataset`: ~1,301.2 MB (16,110 files: `extracted/*`,
    `work/full_disasm`, `scripts/*`).
  - `keep-canonical`: 70.9 MB (`work/sr4-alttab-fix-v110`).
  - `unknown`: 21.6 MB (`work/pylua`, 41 files).
  - `keep-historical-release`: 9.6 MB (`D:\sr4-alttab-fix`).
  - `generated-rebuildable`: 5.5 MB (`work/compile_check`).
  - Confirmed 5 real non-empty `sr4fix.ini.*.bak` SHA-256 duplicate candidates.
- Updated `reports/STATUS.md` with reverse-index verification and links to the
  3 new reverse notes.

### Intentionally not done

- No files were quarantined, moved, or deleted (requires user approval per §12.4).
- Branches `chore/repository-foundation` (`b36e5bf`), `re/index-foundation`
  (`94f88c7`), and `re/display-focus-notes` (`8c4a5b5`) remain local and unmerged
  into `main` or `feat/v1.1.0-online` (requires user decision per §4.4/§10.2).
- Remaining reverse notes NOT yet created: `online-eos-shim-lifecycle.md`,
  `loc-live-language-switch.md`, `font-vf3-uk-path.md`, `captions-hud-audio.md`.
- Regression clone branch `test/display-focus-regression` NOT yet created.
- `scripts/missions_flow` (105.9 MB) and `scripts/relected_online` (89.5 MB)
  have not yet been inspected inside to separate scripts from cached/raw dumps.
- `work/pylua` (21.6 MB) remains `unknown` pending inspection.

### Handoff — exact next actions (in priority order)

1. **User decision**: approve merging/promoting branch chain
   `feat/v1.1.0-online` (`265d917`) → `re/display-focus-notes` into `main`
   (or keep as migration branch).
2. **User approval**: approve which `archive-only` items from
   `archive-manifests/2026-12-25-sr4-re-inventory.json` to move to
   `D:\sr4-re\archive\quarantine\2026-12-25\` (largest safe win:
   `D:\sr4-test\r131\*.bak` 460.8 MB).
3. **Next reverse notes** (small topic branch `re/online-loc-notes`):
   - `reverse/notes/font-vf3-uk-path.md` (specifically verify whether skipping
     `present_hook()` under Steam Overlay affects `sr4_native_font_present()`).
   - `reverse/notes/online-eos-shim-lifecycle.md`.
   - `reverse/notes/loc-live-language-switch.md`.
   - `reverse/notes/captions-hud-audio.md`.
4. **Next test branch** (`test/display-focus-regression`):
   - Dedicated Alt+Tab loss/restore + Alt+Enter clone scenario (beyond
     `SC00_smoke_focus.ps1`).
5. **Cleanup follow-up**: inspect `scripts/missions_flow`,
   `scripts/relected_online`, and `work/pylua` before deciding quarantine.

## P10 — Canonical main updated, r131 backups quarantined, all 7 core notes complete

### Done

- User approved choices `1A, 2A, 3A` (no GitHub push, reversible quarantine,
  no physical delete of raw data without separate approval).
- Fast-forwarded local `main` from `15bed11` to `b606445` (ahead 31 of
  `origin/main`, NOT pushed; `feat/v1.1.0-online` and safety refs untouched).
- Quarantined **60 `*.bak` files (460.75 MB)** from `D:\sr4-test\r131` to
  `D:\sr4-re\archive\quarantine\2026-12-25\sr4-test-r131-bak\` with SHA-256
  verified before/after move (`verify.txt` + `manifest.json` + repo copy
  `archive-manifests/2026-12-25-r131-bak-quarantine.json`). Active game files
  in `D:\sr4-test\r131` were untouched; `0` `.bak` files remain in the clone.
- Identified `D:\sr4-re\work\pylua` (21.6 MB) as `lupa 2.9` (NOT junk!) and
  ran the full optional Lua mock UI suite with `PYTHONPATH=D:\sr4-re\work\pylua`:
  **`ALL OK: 62/62 scenarios, 3783 checks`**. Updated its classification in
  `archive-manifests/2026-12-25-sr4-re-inventory.json` to `keep-raw-dataset`.
- Created branch `re/online-loc-notes` and added the 4 remaining core reverse
  notes (all 7 high-risk subsystems now covered):
  - `reverse/notes/font-vf3-uk-path.md`
  - `reverse/notes/online-eos-shim-lifecycle.md`
  - `reverse/notes/loc-live-language-switch.md`
  - `reverse/notes/captions-hud-audio.md`
- Resolved the open question in `reverse/notes/online-steam-overlay-present.md`:
  `sr4_native_font_present()` is also called from `src/sr4_loc.c:365,1232` (and
  `sr4_native_font_on_font_setup()` from `:810,934`), not only from `present_hook()`.
- Inspected top level of `scripts/missions_flow` (105.9 MB) and
  `scripts/relected_online` (89.5 MB): almost all size sits in `out/`
  (`strings_reelected.jsonl` 34.8 MB, `calls_*.json` ~28.7 MB, old `sr4.db` 91.9 MB).
- Updated `reports/STATUS.md` with all 7 notes and Lua mock test result.

### Intentionally not done

- Nothing was pushed to `origin` (`main` is local-only ahead 31; `feat/v1.1.0-online`
  is untouched).
- Nothing was physically deleted — `r131\*.bak` is safely quarantined (can be
  deleted permanently later if user approves removing 60 files / 460.75 MB).
- `reports/r13*_shots` (~500+ MB) and `scripts/*/out` (~195 MB) were NOT moved
  yet (still waiting for separate approval).
- No runtime source code (`src/`) was modified.
- `test/display-focus-regression` clone scenario is not yet created.

### Handoff — exact next actions for the next session

1. **Optional cleanup approval**:
   - Permanently delete already-quarantined `D:\sr4-re\archive\quarantine\2026-12-25\sr4-test-r131-bak\` (60 files, 460.75 MB) if no longer needed.
   - Move `reports/r13*_shots` (~500+ MB) and/or `scripts/*/out` (~195 MB, including old `sr4.db` 91.9 MB) to quarantine using a manifest.
   - Optionally delete `work/__pycache__` and `tools/**/__pycache__` caches.
2. **Optional GitHub push** (ONLY if user explicitly asks):
   - Push local `main` (and decide whether to retire/keep `feat/v1.1.0-online`).
3. **Next test branch (`test/display-focus-regression`)**:
   - Build a clone scenario in `tools/live_sweep/scenarios/` testing real Alt+Tab
     focus loss/restore + Alt+Enter + Steam Overlay live UK font switch
     (verifying `sr4_native_font_present()` fallback when `present_hook()` is skipped).
4. **Known unverified live matrices**:
   - Real two-account Steam↔Steam and Steam↔Epic co-op flow.
   - Live campaign/cutscene/radio Ukrainian caption coverage.
   - Hot-plug stress test with Display menu open (`SetWindowPos` worker affinity).
5. **Cleanup of old docs/reports (only when needed)**:
   - Audit `D:\sr4-re\reports\*.md` (top-level huge historical reports like
     `WORK_REPORT.md` 506 KB, `steamworks_shim_spec.md` 453 KB) — keep as
     historical archive; agents should read `reverse/notes/*.md` and `reports/STATUS.md` instead.

## P11 — GitHub pushed & user live visual check of UK VF3 under Steam Overlay

### Done

- Verified zero secrets/PII in `265d917..main`.
- Pushed `main` (`15bed11..fbfc97a`, fast-forward) and safety tag
  `archive/pre-reorganization-20261225` (targets `265d917`) to `origin` using
  one-shot Windows Credential Manager (`-c credential.helper= -c credential.helper=manager`;
  `.git/config` left unmodified — local `.git/config` overrides it with `gh`,
  whose saved tokens currently return HTTP 401).
- User visually checked `і`, `ї`, `є`, `г` in-game after language switch under
  Steam Overlay and reported everything looks good (`2026-12-25`).
- Recorded this result honestly in `reverse/notes/font-vf3-uk-path.md` and
  `reports/STATUS.md` (without claiming automated `EN→UK→EN` loop or `ґ` HUD
  string verification).

### Next

- Next technical step: branch `test/display-focus-regression` for a dedicated
  Alt+Tab loss/restore + Alt+Enter clone scenario (and/or automated repeat
  `EN→UK→EN` under Steam Overlay).
- Optional cleanup approval: delete quarantined `D:\sr4-re\archive\quarantine\2026-12-25\sr4-test-r131-bak\`
  (60 files, 460.75 MB) or move `reports/r13*_shots` / `scripts/*/out` to quarantine.

## P12 — RU/JP Steam Overlay diagnosis, hook-order fix & 10 MB log rotation

### Done

- Diagnosed user bug report (*"RU and JP characters invisible and lag like UK
  used to"*) from real install `sr4_fix.log` (found **1,221,626,411 bytes / 1.16 GB!**)
  and source code:
  - **BUG-A (`confirmed-static` for custom UI)**: `sr4_ui_i18n_data.c` holds
    **raw UTF-8 Unicode** (`tools/loc/build_loc.py:97`: never VF3 glyph codes).
    Under Steam Overlay (`265d917`), DirectWrite `present_hook()` is skipped and
    `text_cb_hook` is rolled back, so raw Unicode RU/JP custom UI text falls
    into the native RU/JP VF3 font (cannot draw raw Unicode -> invisible text).
    UK still works because `sr4_loc_data.c` uses VF3 glyph codes + `sr4_native_font.c`.
  - **BUG-B (`confirmed-runtime`, FIXED on `fix/ru-jp-overlay-and-log`)**:
    `sr4_unicode_install()` installed `install_layer_hooks()` and width hooks
    **before** `ensure_present_hook()` checked `GameOverlayRenderer64.dll`;
    rollback only restored `kRvaTextCbSlot`, leaving `doc_render_hook` and
    `quad_draw_hook` firing every frame with undrained buffers
    (`doc event buffer full (64)`, `quad event buffer full (512)`).
    Moved Steam Overlay check to top of `sr4_unicode_install()` and expanded
    rollback to clear `g_layer_hooks_ok`, `g_width_ready`, and width hook slots.
  - **BUG-C (`confirmed-runtime`, FIXED on `fix/ru-jp-overlay-and-log`)**:
    `sr4_log.c` appended forever with no size limit (real log hit 1.16 GB).
    Added 10 MB rotation on `sr4_log_open()` (`sr4_fix.log` -> `sr4_fix.log.1`).
  - **Open Hypothesis 3**: During `US(0) -> JP(3)` (`20:43:37.417`),
    `native font` did **not** log `reloaded outside UK mode` (unlike `RU` at
    `20:43:38.471`); verify live whether `JP` leaves UK font/atlas state or
    uses a separate font file.
- Created patch packet `patches/ru-jp-steam-overlay/` (`README.md`,
  `hypothesis.md`, `test-plan.md`).
- Updated `reverse/notes/online-steam-overlay-present.md`.
- Note: also synced `D:\sr4-test\r131\dinput8.dll` to final `r137` (`6C310464...`);
  old diag DLL backed up to quarantine. Real install was already `6C310464...`.

### Intentionally not done

- `fix/ru-jp-overlay-and-log` is NOT yet built into `dist\dinput8.dll`, NOT
  installed into clone or real game, and NOT merged into `main` or pushed.
- BUG-A (native VF3 glyph encoding for RU/JP/PL `UI_I18N` OR ASCII fallback
  when overlay is disabled) is NOT yet implemented — needs design choice +
  live clone verification of `RU`/`JP` both with and without Steam Overlay.
- Real game's existing 1.16 GB `sr4_fix.log` was NOT touched (will auto-rotate
  to `sr4_fix.log.1` once the new DLL launches, or user can approve deleting it).

### Handoff — exact next actions

1. **BUG-A decision & implementation** on `fix/ru-jp-overlay-and-log`:
   - **Option 1 (best, zero lag even under Steam Overlay)**: encode
     `sr4_ui_i18n_data.c` RU/JP/PL strings into native engine VF3 glyph codes
     (verify reverse mapping for `0x4B69E0` / `charlist_*.dat` in
     `extracted/relected` and `reverse/index.sqlite`), just like Ukrainian.
   - **Option 2 (fast 5-line safety fallback)**: when `sr4_unicode_installed() == 0`
     (overlay skipped under Steam), fall back `ru`/`jp`/`pl` custom `SR4 FIX`
     labels to `en` instead of invisible raw Unicode (native game menus stay RU/JP).
2. **Verify Open Hypothesis 3** (`US -> JP` font reload): run `SC10g` extended
   with `JP` on `D:\sr4-test\r131` (both with and without Steam Overlay) and
   check whether `JP` uses `font_jp*` or keeps patched UK `font_body`/`font_header_pc`.
3. **Rebuild & live-verify** BUG-B + BUG-C via `build.ps1` → install in
   `D:\sr4-test\r131` → confirm zero `layer hooks active` / `buffer full` lines
   under Steam Overlay and confirm 10 MB rotation works.
4. **Update `reverse/notes/online-steam-overlay-present.md` + `STATUS.md`**,
   merge `fix/ru-jp-overlay-and-log` to `main` (and push via Windows Credential
   Manager `-c credential.helper= -c credential.helper=manager` if approved).
5. **BUG-D — Japanese adaptive glyph sizing** (user feedback, 2026-12-25: JP
   glyphs looked smaller than other languages; RU looked normal): inspect
   `font_px_for_font()` (`kOtherPx / kOtherCell` branch when font name lacks
   `"header"`/`"body"`) and `format_for_px()` (`L"Segoe UI"` / `L"en-us"` CJK
   fallback) in `src/sr4_unicode.cpp`, or confirm native JP VF3 sizing if
   moving `UI_I18N` `jp` to native VF3 glyph codes (Option 1). Verify with
   side-by-side `1280×720` and `1920×1080` captures.
6. **Separate follow-up branch `fix/fullscreen-auto-native-res`** (user request,
   2026-12-25): packet created at `patches/fullscreen-auto-native-res/README.md`.
   Currently `disp_validate_fullscreen()` (`src/sr4_display_fix.c:960-1035`)
   only runs at startup and only fixes invalid modes; switching
   Windowed → Fullscreen live leaves a small borderless window instead of
   auto-picking the active monitor's native desktop resolution. Implement on its
   own branch after `fix/ru-jp-overlay-and-log`.
