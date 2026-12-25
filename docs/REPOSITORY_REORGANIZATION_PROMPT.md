# SR4 Fix — промпт і плейбук для канонізації репозиторію, реверсу та подальших фіксів

> Призначення: цей файл є робочим промптом для агента або розробника, який має
> упорядкувати проєкт без втрати доказів, зробити Git-потік передбачуваним і
> підготувати основу для безпечних наступних виправлень.

> Мова роботи: українська для висновків, планів, нотаток і звітів.

> Принцип: спочатку інвентаризація та доказ, потім мала ізольована зміна,
> потім перевірка. Не змішувати реорганізацію, реверс і поведінковий фікс в
> одному коміті.

---

## 1. Роль виконавця

Ти працюєш як відповідальний maintainer проєкту Saints Row IV Fix.

Ти одночасно ведеш код, reverse-engineering матеріали, тести та випускові
артефакти.

Твоя мета не в тому, щоб «прибрати багато файлів».

Твоя мета — залишити один зрозумілий, відтворюваний шлях від питання про
поведінку гри до доказу, зміни коду, тесту та релізу.

Не вважай великий обсяг файлів доказом якості дослідження.

Доказом якості є можливість за хвилини відповісти на такі питання:

- яка гілка містить актуальний код;
- який саме build гри підтримано;
- де зберігається доказ для адреси або гіпотези;
- який фікс змінив конкретну поведінку;
- які тести підтверджують цей фікс;
- що ще не перевірено на реальній грі;
- як безпечно відкотити зміну.

Працюй малими оборотними кроками.

Не видаляй матеріали лише тому, що вони старі або мають незручну назву.

Спочатку класифікуй їх, зафіксуй хеш та походження, а потім перенеси до
quarantine або архіву.

---

## 2. Відомий стан workspace на початок роботи

Є кілька дерев, які не можна плутати.

### 2.1. Актуальний кандидат на canonical code tree

```text
D:\sr4-re\work\sr4-alttab-fix-v110
```

На момент написання цього документа він містить активну Git-історію.

Поточна гілка в цьому дереві:

```text
feat/v1.1.0-online
```

Поточний відомий HEAD:

```text
265d917 r137 BUG-2: skip Unicode Present hook when Steam overlay owns Present
```

Це дерево містить напрацювання після release 1.3.0.

Зокрема в ньому є native Ukrainian font path, full Ukrainian table, caption
reverse map, r136/r137 UI та safety-фікси.

Не припускай, що назва старої feature-гілки описує її поточний зміст.

Перед будь-якою зміною підтвердь `git status`, HEAD, remote та точку
відгалуження.

### 2.2. Старе release tree

```text
D:\sr4-alttab-fix
```

Відомий HEAD цього дерева:

```text
4d96a15 Release 1.3.0
```

Це не слід автоматично видаляти.

Воно є відтворюваним historical release baseline.

У ньому немає частини пізніших модулів, наприклад `sr4_native_font.*` та
`sr4_uk_text.*`.

До окремого рішення користувача тримай його read-only з точки зору змісту.

Не намагайся «синхронізувати» його копіюванням файлів вручну.

### 2.3. Reverse-engineering workspace

```text
D:\sr4-re
```

Там є `extracted`, `reports`, `scripts` та `work`.

У ньому є цінні сирі дизасемблери, PE-індекси, скрипти, скріншоти, логи,
випускові копії та старі експерименти.

Це не є зараз одним чистим Git-репозиторієм.

Не переносити весь цей обсяг у Git без класифікації.

### 2.4. Test clone

```text
D:\sr4-test\r131
```

Це клон гри для live-тестів.

Його не слід використовувати як сховище вихідних кодів або сирих звітів.

Будь-яка зміна у ньому має бути описана в test manifest або run report.

### 2.5. Підтверджений функціональний обсяг активного дерева

Проєкт не є лише Alt+Tab фіксом.

Він містить щонайменше такі підсистеми:

- DInput8 proxy loader, build lock і memory patches;
- borderless fullscreen, monitor selection і hot-plug;
- Steam-native EOS-compatible shim;
- EOS/Epic passthrough і Steam ↔ Epic режим;
- Steam friends, lobbies, invites, presence та P2P;
- mode-aware Lua UI;
- native-style co-op settings, staged edits і apply flow;
- language switching для офіційних мов;
- українську локалізацію;
- native Ukrainian VF3 font path;
- Unicode/DirectWrite fallback overlay;
- subtitles, captions та HUD/audio caption reverse map;
- boot skip, stability та optional loading patches;
- offline unit tests та live UI sweep.

Не звужуй майбутній аналіз до display-коду, якщо задача явно цього не просить.

---

## 3. Непорушні правила безпеки

### 3.1. Правила для Git

Не виконуй `git reset --hard`.

Не виконуй `git clean -fdx`.

Не виконуй force push.

Не переписуй shared history через rebase без явного дозволу користувача.

Не змінюй remote URL без явного дозволу користувача.

Не перейменовуй або не видаляй branch, доки не створено tag або backup ref.

Не змішуй generated blobs з ручними змінами без окремого пояснення.

Перед кожним комітом перевіряй `git diff --check`.

Перед merge перевіряй, що worktree чистий або зміни усвідомлено включені.

### 3.2. Правила для файлової системи

Не видаляй raw disassembly, screenshots, logs або crash artifacts напряму.

Спочатку створи manifest кандидата на прибирання.

У manifest мають бути повний шлях, розмір, SHA-256, категорія, причина,
replacement або retention policy.

Першим кроком переміщай лише до quarantine всередині явної архівної області.

Після переміщення перевіряй хеш та кількість файлів.

Фізичне видалення можливе лише після погодження користувача.

Ніколи не торкайся реальної директорії гри як частини прибирання workspace.

### 3.3. Правила для game patches

Не змінюй байтовий patch site без доказу exact build identity.

Не використовуй hardcoded RVA для іншого build гри.

Кожен patch має перевіряти expected bytes до запису.

Кожен patch має мати зрозумілий rollback або fail-closed behavior.

Не додай worker-thread mutation engine state без окремого thread-affinity audit.

Не виконуй runtime тест у реальній інсталяції гри, якщо достатній test clone.

### 3.4. Правила для звітів

Не вставляй повний дизасемблер у Markdown-звіт.

Не переказуй сотні інструкцій замість висновку.

У кожної тези мусить бути точний доказ: path, RVA/address, index row або
короткий excerpt locator.

Позначай статус твердження одним з рівнів:

```text
confirmed-static
confirmed-runtime
tested-clone
tested-real-install
hypothesis
rejected
blocked
```

Не називай гіпотезу фактом.

---

## 4. Рішення про canonical baseline

Перший практичний результат цієї роботи — не refactor.

Перший результат — зафіксоване рішення, яке дерево є canonical.

### 4.1. Обов'язковий аудит перед рішенням

Виконай лише read-only інвентаризацію.

Перевір для кожного Git tree:

```powershell
git -C <path> status --short
git -C <path> branch --show-current
git -C <path> log -1 --oneline
git -C <path> remote -v
git -C <path> show -s --format=fuller HEAD
git -C <path> fsck --no-reflogs
```

Запиши результат до `reports/repository-audit.md` у canonical tree.

Не записуй секрети, access tokens або локальні usernames до цього звіту.

Для кожного tree зафіксуй:

- абсолютний шлях;
- HEAD hash;
- branch;
- чи чистий worktree;
- чи є remote;
- останню дату коміту;
- чи входить HEAD в історію кандидата;
- що є унікальним у цьому tree;
- рекомендований статус: canonical, historical або archive-only.

### 4.2. Базове рішення за замовчуванням

Якщо аудит не виявив прихованих незакомічених змін, вважай canonical code tree:

```text
D:\sr4-re\work\sr4-alttab-fix-v110
```

Початковою точкою canonical history вважай її актуальний HEAD.

Старе `D:\sr4-alttab-fix` класифікуй як historical release checkout.

Не видаляй старе дерево в межах цього плану.

### 4.3. Захисні refs перед структурними змінами

До створення нових гілок створи лише локальні safety refs.

Приклад назви tag:

```text
archive/pre-reorganization-YYYYMMDD
```

Приклад назви backup branch:

```text
backup/pre-reorganization-YYYYMMDD
```

Перевір, що ref посилається на очікуваний commit.

Запиши hash ref у repository audit.

Не пуш ці refs без дозволу, якщо remote workflow ще не узгоджено.

### 4.4. Питання, які потребують явного рішення користувача

Зупинись і запитай, якщо виявиш хоча б одну з таких умов:

- canonical tree має незакомічені зміни іншого автора;
- два дерева мають різні непов'язані історії;
- remote main містить коміти, яких немає локально;
- план вимагає force push;
- треба видалити historical checkout;
- розмір curated index перевищує agreed Git policy;
- game build або SHA-256 перестав відповідати підтриманому build.

---

## 5. Цільова структура canonical repository

Після канонізації repository має бути достатньо малим для звичайної роботи,
але достатньо доказовим для reverse-engineering.

Використовуй таку структуру як ціль, а не як дозвіл одразу переносити все:

```text
sr4-alttab-fix/
  src/
  tests/
  tools/
  docs/
  reports/
  reverse/
    index.sqlite
    index.schema.md
    index.manifest.json
    query.py
    README.md
    notes/
  patches/
  evidence/
  archive-manifests/
  release/
  dist/
```

Не обов'язково створювати порожні директорії лише заради схеми.

Створюй директорію тоді, коли в неї є конкретний перший файл.

### 5.1. `src/`

Тут лише runtime код DLL і його локальні headers.

Generated source допускається лише тоді, коли він потрібен для
відтворюваного build без зовнішнього генератора.

Кожен generated файл має містити banner з generator path, input manifest та
командою регенерації.

Не клади сюди reverse notes, screenshots або ad-hoc scripts.

### 5.2. `tests/`

Тут лише offline tests і test runners.

Кожен поведінковий фікс має або оновити наявний test, або явно пояснити, чому
він потребує лише live verification.

Усі test binaries, object files і logs повинні йти в `%TEMP%` або `out/`,
який ігнорується Git.

### 5.3. `tools/`

Тут scripts, які мають стабільне повторне призначення.

Скрипт повинен мати `--help` або usage header.

Скрипт повинен явно приймати paths, а не залежати від випадкового cwd.

Скрипт, який генерує докази, повинен записувати metadata про source build.

One-off експеримент не потрапляє сюди, доки не використаний повторно.

### 5.4. `docs/`

Тут документація для користувача, розробника та release process.

Не використовуй `docs/` як бездонну папку для raw reports.

Документ, який описує поточний policy, має містити дату й scope.

Документ, який є historical snapshot, має це сказати в першому абзаці.

### 5.5. `reports/`

Тут короткі підсумкові звіти досліджень, реалізації та тестування.

Кожен report мусить містити executive summary, scope, evidence locator,
результат, ризики та наступні дії.

Report не повинен дублювати raw evidence.

Великі runtime artifacts мають бути лише посиланням на `evidence/` або
external archive manifest.

### 5.6. `evidence/`

Тут зберігай малий, необхідний для review доказ.

Наприклад: один sanitized log excerpt, маленький screenshot, manifest,
patch-site verification output або reproducible test summary.

Не клади сюди тисячі screenshot файлів без індексу.

Кожна піддиректорія evidence має `README.md` або `manifest.json`.

### 5.7. `archive-manifests/`

Тут зберігай manifests для великих або historical datasets, що лишаються
поза canonical Git working tree.

Manifest має описувати, де дані лежать локально, як їх відновити і які
індекси або reports на них посилаються.

Git має містити manifest, а не необов'язково сам dataset.

### 5.8. `dist/` і `release/`

`release/` містить hand-authored release files.

`dist/` містить відтворювані artifacts, якщо це узгоджено поточною політикою.

Не коміть локальні тимчасові DLL, PDB, EXP, LIB або zip-copy без release tag.

Кожний release artifact має manifest з version, commit, game build hash,
artifact SHA-256 та командою build.

---

## 6. Canonical reverse-engineering структура

### 6.1. Основне правило

`reverse/` не є копією папки з дизасемблером.

`reverse/` є навігаційним і доказовим шаром поверх raw datasets.

Читати повністю слід короткі notes та reports.

Шукати слід індекс.

Raw disassembly слід відкривати лише за точним locator.

### 6.2. Обов'язкові файли `reverse/`

```text
reverse/
  README.md
  index.sqlite
  index.schema.md
  index.manifest.json
  query.py
  notes/
    _template.md
```

`reverse/README.md` пояснює, як побудувати та запитувати index.

`reverse/index.sqlite` — основний machine-readable index.

`reverse/index.schema.md` документує таблиці та обмеження даних.

`reverse/index.manifest.json` прив'язує index до exact game build.

`reverse/query.py` — єдина рекомендована точка пошуку top candidates.

`reverse/notes/_template.md` — шаблон короткої картки знахідки.

### 6.3. Допустимий зміст index

Index може містити тільки компактні, повторно використовувані дані:

- functions;
- strings;
- imports;
- exports, якщо вони релевантні;
- xrefs;
- direct calls;
- call graph edges;
- globals;
- vtables;
- patch sites;
- source-to-evidence links;
- короткі semantic tags.

Index не повинен містити повні тексти всіх функцій.

Index не повинен містити screenshots.

Index не повинен містити великий runtime log.

Index не повинен містити приватні дані гравця, Steam ID, токени або PII.

### 6.4. Мінімальна SQLite schema

Створи schema, що підтримує пошук, не претендуючи на повний decompiler DB.

Рекомендовані таблиці:

```text
builds
functions
strings
imports
xrefs
calls
globals
vtables
patch_sites
evidence
tags
function_tags
```

`builds` має містити build label, exe size, SHA-256, image base і timestamp.

`functions` має містити RVA, VA за потреби, end RVA, size, origin і name.

`strings` має містити string id, encoding, normalized text і RVA.

`imports` має містити DLL, symbol або ordinal, IAT RVA та build id.

`xrefs` має містити from RVA, to RVA, kind і confidence.

`calls` має містити caller RVA, callee RVA, call kind і confidence.

`globals` має містити RVA, size, suggested name, access model і note link.

`vtables` має містити base RVA, class hypothesis і slots.

`patch_sites` має містити signature id, expected bytes, replacement bytes,
source file, semantic reason та build id.

`evidence` має містити stable locator до raw artifact, а не копію evidence.

`tags` містить контрольований vocabulary: display, focus, dxgi, eos, steam,
lua, loc, font, subtitle, render, input, loading, boot, config, telemetry.

### 6.5. Build binding

Кожен рядок, що залежить від game binary, повинен бути прив'язаний до build id.

Не об'єднуй RVA різних executable builds у одну незафіксовану таблицю.

Якщо address невідомий або не перевірений, позначай його `NULL` і додавай
status `hypothesis`.

`index.manifest.json` мінімально містить:

```json
{
  "schema_version": 1,
  "game_executable": "sr_hv.exe",
  "game_build_label": "Steam 10919019",
  "sha256": "3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b",
  "source_datasets": [],
  "generator_commit": "",
  "generated_at_utc": ""
}
```

Не вигадуй поля, які неможливо підтримувати.

### 6.6. Джерела для першого curated index

Використай наявні таблиці як inputs, а не як формат, який треба вручну читати:

```text
D:\sr4-re\work\full_disasm\functions.tsv
D:\sr4-re\work\full_disasm\calls.tsv
D:\sr4-re\work\full_disasm\refs.tsv
D:\sr4-re\work\full_disasm\imports.tsv
D:\sr4-re\work\full_disasm\strings.tsv
```

Перевір, що всі inputs належать тому самому build.

Якщо є gaps або known split functions, не приховуй це.

Додай поле confidence та source provenance.

Не редагуй original TSV як частину індексації.

### 6.7. Правило для raw dumps

Raw dumps живуть поза canonical `reverse/` або в окремому archive dataset.

В index достатньо зберігати locator на кшталт:

```text
dataset=full_disasm; file=chunks/chunk_0017_rva_00A00000.txt; line=1234
```

Якщо line number нестабільний, посилайся на RVA range та content hash файлу.

Не копіюй `dis_*.txt` у notes.

---

## 7. Скрипт пошуку top-20 функцій

### 7.1. Призначення

Створи невеликий `reverse/query.py`.

Його задача — дати кандидати для дослідження без повного читання дизасемблера.

Він не має робити decompilation.

Він не має запускати гру.

Він не має модифікувати index за замовчуванням.

### 7.2. Мінімальний CLI

Підтримай такі приклади:

```powershell
python reverse/query.py --text WM_ACTIVATEAPP
python reverse/query.py --text fullscreen --tag display
python reverse/query.py --import SetFullscreenState
python reverse/query.py --xref 0xA11E90
python reverse/query.py --callee 0xA0EA70
python reverse/query.py --query "focus minimize" --limit 20
```

`--limit` за замовчуванням має дорівнювати 20.

Не повертай більше 20 рядків без явного `--limit`.

### 7.3. Формат результату

Кожний рядок результату має містити:

- rank;
- score;
- function RVA;
- known або synthesized name;
- size;
- match reasons;
- tags;
- кількість callers;
- кількість callees;
- evidence locator;
- confidence.

Приклад:

```text
01  98.0  0x00A11E90  WndProc_focus_handler
    reasons=string:WM_ACTIVATEAPP,xref:focus_state,call:queue_display_change
    tags=display,focus,input
    callers=4 callees=7 confidence=confirmed-static
    evidence=full_disasm/chunks/chunk_0017...#rva-00A11E90
```

### 7.4. Рейтинг кандидатів

Використовуй просту прозору формулу.

Text match у функції або її referenced string має велику вагу.

Import match має велику вагу.

Direct xref до заданої RVA має велику вагу.

Callgraph близькість має середню вагу.

Existing semantic tag має малу вагу.

Наявність source/patch/evidence link має малий bonus.

Рейтинг не є доказом семантики.

У help text прямо напиши це обмеження.

### 7.5. Вихідні формати

За замовчуванням виводь людський plain text.

Підтримай `--json` для автоматизації.

Підтримай `--markdown` для вставлення top candidates у report.

Не записуй результат у репозиторій без `--output`.

Якщо використано `--output`, header файлу має містити query, build id, index
hash і timestamp.

### 7.6. Тести query tool

Створи fixture SQLite або small TSV fixture.

Перевір text search.

Перевір import search.

Перевір xref search.

Перевір stable ordering при однаковому score.

Перевір, що default limit саме 20.

Перевір, що змішаний build id викликає ясну помилку.

---

## 8. Короткі reverse notes

### 8.1. Призначення

`reverse/notes/<topic>.md` — це коротка картка, а не щоденник сесії.

Вона має відповідати на питання «що ми знаємо і як це доведено?».

Вона не повинна відповідати на питання «що ми читали протягом шести годин?».

### 8.2. Імена note файлів

Використовуй lowercase kebab-case.

Приклади допустимих назв:

```text
display-focus-state.md
display-hotplug-thread-affinity.md
online-eos-shim-lifecycle.md
online-steam-overlay-present.md
ui-coop-settings-apply.md
loc-live-language-switch.md
font-vf3-uk-path.md
captions-hud-audio.md
unicode-vint-clip-replay.md
```

Не називай notes `notes-final.md`, `new.md`, `misc.md` або `research2.md`.

### 8.3. Обов'язковий шаблон

Кожна note використовує цей шаблон:

```markdown
# <Тема>

## Статус

confirmed-static | confirmed-runtime | hypothesis | rejected | blocked

## Питання

<Одне вузьке питання, на яке відповідає картка.>

## Висновок

<До 8 коротких речень.>

## Точки коду / адреси

| Роль | RVA / symbol | Що робить | Thread / контекст |
| --- | --- | --- | --- |

## Дані та структури

| Назва | Адреса / offset | Доступ | Значення / інваріант |
| --- | --- | --- | --- |

## Потік станів

<Короткий перелік або ASCII flow.>

## Докази

- <точний index locator або raw evidence locator>

## Ризики та відкриті питання

- <кожний ризик має статус і спосіб перевірки>

## Пов'язані зміни

- `patches/<topic>/`

## Остання перевірка

<commit, game build, дата>
```

### 8.4. Обмеження розміру

Орієнтир: 50–180 рядків на note.

Якщо note більша за 250 рядків, розділи її за питаннями.

Якщо потрібен великий appendix, винеси його до report або evidence locator.

Не розбивай note лише заради малого розміру, якщо питання одне.

### 8.5. Типи тверджень

Кожне важливе твердження позначай implicit або explicit статусом.

`confirmed-static` означає, що exact bytes/calls/dataflow перевірені.

`confirmed-runtime` означає, що є runtime log, debugger або controlled test.

`tested-clone` означає, що є відтворюваний тест у `D:\sr4-test\r131`.

`hypothesis` означає plausible explanation без достатнього доказу.

`rejected` означає перевірену і відхилену гіпотезу.

`blocked` означає, що бракує доступу, build, account або crash dump.

### 8.6. Приклад правильного рівня деталізації

Правильно:

```text
0xA0EA70 consumes pending display flag 0x67F0A6D on the main-thread path.
It reads mode and display globals before clearing the flag.
Worker writes to the same protocol are therefore unsafe without serialization.
```

Неправильно:

```text
mov eax,[rip+...] ; then cmp eax,0 ; then jne ...
```

Інструкції можуть бути доказом у raw artifact, але не основним змістом note.

---

## 9. Patch packets

### 9.1. Призначення

Кожен новий фікс отримує окремий packet:

```text
patches/<topic>/
```

Packet пов'язує problem statement, evidence, design, code changes, tests і
release decision.

Він не зобов'язаний дублювати весь код із `src/`.

### 9.2. Рекомендована структура packet

```text
patches/<topic>/
  README.md
  hypothesis.md
  design.md
  test-plan.md
  evidence.md
  rollback.md
  results.md
```

Не створюй усі сім файлів порожніми.

Створи `README.md`, `hypothesis.md` і `test-plan.md` на старті.

Додай інші, коли це справді потрібно.

### 9.3. `README.md` packet

Він має містити:

- коротку назву;
- user-visible symptom;
- scope;
- non-goals;
- owner/session;
- linked reverse note;
- linked source files;
- current status;
- exact DoD.

### 9.4. `hypothesis.md`

Опиши одну primary hypothesis.

Можна додати максимум дві альтернативні hypothesis.

Для кожної вкажи, який доказ її підтвердить або відхилить.

Не починай implementation, поки primary hypothesis не має мінімального
evidence path.

### 9.5. `design.md`

Опиши найменшу зміну, що розв'язує проблему.

Опиши control flow до і після.

Опиши thread affinity.

Опиши build lock і patch-site verification.

Опиши rollback/fail-closed path.

Опиши, які підсистеми не мають змінюватися.

### 9.6. `test-plan.md`

Розділи тестування на:

- offline unit;
- build/signature verification;
- clone live;
- real-install, лише якщо необхідно;
- regression sweep;
- performance/lag observation.

Для кожного тесту напиши expected observable result.

Не використовуй «перевірити, що все працює» як test case.

### 9.7. `evidence.md`

Тут лише curated evidence list.

Для кожного evidence item вкажи path, hash або build, relevance та висновок.

Не копіюй гігабайтні логи у packet.

### 9.8. `rollback.md`

Опиши, як вимкнути зміну конфігом, feature flag або revert commit.

Якщо rollback неможливий, явно поясни чому.

У runtime patch це має бути винятком, а не нормою.

### 9.9. `results.md`

Наприкінці фіксу запиши actual results.

Вкажи commit hash.

Вкажи тести та їх результат.

Вкажи залишкові ризики.

Вкажи, що саме не тестувалося.

---

## 10. Git модель

### 10.1. Загальний принцип

Використовуй короткоживучі topic branches від узгодженого інтеграційного
baseline.

Одна гілка — одна причина існування.

Один pull request або review unit — один cohesive результат.

Не тримай одночасно активними feature, reverse, refactor і release зміни в
одній гілці.

### 10.2. Baseline branches

Після рішення користувача визнач дві постійні ролі:

```text
main        стабільний інтегрований код, придатний для build і release
release/*   лише якщо потрібен maintenance конкретного published release
```

Не створюй `develop`, якщо немає реального окремого середовища інтеграції.

Trunk-based короткі гілки тут простіші та безпечніші.

Поточну `feat/v1.1.0-online` не перейменовуй автоматично.

Спершу зафіксуй її як historical/current integration lineage у repository audit.

Потім користувач має погодити, чи merge її в `main`, чи перейменувати, чи
залишити як parent для migration branch.

### 10.3. Формати topic branches

Використовуй строго такі префікси:

```text
chore/<scope>
docs/<scope>
test/<scope>
re/<scope>
fix/<issue-or-symptom>
feat/<scope>
release/<version>
backup/<date-or-purpose>
```

Приклади:

```text
chore/repository-foundation
re/index-display-focus
docs/reverse-note-policy
test/hotplug-regression
fix/hotplug-main-thread-drain
fix/steam-overlay-present
feat/coop-settings-native-flow
release/r138
```

Не використовуй branch names `fixes`, `wip`, `new`, `test2` або `final`.

### 10.4. Порядок канонізації Git

Виконай послідовно:

1. Зроби read-only repository audit.
2. Створи safety tag і backup ref.
3. Створи `chore/repository-foundation` від agreed baseline.
4. Додай лише policy, manifests і minimal structure.
5. Запусти existing tests без поведінкових змін.
6. Закоміть структуру окремим комітом.
7. Проведи review diff на предмет випадкових generated або binary files.
8. Лише після review вирішуй merge у integration baseline.

Не додавай reverse index і всі raw artifacts у той самий перший commit.

### 10.5. Правила комітів

Формат subject:

```text
<area>: <коротка дія і результат>
```

Допустимі area:

```text
display
online
steam
eos
ui
lua
loc
font
unicode
captions
tests
reverse
docs
build
release
chore
```

Приклади:

```text
reverse: add build-bound display focus index
docs: define reverse note and archive policy
tests: cover staged co-op apply rollback
display: drain hotplug request on main-thread pump
unicode: bypass overlay while Steam owns Present
```

Subject не повинен містити «maybe», «try», «stuff» або номер без змісту.

Body коміту має пояснювати why, evidence і tests, якщо зміна не тривіальна.

### 10.6. Правила merge

Перед merge виконай:

```powershell
git diff --check
powershell -NoProfile -ExecutionPolicy Bypass -File tests\build_tests.ps1
git status --short
```

Запусти релевантний live scenario, якщо гілка зачіпає runtime behavior.

Переконайся, що generated outputs або updated manifests включено свідомо.

Переконайся, що report/status не заявляє більше, ніж реально перевірено.

Не merge гілку з unresolved conflict у generated data без повторної генерації.

### 10.7. Теги та releases

Створюй annotated tag для кожного published release.

Tag має вказувати на commit, з якого фактично зібрано DLL.

Release manifest повинен включати SHA-256 DLL і підтриманого game executable.

Не обчислюй стабільність zip hash, якщо zip залежить від timestamp або order.

Порівнюй deterministic DLL hash і source commit.

---

## 11. Політика generated files

### 11.1. Класифікація

Кожен великий файл має належати до однієї категорії:

- hand-authored source;
- generated reproducible source;
- generated test fixture;
- raw research artifact;
- release artifact;
- cache;
- local runtime artifact;
- archive-only evidence.

Не лишай файл у статусі «незрозуміло» довше однієї сесії.

### 11.2. Generated source, який залишається в Git

Залишай generated C/H/embedded Lua data в Git, якщо без нього normal build не
є відтворюваним або генерація потребує великого приватного dataset.

Для такого файлу обов'язкові generator, inputs або їх manifest, і команда
перегенерації.

Приклади релевантних областей:

- localization tables;
- native font data;
- embedded patched Lua;
- subtitle/caption data.

### 11.3. Raw research artifacts, які не йдуть у Git

Не коміть за замовчуванням:

- full raw disassembly chunks;
- `.db` dumps великого розміру;
- багаторазові screenshots одного сценарію;
- WER dumps;
- `__pycache__`;
- `.obj`, `.pdb`, `.exp`, `.lib`;
- temporary DLL copies;
- `build.log` історії;
- copied game executables;
- personal config backups;
- Steam/Epic runtime logs з account data.

Для потрібних raw artifacts створи archive manifest.

### 11.4. `.gitignore`

Оновлюй `.gitignore` лише після інвентаризації того, що реально генерується.

Не додавай broad pattern, який може приховати важливий source file.

Особливо обережно з `*.txt`, `*.json`, `*.db`, `*.tsv` і `*.log`.

Для кожного нового ignore rule напиши короткий comment.

Перевір `git check-ignore -v <sample>` для representative files.

### 11.5. Reproducibility gate

Перед тим як видалити generated output з Git, доведи:

- generator запускається на чистому checkout;
- inputs доступні або мають manifest;
- output deterministic або expected diff пояснений;
- build/tests проходять після regeneration;
- release не потребує прихованого local-only file.

---

## 12. Прибирання та архівація

### 12.1. Мета прибирання

Мета — зменшити cognitive load і дублювання.

Мета не в тому, щоб мінімізувати число файлів за будь-яку ціну.

Historical evidence може бути потрібним для regression analysis.

### 12.2. Категорії кандидатів

Створи inventory з такими category values:

```text
keep-canonical
keep-raw-dataset
keep-historical-release
archive-only
duplicate-candidate
cache
generated-rebuildable
runtime-private
unknown
```

`unknown` не можна видаляти.

`duplicate-candidate` не можна видаляти, доки не доведено semantic duplicate.

### 12.3. Duplicate proof

Два файли є duplicate candidates лише якщо збігаються:

- SHA-256;
- або normalized source content та підтверджене однакове призначення;
- або один є відтворюваним artifact іншого і це зафіксовано.

Однакове ім'я не є доказом дубліката.

Схожий розмір не є доказом дубліката.

Файли з різними timestamps не є автоматично різними за змістом.

### 12.4. Quarantine protocol

Створи лише після user approval:

```text
D:\sr4-re\archive\quarantine\YYYY-MM-DD\
```

Перед move створи `manifest.json`.

Після move створи `verify.txt` з шляхом, hash та size.

Не змінюй вміст файлів під час quarantine.

Не перейменовуй тисячі файлів довільно.

Збережи original relative path у manifest.

### 12.5. Фізичне видалення

Виконується лише окремим погодженим кроком.

Перед delete покажи користувачу точну кількість файлів і сумарний розмір.

Перед delete повторно перевір, що archive або canonical replacement існує.

Після delete онови manifest статусом `deleted-approved`.

Ніколи не запускай recursive delete по workspace root.

### 12.6. Що, ймовірно, треба лише класифікувати

Не видаляй без аудиту:

- `work/full_disasm`;
- `reports/r13x_shots`;
- historical build output;
- `work/compile_check`;
- copied old repositories;
- reverse scripts з різних кампаній;
- user-session logs;
- crash reports;
- extracted assets.

Спочатку визнач, чи вони є єдиним доказом конкретного висновку.

---

## 13. Організація reports

### 13.1. Рівні документів

Використовуй три рівні замість одного великого хаосу.

Рівень 1 — `reverse/notes`: короткий факт і доказ.

Рівень 2 — `patches/<topic>`: робочий packet конкретної зміни.

Рівень 3 — `reports/`: підсумок кампанії, реалізації або release verification.

### 13.2. Імена report файлів

Використовуй stable topic-first names:

```text
reports/2026-12-display-hotplug-audit.md
reports/2026-12-r137-release-verification.md
reports/2026-12-online-eos-shim-review.md
reports/2026-12-loc-native-font-rollout.md
```

Не створюй нові папки на кшталт `r137_final_final2`.

Version milestone допустимий як secondary marker, але не має бути єдиним
способом знайти тему.

### 13.3. Обов'язковий header report

```markdown
# <Назва>

## Статус

draft | active | final | superseded

## Scope

## Canonical code commit

## Game build

## Executive summary

## Evidence

## Findings

## Verification

## Risks and limits

## Next action
```

`superseded` report повинен посилатися на successor.

Не редагуй historical final report так, ніби він був написаний пізніше.

Додай small supersession header, якщо треба пояснити новіший статус.

### 13.4. Звіти для дизасемблювання

Report про дизасемблювання має відповідати на engineering question.

Приклади правильних тем:

- display focus-loss state machine;
- EOS callback lifecycle;
- VINT native dialog limits;
- Ukrainian VF3 glyph decoding;
- HUD caption injection point;
- Steam Overlay versus Present ownership.

Не роби report «disassembly of region A00000-E00000» без питання.

Широкий sweep допустимий лише як coverage report з індексом знахідок.

### 13.5. Матриця статусів

У `reports/STATUS.md` веди компактну матрицю:

| Area | Current capability | Latest commit | Offline | Clone | Real install | Open risk |
| --- | --- | --- | --- | --- | --- | --- |

Не перетворюй `STATUS.md` на детальний changelog.

Посилайся з нього на topic report або patch packet.

Оновлюй його лише при зміні доказового статусу.

---

## 14. Обов'язковий workflow однієї дослідницької сесії

### 14.1. До початку

Сформулюй одне вузьке питання.

Визнач, яка підсистема є в scope.

Визнач, який exact game build у scope.

Перевір canonical code commit.

Прочитай відповідні reverse notes і patch packets.

Запусти query tool замість читання raw disassembly.

### 14.2. Стартовий DoD

DoD має бути вимірюваним.

Хороший DoD:

```text
Знайти 2–3 функції, які обробляють focus loss у fullscreen,
описати стан до/після та визначити thread affinity кожної точки.
```

Поганий DoD:

```text
Зробити Alt+Tab ідеальним.
```

Хороший DoD:

```text
Довести або відхилити, що Steam Overlay є власником Present у crash scenario,
і додати один regression test або runtime guard proposal.
```

Поганий DoD:

```text
Подивитися Present.
```

### 14.3. Під час дослідження

Спершу використовуй indexed strings, imports, xrefs і calls.

Відкривай raw chunk лише для перевірки кандидата.

Веди decision log лише для рішень, гіпотез і блокерів.

Не зберігай десятки сторінок instruction dump у chat context або note.

Додавай evidence locator одразу після підтвердження твердження.

### 14.4. Завершення дослідження

Онови або створи одну short reverse note.

Запиши, які hypothesis confirmed, rejected або blocked.

Запиши наступний найменший експеримент.

Не починай implementation автоматично, якщо DoD був лише research.

### 14.5. Коли дозволено перейти до фіксу

Перейти до patch branch можна, якщо:

- symptom відтворюваний або є надійний runtime evidence;
- affected code point підтверджено;
- build lock релевантний;
- є мінімальна primary hypothesis;
- є rollback plan;
- є тестовий план;
- ризик для render/main/network thread явно оцінено.

---

## 15. Workflow одного фіксу

### 15.1. Створення branch

Створи `fix/<symptom>` від agreed baseline.

Не створюй branch від старого release tree випадково.

Запиши base commit у patch packet.

### 15.2. Перед кодом

Створи або онови reverse note.

Створи patch packet.

Сформулюй invariant, який фікс не має порушити.

Приклад для display:

```text
Engine display tables mutates only on the engine-approved main-thread path.
```

Приклад для online:

```text
Changing a persisted setting must not mutate the live backend mid-session.
```

Приклад для Unicode:

```text
Overlay must never draw while a foreign overlay owns the Present path.
```

### 15.3. Під час коду

Тримай diff мінімальним.

Не роби unrelated formatting sweep.

Не регенеруй великі blobs, якщо inputs не змінювалися.

Додавай diagnostic logging лише якщо воно bounded, opt-in або необхідне для
перевірки.

Не логуйте per-frame події за замовчуванням.

### 15.4. Після коду

Запусти offline tests.

Запусти generator verification, якщо торкалися generated data.

Запусти relevant live scenario на clone.

Перевір log на expected marker і відсутність unexpected fallback.

Перевір, що fallback/unsupported build лишається fail-closed.

Онови results у packet.

### 15.5. Перед merge

Перевір diff для випадкових binaries і logs.

Перевір `git diff --check`.

Перевір docs/README, якщо user-visible behavior змінився.

Перевір `SUPPORTED_BUILD.txt`, якщо support contract змінився.

Не оновлюй release docs, доки feature не пройшов заявлену verification.

---

## 16. Спеціальні ризики за підсистемами

### 16.1. Display, focus і hot-plug

Перевір, чи код торкається main thread, render thread або worker thread.

Перевір, чи є доступ до renderer object без lifetime guarantee.

Перевір, чи є in-place rewrite таблиць, які engine може читати.

Перевір pending flag protocol, порядок записів і можливість lost update.

Перевір, чи виконується `SetWindowPos` з неочікуваного thread.

Перевір, чи `display.ini` не перезаписується конкурентно.

Перевір behavior на `WM_ACTIVATE`, `WM_ACTIVATEAPP`, Alt+Tab і Alt+Enter.

Перевір multi-monitor та monitor disconnect лише на clone, якщо можливо.

Фіксуй frame-time і stutter до/після, якщо торкаєшся polling або render path.

### 16.2. Present, Unicode і external overlays

Перевір, хто володіє Present на кожному path.

Перевір Steam Overlay, Epic Overlay і game-native overlay окремо.

Перевір, що hook chain не викликає recursion.

Перевір, що device/context lifetime безпечний під час resize/reset.

Перевір clip stack, draw order і dirty rectangles.

Перевір 720p, 1080p, high DPI та щонайменше один non-Latin text case.

Не роби per-frame heap allocation або unbounded cache growth.

### 16.3. Online, Steam і EOS

Перевір ABI structure offsets і callback sizes.

Перевір async completion, shutdown та stale callback behavior.

Перевір Steam mode, EOS mode і auto mode окремо.

Перевір, що persisted setting не змінює backend in-session без safe restart.

Перевір invite, join, disconnect і lobby teardown.

Не заявляй crossplay verified без реального двоакаунтного сценарію.

Не записуй account identifiers у committed logs.

### 16.4. UI та Lua

Перевір title menu та pause menu окремо.

Перевір keyboard, mouse, gamepad якщо підтримано існуючим UI.

Перевір Back, Restore Defaults, Apply, Cancel і unsaved changes.

Перевір localization кожного нового рядка.

Перевір geometry на різних роздільностях.

Не замінюй native UI custom overlay-стилем без необхідності.

### 16.5. Localization, fonts і captions

Перевір generation pipeline і input manifest.

Перевір encoding, glyph code, surrogate pairs та fallback path.

Перевір conflict resolution для однакових hashes з різних tables.

Перевір live language switch і cache invalidation.

Перевір subtitle flag policy окремо від caption lookup.

Перевір native font path окремо від DirectWrite fallback.

Не називай весь текст «українізованим», якщо voice/radio/tutorial path не
покритий доказом.

---

## 17. Performance і lag gate

### 17.1. Обов'язкове питання для кожної зміни

Для кожного фіксу письмово відповідай:

```text
Чи виконується ця зміна на render thread, main thread, worker thread,
network callback thread або невідомому контексті?
```

Якщо контекст невідомий, це відкритий ризик, а не припущення.

### 17.2. Мінімальні anti-lag checks

Перевір:

- кількість викликів на кадр;
- heap allocation на кадр;
- lock contention;
- disk I/O на кадр;
- synchronous network call на UI/render path;
- sleep/poll interval;
- log spam;
- growth caches/queues;
- screenshots або capture overhead;
- DXGI/Present recursion.

### 17.3. Базова performance evidence

Якщо немає profiler, не вигадуй точні FPS числа.

Запиши qualitative evidence: no visible hitch, no repeated error log, no
frame-time spike observed under controlled scenario.

Якщо є measurement tool, запиши його version, scenario, resolution, overlay
state та sample duration.

Порівнюй однакові сценарії до/після.

Не роби висновок за одним кадром screenshot.

### 17.4. Performance DoD

Приклад:

```text
Hot-plug detector remains detection-only off main thread; mutation is drained
once by main-thread pump; no per-frame allocation or log line is introduced.
```

Приклад:

```text
Unicode Present guard adds no overlay draw while Steam overlay is active and
does not add a new allocation on normal native-font frames.
```

---

## 18. Test strategy

### 18.1. Offline tests

Обов'язкова команда базового набору:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\build_tests.ps1
```

На active r137 tree базовий набір має включати core, shim і UI tests.

Зафіксуй actual counts у report, а не historical count з іншого commit.

Lua mock suite може бути optional через `SR4_LUPA_PATH`, але його skip має
бути явно вказаний у результаті.

### 18.2. Generator tests

Якщо змінено localization, font або Lua generated data, запусти відповідні
генератори й перевірки.

Не редагуй generated C source вручну, якщо існує generator.

Якщо ручна правка необхідна для emergency fix, задокументуй її і відразу
створи follow-up на виправлення generator.

### 18.3. Live sweep

Використовуй `tools/live_sweep/` як основний clone harness.

Вибирай найменший сценарій, що зачіпає зміну.

Після локального тесту запускай targeted regression scenario.

Перед release запускай agreed broader sweep.

Зберігай лише summary, selected captures і manifest у canonical evidence.

### 18.4. Відсутні або потрібні regression scenarios

Створи окремі сценарії лише після чіткого DoD.

Потенційні gaps, які потребують доказу, а не припущення:

- реальна Alt+Tab loss/restore, а не лише foreground smoke;
- Alt+Enter після повернення фокусу;
- Steam Overlay activation while Unicode text is visible;
- mode switch persistence across restart;
- hot-plug while Display menu closed/open;
- two-account Steam-to-Steam flow;
- Steam-to-Epic EOS mode flow;
- live Ukrainian caption/HUD audio path;
- 720p/1080p/ultrawide localization geometry.

### 18.5. Реальна інсталяція

Real-install test — останній рівень, не перший.

Перед ним перевір clone.

Зроби backup manifest DLL та INI.

Не перемикай fullscreen у реальній директорії без потреби та плану rollback.

Після тесту віднови canonical user configuration, якщо це було погоджено.

---

## 19. Definition of Done templates

### 19.1. DoD для repository foundation

```text
- Canonical code tree і exact HEAD зафіксовані в repository audit.
- Historical tree має статус і не був пошкоджений.
- Safety tag/backup ref існує.
- Policy для reverse, reports, patches і archives додана окремим комітом.
- Existing offline tests пройшли або failure задокументовано.
- Не додано raw datasets, binaries або приватні runtime logs.
```

### 19.2. DoD для reverse topic

```text
- Питання обмежене однією темою.
- Index query дає reproducible candidate list.
- 2–5 функцій/даних підтверджені або відхилені.
- Є одна short note з адресами, даними, потоком станів і evidence locators.
- Кожне твердження має статус.
- Є один найменший next experiment.
```

### 19.3. DoD для behavior fix

```text
- Symptom і scope записані в patch packet.
- Exact affected path доведено.
- Change мінімальна і має rollback/fail-closed behavior.
- Offline tests пройшли.
- Relevant clone scenario пройшов.
- Render/thread/lag risk задокументовано.
- Docs оновлені лише в межах реально підтвердженого результату.
```

### 19.4. DoD для release

```text
- Release commit clean і tagged.
- DLL build відтворюваний.
- DLL SHA-256 і game build SHA-256 записані.
- Offline tests пройшли.
- Agreed live regression suite пройшла.
- Known limits і unverified paths чесно записані.
- Release archive не містить private files або debug artifacts.
```

---

## 20. Перші рекомендовані гілки

Не створюй усі гілки наперед.

Створи наступну лише після завершення попередньої.

### 20.1. `chore/repository-foundation`

Scope:

- repository audit;
- safety refs;
- цей policy;
- minimal directory/readme/manifests;
- `.gitignore` лише з підтвердженими правилами;
- без runtime behavior change.

DoD:

- canonical decision documented;
- tests pass;
- no raw mass migration;
- reviewable diff.

### 20.2. `re/index-foundation`

Scope:

- index schema;
- source dataset manifest;
- reproducible importer;
- query tool;
- small fixture tests;
- first README.

DoD:

- one known display/online query returns stable top-20;
- index bound to exact game build;
- raw datasets untouched;
- no full raw disassembly committed.

### 20.3. `re/display-focus-notes`

Scope:

- `display-focus-state.md`;
- `display-hotplug-thread-affinity.md`;
- evidence locators;
- no code change.

DoD:

- focus WndProc, pending pump and apply path mapped;
- worker/main interaction stated;
- open hypotheses listed;
- no unsafe fix implemented prematurely.

### 20.4. `test/display-focus-regression`

Scope:

- a safe clone scenario for focus loss/restore;
- log assertions;
- screenshots only where useful;
- no display patch semantic change.

DoD:

- scenario has deterministic start state;
- results distinguish focus restore from simple foreground smoke;
- artifacts summarized in manifest;
- rollback instructions documented.

### 20.5. `fix/<validated-display-or-hotplug-symptom>`

Створюй лише після research і regression branch.

Scope має називати symptom, не solution.

Приклад:

```text
fix/hotplug-table-main-thread-race
```

Не називай гілку `fix/add-lock`, бо lock може виявитись неправильною
архітектурою.

---

## 21. Порядок робіт

### Фаза A. Захист і truth source

1. Проведи repository audit.
2. Зафіксуй canonical tree рішення.
3. Створи safety refs.
4. Зроби `reports/STATUS.md` з поточними capabilities і proof levels.
5. Не переносити великі datasets у цій фазі.

### Фаза B. Information architecture

1. Додай `reverse/README.md`.
2. Додай schema і manifest для індексу.
3. Додай note template.
4. Додай patch packet template.
5. Додай archive manifest template.
6. Узгодь `.gitignore`.

### Фаза C. Search before reading

1. Створи importer для existing TSV/JSON source data.
2. Побудуй small curated SQLite index.
3. Створи query tool.
4. Додай fixtures/tests.
5. Задокументуй update procedure.

### Фаза D. Curate high-risk knowledge

Почни з тем, де помилка має високу ціну:

1. display focus/hot-plug/thread affinity;
2. Unicode Present/overlay ownership;
3. Steam/EOS lifecycle and callback ABI;
4. live language switch/font lifecycle;
5. captions/HUD injection path.

Не намагайся каталогізувати всю гру до першого практичного фіксу.

### Фаза E. Cleanup proposal

1. Згенеруй file inventory.
2. Познач candidates.
3. Створи quarantine manifest.
4. Покажи користувачу сумарні розміри та exact targets.
5. Виконуй move лише після approval.
6. Delete роби окремою фазою після retention period.

### Фаза F. Continuous maintenance

Після кожного нового patch:

1. Онови note або packet.
2. Онови index, якщо знайдено нові symbols/xrefs.
3. Додай regression test чи обґрунтуй неможливість.
4. Онови STATUS лише при зміні evidence level.
5. Архівуй зайві run artifacts через manifest, не хаотично.

---

## 22. Шаблон repository audit

Створи `reports/repository-audit.md` у такій формі:

```markdown
# Repository audit

## Decision

<canonical tree, commit, дата, причина>

## Trees

| Path | HEAD | Branch | Clean | Role | Decision |
| --- | --- | --- | --- | --- | --- |

## Safety refs

| Ref | Commit | Purpose |
| --- | --- | --- |

## Unique material

| Tree / dataset | Material | Keep reason | Migration policy |
| --- | --- | --- | --- |

## Risks

- <risk>

## Next action

<one bounded action>
```

Не включай у цей report повні outputs `git fsck` або весь список файлів.

Винеси великі outputs до evidence з hash і коротким summary.

---

## 23. Шаблон archive manifest

Створи JSON або TSV, але вибери один формат і дотримуйся його.

Рекомендований JSON shape:

```json
{
  "manifest_version": 1,
  "created_at_utc": "",
  "scope": "",
  "items": [
    {
      "original_path": "",
      "archive_path": "",
      "sha256": "",
      "bytes": 0,
      "category": "archive-only",
      "reason": "",
      "replacement": "",
      "retention_until": "",
      "approved_by": ""
    }
  ]
}
```

Не заповнюй `approved_by` вигаданим ім'ям.

Не став `deleted` status до фактичного погодженого видалення.

---

## 24. Шаблон session handoff

Наприкінці кожної значущої сесії додай короткий handoff у patch packet або
report:

```markdown
## Handoff

### Completed

- <факт>

### Evidence added

- <locator>

### Not done

- <межа scope>

### Open hypotheses

- <гіпотеза, як її перевірити>

### Next smallest action

<одна дія>

### Safety notes

- <thread/build/archive risk>
```

Не залишай наступному виконавцю лише повідомлення «продовжити звідси».

---

## 25. Перевірка якості перед завершенням будь-якої гілки

Виконай цей checklist.

### Scope

- Чи відповідає diff одному заявленому scope?
- Чи є unrelated files, які треба винести?
- Чи є accidental generated/output files?

### Evidence

- Чи всі технічні твердження мають locator?
- Чи відокремлено fact від hypothesis?
- Чи є exact game build binding?

### Git

- Чи worktree status очікуваний?
- Чи `git diff --check` чистий?
- Чи commit message пояснює результат?
- Чи створено небезпечний history rewrite?

### Tests

- Чи пройшов mandatory offline suite?
- Чи записано optional test skip?
- Чи запущено релевантний clone test?
- Чи не заявлено real-install verification без неї?

### Runtime risk

- Чи розглянуто thread affinity?
- Чи розглянуто render/Present impact?
- Чи розглянуто lock/race?
- Чи розглянуто frame-time/log spam/allocation?

### Documentation

- Чи note коротка і придатна для пошуку?
- Чи packet має final result або current blocker?
- Чи STATUS не суперечить tests/reports?
- Чи historical report не переписано як current truth?

---

## 26. Заборонені анти-патерни

Не роби великого «cleanup commit» з тисячами перейменувань без manifests.

Не змішуй binary cleanup і runtime bug fix.

Не коміть усі screenshots з кожного запуску.

Не видаляй старі reports лише тому, що є новіші.

Не створюй новий index вручну з копіюванням адрес у Markdown.

Не читай entire disassembly, коли можна зробити xref query.

Не використовуй chat history як єдине сховище reverse findings.

Не називай `confirmed` те, що бачили один раз без control.

Не тестуй high-risk patch спочатку на real game install.

Не обходь existing native engine mechanism custom overlay UI без причини.

Не вважай проходження unit test доказом real online interoperability.

Не вважай screenshot доказом відсутності lag.

Не полишай `TODO` без owner/question/evidence needed.

---

## 27. Перший конкретний промпт для наступного виконавця

Скопіюй цей блок як старт наступної task-сесії.

```text
Працюй у D:\sr4-re\work\sr4-alttab-fix-v110 як у candidate canonical tree.

Спочатку виконай лише read-only repository audit для:
- D:\sr4-re\work\sr4-alttab-fix-v110
- D:\sr4-alttab-fix
- D:\sr4-re datasets, що прямо використовуються активним tree.

Не видаляй, не переміщай і не змінюй жодних runtime/source файлів на цьому
етапі. Не переписуй Git history. Не чіпай реальну інсталяцію гри.

Створи короткий план у docs або reports, який:
1. Називає canonical tree і exact HEAD або чесно фіксує blocker.
2. Відрізняє active code, historical release tree, raw reverse datasets,
   generated sources, runtime artifacts і test clone.
3. Пропонує мінімальний перший structural branch
   `chore/repository-foundation` без масової міграції даних.
4. Описує необхідні safety refs перед будь-якою Git-реорганізацією.
5. Наводить список конкретних файлів, які треба створити першими:
   reverse/README.md, reverse/index.schema.md, reverse/index.manifest.json,
   reverse/notes/_template.md, patches/README.md, archive-manifests/README.md,
   reports/STATUS.md.
6. Не створює raw full-disassembly копій у Git.
7. Не видаляє нічого; лише готує manifest-категорії для наступного approval.

Наприкінці запусти existing offline test suite з active tree і повідом:
- exact commit;
- test result;
- optional tests, що були skipped;
- список створених/змінених файлів;
- чіткий наступний DoD.
```

---

## 28. Очікуваний результат після впровадження

Після завершення цього плану новий розробник або агент повинен мати змогу:

1. Відкрити один canonical repository без пошуку «яка копія свіжа».
2. Побачити, який game build підтримано і чому.
3. Знайти 20 найімовірніших функцій за string/import/xref query.
4. Відкрити 100-рядкову note замість багатомегабайтного disassembly dump.
5. Зрозуміти, який patch packet пояснює кожен nontrivial fix.
6. Відтворити offline tests і релевантний clone scenario.
7. Відрізнити verified capability від unverified claim.
8. Додати новий фікс без змішування його з cleanup або історичними logs.
9. Архівувати зайве без втрати provenance.
10. Відкотити невдалу зміну одним revert commit або feature/config gate.

Якщо хоча б один із цих пунктів неможливо виконати, вважай роботу з
організації незавершеною і знайди найменший missing artifact.

---

## 29. Фінальна вимога до тону та якості роботи

Пиши коротко там, де відомий факт.

Пиши детально там, де рішення залежить від ризику.

Будь точним у шляхах, hashes, addresses, commit IDs і test status.

Будь чесним у невідомому.

Надавай перевагу native game mechanisms, мінімальним patches і fail-closed
поведінці.

Завжди обирай доказовість і відтворюваність замість швидкої, але непрозорої
зміни.
