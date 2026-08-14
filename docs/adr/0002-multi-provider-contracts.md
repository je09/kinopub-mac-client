# ADR 0002: Multi-provider contracts

- Status: Accepted
- Date: 2026-08-13

## Context

The application currently supports kino.pub, but additional content providers are expected. Most
legacy feature contracts still expose `KinoPubBackend` DTOs, response envelopes, numeric identifiers,
and transport errors. Replacing `APIClient` with a protocol alone does not create a provider boundary:
its `Endpoint` parameter is still a kino.pub transport concept.

A single large `ContentProvider` protocol would also be unsafe. Providers have different capabilities,
authentication, pagination, metadata, playback, and mutation semantics. It would accumulate optional
methods and provider switches in features.

## Decision

1. `KinoPubDomain` owns provider-neutral entities, errors, queries, narrow capability contracts,
   and use cases, such as catalog, details, search, library, playback, comments, guide, session, and
   device access. Use cases depend only on these contracts; Presentation invokes use cases rather
   than transport-shaped forwarding services.
2. Domain identities are provider-qualified before a second provider is enabled. A media identity is
   `(providerID, providerItemID)`, where both components are stable opaque values. Features must not
   assume that remote IDs are integers or globally unique.
3. `KinoPubData` owns each provider adapter and all DTO-to-domain mapping. It may depend on a provider's
   transport module; Presentation and `KinoPubUI` may not.
4. Transport contracts (`HTTPClient`, endpoints, HTTP status, DTOs, response envelopes) stop at the
   provider adapter. They are not multi-provider application contracts.
5. Capability composition is explicit. A provider registry/router selects adapters by `providerID`;
   features depend on the capability they need, not on the registry or a concrete provider.
6. Authentication and caches are provider- and account-scoped. Logging out of one provider must not
   clear another provider's session or cached domain state.
7. Cross-provider aggregation, deduplication, ranking, and partial-failure policy belong to Data or an
   application use case. SwiftUI must not branch on provider implementations.
8. Unsupported operations are represented by declared capabilities or a stable domain error, never by
   silent no-ops or dummy successful values.
9. Swift boundaries use immutable `Sendable` values, `any Protocol` existential spelling, constructor
   injection, `@MainActor` only for UI-observable state, and actors for shared mutable I/O state.
   Protocols are kept narrow and are not added to pure value types without a volatility or test seam.

Example dependency direction:

```text
Feature -> SearchRepository (Domain)
                    ^
                    |
          AggregatingSearchRepository (Data)
              /                    \
   KinoPubSearchAdapter       OtherProviderAdapter
           |                         |
   KinoPubBackend             OtherTransport
```

## Enforcement

- New or migrated feature files cannot import provider transport modules.
- Completed feature contracts cannot mention transport DTOs, `Endpoint`, `HTTPClient`, or
  `APIClientError`.
- Service implementations that still form the legacy transport layer depend on `any HTTPClient`, not
  concrete `APIClient`; CI blocks regressions.
- The transitional View-to-Backend ceiling only decreases.
- Every new provider adapter has mapping tests for malformed data, error mapping, cancellation, and
  unsupported capabilities.

## Consequences

- Adding a provider means adding adapters and composition, not rewriting screens.
- Domain IDs and persisted keys require a versioned migration from current integer kino.pub IDs.
- Some provider-specific features remain possible through explicit capability contracts without
  contaminating common entities.
- During migration, legacy app services may still expose backend DTOs. They are compatibility seams,
  not the target provider API, and are removed feature by feature.
