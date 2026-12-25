# Live native language switching sequence

## Статус

`confirmed-static` (all engine RVAs and resource-context invariant) /
`tested-clone` (historical r131/r137 live switch sweeps; `test_ui_mock.py`
62/62 scenarios, 3783 checks pass with `PYTHONPATH=D:\sr4-re\work\pylua`).

## Питання

Яку послідовність рушія відтворює `sr4_loc_switch_engine_language` для
безпечного перемикання офіційних мов і української мови без перезапуску гри?

## Висновок

До старту `init_language` (`0x004B68A0`) DLL pre-seed-ить глобальний індекс
мови `0x01826368`, щоб одразу завантажити потрібні `*_<code>.le_strings` і
`charlist` (для `uk`/`us` використовується базовий індекс `0`).
Після старту `sr4_loc_switch_engine_language` (`src/sr4_loc.c:35-58`)
виконує 6 обов'язкових кроків: (1) зняти старі loc-таблиці `0x004B6B20`;
(2) завантажити нову мову `0x004B6590`; (3) перезавантажити DLC-таблиці через
`0x004B5E20` під активним resource install context `[0x0718B158]`
(`0x00CBBB10 -> 0x004B5E20 -> 0x00CBBD90`); (4) перебудувати реєстр шрифтів
`0x00233A00` (бо `0x004B6590` очищує кеш через `0x00BF90F0` — без цього кроку
lookup гліфів падає на NULL); (5) оновити `CONTROL_OKAY/YES/NO` (`0x004B5770`)
і прапорець субтитрів через hook-aware helper (`0x003D1E60`); (6) викликати
`text_refresh_all` (`0x00CDFCC0`).
Карта loc-таблиць `0x01826370` індексується базовим іменем (`"menu"`, `"hud"`)
і відхиляє дублікати, тому старі таблиці мають зніматися ДО `0x004B6590`.

## Точки коду / адреси

| Роль | RVA / symbol | Що робить | Thread / контекст |
| --- | --- | --- | --- |
| `loc_get` hook | `0x004B5570..0x004B5592` (34 B) | Перенаправляє lookup на EN-субтитри або UK-таблицю | main / UI (`confirmed-static`) |
| `init_language` | `0x004B68A0..0x004B68BC` (28 B) | Читає pre-seeded `0x01826368` на старті | init (`confirmed-static`) |
| `unregister` | `0x004B6B20..0x004B6B38` (24 B) | Видаляє базові ключі з `0x01826370` | UI switch (`confirmed-static`) |
| `load_language_code` | `0x004B6590..0x004B65C9` (57 B) | Завантажує таблиці мови, очищує кеш шрифтів | UI switch (`confirmed-static`) |
| `load_table_by_name` | `0x004B5E20..0x004B6076` (598 B) | Форматує `<name>_<code>.le_strings`, вантажить DLC | UI switch (`confirmed-static`) |
| Resource ctx open/close | `0x00CBBB10` / `0x00CBBD90` | Тримає `[0x0718B158]` не-NULL для створення таблиць | UI switch (`confirmed-static`) |
| Font rebuild | `0x00233A00..0x00233A08` (8 B) | Відновлює реєстр шрифтів після очищення кешу | UI switch (`confirmed-static`) |
| `text_refresh_all` | `0x00CDFCC0..0x00CDFD16` (86 B) | Перемальовує активні текстові елементи | UI switch (`confirmed-static`) |

## Дані та структури

| Назва | Адреса / offset | Доступ | Інваріант |
| --- | --- | --- | --- |
| Language index | `0x01826368` | pre-seed before `0x004B68A0` | `-1` запускає platform detection; `0` = US/UK |
| Loc map | `0x01826370` | keyed by base name | дублікати заборонені; unregister до reload |
| Resource install ctx | `0x0718B158` | opened/closed around DLC load | не має бути `NULL` під час `0x004B5E20` |

## Потік станів

```text
0x004B6B20 (unregister) -> 0x004B6590 (load code, clears font cache)
  -> [0x00CBBB10 -> 0x004B5E20 (DLC) -> 0x00CBBD90]
  -> 0x00233A00 (rebuild fonts) -> 0x004B5770 -> hook-aware sub flag -> 0x00CDFCC0 (refresh)
```

## Докази

- `src/sr4_loc.c:4-90, 890-940, 1221-1265, 1372-1390`.
- `reverse/index.sqlite` (`steam-10919019`): `full_disasm/chunks/chunk_0071_rva_04ad830.txt#rva-004B5570`, `#rva-004B5E20`, `#rva-004B6590`, `#rva-004B68A0`, `#rva-004B6B20`; `chunk_0204_rva_0cb59e0.txt#rva-00CBBB10`, `#rva-00CBBD90`; `chunk_0031_rva_02315d7.txt#rva-00233A00`; `chunk_0206_rva_0cd7520.txt#rva-00CDFCC0`.

## Ризики та відкриті питання

- `confirmed-static`: `sr4_loc_switch_engine_language` мусить виконуватись на
  UI/main потоці; немає міжелементного блокування для фонових потоків.
- `hypothesis`: перевірити повторні перемикання EN → UK → FR → UK під Steam
  Overlay (пов'язано з `font-vf3-uk-path.md`).

## Пов'язані зміни

- `src/sr4_loc.c`, `src/sr4_loc_data.c`, `tools/loc/build_loc.py`.

## Остання перевірка

- Code commit: `b606445` (code unchanged since `265d917`).
- Game build: `sr_hv.exe` Steam buildid `10919019`, SHA-256
  `3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b`.
- Date: `2026-12-25`.
