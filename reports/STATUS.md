# Current capability and verification status

This table is a navigation aid, not a replacement for tests, reports or patch
packets. “Historical clone” means that evidence exists in the repository or
research workspace but was not re-run during this reorganization session.

| Area | Current capability | Code baseline | Offline evidence | Live evidence | Open limit / next evidence |
| --- | --- | --- | --- | --- | --- |
| Loader/build lock | DInput8 proxy, exact-build SHA-256 gate, fail-closed initialization | `265d917` | build/test suite | historical clone/release evidence | re-run only if loader behavior changes |
| Display | borderless fullscreen, focus-loss patch, Alt+Enter, monitor selection and hot-plug | `265d917` | source/signature tooling | historical clone evidence | `reverse/notes/display-focus-state.md` added; dedicated Alt+Tab regression scenario still open |
| Hot-plug safety | r137 serializes display updates with engine apply flag | `e82d486` ancestry | source review | historical evidence | `reverse/notes/display-hotplug-thread-affinity.md` added; worker TOCTOU / `SetWindowPos` thread affinity stress test still open |
| Steam/EOS | EOS-compatible Steam shim, EOS passthrough, lobbies, social and P2P | `265d917` | shim test: 190 checks | limited historical evidence | `reverse/notes/online-eos-shim-lifecycle.md` added; real two-account Steam↔Steam and Steam↔Epic matrix |
| Co-op UI | native-style settings, staged changes, F1/F2/apply dialog behavior | `265d917` | UI tests (552) + Lua mock (62/62, 3783) | historical clone sweeps | rerun targeted co-op flow after future UI changes |
| Localization | official live language switch and Ukrainian runtime localization | `265d917` | core/UI + Lua mock checks | historical clone sweeps | `reverse/notes/loc-live-language-switch.md` added; EN→UK→FR→UK under Steam Overlay |
| Native Ukrainian font | VF3 glyph-code path and atlas patch for Ukrainian content | `265d917` | core/UI checks | historical `SC23` + user live check (`і`, `ї`, `є`, `г` under Steam Overlay, 2026-12-25) | `reverse/notes/font-vf3-uk-path.md`; `EN→UK→EN` repeat loop & `ґ` HUD string not yet tested |
| Unicode overlay | fallback Unicode draw/measure, VINT clipping/order replay, Steam Overlay Present guard | `265d917` | UI/helper checks | historical evidence | `reverse/notes/online-steam-overlay-present.md` updated; verify non-Steam overlays |
| Captions/HUD audio | Ukrainian localization and reverse EN→UK caption map | `265d917` | generated-data/core checks | partial historical evidence | `reverse/notes/captions-hud-audio.md` added; live campaign/cutscene/radio matrix |
| Boot/stability/loading | boot skip, stability defaults, optional loading patches | `265d917` | core config checks | historical startup evidence | separate A/B measurements for optional loading patches |
| QA harness | offline suite and menu-driven clone sweep | `265d917` | core + shim + UI suite | 20+ historical scenarios | current run manifest per behavior change |

| Reverse index | build-bound importer (`tools/build_reverse_index.py`), `reverse/query.py`, 8 fixture tests, manifest verified against `sr_hv.exe` SHA-256 | `94f88c7` | `test_reverse_index.py`: 8 ok | n/a (offline tool) | `reverse/index.sqlite` (~40 MB) is gitignored and rebuildable locally |

## Most recent local verification

The canonical r137 tree passed `tests\build_tests.ps1` and `tests/test_reverse_index.py` on 2026-12-25 (branch `re/display-focus-notes`).

- `test_core.exe`: passed.
- `test_shim.exe`: `190 ok, 0 failed`.
- `test_ui.exe`: `552 ok, 0 failed`.
- `tests/test_reverse_index.py`: `8 ok`.
- Lua mock suite (`PYTHONPATH=D:\sr4-re\work\pylua python tools\lua_ui\test_ui_mock.py`): `ALL OK: 62/62 scenarios, 3783 checks`.

Do not infer real multiplayer, overlay, frame-time or hardware coverage from the
offline results.
