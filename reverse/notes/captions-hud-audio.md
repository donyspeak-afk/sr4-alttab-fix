# Subtitles, HUD audio captions and EN→UK reverse map

## Статус

`confirmed-static` (hook points, flag policy, reverse lookup data structures) /
`partial` (live campaign/cutscene/radio matrix still incomplete).

## Питання

Як розділені політика субтитрів (`[ui] subtitles_en`), таблиця української
локалізації (`sr4_loc_data.c`) і зворотний EN→UK пошук для HUD/аудіо-субтитрів
(`0x003D18F0`), та які обмеження покриття залишаються?

## Висновок

У `sr4_loc_get_hook` (`0x004B5570`) пріоритет такий: (a) якщо
`[ui] subtitles_en=1` і хеш є в `g_sr4_sub_hash` (`src/sr4_sub_data.c`),
повертається англійський текст; (b) якщо `[ui] language=uk` і хеш є у повній
українській таблиці (`src/sr4_loc_data.c`, 28 466 рядків, включно з 17 573
captions у VF3 glyph-кодах), повертається український рядок; інакше — fallback
на оригінальну мову.
Прапорець субтитрів (`0x017D3744`) керується через хук на `0x003D1E60`: при
`subtitles_en=1` він примусово `1`, а при `subtitles_en=0` слухається нативний
перемикач Gameplay (з дефолтом ON у режимі `uk`).
Для HUD/аудіо-субтитрів, що надходять уже як англійський рядок у воронку
`0x003D18F0` без loc-хеша, `src/sr4_loc.c:305-365` виконує пошук у відсортованій
зворотній таблиці `g_sr4_loc_rev` (10 980 EN→UK ключів) — але ТІЛЬКИ коли
`language=uk && !subtitles_en`.
Таблиця `src/sr4_loc_data.c` зберігає українські символи у VF3 glyph-кодах,
а не сирий UTF-16, щоб нативний шрифт малював їх без DirectWrite.

## Точки коду / адреси

| Роль | RVA / symbol | Що робить | Thread / контекст |
| --- | --- | --- | --- |
| `loc_get` hook | `0x004B5570..0x004B5592` (34 B) | Вибір EN subtitle override або UK table | main / UI (`confirmed-static`) |
| Subtitles flag setter | `0x003D1E60` (8 B) | `mov [base+0x17D3744], cl; ret`; хукається з перевіркою prologue | main / UI (`confirmed-static`) |
| HUD subtitle funnel | `0x003D18F0..0x003D1951` (97 B) | `(rcx=text, xmm1, xmm2=dur, r9d)`; reverse EN→UK lookup | main / HUD (`confirmed-static`) |
| Reverse lookup | `sr4_loc_lookup_uk_by_en` (`src/sr4_loc.c:305-365`) | Бінарний пошук за `(hash, en_offset)` при `!subtitles_en` | main / HUD (`confirmed-static`) |

## Дані та структури

| Назва | Розмір / межа | Доступ | Інваріант |
| --- | --- | --- | --- |
| `g_sr4_sub_hash` | `src/sr4_sub_data.c` | read-only, sorted by hash | консультується лише коли `subtitles_en=1` |
| `sr4_loc_data.c` | 28 466 рядків (VF3 glyph codes) | read-only, ascending hash | генерується `tools/loc/build_loc.py` |
| `g_sr4_loc_rev` | 10 980 EN→UK ключів, max 543 wchars | read-only, sorted by `(hash, en_offset)` | не активується при `subtitles_en=1` |
| Subtitles flag | `0x017D3744` (1 B) | hooked via `0x003D1E60` | `1` при `subtitles_en=1` |

## Потік станів

```text
loc hash -> 0x004B5570:
  ├─ subtitles_en==1 & in g_sr4_sub_hash -> EN string
  ├─ language==uk & in sr4_loc_data      -> UK VF3 glyph string
  └─ else                                -> native engine lookup

raw EN caption -> 0x003D18F0:
  └─ language==uk & subtitles_en==0      -> binary search g_sr4_loc_rev -> UK VF3 string
```

## Докази

- `src/sr4_loc.c:4-34, 78-82, 305-365, 890-935, 1221-1265, 1372-1390`.
- `src/sr4_sub_data.h:1-21`.
- `tests/test_core.c` (перевірка 28 466 UK рядків, 10 980 reverse EN ключів,
  сортування, мульти-варіантні ключі та VF3 коди).
- `reverse/index.sqlite` (`steam-10919019`): `full_disasm/chunks/chunk_0056_rva_03c76f0.txt#rva-003D18F0`, `chunk_0071_rva_04ad830.txt#rva-004B5570`.

## Ризики та відкриті питання

- `partial`: live-покриття всіх шляхів voice/radio/cutscene/tutorial ще не
  перевірене повністю; не можна заявляти «100% озвучки/тексту покрито».
- `confirmed-static`: мульти-варіантні EN-фрази (`"Nevermind."` тощо) мають
  кілька рядків під одним хешем у `g_sr4_loc_rev`, що вирішується порівнянням
  повного EN-ключа.

## Пов'язані зміни

- `src/sr4_loc.c`, `src/sr4_loc_data.c`, `src/sr4_sub_data.c`,
  `tools/loc/build_loc.py`, `tools/loc/build_subtitles.py`.

## Остання перевірка

- Code commit: `b606445` (code unchanged since `265d917`).
- Game build: `sr_hv.exe` Steam buildid `10919019`, SHA-256
  `3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b`.
- Date: `2026-12-25`.
