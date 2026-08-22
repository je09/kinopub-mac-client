# ADR-0003: Provider priority, bookmark mirroring and multi-provider auth

Status: accepted
Date: 2026-08-15

## Context

When the Anime365 provider lands (M3+), the same logical title can exist on both kino.pub and
Anime365 with different `ContentID`s. Surfaces that aggregate provider results (search, Home
shelves) would show duplicates; `Route.content(ContentID)` must know which provider's details to
open; and the local library (bookmarks / history / progress) is keyed per provider. Anime365 has
no official API for bookmarks/shelves, and its account is separate from kino.pub.

ADR-0002 §7 already requires aggregation, deduplication, ranking and partial-failure policy to live
in Data or an application use case — never in SwiftUI. This ADR fixes the concrete policy.

## Decision

### 1. User-configurable provider priority (Settings)

The user can reorder the provider list in Settings. The highest-priority provider:

- shows its title entries first in aggregated surfaces (search, Home shelves);
- is the default destination for its titles' detail pages and video files.

`ProviderPreferenceStore` (Services, UserDefaults-backed) owns the persisted ordered list and
exposes it as a `ProviderRanking` (Domain value). Default order is `[.kinoPub, .anime365]` — the
incumbent wins until the user changes it. The composition root reads the store and injects the
ranking into the aggregating adapters; SwiftUI only renders the reorder control.

### 2. Canonical title identity and dedup (Domain + Data)

A `TitleIdentity` is the cross-provider dedup key: any shared external id (MAL / AniList / IMDb),
else `(normalizedTitle, year)`. `MediaSummary`/`MediaDetails` expose `titleIdentity`.
`TitleMerger` collapses duplicates by identity keeping the highest-ranked provider's entry; partial
provider failure keeps the successful providers' results. Lives in Domain (pure, tested); the
`AggregatingSearchRepository` (Data) and the aggregated Home feed apply it.

### 3. Local bookmarks first; optional mirroring to a bookmark-capable provider

Anime365 has no bookmark/API shelf, so bookmarking an Anime365 title creates a **local, provider-
neutral bookmark** (the roadmap's local library) — offline, no cross-account coupling, and the
bookmark shelf always works.

An optional Settings toggle ("also save to a provider that supports bookmarks") additionally
mirrors the bookmark to the same title on a bookmark-capable provider (kino.pub). The mirroring
use case (`BookmarkMirroringPolicy`, Services/Data, never SwiftUI):

- looks the title up across providers by `TitleIdentity` (external ids are one-directional: kino.pub
  exposes imdb/kinopoisk, Anime365 exposes MAL/AniList — the fallback title+year match is fuzzy and
  documented as best-effort);
- always keeps the local bookmark regardless of mirroring;
- when the toggle is off, no cross-account write happens (a toast explains the provider has no
  bookmarks API).

A bookmark on a provider that DOES support bookmarks (kino.pub) never mirrors the other way.

### 4. Library and progress are NOT collapsed

Bookmarks, history, watch progress and Continue Watching stay keyed per `ContentID` — genuinely
different watch states per provider. Cross-provider duplicates in those shelves are acceptable and
documented; a future "group by title" affordance may group them via `TitleIdentity` without merging
state.

### 5. Second-provider authorization lives in Settings, not the first-run screen

The first-run auth screen stays a single, clear primary flow. Connecting an optional second
provider (Anime365) happens in Settings → Account: "Connect <provider>", status, and Disconnect.
`AuthState` becomes a per-provider session map (`ProviderSessionStore`): logging out of one
provider never clears another's session or caches (ADR-0002 §6). A provider without an active
session degrades its features to the `.unauthorized` capability state — never a silent no-op.

### 5a. Priority affects aggregation, not already-open entries

Provider priority decides which entry surfaces in aggregated NEW views (search, Home shelves) and
which detail page the winner opens. An already-open entry — a bookmark, history row, or direct
link — always plays and displays that provider's own files and page. Priority never rewires
existing per-provider state.

### 5b. One order, two preferences (known limitation)

A single provider order conflates browsing preference (richer metadata) with playback preference
(better subtitles/files). Accepted for v1; the store is a plain ordered list, so splitting into
per-axis orders later does not change the data model.

### 6. Tie-breaking

Within a provider there are no duplicates. Across providers the ranked winner wins; unranked
providers keep their entries after ranked ones (never silently dropped).

## Consequences

- SwiftUI never branches on provider identity for dedup/ranking/mirroring (ADR-0002 §7 holds).
- Adding Anime365 means registering its adapter + auth flow in the composition root — no changes to
  search/Home/library logic.
- Cross-provider progress remains independent.

## Tests

- `TitleIdentity`: external-id match, title+year fallback, normalization.
- `ProviderRanking`: ordering, unranked last, preferred provider.
- `TitleMerger`: winner selection, partial-failure merge, no duplicate ids.
- `ProviderPreferenceStore`: persistence round-trip, default order, mirroring toggle.
- `BookmarkMirroringPolicy`: mirror-on, mirror-off, no cross-provider match.
