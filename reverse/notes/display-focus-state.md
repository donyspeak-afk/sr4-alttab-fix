# Display focus loss and borderless fullscreen state

## Статус

`confirmed-static` (patch sites, function ranges, caller/callee graph) /
`tested-clone` (historical r137 focus/fullscreen scenarios; dedicated Alt+Tab
loss/restore regression scenario still open).

## Питання

Який шлях у `sr_hv.exe` (Steam buildid `10919019`) переводить гру з fullscreen
у windowed і мінімізує вікно під час втрати фокусу, і як фікс змінює цей потік
без увімкнення exclusive DXGI fullscreen?

## Висновок

Гра не використовує borderless fullscreen нативно: вона створює вікно з
`WS_EX_TOPMOST`/`HWND_TOPMOST` і викликає `IDXGISwapChain::SetFullscreenState(TRUE)`.
На `WM_ACTIVATE` / `WM_ACTIVATEAPP` під час втрати фокусу WndProc `0x00A11E90`
(ділянка `0x00A11F9C..0x00A11FB3`) ставить pending-запит на перехід у windowed і
мінімізацію.
Споживач `0x00A0EA70` читає pending-байт `0x67F0A6D`, викликає `0x00A0EB40`
(`SetWindowPos`) та `0x00E4E2F0 -> 0x00E4E700` і лише після завершення скидає
прапорець.
`src/sr4_display_fix.c` замінює 9 байтових сигнатурних місць (з exact-build
SHA-256 gate): глушить `SetFullscreenState(TRUE)`, прибирає `TOPMOST`, замінює
`JNE` (`75 14`) на `JMP` (`EB 14`) на `0x00A11F9C` і NOP-ить startup fallback
`call 0x00A13AA0` на `0x00A128ED`.
Усі 9 патчів fail-closed: якщо SHA-256 EXE не збігається або очікувані байти не
знайдено в єдиному місці, DLL не патчить гру й не запускає hot-plug потік.

## Точки коду / адреси

| Роль | RVA / symbol | Що робить | Thread / контекст |
| --- | --- | --- | --- |
| WndProc focus handler | `0x00A11E90..0x00A12092` (514 B) | Обробляє `WM_ACTIVATE`/`WM_ACTIVATEAPP`; `0x00A11F9C` ініціює windowed+minimize при втраті фокусу | main / window thread (`confirmed-static`) |
| Startup FS fallback | `0x00A12839..0x00A12914` (219 B; callsite `0x00A128ED`) | Після перевірки `GetFullscreenState()` викликає `0x00A13AA0`, щоб скинути `Fullscreen=true` у windowed | main / init (`confirmed-static`) |
| Pending producer | `0x00A13AA0..0x00A13B25` (133 B) | Публікує pending display-change запит; перевіряє `0x67F0A6D` на `0x00A13AB3` | main / UI (`confirmed-static`) |
| Pending producer | `0x00A13BB0..0x00A13C30` (128 B) | Альтернативний producer; перевіряє `0x67F0A6D` на `0x00A13BC3` | main / UI (`confirmed-static`) |
| Pending consumer | `0x00A0EA70..0x00A0EB37` (199 B) | Читає та скидає `0x67F0A6D`; викликає `0x00A0EB40` і `0x01362ED0` (4 callers: `0x002342B0`, `0x0023AECF`, `0x0023F970`, `0x0023FB80`) | main / frame loop (`confirmed-static`) |
| Window apply | `0x00A0EB40..0x00A0ED34` (500 B) | Викликає `USER32.dll!SetWindowPos`; 2 callers | main / frame loop (`confirmed-static`) |
| Display apply chain | `0x00E4E2F0..0x00E4E349` → `0x00E4E700..0x00E4E998` | Застосовує режим/borderless геометрію | main / render apply (`confirmed-static`) |
| Startup reader hook | `0x009A5EC0..0x009A5EDF` (31 B) | Читає `display.ini`; хукається з перевіркою prologue bytes | startup (`confirmed-static`) |

## Дані та структури

| Назва | Адреса / offset | Доступ | Інваріант |
| --- | --- | --- | --- |
| Renderer pointer | `0x01B6FB50` | read by fix, owned by engine | `NULL` до створення renderer |
| Pending display flag | `0x067F0A6D` | native producers/consumer + hotplug guard | `!= 0` означає apply in flight; скидає лише `0x00A0EA70` |
| Pending mode struct | `0x067F0A88` (16 B) | копія `renderer+0xF8`, `+4` = fullscreen | пишеться до встановлення `0x67F0A6D` |
| Pending display/mode | `0x019131F0` / `0x019131EC` | int32 display/mode index | пишуться до встановлення `0x67F0A6D` |

## Потік станів

```text
WM_ACTIVATE/WM_ACTIVATEAPP (deactivate)
  → 0x00A11F9C (patched: 75 14 -> EB 14)
  → skips native enqueue to 0x67F0A6D
  → borderless fullscreen window stays visible & un-minimized
```

## Докази

- `reverse/index.sqlite` (`steam-10919019`): `full_disasm/chunks/chunk_0160_rva_0a03d30.txt#rva-00A0EA70`, `#rva-00A0EB40`, `#rva-00A11E90`, `#rva-00A13AA0`, `#rva-00A13BB0`.
- `reverse/index.sqlite` (`steam-10919019`): `full_disasm/chunks/chunk_0229_rva_0e49050.txt#rva-00E4E2F0`, `#rva-00E4E700`.
- `reverse/index.sqlite` (`steam-10919019`): `full_disasm/chunks/chunk_0153_rva_099ec73.txt#rva-009A5EC0`.
- `src/sr4_display_fix.c:280-335, 650-725, 961-1115`.
- `D:\sr4-re\work\dis_a0ea70.txt`, `dis_a0eb40.txt`, `dis_a13aa0.txt`, `dis_a13bb0.txt`, `dis_e4e2f0.txt`, `dis_e4e700.txt`.

## Ризики та відкриті питання

- `hypothesis`: чи вистачає лише `0x00A11F9C` для всіх комбінацій Alt+Tab →
  Alt+Enter → повторний Alt+Tab на Win10/Win11 з кількома моніторами; перевірка:
  окремий clone-сценарій `test/display-focus-regression` (зараз є лише
  `SC00_smoke_focus.ps1`).
- `confirmed-static`: `SetFullscreenState` не відображається в IAT, бо це COM
  vtable виклик (`ff 50 50`).

## Пов'язані зміни

- `src/sr4_display_fix.c` (build-locked patches + startup reader hook).
- Наступний крок: окрема гілка `test/display-focus-regression` (без змін коду).

## Остання перевірка

- Code commit: `94f88c7` (code unchanged since `265d917`).
- Game build: `sr_hv.exe` Steam buildid `10919019`, SHA-256
  `3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b`.
- Date: `2026-12-25`.
