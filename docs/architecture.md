# Architecture

## Dependency direction

```text
KinoPubAppleClient (composition root)
  ├─ Features / SwiftUI ────────> KinoPubDomain
  ├─ Infrastructure adapters ───> KinoPubDomain
  │          ├──────────────────> KinoPubBackend (transport DTOs/client)
  │          └──────────────────> local stores and platform APIs
  └─ SwiftUI components ────────> KinoPubUI

KinoPubData ─────────────────────> KinoPubDomain + KinoPubBackend
KinoPubUI ───────────────────────> SwiftUI/AppKit only
KinoPubDomain ───────────────────> Foundation only where required
```

Dependencies point inward toward stable domain contracts. `KinoPubAppleClientApp` and
`AppDependencies` are the composition root and may import concrete implementation modules.

## Clean Architecture mapping

- **Entities and ports:** provider-neutral values, errors, and repository protocols in
  `KinoPubDomain`.
- **Use cases:** application workflows expressed only through Domain ports. They may live in
  `KinoPubDomain` while the codebase is small; they never import transport, UI, or platform APIs.
- **Interface adapters:** provider DTO mapping and repository implementations in `KinoPubData`.
- **Frameworks and drivers:** HTTP/DTO transport in `KinoPubBackend`, persistence/platform adapters,
  and SwiftUI in the app target.
- **Composition:** `AppDependencies` is the only place that selects concrete live adapters.

A transport protocol such as `HTTPClient` is an infrastructure seam, not a Domain port. Presentation
must depend on use cases/repositories returning Domain values; wrapping a provider DTO service in a
protocol does not satisfy the boundary.

## Module responsibilities

### KinoPubDomain

Stable values, repository protocols, application errors, and workflow contracts. It must not import
SwiftUI, AppKit, AVKit, URLSession, KinoPubBackend, or KinoPubData.

### KinoPubBackend

Transport only: HTTP requests, response envelopes, wire DTOs, decoding, authentication transport,
retry, and raw-response caching. Transport DTOs must not gain presentation helpers or skeleton data.

### KinoPubData

DTO/domain mapping and concrete repository adapters. It may import Domain and Backend but must not
contain SwiftUI views.

### KinoPubUI

Reusable rendering components, semantic design tokens, and image-pipeline UI integration. Public
components accept display values, bindings, and actions. It must not import Backend or Data.

### KinoPubAppleClient

Feature state, SwiftUI screens, navigation, composition, and platform adapters. Feature code should
consume Domain contracts. Direct Backend imports under `Views` are migration debt and may only
decrease from the CI baseline.

## State ownership

- App lifetime: `AppDependencies`, session/auth state, library projection, appearance, navigation.
- Feature lifetime: one model/store created by a feature factory; long-running tasks are retained and
  cancelled on replacement or teardown.
- View lifetime: focus, selection, sheet presentation, hover, and other rendering-only state.
- Durable library mutations use one command path through `LibraryViewState`/`LibraryRepository`.
- `LibraryRepository` owns local state and depends on `KinoPubDomain` library capabilities; provider
  network behavior is supplied by adapters such as `KinoPubLibraryAdapter` at composition.
- Transport DTOs are never an additional source of mutable UI truth.

See [dependency-lifecycle.md](dependency-lifecycle.md) for construction and preview rules.

## Error policy

- Cancellation is control flow and is not presented as an error.
- Infrastructure maps transport failures to stable application/domain errors at the boundary.
- Screens represent loading, empty, partial, failed, and loaded states deliberately.
- Recoverable failures expose an action; non-actionable failures are logged with sanitized context.
- Optimistic mutations retain rollback state and reconcile through the shared library command path.

## Enforcement

`scripts/architecture-metrics.sh` runs in CI and blocks:

- service-locator and ambient live dependencies;
- Backend dependencies in KinoPubUI;
- growth in transitional Backend imports under Views;
- direct library mutation bypasses;
- provider transport dependencies in `LibraryRepository`;
- platform/filesystem/network work in migrated views;
- force operations in production sources;
- oversized SwiftUI screen files.

The transitional View-to-Backend import ceiling is ratcheted downward whenever a feature migrates.
It reaches zero before Phase 10 is complete.
