# Auto-select monitor native resolution when enabling fullscreen

## Symptom

Because the fix implements fullscreen as borderless (with DXGI
`SetFullscreenState(TRUE)` disabled), switching **Windowed → Fullscreen**
from a smaller resolution (e.g. `1280×720` on a `1920×1080` / `2560×1440`
monitor) leaves a small borderless window covering only part of the screen
instead of automatically selecting the active monitor's native resolution.

## Current behavior (`confirmed-static`)

- `disp_validate_fullscreen()` (`src/sr4_display_fix.c:960-1035`, startup hook
  at `0x9A5EC0`) runs **only at startup** and **only replaces** a mode when the
  output index is out of range or the requested mode is not listed on the
  selected output.
- Runtime Windowed → Fullscreen switches (via Display options UI / `F2` apply /
  `Alt+Enter`) are not intercepted to promote the resolution to the target
  monitor's desktop mode.

## Proposed direction (`design` — separate branch after `fix/ru-jp-overlay-and-log`)

- On a **Windowed → Fullscreen** transition only (never override an explicit
  user resolution choice made *while already in fullscreen* — confirm this UX
  preference with the user first!), auto-pick the target monitor's current
  desktop resolution (and matching refresh rate) before `0x00A0EB40`/`0x00E4E2F0`
  applies the mode.
- Keep `display.ini` writes atomic (`hp_update_ini`), respect pending flag
  `0x067F0A6D`, and keep windowed mode arbitrary resolutions untouched.
- Candidate hook points: `0x00A13AA0` / `0x00A13BB0` / `0x00A0EA70` (verify
  exact caller in `reverse/index.sqlite` and `reverse/notes/display-focus-state.md`).
- Also confirm behavior on multi-monitor setups (`DisplayIndex` -> that monitor's
  own desktop resolution, not always primary).

## Status

`design` (queued as separate branch `fix/fullscreen-auto-native-res`)

## Definition of Done

- Switching Windowed (`1280×720`) → Fullscreen on a higher-res monitor (via
  Display menu `F2` and `Alt+Enter`) fills the entire active monitor automatically.
- Switching back to Windowed restores or keeps a valid windowed size cleanly.
- Already-in-fullscreen manual resolution selection is preserved (unless user
  requests otherwise).
- No crash under Steam Overlay (`0xC00000FD` regression check).
- Tested on clone `D:\sr4-test\r131`.
