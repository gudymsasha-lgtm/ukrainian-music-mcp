# ukrainian-music-mcp v2 (0.2.0) — план реалізації

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Кеш на диску, короткий режим дискографії, вибір виконавця через elicitation і повідомлення про прогрес — без поломок для клієнтів, які цього не вміють.

**Architecture:** Ядро отримує два необов'язкові «гачки» — `ChooseArtist` (вибір серед кандидатів) і `ReportProgress` (прогрес) — і нічого не знає про MCP. Адаптер `lib/src/mcp` будує ці гачки з `RequestHandlerExtra` (`clientCapabilities`, `sendProgress`) і `McpServer.elicitInput`. `DiskCache` — другий рівень під кешем у пам'яті в `HttpGateway`.

**Tech Stack:** Dart ≥3.4, `mcp_dart` ^2.4.4 (`elicitInput`, `ElicitRequest.form`, `ElicitResult`, `RequestHandlerExtra.sendProgress`), `http`, `test`.

**Spec:** `docs/superpowers/specs/2026-12-19-ukr-music-mcp-v2-design.md`

## Global Constraints

- Без нових залежностей у `pubspec.yaml`.
- Версія `0.2.0` у `pubspec.yaml`, `kServerVersion`, `kUserAgent`.
- Кеш на диску: TTL **7 днів**; у пам'яті 24 год (без змін).
- Папка кешу: Windows `%LOCALAPPDATA%\ukrainian-music-mcp\cache`; інакше `$XDG_CACHE_HOME/ukrainian-music-mcp` або `~/.cache/ukrainian-music-mcp`; `UKR_MUSIC_MCP_CACHE_DIR` перекриває; `UKR_MUSIC_MCP_NO_DISK_CACHE=1` вимикає.
- Ім'я файлу кешу: FNV-1a 64 від `uri.toString()` (UTF-8), 16 hex-символів + `.json`; вміст `{"url","fetched_at","body"}`.
- Elicitation: до 5 кандидатів + «None of these»; очікування **2 хвилини**; у 4 інструментах з `artist`.
- Короткий режим: `detail` = `"summary"` (за замовчуванням) | `"full"`; у summary перші **30** українських пісень і `hint`.
- Тести без мережі; кеш у тестах — у `Directory.systemTemp.createTempSync()`, видаляється в `tearDown`.
- Будь-яка помилка диска, прогресу чи elicitation **не ламає** відповідь інструмента.

## Review Focus

1. **Папка кешу недоступна для запису** (немає прав, це файл, диск заповнений) → запит працює без кешу, у stderr лог. Тест у Task 1 (`write to an unwritable location does not throw`) і Task 2 (`gateway works when disk cache fails`).
2. **Пошкоджений або чужий файл кешу** (обрізаний JSON, інший `url` при колізії) → промах, пошкоджений файл видалено. Тести в Task 1.
3. **Клієнт оголосив elicitation, але не відповідає або падає** → через 2 хв (або одразу при помилці) відповідь `ambiguous`, як у v1. Тест у Task 5 (`chooser falls back to NoAnswer on error`).
4. **Людина вибрала «None of these», нічого не вибрала або повернула невідомий ID** → `not_found` або `ambiguous` без падіння. Тести в Task 4 і Task 5.
5. **Надсилання прогресу падає** (клієнт відключився) → інструмент усе одно повертає результат. Тест у Task 4 (`progress failures are ignored`).

---

## Структура файлів

```
lib/src/http/disk_cache.dart        NEW  DiskCache, fnv1a64Hex, defaultCacheDirectory
lib/src/http/http_gateway.dart      MOD  другий рівень кешу
lib/src/core/hooks.dart             NEW  ArtistChoice, ChooseArtist, ReportProgress
lib/src/core/music_service.dart     MOD  detail, choose, progress
lib/src/mcp/interaction.dart        NEW  elicitation- і progress-гачки з RequestHandlerExtra
lib/src/mcp/server.dart             MOD  передає гачки й detail
bin/ukrainian_music_mcp.dart        MOD  DiskCache з оточення, prune при старті
```

---

### Task 1: DiskCache

**Files:**
- Create: `lib/src/http/disk_cache.dart`
- Test: `test/http/disk_cache_test.dart`

**Interfaces:**
- Produces:
  - `String fnv1a64Hex(String input)` — 16 hex-символів у нижньому регістрі. Сталі: offset `0xcbf29ce484222325`, prime `0x100000001b3`; у Dart offset задається як `-3750763034362895579` (те саме значення у доповняльному коді), результат — `.toUnsigned(64).toRadixString(16).padLeft(16, '0')`.
  - `class DiskCache { DiskCache(Directory dir, {Duration ttl = const Duration(days: 7), DateTime Function()? now}); Future<Object?> read(Uri uri); Future<void> write(Uri uri, Object? body); Future<int> prune(); static String fileNameFor(Uri uri); }`
    - `read`: немає файлу / прострочений / `url` не збігається → `null`; не JSON → видалити файл і `null`; помилки IO → `null` + `log`.
    - `write`: створює папку за потреби; пише в `<name>.tmp`, потім `rename`; будь-яка помилка → `log`, не кидає.
    - `prune`: видаляє `*.json`, у яких `fetched_at` старший за TTL або які не читаються; повертає кількість видалених; помилки → `log`, повертає скільки встиг.
  - `Directory? defaultCacheDirectory(Map<String, String> env, {required bool isWindows})` — за правилами з Global Constraints; `null`, якщо `UKR_MUSIC_MCP_NO_DISK_CACHE == '1'` або не вдалося визначити домашню папку (`USERPROFILE`/`HOME`).

- [ ] **Step 1: Тести (падають)**

```dart
test('fnv1a64Hex matches reference vectors', ...);       // '' → 'cbf29ce484222325', 'a' → 'af63dc4c8601ec8c'
test('fileNameFor is stable and ends with .json', ...);   // ту саму Uri двічі → однакове ім'я, довжина 21
test('write then read returns the body', ...);
test('read returns null after TTL', ...);                 // now зсунуто на 8 днів
test('read returns null when stored url differs', ...);   // файл з іменем від uri A, але url B
test('corrupt file is a miss and gets deleted', ...);     // пишемо '{"url":' → read == null, файлу немає
test('write to an unwritable location does not throw', ...); // dir = шлях до існуючого ФАЙЛУ
test('prune deletes expired and unreadable files only', ...); // 1 свіжий, 1 старий, 1 сміття → 2 видалено, свіжий лишився
test('defaultCacheDirectory follows env rules', ...);     // LOCALAPPDATA на Windows; XDG_CACHE_HOME; HOME/.cache; override; NO_DISK_CACHE=1 → null
```

- [ ] **Step 2:** `dart test test/http/disk_cache_test.dart` → FAIL
- [ ] **Step 3:** Реалізувати.
- [ ] **Step 4:** Той самий запуск → PASS
- [ ] **Step 5: Commit** — `feat: disk cache with FNV file names, TTL and pruning`

---

### Task 2: Кеш на диску в HttpGateway і в запуску сервера

**Files:**
- Modify: `lib/src/http/http_gateway.dart`, `bin/ukrainian_music_mcp.dart`
- Test: `test/http/http_gateway_test.dart`

**Interfaces:**
- Consumes: `DiskCache.read/write/prune`, `defaultCacheDirectory`.
- Produces: новий параметр `HttpGateway({..., DiskCache? diskCache})`. Порядок у `_fetch`: пам'ять → диск (влучання кладеться в пам'ять) → мережа → запис у пам'ять і на диск.
- `bin`: `final dir = defaultCacheDirectory(Platform.environment, isWindows: Platform.isWindows);` → `DiskCache(dir)` або `null`; `unawaited(cache.prune())` після старту; у stderr рядок `disk cache: <path>` або `disk cache: off`.

- [ ] **Step 1: Тести (падають)**

```dart
test('disk hit avoids the network', ...);                 // DiskCache з записом → MockClient викликано 0 разів
test('network result is written to disk', ...);          // після getJson файл fileNameFor(uri) існує
test('second gateway on same dir reads from disk', ...);  // "перезапуск": новий HttpGateway, той самий dir → 0 мережевих
test('gateway works when disk cache fails', ...);        // dir = шлях до файлу → результат з мережі, без винятку
```

- [ ] **Step 2:** `dart test test/http` → FAIL
- [ ] **Step 3:** Реалізувати.
- [ ] **Step 4:** `dart test` → PASS
- [ ] **Step 5: Commit** — `feat: use disk cache below the memory cache`

---

### Task 3: Короткий режим дискографії

**Files:**
- Modify: `lib/src/core/music_service.dart`, `lib/src/mcp/server.dart`
- Test: `test/core/music_service_language_test.dart`

**Interfaces:**
- Produces: `MusicService.ukrainianDiscography(String nameOrMbid, {int maxReleases = maxReleasesDefault, String detail = 'summary'})`.
  - `detail == 'full'` → відповідь v1.
  - інакше (`summary`, також невідоме значення): `{'status','artist' (summary),'counts': {'ukrainian','other','unknown'},'ukrainian': [перші 30 {'title','versions'}],'releases_scanned','truncated','hint','sources'}`.
  - `hint` (точний текст): `'Showing $shown of $total Ukrainian songs. Call again with detail: "full" for every song with its language verdict.'`; якщо `$total == 0` → `'No Ukrainian-language songs found. Call again with detail: "full" to see all songs.'`
- `server.dart`: інструмент `get_ukrainian_discography` отримує аргумент `detail` — `JsonSchema.string` з описом `'summary (default): counts and the first 30 Ukrainian songs; full: every song with its language verdict.'`; передається в метод.

- [ ] **Step 1: Тести (падають)**

```dart
test('summary is the default and lists at most 30 Ukrainian titles', ...); // 40 укр. пісень → 30, counts.ukrainian == 40
test('summary hint names shown and total counts', ...);   // 'Showing 30 of 40 Ukrainian songs. ...'
test('summary items have only title and versions', ...);
test('summary hint when there are no Ukrainian songs', ...);
test('detail full returns the v1 shape', ...);            // ключі 'ukrainian','other','unknown' — списки з verdict
```
Існуючі тести дискографії оновити: передавати `detail: 'full'`, де вони перевіряють списки `other`/`unknown`.

- [ ] **Step 2:** `dart test test/core` → FAIL
- [ ] **Step 3:** Реалізувати.
- [ ] **Step 4:** `dart test` → PASS
- [ ] **Step 5: Commit** — `feat: summary mode for discography`

---

### Task 4: Гачки вибору й прогресу в ядрі

**Files:**
- Create: `lib/src/core/hooks.dart`
- Modify: `lib/src/core/music_service.dart`
- Test: `test/core/music_service_hooks_test.dart`

**Interfaces:**
- Produces (`hooks.dart`):
  - `sealed class ArtistChoice {}` з `Chosen(String mbid)`, `NoneOfThese()`, `NoAnswer()`.
  - `typedef ChooseArtist = Future<ArtistChoice> Function(List<Artist> candidates);`
  - `typedef ReportProgress = Future<void> Function(double progress, double total, String message);`
- `MusicService`: чотири методи з `artist` (`artistProfile`, `similarUkrainianArtists`, `ukrainianAlternative`, `ukrainianDiscography`) отримують `{ChooseArtist? choose, ReportProgress? progress}`. `artistProfile` — лише `choose`.
- Приватний `_resolve(String input, ChooseArtist? choose)`: `Ambiguous` + `choose != null` → `Chosen(mbid)` з MBID серед кандидатів → `Found(await mb.getArtist(mbid))`; `Chosen` з чужим MBID → як `NoAnswer`; `NoneOfThese` → `NotFound`; `NoAnswer` або виняток з `choose` → початковий `Ambiguous`.
- Приватний `_report(ReportProgress? p, double progress, double total, String message)` — викликає `p`, ловить і логує будь-який виняток.
- Прогрес: дискографія — після кожної сторінки `(scanned, min(total, maxReleases), 'Scanned $scanned of ${min(total, maxReleases)} releases')`; схожі/альтернатива — `1/4 'Found <name>'`, `2/4 'Asked ListenBrainz'`, `3/4 'Checked candidates'`, `4/4 'Searched by genre'`.

- [ ] **Step 1: Тести (падають)**

```dart
test('choose picks one of the candidates', ...);         // Ambiguous [s1,s2], choose → Chosen('s2') → profile s2
test('NoneOfThese gives not_found', ...);
test('NoAnswer keeps the ambiguous answer', ...);
test('unknown mbid from choose keeps the ambiguous answer', ...);
test('choose throwing keeps the ambiguous answer', ...);
test('choose is not called when the name is unambiguous', ...);
test('discography reports progress per page', ...);       // total 150, сторінки по 100 → (100,150), (150,150)
test('similar reports four stages', ...);                 // progress 1..4, total 4
test('progress failures are ignored', ...);               // progress кидає → status ok
```

- [ ] **Step 2:** `dart test test/core` → FAIL
- [ ] **Step 3:** Реалізувати.
- [ ] **Step 4:** `dart test` → PASS
- [ ] **Step 5: Commit** — `feat: artist choice and progress hooks in the core`

---

### Task 5: Elicitation і прогрес у MCP-адаптері

**Files:**
- Create: `lib/src/mcp/interaction.dart`
- Modify: `lib/src/mcp/server.dart`
- Test: `test/mcp/interaction_test.dart`

**Interfaces:**
- Consumes: `ArtistChoice`, `ChooseArtist`, `ReportProgress`, `Artist.toSummaryJson`.
- Produces (`interaction.dart`):
  - `const kNoneOfThese = 'none';` `const kElicitTimeout = Duration(minutes: 2);`
  - `String candidateLabel(Artist a)` — `'Name — disambiguation, country, begin-year'`, порожні частини пропускаються (напр. `'Sonce — Kyiv band, UA, 2005'`, `'Sonce'`).
  - `ElicitRequest artistElicitRequest(String query, List<Artist> candidates)` — `ElicitRequest.form(message: 'Several artists match "$query". Which one did you mean?', requestedSchema: …)`; одне обов'язкове поле `artist`: рядок-перелік зі значеннями MBID кандидатів (до 5) + `kNoneOfThese`, з підписами `candidateLabel` / `'None of these'`. Конструкцію схеми взяти з `ElicitationInputSchema` у `mcp_dart` (одновибірний перелік із назвами).
  - `ArtistChoice choiceFromElicitResult(ElicitResult r)` — `accepted` і `content['artist']` == `kNoneOfThese` → `NoneOfThese`; `accepted` і рядок → `Chosen`; інакше → `NoAnswer`.
  - `ChooseArtist? chooserFor(RequestHandlerExtra extra, String query, Future<ElicitResult> Function(ElicitRequest) elicit)` — `null`, якщо `extra.clientCapabilities?.elicitation == null`; інакше функція, яка викликає `elicit(artistElicitRequest(...))` з тайм-аутом `kElicitTimeout` і будь-який виняток чи тайм-аут перетворює на `NoAnswer`.
  - `ReportProgress? progressFor(RequestHandlerExtra extra)` — `null`, якщо в `extra.meta` немає `progressToken`; інакше `(p, t, m) => extra.sendProgress(p, total: t, message: m)`.
- `server.dart`: у колбеках 4 інструментів передавати `choose: chooserFor(extra, artist, (req) => server.elicitInput(req, const RequestOptions(timeout: kElicitTimeout)))` і `progress: progressFor(extra)`.

- [ ] **Step 1: Тести (падають)**

```dart
test('candidateLabel joins non-empty parts', ...);
test('artistElicitRequest offers candidate ids and none', ...);   // через toJson(): message містить "Sonce", перелік == ['s1','s2','none']
test('choiceFromElicitResult maps accept, none, decline, cancel', ...);
test('chooserFor is null when the client has no elicitation', ...);
test('chooser falls back to NoAnswer on error', ...);             // elicit кидає → NoAnswer
test('chooser falls back to NoAnswer on timeout', ...);           // elicit ніколи не завершується; тайм-аут у тесті через параметр або fakeAsync
test('progressFor is null without progressToken', ...);
```
Для `RequestHandlerExtra` у тестах — конструктор з `signal`, `requestId`, `meta`, заглушками `sendNotification`/`sendRequest`; можливості клієнта — так, як їх читає `clientCapabilities` у `mcp_dart` (звірити з джерелом пакета).

- [ ] **Step 2:** `dart test test/mcp` → FAIL
- [ ] **Step 3:** Реалізувати.
- [ ] **Step 4:** `dart test` → PASS (включно з наявним stdio e2e)
- [ ] **Step 5: Commit** — `feat: ask the user to pick an artist (elicitation) and report progress`

---

### Task 6: Версія 0.2.0, README і жива перевірка

**Files:**
- Modify: `pubspec.yaml`, `lib/src/http/http_gateway.dart` (`kUserAgent`), `lib/src/mcp/server.dart` (`kServerVersion`), `README.md`, `docs/live-check.md`

- [ ] **Step 1:** Версія `0.2.0` у трьох місцях.
- [ ] **Step 2: README.** Нові розділи: *Picks the right artist* (elicitation, фолбек), *Progress*, *Disk cache* (шлях, TTL 7 днів, змінні `UKR_MUSIC_MCP_CACHE_DIR` / `UKR_MUSIC_MCP_NO_DISK_CACHE`), аргумент `detail`. Roadmap: прибрати sampling з поясненням «deprecated in MCP 2026-07-28».
- [ ] **Step 3:** `dart format --output=none --set-exit-if-changed .`, `dart analyze --fatal-infos`, `dart test` → чисто.
- [ ] **Step 4: Commit** — `chore: release 0.2.0`; `git push`.
- [ ] **Step 5: Жива перевірка** (автор перекомпілює `.exe` і перезапускає Claude Desktop; Claude викликає інструменти): дискографія Тіни Кароль у summary (< 5 КБ, `hint`) і `full`; повторний виклик після перезапуску — швидко (кеш на диску, у stderr `disk cache: …`); «Сонце» або інше неоднозначне ім'я → форма вибору, якщо клієнт її підтримує, інакше `ambiguous`. Дописати результати в `docs/live-check.md` (розділ v2).
