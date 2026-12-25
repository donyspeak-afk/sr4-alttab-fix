# Display hot-plug worker thread affinity and synchronization

## Статус

`confirmed-static` (r137 item 6 `e82d486` serialization review) /
`hypothesis` (zero-race guarantee under concurrent main-thread table reads
without moving mutations onto main thread).

## Питання

Чи безпечно фоновий потік `hotplug_thread` у `src/sr4_display_fix.c` мутує
таблиці дисплеїв рушія, pending-прапорець `0x67F0A6D`, позицію вікна та
`display.ini`, і які залишкові гонки існують після r137 (`e82d486`)?

## Висновок

`sr_hv.exe` перелічує DXGI outputs один раз у `0x00E4F1A0` і не обробляє
підключення/відключення моніторів у рантаймі.
`hotplug_thread` (`src/sr4_display_fix.c:920`, створюється на `:1170`)
опитує топологію кожні 350 мс і після 2 однакових змін викликає
`hp_apply_change`, `hp_trigger_switch`, `hp_update_ini` та `hp_place_window`.
Коміт `e82d486` додав перевірку `hp_apply_in_flight(base)` (`0x67F0A6D != 0`)
перед мутаціями таблиці, pending-запиту, `SetWindowPos` та `display.ini`,
`MemoryBarrier()` перед публікацією mode count і pending flag, а також атомарну
заміну `display.ini` через `.tmp` файл.
Цей протокол суттєво зменшує вікно гонки, але НЕ переносить запис таблиць на
main thread: між перевіркою `0x67F0A6D` у worker thread та встановленням цього
прапорця native producer-ом на main thread залишається теоретичне TOCTOU-вікно.
Крім того, `hp_place_window` викликає `SetWindowPos` з worker thread (потрібен
окремий runtime/stress аудит на Windows UI thread affinity).

## Точки коду / адреси

| Роль | RVA / symbol | Що робить | Thread / контекст |
| --- | --- | --- | --- |
| Initial DXGI enum | `0x00E4F1A0..0x00E4FA7C` (2268 B) | Одноразова побудова таблиць дисплеїв | init (`confirmed-static`) |
| Pending consumer | `0x00A0EA70..0x00A0EB37` (199 B) | Виконує apply і скидає `0x67F0A6D` | main / frame loop (`confirmed-static`) |
| Native menu save | `0x00985B60..0x00985BB7` (87 B) | Читає/записує `display.ini` | main / UI (`confirmed-static`) |
| Worker loop | `hotplug_thread` (`src/sr4_display_fix.c:920`) | Poll 350 мс, debounce 2×, мутує таблицю/pending/INI/window | dedicated worker thread (`confirmed-static`) |
| Guard | `hp_apply_in_flight` (`src/sr4_display_fix.c:660`) | Повертає `*(base + 0x67F0A6D) != 0` | worker thread (`confirmed-static`) |

## Дані та структури

| Назва | Адреса / offset | Доступ | Інваріант |
| --- | --- | --- | --- |
| Renderer pointer | `0x01B6FB50` | read by worker | `NULL` пропускається |
| Display count / ptr | `0x07A69764` / `0x07A69768` | rewritten by `hp_write_table` | `modes` ptr пишеться до `mode_count` (`MemoryBarrier`) |
| Display entries | `0x07A69770` (stride `0x20`) | rewritten by `hp_write_table` | зберігає попередній `msaa_cnt` якщо ненульовий |
| MSAA / mode arrays | `0x07A697F0` / `0x07A698F0` | rewritten in-place | не мають подвійної буферизації |
| Pending flag / struct | `0x067F0A6D` / `0x067F0A88` | guard + `MemoryBarrier` | worker не пише, коли `0x67F0A6D != 0` |

## Потік станів

```text
hotplug_thread (350 ms)
  → hp_snapshot()
  → hp_place_window() -> SetWindowPos (if fs==1 and origin differs and flag==0)
  → 2 consecutive topology diffs & flag==0
      → hp_write_table() (in-place, ptr before count + MemoryBarrier)
      → hp_trigger_switch() (re-checks flag==0 before setting 0x67F0A6D=1)
      → hp_update_ini() (atomic temp file replace)
```

## Докази

- Commit `e82d486` (`r137 item 6: serialize hotplug display updates with engine apply flag`).
- `src/sr4_display_fix.c:433-460, 653-725, 739-805, 874-955, 1168-1170`.
- `reverse/index.sqlite` (`steam-10919019`): `full_disasm/chunks/chunk_0229_rva_0e49050.txt#rva-00E4F1A0`, `chunk_0160_rva_0a03d30.txt#rva-00A0EA70`, `chunk_0151_rva_097eef0.txt#rva-00985B60`.

## Ризики та відкриті питання

- `hypothesis`: TOCTOU між `hp_apply_in_flight()` та native producer на main
  thread (немає атомарного CAS або drain на main thread); перевірка: stress
  test із відкритим меню Display під час перемикання монітора.
- `hypothesis`: in-place перезапис `0x07A698F0` поки Display UI читає старий
  вказівник; якщо проявиться, цільовий дизайн — detection-only worker +
  main-thread drain (у межах окремого patch packet).
- `hypothesis`: `SetWindowPos` із worker thread (`hp_place_window`) може
  призводити до міжпотокового очікування/deadlock при модальному resize.

## Пов'язані зміни

- `src/sr4_display_fix.c` (`e82d486`).
- Runtime fix НЕ починати без відтвореного symptom і окремого `patches/` packet.

## Остання перевірка

- Code commit: `94f88c7` (code unchanged since `e82d486`/`265d917`).
- Game build: `sr_hv.exe` Steam buildid `10919019`, SHA-256
  `3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b`.
- Date: `2026-12-25`.
