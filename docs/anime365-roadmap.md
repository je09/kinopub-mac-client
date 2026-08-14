# Roadmap: multi-provider client and Anime365

## Цель

Добавить Anime365 как независимого провайдера, не превращая приложение в набор `if provider == ...`.
Presentation зависит только от `KinoPubDomain` и узких capability-контрактов. Каждый транспорт,
auth-flow и DTO mapper остаются в своём provider adapter.

## Текущая база

Уже готово:

- provider-qualified `ContentID`, `EpisodeID`, `TranslationID`, `BookmarkFolderID`;
- provider-neutral `PlaybackRecord` и library capabilities;
- `LibraryRepository` не зависит от `KinoPubBackend`/`UserActionsService`;
- kino.pub sync изолирован в `KinoPubLibraryAdapter`;
- persisted library schema v4 мигрирует numeric IDs из v2/v3;
- progress, media preferences и download-status cache используют qualified IDs;
- provider branching в Presentation блокируется CI;
- Search, Comments и Collections работают через Domain/Data boundaries.

Оставшийся долг:

- 45 View-файлов всё ещё импортируют `KinoPubBackend`;
- media details, episodes, playback, home/history/bookmarks/download DTO ещё provider-specific;
- navigation частично содержит legacy kino.pub routes;
- auth/session пока не provider-scoped;
- Anime365 app ID и premium playback fixture отсутствуют.

---

# Этапы

## M0 — Зафиксировать продуктовые решения и тестовые данные

### Решения

- Anime365 подключается отдельными пакетами `Anime365Backend` и `Anime365Data`.
- Пароль не передаётся приложением в `/api/login` query parameters.
- Основной login-flow: системный Web login → `/api/accessToken?app=...`.
- Anime365 bookmarks/history/progress являются local-first, потому что официальный API их не
  предоставляет.
- kino.pub продолжает remote sync через adapter; Presentation не различает эти политики.
- MAL/AniList/Shikimori/Simkl — отдельная optional capability, не часть Anime365 transport.
- HTML/internal GraphQL scraping не входит в core и не блокирует релиз.

### Требуется до playback-разработки

- зарегистрированный публичный Anime365 `app` ID;
- отдельный premium test account без production credentials в репозитории;
- sanitized fixtures успешного playback response и 403/no-subscription;
- подтверждённые Terms/API usage requirements и корректный `User-Agent`.

### Exit gate

- решения записаны в ADR;
- secrets находятся только в local configuration/CI secret store;
- fixtures не содержат token, cookie, email или password.

---

## M1 — Завершить provider-neutral media Domain

Добавить immutable `Sendable` values:

- `MediaDetails`;
- `MediaArtwork`;
- `MediaMetadata`;
- `MediaEpisode`;
- `MediaTranslation`;
- `PlaybackSource`;
- `CatalogQuery`, `CatalogFilter`, `CatalogPage`;
- typed availability/subscription errors.

Добавить узкие capabilities:

- `CatalogRepository`;
- `MediaDetailsRepository`;
- `EpisodeRepository`;
- `PlaybackRepository`;
- `AuthenticationRepository`;
- `ProviderSessionRepository`;
- `ProviderRegistry`/capability router только в application/composition layer.

Правила:

- Domain не содержит endpoint names, query keys, cookies и transport envelopes;
- неизвестные provider enum values не ломают decoding adapter-а;
- URL валидируется mapper-ом, а не View;
- episode/translation/content IDs нельзя взаимозаменять.

### Exit gate

- Domain tests покрывают validation, Codable, cross-provider collisions и unknown values;
- ни один новый Domain тип не импортирует SwiftUI, AVKit или provider module.

---

## M2 — Мигрировать существующие kino.pub vertical slices

Порядок миграции:

1. media details + metadata/artwork;
2. seasons/episodes;
3. playback source and recovery;
4. home/catalog/watching/new episodes;
5. history/bookmarks;
6. downloads;
7. remaining profile/auth/device screens, если они должны быть multi-provider.

Для каждого slice:

- Domain contract/value;
- `KinoPubData` adapter и DTO mapper;
- malformed/empty/cancellation/error tests;
- Feature model получает capability через constructor;
- View перестаёт импортировать `KinoPubBackend`;
- CI ceiling уменьшается в том же commit/PR.

Navigation:

- заменить `Route.detailsByID(Int)` и DTO routes на qualified Domain routes;
- destination resolver получает provider-neutral factory;
- unsupported capability показывает typed unavailable state, а не `Text` fallback;
- удалить `LegacyMediaIdentity` после последнего transport DTO caller.

### Exit gate

- `Views` imports `KinoPubBackend`: 45 → 0;
- app routes не содержат bare media/episode IDs;
- `KinoPubUI` остаётся transport-free;
- старые services/compatibility overloads удалены после последнего caller.

---

## M3 — Создать `Anime365Backend`

Новый package отвечает только за transport:

- base URL configuration для `https://smotret-anime.app/api`;
- обязательный осмысленный `User-Agent`;
- typed request/response DTO из проверенной OpenAPI schema;
- `limit`/`offset`, а для больших списков — поддержка `afterId`;
- access-token injection;
- status/error decoding;
- cancellation-aware HTTP client;
- redacted logging;
- никакой local library логики.

Минимальные endpoint groups:

- catalog/search/list;
- title/details;
- episodes;
- translations;
- playback/embed data;
- `/me`;
- `/api/accessToken?app=...`.

Не добавлять:

- kino.pub endpoints;
- bookmarks/history/watch-progress, которых нет в official Anime365 API;
- HTML scraping;
- password storage.

### Tests

- exact URL/query/header construction;
- pagination and `afterId`;
- malformed JSON and missing optional fields;
- 401/403/404/429/5xx mapping;
- cancellation;
- token and cookie redaction;
- meaningful User-Agent presence.

### Exit gate

- package test suite не требует сети;
- all fixtures sanitized;
- package не зависит от `KinoPubBackend` или app target.

---

## M4 — Создать `Anime365Data`

Adapters реализуют Domain capabilities поверх `Anime365Backend`:

- `Anime365CatalogAdapter`;
- `Anime365MediaDetailsAdapter`;
- `Anime365EpisodeAdapter`;
- `Anime365PlaybackAdapter`;
- `Anime365AuthenticationAdapter`.

Mapper policy:

- IDs всегда `.anime365`;
- `myAnimeListId` сохраняется как optional external reference;
- malformed URLs становятся nil/mapping error по обязательности поля;
- unknown episode/translation types сохраняются как `.unknown(rawValue)`;
- пустые audio/subtitle arrays являются валидным состоянием;
- 403 playback без подписки → typed `.subscriptionRequired`;
- transport errors не проходят в Presentation;
- partial pagination failure моделируется явно.

### Required mapping fixtures

- movie and series;
- title without poster/description/year;
- multiple seasons;
- unknown episode type;
- unknown translation type;
- malformed stream URL;
- empty audio/subtitles;
- premium playback success;
- 403 without subscription;
- pagination boundary and empty page.

### Exit gate

- adapters проходят contract tests;
- Feature tests могут заменить kino.pub adapter на Anime365 adapter без изменения View.

---

## M5 — Provider-scoped auth and sessions

Domain/application state:

```text
ProviderSessionState
  providerID
  status
  profile
  capabilities
```

Infrastructure:

- token хранится в Keychain namespace по `ProviderID` и account identity;
- kino.pub и Anime365 logout независимы;
- cache partition включает provider + account;
- logout Anime365 не очищает kino.pub library/session и наоборот;
- access token никогда не попадает в logs, analytics или UserDefaults.

Anime365 flow:

1. открыть `/users/login` в системной Web authentication session/browser;
2. дождаться подтверждённой web session;
3. запросить `/api/accessToken?app=<public-app-id>`;
4. сохранить только полученный access token;
5. проверить `/me`;
6. определить playback capability/subscription state.

Не использовать `/api/login` как основной flow: он передаёт password через query parameters.

### Exit gate

- login/cancel/failure/logout tests;
- two providers can remain logged in simultaneously;
- token rotation/removal does not affect another provider;
- no secret appears in generated request logs.

---

## M6 — Capability router and provider selection

Composition root создаёт adapters и registry:

```text
ProviderRegistry
  kino.pub: catalog, details, episodes, playback, auth, library sync
  anime365: catalog, details, episodes, playback, auth
```

Presentation получает конкретную capability, а не registry.

UX:

- provider selector in settings/onboarding;
- optional "All providers" catalog aggregation;
- provider badge только как display value;
- deterministic ranking and pagination policy;
- duplicate titles не объединяются автоматически по numeric ID;
- optional cross-provider matching использует external IDs и confidence score.

Failure policy:

- один provider failed → partial result с retry для него;
- cancellation отменяет fan-out;
- provider ordering stable;
- unsupported capability disabled with explanation.

### Exit gate

- no provider switch in Views;
- registry routing and partial-failure tests;
- same raw ID from two providers renders and navigates independently.

---

## M7 — Unified local-first library

`LibraryRepository` остаётся authoritative owner:

- bookmarks/folders;
- watchlist;
- watched state;
- history;
- `PlaybackRecord` progress;
- audio/subtitle preferences;
- download status.

Policies:

- kino.pub mutation → optimistic local apply + `KinoPubLibraryAdapter` sync;
- Anime365 mutation → local commit without fake remote call;
- provider-specific sync policy выбирается adapter/router-ом;
- failed kino.pub sync rolls back только соответствующий provider item;
- local records partitioned by app account where required, but IDs always retain provider.

Добавить:

- `LocalOnlyLibrarySynchronizer` for Anime365;
- optional queued sync status (`local`, `syncing`, `synced`, `failed`);
- history retention/clear policy;
- progress merge rule by `updatedAt`;
- schema migrations and corruption recovery.

Bookmark folders:

- local Domain `LibraryFolder` используется UI;
- legacy kino.pub `Bookmark` DTO остаётся только adapter input;
- Anime365 получает local default folders;
- folder IDs provider-qualified.

### Exit gate

- same numeric content/folder/episode IDs never collide;
- offline Anime365 library fully works;
- kino.pub sync behavior unchanged;
- relaunch/account switch/corruption/concurrency tests green.

---

## M8 — Anime365 playback integration

Playback flow:

1. Domain media/episode selection;
2. translation selection;
3. `Anime365PlaybackAdapter` resolves source;
4. subscription/403 handled as typed state;
5. player receives provider-neutral `PlaybackSource`;
6. progress written locally through `PlaybackRecord`;
7. source refresh does not expose token to View/player logs.

Player cleanup required before wiring:

- `PlaybackSourceDescriptor` uses qualified IDs;
- refreshed source cache is provider-qualified;
- `PlaybackSourceRemote` becomes Domain `PlaybackRepository` adapter;
- local download matching uses `ContentID`;
- `PlayerManager` no longer imports provider DTOs;
- episode and translation IDs flow through the session.

### Exit gate

- fixture-based premium playback succeeds;
- no-subscription state is actionable;
- translation switching, empty subtitles/audio, cancellation and expired URL recovery tested;
- final progress persists locally for Anime365.

---

## M9 — Downloads

Сначала определить product policy: разрешают ли Anime365 terms и playback URLs offline download.

Если разрешено:

- `DownloadMeta` replaces numeric `id` with `ContentID`;
- add `EpisodeID?`, `TranslationID?`, provider/source metadata;
- migrate existing downloaded database as `.kinoPub`;
- filenames remain human-readable, identity stays typed;
- credentials never persist in metadata;
- expired signed URLs refresh through provider playback adapter.

Если не разрешено:

- capability отсутствует для Anime365;
- UI скрывает/disabled action через capability, без provider condition.

### Exit gate

- old kino.pub downloads migrate and play;
- no cross-provider collision;
- policy documented and tested.

---

## M10 — External anime-list sync (optional, after core release)

Отдельный `AnimeListSyncRepository`:

- MyAnimeList/AniList/Shikimori/Simkl adapters;
- mapping primarily through Anime365 `myAnimeListId` plus explicit user confirmation;
- sync watched episode/status/rating according to each provider capability;
- conflict resolution and rate limiting independent from Anime365 transport;
- disableable per account/provider.

Не смешивать с local library или `Anime365Backend`.

---

## M11 — Optional site sync research (not release-blocking)

Только после sanitized HAR без password/cookies/tokens:

- подтвердить стабильные site endpoints and CSRF/session behavior;
- юридически/технически оценить допустимость;
- реализовывать только как replaceable adapter behind library capability;
- feature flag off by default;
- любое изменение сайта не должно ломать local library.

Internal GraphQL/HTML parsing запрещено в Domain и `Anime365Backend` official API core.

---

## M12 — Release hardening

- feature flag `anime365.enabled`;
- internal alpha → opt-in beta → default available;
- sanitized structured metrics: provider, capability, error category; no title/token/query PII;
- rate-limit/backoff tests;
- account deletion/logout/token revocation documentation;
- localization RU/EN for provider/auth/subscription states;
- accessibility and keyboard navigation;
- minimum supported macOS build;
- package/app tests and architecture metrics blocking.

### Production exit gate

- zero provider transport imports in Presentation;
- zero provider branches in Views;
- all IDs provider-qualified end-to-end;
- independent provider sessions and logout;
- Anime365 catalog/details/episodes/playback/auth contract tests green;
- local Anime365 bookmarks/history/progress survive relaunch;
- kino.pub regression suite green;
- no secrets in repository, fixtures, logs or crash metadata;
- app works when either provider is unavailable.

---

# Рекомендуемый порядок atomic commits

1. `feat(domain): add media detail contracts`
2. `refactor(details): map kino.pub media details`
3. `refactor(episodes): map kino.pub episodes`
4. `refactor(playback): use qualified source IDs`
5. `refactor(navigation): route domain content`
6. `refactor(presentation): remove backend DTO imports` — по feature, не одним giant commit
7. `feat(anime365-backend): add catalog transport`
8. `feat(anime365-data): map catalog and details`
9. `feat(auth): add provider-scoped sessions`
10. `feat(anime365-auth): add web token flow`
11. `feat(anime365-data): map episodes and playback`
12. `feat(providers): compose capability registry`
13. `feat(library): add local-only anime sync policy`
14. `feat(anime365): expose provider selection`
15. `test(anime365): add release contract matrix`
16. `docs(anime365): document setup and limitations`

Каждый commit должен проходить:

- package tests затронутого module;
- targeted app tests;
- macOS app build;
- `scripts/architecture-metrics.sh`;
- `git diff --check`;
- sanitized fixture audit.

# Не делать

- не добавлять Anime365 endpoints в `KinoPubBackend`;
- не передавать password через query;
- не хранить token/cookie в UserDefaults или fixture;
- не создавать giant `ContentProvider` protocol;
- не делать provider switch в SwiftUI;
- не считать одинаковые numeric IDs одинаковым контентом;
- не имитировать remote bookmarks/history API, которого нет;
- не блокировать core release HTML scraping или external-list integrations;
- не начинать Anime365 playback без app ID и premium fixture.
