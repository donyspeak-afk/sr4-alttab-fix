# Native Ukrainian VF3 font path and atlas upload

## Статус

`confirmed-static` (hook sites, callers, VF3/D3D11 upload chain) /
`tested-clone` (historical `SC23_r134_native_fonts.ps1` evidence; live check of
UK font reload under Steam Overlay still useful).

## Питання

Як українські гліфи рендеряться через нативний VF3-шлях без DirectWrite
оверлею, і чи ламає пропуск `present_hook()` під Steam Overlay оновлення
атласів шрифтів?

## Висновок

`src/sr4_native_font.c` хукає build-locked завантажувач шрифтів `0x00BF8870`
(`sr4_native_font_install()`, викликається з `src/sr4_loc.c:1558`).
Коли активний `[ui] language=uk`, модуль перевіряє VF3-заголовок (`TNFV`,
`0x56464E54`) у слотах реєстру шрифтів `[base+0x6AE7060 + index*8]`, дописує
8 нових українських записів/координат (`g_sr4_nf_body` / `g_sr4_nf_header`) і
один раз на покоління шрифту замінює IMMUTABLE D3D11-атлас на DEFAULT-текстуру
через ланцюжок `0x00B7AC30(handle, 1) -> texinfo+0x38` і `CopyResource`.
`sr4_native_font_present()` викликається НЕ лише з `present_hook()`
(`src/sr4_unicode.cpp:2860`), а й напряму з локалізаційного шляху
(`src/sr4_loc.c:365`, `src/sr4_loc.c:1232`).
Додатково `sr4_native_font_on_font_setup()` викликається під час налаштування
шрифтів (`src/sr4_loc.c:810`, `:934`).
Отже, пропуск `present_hook()` під Steam Overlay (коміт `265d917`) НЕ вимикає
нативний VF3-шлях повністю, хоча цей сценарій бажано окремо підтвердити live.

## Точки коду / адреси

| Роль | RVA / symbol | Що робить | Thread / контекст |
| --- | --- | --- | --- |
| Font loader hook | `0x00BF8870..0x00BF892E` (190 B) | Завантажує VF3; хукається `sr4_native_font_install()` | main / init & live switch (`confirmed-static`) |
| Texture resolve | `0x00B7AC30` | Повертає запис текстури для `texinfo+0x38` | render / setup (`confirmed-static`) |
| Font cache clear | `0x00BF90F0..0x00BF9101` (17 B) | Скидає кеш шрифтів при `0x004B6590` | live switch (`confirmed-static`) |
| Font entry points | `sr4_native_font_present()` | Викликається з `sr4_loc.c:365, 1232` та `sr4_unicode.cpp:2860` | UI/loc + Present (`confirmed-static`) |
| Setup hook | `sr4_native_font_on_font_setup()` | Викликається з `sr4_loc.c:810, 934` | main / font setup (`confirmed-static`) |

## Дані та структури

| Назва | Адреса / offset | Доступ | Інваріант |
| --- | --- | --- | --- |
| Font registry | `0x06AE7060` (count `0x06AE504C`) | read/patch by `sr4_native_font.c` | перевіряється `TNFV` magic та ім'я VF3 |
| D3D device / context | `0x07667C70` / `0x07667C78` | read for `CreateTexture2D` / `CopyResource` | заміна 1 раз на покоління шрифту |

## Потік станів

```text
[ui] language=uk
  → font load (0x00BF8870) / setup (sr4_loc.c:810,934) / loc call (sr4_loc.c:365,1232)
  → validate TNFV header -> patch 8 UK glyphs -> replace IMMUTABLE atlas with DEFAULT
  → engine renders UK natively (no DirectWrite draw needed for UK glyph codes)
```

## Докази

- `src/sr4_native_font.c:1-50, 151-197, 280-315, 877, 977, 997`.
- `src/sr4_loc.c:365, 810, 934, 1232, 1558`; `src/sr4_unicode.cpp:2860`.
- `reverse/index.sqlite` (`steam-10919019`): `full_disasm/chunks/chunk_0191_rva_0bf0a56.txt#rva-00BF8870`, `#rva-00BF90F0`.

## Ризики та відкриті питання

- `hypothesis`: під Steam Overlay (`present_hook()` пропущено) чи достатньо
  викликів `sr4_native_font_present()` із `sr4_loc.c:365,1232` для коректної
  заміни атласу при повторному live-перемиканні EN → UK → EN; перевірка: live
  тест у `D:\sr4-test\r131` під запущеним Steam Overlay.
- `confirmed-static`: raw Unicode ніки (поза кодами UK VF3) все ще потребують
  DirectWrite оверлею, який під Steam Overlay вимкнений (`265d917`).

## Пов'язані зміни

- `src/sr4_native_font.c`, `src/sr4_native_font_data.c`, `src/sr4_loc.c`.

## Остання перевірка

- Code commit: `b606445` (code unchanged since `265d917`).
- Game build: `sr_hv.exe` Steam buildid `10919019`, SHA-256
  `3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b`.
- Date: `2026-12-25`.
