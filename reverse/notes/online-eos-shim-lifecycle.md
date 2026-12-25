# Steam-native EOS shim lifecycle and callback ring

## Статус

`confirmed-static` (IAT installation, RVA gate, ring buffer, teardown latch) /
`tested-offline` (`test_shim.exe`: `190 ok, 0 failed`; real two-account
Steam↔Steam / Steam↔Epic matrix still unverified).

## Питання

Як `sr4_eos_shim.c` перехоплює `EOSSDK-Win64-Shipping.dll`, гарантує безпечний
порядок async-колбеків та виключає zombie `READY` після `Shutdown`/`Release`?

## Висновок

`sr4_eos_shim_install()` (`src/sr4_eos_shim.c:75`) встановлює IAT-хуки на
імпорти `EOSSDK-Win64-Shipping.dll` і перевіряє, що кожен слот збігається з
очікуваним RVA (`g_eos_expected_rva`); при будь-якій невідповідності чи
неповному перехопленні виконується повний rollback (`sr4_iat_uninstall`).
Усі async EOS-операції не викликають колбек inline, а ставляться в чергу й
завершуються через кільцевий буфер `SR4_CB_RING = 512` слотів
(`SR4_CB_INFO_MAX = 112` байт; хвіст обнуляється при записі `sr4_cb_push`, щоб
не протікали старі дані).
`Shutdown` ставить teardown-latch, скидає `READY` / локальні ID, очищує
реєстрації сповіщень, кешовані details handles і кільцевий буфер; новий
`Platform_Create` знімає latch без успадкування старих підписок.
Починаючи з r137 (`d15193a`), зміна `[online] mode` у UI зберігається лише для
наступного запуску (`next-launch only`), щоб ніколи не перемикати backend
усередині активної сесії.

## Точки коду / адреси

| Роль | File / symbol | Що робить | Thread / контекст |
| --- | --- | --- | --- |
| IAT installer | `sr4_eos_shim_install()` (`src/sr4_eos_shim.c:75`) | Патчить IAT `EOSSDK-Win64-Shipping.dll` з RVA check + fail-closed rollback | init (`confirmed-static`) |
| Callback ring | `sr4_cb_push` / `sr4_cb_drain` / `sr4_cb_clear` (`src/sr4_eos_core.c:72,96,122`) | 512×112 B FIFO, zero-pads tail bytes | shim tick (`confirmed-static`) |
| Core service | `sr4_eos_core_service()` / `sr4_eos_steam_event()` (`src/sr4_eos_core.c:266,292`) | Проганяє pending ops і події Steam→EOS | main/tick (`confirmed-static`) |
| Backend mode | `d15193a` (`sr4_config.c`) | `[online] mode` застосовується лише після рестарту | config save (`confirmed-static`) |

## Дані та структури

| Назва | Розмір / межа | Доступ | Інваріант |
| --- | --- | --- | --- |
| `SR4_CB_RING` | 512 записів | push/drain/clear | після `sr4_cb_clear` старі push відхиляються |
| `SR4_CB_INFO_MAX` | 112 B на запис | zero-padded | байти `[size..112)` завжди `0` |
| Teardown latch | `sr4_eos_core.c` | set on `Shutdown`, cleared on `Platform_Create` | немає `rc=0` completion проти зупиненого Steam state |

## Потік станів

```text
Platform_Create -> pending Auth/Connect -> Steam READY -> sr4_cb_push -> sr4_cb_drain
  └─ Shutdown/Release -> latch=1, clear READY/ids/notifs/handles/ring
       └─ new Platform_Create -> latch=0 (clean state, no stale subs)
```

## Докази

- `src/sr4_eos_shim.c:47-111`, `src/sr4_eos_core.c:56-125, 191, 266, 292`.
- `tests/test_shim.c`: `190 ok, 0 failed` (включаючи full-ring tail-zeroing,
  `Shutdown`/`Release` → re-create lifecycle, zombie `READY` guard).
- Commit `d15193a` (`[online] mode becomes next-launch only`).

## Ризики та відкриті питання

- `blocked`: реальний двоакаунтний live-тест Steam↔Steam та Steam↔Epic
  (invite, join, lobby teardown, disconnect) не виконувався в межах цієї
  сесії; offline `test_shim.exe` НЕ є доказом сумісності живих серверів.
- `confirmed-static`: діагностичний лог акаунтів не повинен потрапляти в Git.

## Пов'язані зміни

- `src/sr4_eos_shim.c`, `src/sr4_eos_core.c`, `src/sr4_eos_sessions.c`,
  `src/sr4_eos_social.c`, `src/sr4_eos_p2p.c`, `src/sr4_steam.c`.

## Остання перевірка

- Code commit: `b606445` (code unchanged since `265d917`).
- Game build: `sr_hv.exe` Steam buildid `10919019`, SHA-256
  `3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b`.
- Date: `2026-12-25`.
