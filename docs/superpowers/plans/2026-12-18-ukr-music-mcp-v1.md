# ukrainian-music-mcp v1 — план реалізації

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Локальний (stdio) MCP-сервер на Dart з 6 інструментами про українську музику, ресурсами, сценаріями й автодоповненням, з тестами, CI і README англійською.

**Architecture:** Ядро (`lib/src/core`, `lib/src/sources`) не знає про MCP: це звичайні Dart-класи, що повертають `Map<String, Object?>`. Тонкий адаптер (`lib/src/mcp`) реєструє їх у `mcp_dart`, вхід `bin/` підключає stdio. Онлайн-вхід (HTTP) — у v2, ядро для нього не змінюється.

**Tech Stack:** Dart SDK (>=3.4), `mcp_dart` ^2.4.4, `http` ^1.2.0, `test`, `lints`; GitHub Actions; API MusicBrainz, ListenBrainz Labs, Wikidata, українська Вікіпедія.

**Spec:** `docs/superpowers/specs/2026-12-18-ukr-music-mcp-design.md`

## Global Constraints

- Корінь проєкту: `C:\cloud_code\ukrainian-music-mcp`; пакет Dart — `ukr_music_mcp`; версія `0.1.0`; ліцензія MIT.
- Репозиторій: `github.com/gudymsasha-lgtm/ukrainian-music-mcp`.
- MusicBrainz: не частіше 1 запиту/с (мінімальний інтервал 1100 мс на хост `musicbrainz.org`), заголовок `User-Agent: ukrainian-music-mcp/0.1.0 ( https://github.com/gudymsasha-lgtm/ukrainian-music-mcp )` на кожному запиті до будь-якого хоста.
- Кожна відповідь інструмента містить ключ `sources`: список `{name, url, license}`; Вікіпедія — `CC BY-SA 4.0`, MusicBrainz/ListenBrainz/Wikidata — `CC0`.
- Мова визначається як `ukrainian` / `russian` / `other` / `unknown`. За сумнівів — `unknown`, ніколи не вгадувати `ukrainian`.
- Українець = `country == "UA"` або область/місце початку діяльності всередині України (див. Task 3).
- Описи інструментів, сценаріїв і README — англійською.
- stdout належить протоколу MCP: будь-які логи — лише в stderr.
- Кеш — у пам'яті, TTL 24 год. Тести не ходять у мережу (лише `MockClient` і фікстури).
- Розробка на Windows 11; команди нижче однакові для PowerShell і bash.

## Review Focus

1. **Лог у stdout ламає з'єднання з клієнтом.** Очікування: жоден рядок у stdout, крім JSON-RPC. Тест у Task 7 (`every stdout line is JSON`).
2. **MusicBrainz відповідає 503/429 або мережі немає.** Очікування: одна повторна спроба, потім зрозуміла помилка інструмента (`isError: true`), сервер живий. Тести в Task 1 (retry) і Task 7 (`runTool maps UpstreamException`).
3. **ListenBrainz Labs недоступний або повертає порожньо.** Очікування: схожі виконавці все одно знаходяться через жанрові теги. Тест у Task 5 (`falls back to tags when labs fails`).
4. **Назва латиницею, змішані алфавіти або порожня назва.** Очікування: `unknown`, а не `ukrainian`. Тести в Task 3.
5. **Виконавець із сотнями релізів.** Очікування: обробка обмежена 200 релізами, у відповіді `truncated: true`, без зависання. Тест у Task 6 (`caps releases and flags truncated`).

---

## Структура файлів

```
pubspec.yaml, analysis_options.yaml, LICENSE, README.md, .gitignore
.github/workflows/ci.yml
bin/ukrainian_music_mcp.dart            вхід stdio
lib/ukr_music_mcp.dart                  експорт публічного API
lib/src/log.dart                        log() → stderr
lib/src/http/http_gateway.dart          ліміт частоти, User-Agent, кеш, повтор, UpstreamException
lib/src/models/models.dart              Artist, AreaRef, Area, ReleasePage, ReleaseTracks, TrackRef, Recording, Source
lib/src/sources/musicbrainz_client.dart
lib/src/sources/listenbrainz_client.dart
lib/src/sources/wikipedia_client.dart
lib/src/core/ukrainian_check.dart
lib/src/core/language_detector.dart
lib/src/core/artist_resolver.dart
lib/src/core/music_service.dart         6 функцій-інструментів
lib/src/data/genres.dart, lib/src/data/regions.dart
lib/src/mcp/server.dart                 buildServer(), runTool()
lib/src/mcp/prompts.dart, lib/src/mcp/resources.dart
test/... дзеркально до lib/src; test/fixtures/*.json
```

---

### Task 1: Каркас проєкту і HTTP-шлюз

**Files:**
- Create: `pubspec.yaml`, `analysis_options.yaml`, `.gitignore`, `LICENSE`, `.github/workflows/ci.yml`, `lib/ukr_music_mcp.dart`, `lib/src/log.dart`, `lib/src/http/http_gateway.dart`
- Test: `test/http/http_gateway_test.dart`

**Interfaces:**
- Produces:
  - `void log(String message)` — пише в `stderr`.
  - `class UpstreamException implements Exception { final String service; final int? statusCode; final String message; }`
  - `class HttpGateway { HttpGateway({http.Client? inner, Map<String, Duration> minIntervalByHost = const {'musicbrainz.org': Duration(milliseconds: 1100)}, Duration cacheTtl = const Duration(hours: 24), Duration retryDelay = const Duration(seconds: 2), String userAgent = kUserAgent, DateTime Function() now = DateTime.now}); Future<Map<String, dynamic>> getJson(Uri uri, {required String service}); }`
  - `const kUserAgent = 'ukrainian-music-mcp/0.1.0 ( https://github.com/gudymsasha-lgtm/ukrainian-music-mcp )';`

- [ ] **Step 1: Ініціалізувати проєкт і git**

  `git init` у `C:\cloud_code\ukrainian-music-mcp` (специфікація й план уже лежать у `docs/`). `pubspec.yaml`: `name: ukr_music_mcp`, `version: 0.1.0`, `environment: sdk: '>=3.4.0 <4.0.0'`, залежності `mcp_dart: ^2.4.4`, `http: ^1.2.0`; dev — `test`, `lints`; `executables: ukrainian-music-mcp: ukrainian_music_mcp`. `analysis_options.yaml` включає `package:lints/recommended.yaml`. `.gitignore`: `.dart_tool/`, `build/`, `pubspec.lock` не ігнорувати (це застосунок). `LICENSE`: MIT, `2026 gudymsasha-lgtm`.
  CI `.github/workflows/ci.yml`: на `push` і `pull_request`, `ubuntu-latest`, `dart-lang/setup-dart@v1` (stable), кроки: `dart pub get`, `dart format --output=none --set-exit-if-changed .`, `dart analyze --fatal-infos`, `dart test`.
  Run: `dart pub get` → Expected: `Got dependencies!`

- [ ] **Step 2: Написати тести шлюзу (падають)**

```dart
test('sends User-Agent on every request', ...);          // MockClient фіксує request.headers['user-agent'] == kUserAgent
test('spaces musicbrainz.org requests by >= 1100 ms', ...); // 2 різні URI; другий запит не раніше ніж через 1100 мс (Stopwatch)
test('does not throttle other hosts', ...);              // 2 запити до labs.api.listenbrainz.org < 300 мс разом
test('serves repeated URI from cache within TTL', ...);  // MockClient викликаний 1 раз на 2 getJson
test('refetches after TTL', ...);                        // now() зсунуто на 25 год → 2 виклики
test('retries once on 503 then succeeds', ...);          // відповіді 503, 200 → результат з 200; retryDelay: Duration.zero
test('throws UpstreamException after second 503', ...);  // statusCode == 503, service == 'musicbrainz'
test('throws UpstreamException on network error', ...);  // MockClient кидає ClientException → statusCode == null
```

- [ ] **Step 3: Запустити** — `dart test test/http` → FAIL (класу немає).

- [ ] **Step 4: Реалізувати `HttpGateway`, `UpstreamException`, `log`.** Затримка — через `Future.delayed` до моменту `lastRequestAt[host] + minInterval`; кеш — `Map<Uri, (DateTime, Map)>`; повтор лише для 503 і 429; відповідь не-2xx інакше → `UpstreamException`.

- [ ] **Step 5: Запустити** — `dart test test/http` → PASS; `dart analyze` → `No issues found!`

- [ ] **Step 6: Commit** — `git add -A && git commit -m "chore: project skeleton, CI, rate-limited cached HTTP gateway"`

---

### Task 2: Моделі і клієнт MusicBrainz

**Files:**
- Create: `lib/src/models/models.dart`, `lib/src/sources/musicbrainz_client.dart`
- Test: `test/sources/musicbrainz_client_test.dart`, `test/fixtures/mb_*.json` (вручну за документацією MusicBrainz WS/2 JSON; мінімальні, але справжньої форми)

**Interfaces:**
- Consumes: `HttpGateway.getJson`.
- Produces (усі моделі з `fromJson` і `Map<String, Object?> toJson()`):
  - `class AreaRef { String mbid; String name; List<String> iso31662Codes; }`
  - `class Area { String mbid; String name; String? type; List<String> iso31661Codes; List<String> iso31662Codes; AreaRef? partOf; }` — `partOf` з відношення `part of`, `direction: backward`.
  - `class Artist { String mbid; String name; String? type; String? country; AreaRef? area; AreaRef? beginArea; String? begin; String? end; bool ended; List<String> tags; String? disambiguation; String? wikidataId; int score; }` — `tags` відсортовані за `count` спадно; `wikidataId` з url-rels типу `wikidata` (останній сегмент URL); `score` з пошуку (0 для lookup).
  - `class TrackRef { String recordingMbid; String title; }`, `class ReleaseTracks { String releaseMbid; String title; String? date; String? language; List<TrackRef> tracks; }` — `language` з `text-representation.language`.
  - `class ReleasePage { int total; List<ReleaseTracks> releases; }`
  - `class Recording { String mbid; String title; List<String> releaseLanguages; }`
  - `class Source { String name; String url; String license; }` + константи `kMusicBrainzSource`, `kListenBrainzSource`, `kWikidataSource`.
  - `class MusicBrainzClient { MusicBrainzClient(HttpGateway gw); Future<List<Artist>> searchArtists(String luceneQuery, {int limit = 25}); Future<Artist> getArtist(String mbid); Future<Area> getArea(String mbid); Future<ReleasePage> browseReleases(String artistMbid, {int offset = 0, int limit = 100}); Future<Recording> getRecording(String mbid); }`
  - База `https://musicbrainz.org/ws/2/`, завжди `fmt=json`. `getArtist`: `inc=tags+url-rels`. `getArea`: `inc=area-rels`. `browseReleases`: `release?artist=..&inc=recordings&limit=..&offset=..`. `getRecording`: `inc=releases`, а мову релізів бере з `releases[].text-representation.language`.

- [ ] **Step 1: Тести (падають)**

```dart
test('searchArtists builds query and parses score, country, areas, tags', ...); // uri.path == '/ws/2/artist', query == 'country:UA AND tag:"rock"', fmt=json
test('getArtist extracts wikidataId from url-rels', ...);   // 'Q1234567'
test('getArea parses iso codes and part-of parent', ...);
test('browseReleases parses language and tracks', ...);      // language == 'ukr'
test('getRecording collects release languages, skipping nulls', ...);
```

- [ ] **Step 2:** `dart test test/sources/musicbrainz_client_test.dart` → FAIL
- [ ] **Step 3:** Реалізувати моделі й клієнт.
- [ ] **Step 4:** Той самий запуск → PASS
- [ ] **Step 5: Commit** — `feat: MusicBrainz client and models`

---

### Task 3: «Чи українець?» і визначення мови

**Files:**
- Create: `lib/src/core/ukrainian_check.dart`, `lib/src/core/language_detector.dart`
- Test: `test/core/ukrainian_check_test.dart`, `test/core/language_detector_test.dart`

**Interfaces:**
- Consumes: `MusicBrainzClient.getArea`, `Artist`, `Area`.
- Produces:
  - `class UkrainianCheck { UkrainianCheck(MusicBrainzClient mb); Future<bool> isUkrainian(Artist a); }`
  - `enum SongLanguage { ukrainian, russian, other, unknown }`, `enum Confidence { high, medium }`
  - `class LanguageVerdict { SongLanguage language; Confidence? confidence; String basis; /* 'musicbrainz' | 'letters' | 'none' */ Map<String, Object?> toJson(); }`
  - `LanguageVerdict detectLanguage(String title, {String? mbLanguage})`
  - `LanguageVerdict detectFromReleases(String title, List<String> releaseLanguages)`

**Правила `isUkrainian`** (по черзі, перше спрацювання — `true`): `country == 'UA'`; будь-який код `iso31662Codes` в `area` або `beginArea` починається з `UA-`; інакше йдемо вгору по `partOf` від `area` і від `beginArea` (до 4 рівнів, `getArea` кешується у власному `Map` класу), доки `iso31661Codes` не міститиме `UA`. Нічого не знайдено → `false`.

**Правила мови:**
- `mbLanguage`: `ukr` → ukrainian/high; `rus` → russian/high; будь-який інший код, крім `mul`, `zxx`, `null` → other/high (`basis: 'musicbrainz'`).
- Інакше за літерами (title у нижньому регістрі): українські маркери `і ї є ґ`, російські `ы э ё ъ`, білоруська `ў`. Лише українські → ukrainian/medium; лише російські → russian/medium; є `ў` → other/medium; обидва набори або жодного (зокрема латиниця, цифри, порожньо) → unknown, `confidence: null`, `basis: 'none'`.
- `detectFromReleases`: беремо мову, що трапляється найчастіше серед не-null; нічия або порожньо → `detectLanguage(title)`.

- [ ] **Step 1: Тести (падають)**

```dart
// ukrainian_check_test.dart (fake MusicBrainzClient або MockClient + фікстури area)
test('country UA is Ukrainian', ...);
test('area with UA- iso-3166-2 code is Ukrainian', ...);
test('city area resolves via part-of chain to UA', ...);  // Lviv → Lviv Oblast → Ukraine
test('Polish city is not Ukrainian', ...);
test('area lookups are cached', ...);                     // 2 виклики isUkrainian → getArea по 1 разу на area

// language_detector_test.dart
test('mb ukr → ukrainian high', ...);
test('mb rus → russian high', ...);
test('mb eng → other high', ...);
test('mb mul falls back to letters', ...);
test('"Їжачок" → ukrainian medium', ...);
test('"Ёлка" → russian medium', ...);
test('"Обійми" → ukrainian medium', ...);
test('"Кохання" (no marker letters) → unknown', ...);
test('Latin "Stefania" → unknown', ...);
test('mixed "Їжак ы" → unknown', ...);
test('empty title → unknown', ...);
test('majority of release languages wins', ...);          // ['ukr','ukr','rus'] → ukrainian high
test('tie in release languages falls back to letters', ...);
```

- [ ] **Step 2:** `dart test test/core` → FAIL
- [ ] **Step 3:** Реалізувати.
- [ ] **Step 4:** `dart test test/core` → PASS
- [ ] **Step 5: Commit** — `feat: Ukrainian artist check and song language detection`

---

### Task 4: Пошук виконавця, профіль, Вікіпедія

**Files:**
- Create: `lib/src/sources/wikipedia_client.dart`, `lib/src/core/artist_resolver.dart`, `lib/src/core/music_service.dart` (перші дві функції)
- Test: `test/sources/wikipedia_client_test.dart`, `test/core/artist_resolver_test.dart`, `test/core/music_service_search_profile_test.dart`

**Interfaces:**
- Consumes: `MusicBrainzClient`, `UkrainianCheck`, `HttpGateway`.
- Produces:
  - `class WikiSummary { String title; String extract; String url; }`
  - `class WikipediaClient { WikipediaClient(HttpGateway gw); Future<WikiSummary?> ukSummary(String wikidataId); }` — `https://www.wikidata.org/wiki/Special:EntityData/{Q}.json` → `sitelinks.ukwiki.title` → `https://uk.wikipedia.org/api/rest_v1/page/summary/{title}` (`extract`, `content_urls.desktop.page`). Немає `ukwiki` або будь-яка помилка → `null`.
  - `sealed class ArtistResolution {}` з `Found(Artist artist)`, `Ambiguous(List<Artist> candidates)`, `NotFound()`.
  - `class ArtistResolver { ArtistResolver(MusicBrainzClient mb); Future<ArtistResolution> resolve(String nameOrMbid); }` — UUID → `getArtist`; інакше `searchArtists('artist:"<name>"', limit: 5)`; 0 результатів → `NotFound`; більше одного з точним (без регістру) збігом імені → `Ambiguous` (до 5); інакше `getArtist` першого.
  - `class MusicService { MusicService({required MusicBrainzClient mb, required ListenBrainzClient lb, required WikipediaClient wiki, UkrainianCheck? check, ArtistResolver? resolver}); final MusicBrainzClient mb; }` з методами:
    - `Future<Map<String, Object?>> searchUkrainianArtists({String? query, String? genre, String? city, int? decade, bool activeOnly = false, int limit = 10})`
    - `Future<Map<String, Object?>> artistProfile(String nameOrMbid)`
  - Відповідь для неоднозначності/відсутності в усіх методах з ім'ям: `{'status': 'ambiguous', 'candidates': [Artist.toJson...], 'sources': [...]}` / `{'status': 'not_found', 'query': ..., 'sources': [...]}`; успіх — `'status': 'ok'`.

**Запит пошуку:** частини через ` AND `: без `city` — `country:UA`; з `city` — `(area:"<city>" OR beginarea:"<city>")`, а результати потім фільтруються `isUkrainian`; `query` → `artist:"<q>"`; `genre` → `tag:"<genre>"`; `decade` (напр. 1990) → `begin:[1990 TO 1999]`; `activeOnly` → `ended:false`. Лапки в аргументах екрануються (`\"`). Результат: `{'status':'ok','artists':[...до limit],'sources':[kMusicBrainzSource]}`.

**Профіль:** `{'status':'ok','artist': Artist.toJson, 'is_ukrainian': bool, 'wikipedia': {title, extract, url} | null, 'sources': [MusicBrainz, + Wikidata і Вікіпедія (CC BY-SA 4.0, url статті), якщо знайдено]}`.

- [ ] **Step 1: Тести (падають)**

```dart
test('ukSummary follows ukwiki sitelink', ...);
test('ukSummary returns null when no ukwiki', ...);
test('resolve UUID uses getArtist', ...);
test('resolve returns Ambiguous for two exact-name matches', ...);
test('resolve returns NotFound for zero hits', ...);
test('search without city uses country:UA and genre/decade/active parts', ...); // точний рядок Lucene
test('search with city filters out non-Ukrainian results', ...);
test('search escapes quotes in query', ...);
test('profile includes wikipedia and CC BY-SA source when available', ...);
test('profile of unknown name returns not_found', ...);
```

- [ ] **Step 2:** `dart test` → FAIL
- [ ] **Step 3:** Реалізувати (`ListenBrainzClient` для конструктора — заглушка-інтерфейс з Task 5; у тестах — fake).
- [ ] **Step 4:** `dart test` → PASS
- [ ] **Step 5: Commit** — `feat: artist search, resolver and profile`

---

### Task 5: ListenBrainz, схожі виконавці, українська альтернатива

**Files:**
- Create: `lib/src/sources/listenbrainz_client.dart`
- Modify: `lib/src/core/music_service.dart`
- Test: `test/sources/listenbrainz_client_test.dart`, `test/core/music_service_similar_test.dart`

**Interfaces:**
- Consumes: `HttpGateway`, `ArtistResolver`, `UkrainianCheck`, `MusicBrainzClient.searchArtists/getArtist`.
- Produces:
  - `class SimilarArtist { String mbid; String name; num score; }`
  - `class ListenBrainzClient { ListenBrainzClient(HttpGateway gw); Future<List<SimilarArtist>> similarArtists(String mbid, {int limit = 20}); }` — `GET https://labs.api.listenbrainz.org/similar-artists/json?artist_mbids=<mbid>&algorithm=<kSimilarArtistsAlgorithm>`; **будь-яка** помилка або неочікувана форма → `[]` + `log(...)`. Сам seed у результаті відкидається.
  - `MusicService.similarUkrainianArtists(String nameOrMbid, {int limit = 10})`
  - `MusicService.ukrainianAlternative(String foreignArtist, {int limit = 10})`
  - Спільний приватний `_ukrainianNeighbors(Artist seed, int limit)`: (1) LB-схожі, перші 15 → `getArtist` + `isUkrainian`, `basis: 'listenbrainz'`; (2) якщо менше `limit` — `searchArtists('country:UA AND tag:("t1" OR "t2" OR "t3")')` за трьома першими тегами seed, `basis: 'tags'`; без seed, без дублів, до `limit`. У seed немає тегів і LB порожній → порожній список з `'note': 'not enough data for this artist'`.
  - Відповідь: `{'status':'ok','seed': Artist.toJson,'artists':[{...Artist.toJson,'basis':...}],'sources':[MusicBrainz, + ListenBrainz якщо використано]}`; неоднозначність/відсутність — як у Task 4.

- [ ] **Step 1: Перевірити значення `kSimilarArtistsAlgorithm`.** Відкрити `https://labs.api.listenbrainz.org/similar-artists` у браузері (там є форма з поточним списком алгоритмів) і взяти рекомендований `session_based_...`. Записати константою в `listenbrainz_client.dart`. Якщо сторінка недоступна, лишити `session_based_days_9000_session_300_contribution_5_threshold_15_limit_50_skip_30` (з документації спільноти) — збій однаково закривається запасним шляхом.

- [ ] **Step 2: Тести (падають)**

```dart
test('similarArtists parses response and drops seed', ...);
test('similarArtists returns [] on HTTP error', ...);
test('similarArtists returns [] on unexpected JSON shape', ...);
test('neighbors keep only Ukrainian LB candidates with basis listenbrainz', ...);
test('falls back to tags when labs fails', ...);          // LB → [], tag search → basis 'tags'
test('alternative for foreign artist returns Ukrainian artists only', ...);
test('neighbors exclude seed and duplicates', ...);
test('no tags and no LB data returns note', ...);
```

- [ ] **Step 3:** `dart test` → FAIL
- [ ] **Step 4:** Реалізувати.
- [ ] **Step 5:** `dart test` → PASS
- [ ] **Step 6: Commit** — `feat: similar Ukrainian artists and Ukrainian alternatives`

---

### Task 6: Мова пісні і україномовна дискографія

**Files:**
- Modify: `lib/src/core/music_service.dart`
- Test: `test/core/music_service_language_test.dart`

**Interfaces:**
- Consumes: `MusicBrainzClient.getRecording/browseReleases`, `detectLanguage`, `detectFromReleases`, `ArtistResolver`.
- Produces:
  - `MusicService.detectSongLanguage({required String title, String? recordingMbid})` → `{'status':'ok','title':..,'verdict': LanguageVerdict.toJson,'sources':[...]}`; з `recordingMbid` — `detectFromReleases(title, recording.releaseLanguages)`, без — `detectLanguage(title)` (`sources` тоді `[]`).
  - `MusicService.ukrainianDiscography(String nameOrMbid, {int maxReleases = 200})` → `{'status':'ok','artist':..,'ukrainian':[song],'other':[song],'unknown':[song],'releases_scanned':int,'truncated':bool,'sources':[MusicBrainz]}`, де `song = {'recording_mbid','title','verdict'}`.
  - Алгоритм: сторінки `browseReleases` по 100, доки `offset < total` і `offset < maxReleases`; `truncated = total > maxReleases`. Групуємо треки за `recordingMbid`, збираємо мови релізів, у яких він трапився → `detectFromReleases`. Списки сортовані за назвою.

- [ ] **Step 1: Тести (падають)**

```dart
test('detectSongLanguage without mbid uses letters', ...);
test('detectSongLanguage with mbid uses release languages', ...);
test('discography groups recordings across releases and splits by language', ...);
test('caps releases and flags truncated', ...);           // total = 450 → 2 сторінки, releases_scanned == 200, truncated == true
test('discography of ambiguous name returns candidates', ...);
```

- [ ] **Step 2:** `dart test` → FAIL
- [ ] **Step 3:** Реалізувати.
- [ ] **Step 4:** `dart test` → PASS
- [ ] **Step 5: Commit** — `feat: song language tool and Ukrainian discography`

---

### Task 7: MCP-адаптер, інструменти і вхід stdio

**Files:**
- Create: `lib/src/mcp/server.dart`, `bin/ukrainian_music_mcp.dart`
- Modify: `lib/ukr_music_mcp.dart` (експорт `buildServer`, `MusicService`)
- Test: `test/mcp/run_tool_test.dart`, `test/mcp/stdio_e2e_test.dart`

**Interfaces:**
- Consumes: `MusicService` (6 методів), `UpstreamException`.
- Produces:
  - `Future<CallToolResult> runTool(Future<Map<String, Object?>> Function() body)` — успіх: `structuredContent` = мапа і `TextContent(text: jsonEncode(map))`; `UpstreamException` → `isError: true`, текст `"<service> is unavailable right now (<status|network error>). Please try again in a minute."`; будь-яке інше виключення → `isError: true` з `e.toString()` і `log(stackTrace)`.
  - `McpServer buildServer(MusicService service)` — `McpServer(Implementation(name: 'ukrainian-music-mcp', version: '0.1.0'), options: McpServerOptions(capabilities: ServerCapabilities(tools: ..., resources: ..., prompts: ..., completions: ...)))`. Реєстрація через `server.registerTool(name, description:, inputSchema: JsonSchema.object(...), callback: (args, extra) => runTool(...))`; анотації `readOnlyHint: true, idempotentHint: true, openWorldHint: true` і `outputSchema` (об'єкт з обов'язковим `status` і `sources`) — через відповідні параметри `registerTool` у `mcp_dart` ^2.4.4 (звірити з API reference пакета).
  - `bin/ukrainian_music_mcp.dart`: збирає `HttpGateway` → клієнти → `MusicService` → `buildServer(...).connect(StdioServerTransport())`; жодних `print`.

**Інструменти (назви й аргументи фіксовані):**

| Назва | Аргументи (обов'язкові **жирним**) | Метод |
|---|---|---|
| `search_ukrainian_artists` | `query`, `genre`, `city`, `decade` (int, напр. 1990), `active_only` (bool), `limit` (1–25, за замовч. 10) | `searchUkrainianArtists` |
| `get_artist_profile` | **`artist`** (ім'я або MBID) | `artistProfile` |
| `find_similar_ukrainian_artists` | **`artist`**, `limit` | `similarUkrainianArtists` |
| `detect_song_language` | **`title`**, `recording_mbid` | `detectSongLanguage` |
| `get_ukrainian_discography` | **`artist`** | `ukrainianDiscography` |
| `find_ukrainian_alternative` | **`artist`** (іноземний виконавець), `limit` | `ukrainianAlternative` |

Описи — одним реченням англійською, з поясненням, коли який обирати (напр. для `find_ukrainian_alternative`: «Use when the user names a non-Ukrainian artist and wants Ukrainian artists in a similar style; for a Ukrainian seed use find_similar_ukrainian_artists.»).

- [ ] **Step 1: Тести (падають)**

```dart
// run_tool_test.dart
test('runTool returns structuredContent and JSON text on success', ...);
test('runTool maps UpstreamException to isError with service name', ...);
test('runTool maps unexpected error to isError', ...);

// stdio_e2e_test.dart — Process.start('dart', ['run', 'bin/ukrainian_music_mcp.dart'])
// пише: initialize (protocolVersion '2025-06-18'), notifications/initialized, tools/list
test('tools/list returns exactly the six tools', ...);
test('every stdout line is JSON', ...);                  // jsonDecode кожного рядка не кидає
```

- [ ] **Step 2:** `dart test test/mcp` → FAIL
- [ ] **Step 3:** Реалізувати адаптер і вхід.
- [ ] **Step 4:** `dart test` (усі) → PASS
- [ ] **Step 5: Commit** — `feat: MCP server with six tools over stdio`

---

### Task 8: Ресурси, сценарії, автодоповнення

**Files:**
- Create: `lib/src/data/genres.dart`, `lib/src/data/regions.dart`, `lib/src/mcp/resources.dart`, `lib/src/mcp/prompts.dart`
- Modify: `lib/src/mcp/server.dart` (виклик `registerResources(server, service)` і `registerPrompts(server, service)`)
- Test: `test/mcp/resources_prompts_test.dart`, доповнити `test/mcp/stdio_e2e_test.dart`

**Interfaces:**
- Consumes: `MusicService.artistProfile`, `MusicService.mb.searchArtists`, `McpServer`.
- Produces:
  - `const List<String> kGenres` — теги MusicBrainz: `pop, rock, indie rock, alternative rock, hard rock, punk, metal, folk, folk rock, ethno, electronic, dance, techno, house, hip hop, rap, r&b, soul, jazz, blues, classical, singer-songwriter, chanson, ska, reggae`.
  - `const List<String> kRegions` — 24 області + `Kyiv`, `Sevastopol`, `Autonomous Republic of Crimea` (англійські назви, як у MusicBrainz); `const List<String> kMajorCities` — `Kyiv, Kharkiv, Odesa, Dnipro, Lviv, Zaporizhzhia, Kryvyi Rih, Mykolaiv, Vinnytsia, Poltava, Chernihiv, Cherkasy, Khmelnytskyi, Chernivtsi, Zhytomyr, Sumy, Rivne, Ivano-Frankivsk, Ternopil, Lutsk, Uzhhorod, Kropyvnytskyi, Kherson`.
  - `void registerResources(McpServer server, MusicService service)` — `ukrmusic://genres` (JSON-список `kGenres`), `ukrmusic://regions` (`{regions, cities}`), шаблон `ukrmusic://artist/{mbid}` → `artistProfile(mbid)` як JSON (`mimeType: application/json`).
  - `void registerPrompts(McpServer server, MusicService service)` — 4 сценарії з автодоповненням аргументів (пошук імен — через `service.mb`):
    - `friday_bar_playlist` (`genre`?, `city`?) — «Build a ~3-hour Friday-night bar playlist of Ukrainian songs{ in genre X}{ from artists from city Y}. Use search_ukrainian_artists and get_ukrainian_discography; include only songs whose language is ukrainian. Group by energy: warm-up, peak, wind-down.»
    - `retro_90s_evening` (`genre`?) — «Plan a retro evening of Ukrainian music from the 1990s. Use search_ukrainian_artists with decade 1990, then pick well-known songs and give one line of context per artist.»
    - `compare_artists` (**`artist_a`**, **`artist_b`**) — «Compare these two artists: origin, years active, genres, language of their songs (use get_artist_profile and get_ukrainian_discography for each), and who to recommend to whom.»
    - `ukrainize_playlist` (**`playlist`** — текст, по пісні в рядку) — «For each foreign artist in this playlist suggest Ukrainian alternatives with find_ukrainian_alternative and pick one Ukrainian-language song for each. Return the new playlist as a table.»
  - Автодоповнення: `genre` → префіксний збіг з `kGenres`; `city` → з `kMajorCities`; `artist_a`/`artist_b` → `searchArtists('artist:<prefix>* AND country:UA', limit: 10)` (імена; при помилці — порожній список). Через механізм completions у `mcp_dart` для аргументів сценаріїв.

- [ ] **Step 1: Тести (падають)**

```dart
test('genres resource lists kGenres', ...);
test('artist resource template returns profile JSON', ...);
test('friday_bar_playlist renders genre and city into the message', ...);
test('genre completion matches prefix "ro" → rock', ...);
test('artist completion queries country:UA with prefix', ...);
test('artist completion returns [] on upstream error', ...);
// e2e: resources/list містить ukrmusic://genres і ukrmusic://regions; prompts/list — 4 назви
```

- [ ] **Step 2:** `dart test` → FAIL
- [ ] **Step 3:** Реалізувати.
- [ ] **Step 4:** `dart test` → PASS
- [ ] **Step 5: Commit** — `feat: resources, prompts and argument completions`

---

### Task 9: README, публікація на GitHub і живий тест

**Files:**
- Create: `README.md`, `docs/claude_desktop_config.example.json`

**Interfaces:**
- Consumes: усе вище; виконуваний файл `ukrainian-music-mcp` з `pubspec.yaml`.

- [ ] **Step 1: README англійською.** Розділи: що це і для кого (1 абзац); `![demo](docs/demo.gif)`; Features (6 інструментів однією фразою кожен, ресурси, сценарії); Install — `dart pub global activate --source git https://github.com/gudymsasha-lgtm/ukrainian-music-mcp` і альтернатива `dart compile exe bin/ukrainian_music_mcp.dart -o ukrainian-music-mcp.exe`; Connect — Claude Desktop, VS Code, Claude Code (`claude mcp add ukrainian-music -- ukrainian-music-mcp`); How language detection works (чесно: дані MusicBrainz → літери → unknown); Architecture (ядро + вхід, схема з 3 рядків); Data & licenses (MusicBrainz/ListenBrainz/Wikidata CC0, Вікіпедія CC BY-SA 4.0; правило 1 запит/с); Roadmap (v2, v3 зі специфікації); License MIT. Бейдж CI зверху.
  `docs/claude_desktop_config.example.json`: `{"mcpServers": {"ukrainian-music": {"command": "ukrainian-music-mcp"}}}`.

- [ ] **Step 2: Перевірки** — `dart format --output=none --set-exit-if-changed .`, `dart analyze --fatal-infos`, `dart test` → усе чисто.

- [ ] **Step 3: Commit** — `docs: README and client config example`

- [ ] **Step 4: Репозиторій на GitHub.** Автор створює публічний порожній репозиторій `ukrainian-music-mcp` в акаунті `gudymsasha-lgtm` (без README). Потім `git remote add origin https://github.com/gudymsasha-lgtm/ukrainian-music-mcp.git`, `git branch -M main`, `git push -u origin main`. Expected: CI на GitHub зелений.

- [ ] **Step 5: Живий тест на ПК автора.** `dart pub global activate --source path .`, додати сервер у Claude Desktop за прикладом конфігу, перезапустити. Перевірити запитами: «Знайди українські рок-гурти зі Львова», «Профіль Океан Ельзи», «Схожі на ДахаБраха», «Українська альтернатива Imagine Dragons», «Україномовна дискографія Тіни Кароль», «Якою мовою пісня "Стефанія"?». Expected: відповіді з `sources`, без помилок; результати записати в `docs/live-check.md` (що спрацювало, що ні).

- [ ] **Step 6: Демо-GIF** — автор записує 20–30 с роботи в Claude Desktop (ScreenToGif), кладе в `docs/demo.gif`; commit `docs: demo gif`, `git push`.
