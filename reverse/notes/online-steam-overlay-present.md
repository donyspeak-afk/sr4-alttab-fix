# Steam Overlay Present ownership and Unicode hook recursion

## Статус

`confirmed-runtime` (Steam repro crash `0xC00000FD` and fix verification in
commit `265d917`; explicit automated Steam Overlay regression scenario still open).

## Питання

Чому `present_hook` у `src/sr4_unicode.cpp` спричиняв stack overflow
(`0xC00000FD`) при F2 Windowed → Fullscreen під Steam Overlay, і як поточний
guard вирішує конфлікт володіння `Present`?

## Висновок

`GameOverlayRenderer64.dll` встановлює власні inline + vtable хуки на
`d3d11.dll!Present` до того, як `ensure_present_hook()` встигає підмінити slot 8
swap-chain vtable під час script load.
Під час перестворення swapchain (F2 Windowed → Fullscreen) два хуки утворювали
рекурсивний цикл, і кадр `draw_overlay` (~18 KB) переповнював стек
(`0xC00000FD`), після чого VEH рушія тихо завершував процес через
`TerminateProcess`.
Коміт `265d917` додає перевірку `GetModuleHandleW(L"GameOverlayRenderer64.dll")`
у `ensure_present_hook()`: якщо Steam Overlay завантажений, Unicode vtable
Present hook пропускається повністю (`g_overlay_failed = 1`), а text/UI
залишається native.
Як defense in depth у `present_hook()` додані per-thread лічильник глибини
`t_present_depth`, детектор циклу (`orig == t_present_orig && swap == t_present_swap`)
і перевірка запасу стеку `49152` байт (48 KB) перед входом у `draw_overlay`.
Жодних нових patch sites у `sr_hv.exe` не додано; display/online/locale фікси
залишаються активними.

## Точки коду / адреси

| Роль | RVA / symbol | Що робить | Thread / контекст |
| --- | --- | --- | --- |
| Hook install gate | `ensure_present_hook()` (`src/sr4_unicode.cpp:2975`) | Пропускає vtable hook якщо `GameOverlayRenderer64.dll` завантажений | script load, outside `DllMain` (`confirmed-static`) |
| Present hook | `present_hook()` (`src/sr4_unicode.cpp:2803-2880`) | Re-entrancy/cycle guard + 48 KB stack headroom check перед `draw_overlay` | render / Present thread (`confirmed-static`) |
| Foreign hook | `GameOverlayRenderer64.dll` | Steam inline + vtable Present hook chain | render / Present thread (`confirmed-runtime`) |

## Дані та структури

| Назва | Адреса / offset | Доступ | Інваріант |
| --- | --- | --- | --- |
| `g_overlay_failed` | `src/sr4_unicode.cpp:310` | `InterlockedExchange` | `1` вимикає vtable install і `draw_overlay` |
| `t_present_depth` | TLS у `src/sr4_unicode.cpp` | render thread | `> 1` пропускає `draw_overlay` |
| `t_present_orig` / `t_present_swap` | TLS у `src/sr4_unicode.cpp` | render thread | блокує повторний вхід у той самий цикл |
| Stack headroom | `49152` B (48 KB) | `GetCurrentThreadStackLimits` | запас під ~18 KB frame `draw_overlay` + D2D/DW |

## Потік станів

```text
ensure_present_hook()
  ├─ GameOverlayRenderer64.dll loaded -> g_overlay_failed=1, skip hook (native text)
  └─ absent -> install dummy swapchain vtable slot 8 hook
                 └─ present_hook(): depth==1 && headroom>=48KB -> sr4_native_font_present() + draw_overlay()
```

## Докази

- Commit `265d917` (`r137 BUG-2: skip Unicode Present hook when Steam overlay owns Present`).
- `src/sr4_unicode.cpp:2827-2880, 2975-2988`.
- `D:\sr4-re\reports\r137_bug2_fix_verify\` та `D:\sr4-re\reports\r137_diag_bug2\` (історичні runtime артефакти).

## Ризики та відкриті питання

- `hypothesis`: під Epic/іншими сторонніми оверлеями (`EOSOVH-Win64-Shipping.dll`,
  RTSS, Discord) може знадобитись подібна перевірка, хоча defense-in-depth cycle
  guard вже захищає від безкінечної рекурсії; перевірка: live тест із увімкненим
  Epic Overlay.
- `confirmed-runtime` (real `sr4_fix.log`, 2026-12-25): до фіксу на гілці
  `fix/ru-jp-overlay-and-log` `install_layer_hooks()` і width hooks ставилися
  **до** перевірки `GameOverlayRenderer64.dll` у `ensure_present_hook()`, тож
  `doc_render_hook` / `quad_draw_hook` лишалися активними й забивали буфери
  (`doc event buffer full (64)`, `quad event buffer full (512)`). Виправлено
  перенесенням ранньої перевірки на початок `sr4_unicode_install()` і повним
  rollback `g_layer_hooks_ok`/`g_width_ready`/width slots.
- `confirmed-static`: коли Steam Overlay завантажений, non-native DirectWrite
  fallback overlay не малюється — через це raw UTF-8 рядки `sr4_ui_i18n_data.c`
  для `ru`/`jp` (не-VF3) стають невидимими (див. `patches/ru-jp-steam-overlay/`).
  Водночас `sr4_native_font_present()` має додаткові виклики у
  `src/sr4_loc.c:365` та `:1232` (а `sr4_native_font_on_font_setup()` — у `:810`
  і `:934`), тому нативний VF3-шлях для `uk` НЕ залежить від `present_hook()`
  (див. `reverse/notes/font-vf3-uk-path.md`).

## Пов'язані зміни

- `src/sr4_unicode.cpp` (`265d917`).

## Остання перевірка

- Code commit: `94f88c7` (code unchanged since `265d917`).
- Game build: `sr_hv.exe` Steam buildid `10919019`, SHA-256
  `3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b`.
- Date: `2026-12-25`.
