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
