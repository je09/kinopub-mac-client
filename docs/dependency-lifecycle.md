# Dependency lifecycle

The application has one composition root: `AppDependencies.make()` in
`KinoPubAppleClientApp.init`. `AppDependencies` is neither a singleton nor a SwiftUI environment
value. SwiftUI receives only scoped `FeatureFactories` and intentionally shared observable state.

## Scopes

| Scope | Ownership | Examples |
|---|---|---|
| App | Created once by app bootstrap and retained for the process lifetime | download manager, repositories, preferences, `LibraryRepository` + `LibraryViewState`, navigation/error/network/sidebar state |
| Session | Account data retained while a user is authorized and cleared or reconciled at logout | token state, authenticated response cache, bookmark-folder cache |
| Feature | Created by one scoped factory and owned by a screen's `@StateObject` or sidebar screen cache | `SearchModel`, `HomeModel`, `MediaItemModel`, `PlayerManager` |
| Transient view | Immutable values, bindings, and one-shot capabilities; never owns repositories | display rows, clipboard/open-URL actions, sheets |

## Rules

1. Production dependencies are constructed only in `AppDependencies.make()`.
2. Views construct feature models only through `FeatureFactories`; they never read the composition
   root or concrete services.
3. Feature-model initializers require every side-effecting collaborator. There are no singleton
   defaults for networking, persistence, filesystem, clipboard, URL opening, notifications, or
   clocks.
4. `AppDependencies.preview()` is an isolated graph: in-memory stores, fixed time, no-op platform
   services, disabled path monitoring, blocked download networking, and mock repositories.
5. Every app preview creates one explicit preview graph and passes that same instance to
   `appPreviewEnvironment(_:)`. Remote image and AVPlayer loading default to disabled and are enabled
   only by app bootstrap.
6. A missing feature-factory environment value remains `nil` during SwiftUI setup and traps only if
   a feature tries to use it, so missing injection is visible without crashing before root modifiers
   are applied.
