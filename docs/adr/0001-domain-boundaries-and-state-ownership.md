# ADR 0001: Domain boundaries and state ownership

- Status: Accepted
- Date: 2026-08-12

## Context

Transport DTOs, feature state, local persistence, and optimistic library mutations historically
crossed presentation boundaries. This made API schema changes visible in SwiftUI and allowed the same
library state to be mutated through multiple paths.

## Decision

1. Dependencies point from Presentation and Infrastructure toward `KinoPubDomain`.
2. `KinoPubBackend` is a transport module; DTOs and response envelopes do not cross completed feature
   boundaries.
3. `KinoPubData` owns DTO/domain mapping and repository implementations.
4. `KinoPubUI` remains independent of Backend, Data, and repositories.
5. App dependencies are created once in the composition root and supplied explicitly through scoped
   factories. Environment defaults cannot silently construct live capabilities.
6. Durable library state has one repository/command path and one main-actor UI projection.
7. Feature stores own workflows and cancellable tasks; views own rendering-only state.
8. Cancellation is not an error. Boundary adapters map infrastructure errors before presentation.

Protocols are introduced only at side-effect, volatility, or deterministic-test boundaries. Concrete
value types are preferred elsewhere.

## Consequences

- Feature tests can use deterministic in-memory dependencies.
- API schema changes are contained by adapters.
- Optimistic mutations have consistent rollback and reconciliation.
- Migration temporarily requires compatibility adapters and direct Backend imports in unfinished
  features. CI uses a decreasing ceiling so this debt cannot grow.
- There is some boundary ceremony; the subtraction phase removes single-use forwarding layers after
  migration without weakening dependency direction or state ownership.
