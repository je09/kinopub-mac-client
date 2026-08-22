#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

count_matches() {
  local pattern="$1"
  shift
  local output
  output="$(rg -n "$pattern" "$@" 2>/dev/null || true)"
  if [[ -z "$output" ]]; then
    echo 0
  else
    printf '%s\n' "$output" | wc -l | tr -d ' '
  fi
}

count_force_operations() {
  local output
  output="$(rg -n '(as!|try!|[[:alnum:]_)\]]!)' "$@" 2>/dev/null || true)"
  # GraphQL non-null type declarations live inside multiline string literals, not Swift code.
  output="$(printf '%s\n' "$output" | grep -Ev 'query .*\$.*: [[:alnum:]_]+!' || true)"
  if [[ -z "$output" ]]; then
    echo 0
  else
    printf '%s\n' "$output" | wc -l | tr -d ' '
  fi
}

app_context_refs="$(count_matches 'AppContext\.shared' KinoPubAppleClient -g '*.swift')"
view_backend_imports="$(count_matches '^import KinoPubBackend$' KinoPubAppleClient/Views -g '*.swift')"
# Transitional ratchet: lower this ceiling in the same PR that migrates a feature to Domain.
view_backend_import_limit=0
ui_backend_imports="$(count_matches '^import KinoPubBackend$' Packages/KinoPubUI/Sources -g '*.swift')"
transport_force_unwraps="$(count_force_operations Packages/KinoPubBackend/Sources -g '*.swift')"
production_force_operations="$(count_force_operations KinoPubAppleClient Packages/*/Sources -g '*.swift')"
comments_boundary_violations="$(count_matches '^(import KinoPubBackend|.*AppContext\.shared)' KinoPubAppleClient/Views/Comments -g '*.swift')"
search_boundary_violations="$(count_matches '^(import KinoPubBackend|.*AppContext\.shared)' KinoPubAppleClient/Views/Search -g '*.swift')"
collections_boundary_violations="$(count_matches '^(import KinoPubBackend|.*AppContext\.shared)' KinoPubAppleClient/Views/Collections -g '*.swift')"
# Bare provider identifiers in any view file. The Sources settings pane is the single sanctioned
# exception: its job is describing the provider sources a user can connect (App ID, session status,
# credentials prompt), so it must be able to name them. Everything else must stay provider-agnostic.
view_provider_branch_violations="$(count_matches '(kinoPub|anime365)' KinoPubAppleClient/Views -g '*.swift' -g '!**/Settings/ProviderSettingsView.swift')"
concrete_service_transport_dependencies="$(count_matches '(apiClient: APIClient|APIClient[),])' KinoPubAppleClient/Services -g '*ServiceImpl.swift')"
library_mutation_bypasses="$(count_matches '(actionsService|userActionsService)\.(toggleBookmark|toggleWatchlist|toggleWatching|createBookmarkFolder|removeBookmarkFolder|vote)\(' KinoPubAppleClient/Views KinoPubAppleClient/States -g '*.swift')"
library_repository_transport_violations="$(count_matches '(KinoPubBackend|UserActionsService|actionsService)' KinoPubAppleClient/Services/Library/LibraryRepository.swift)"
service_locator_violations="$(count_matches '(@Environment\(\\\.dependencies\)|AppContext\.shared|SectionVisibilityStore\.shared)' KinoPubAppleClient -g '*.swift')"
feature_ambient_dependency_violations="$(count_matches '(UserDefaults\.standard|FileManager\.default|NSWorkspace\.shared|NSPasteboard\.general|MPRemoteCommandCenter\.shared|URLSession\.shared|NotificationCenter\.default|ImageCache\.shared|KinopoiskExtrasService\(\))' KinoPubAppleClient/Views -g '*Model.swift' -g '*Catalog.swift' -g '*Store.swift' -g 'PlayerManager.swift')"
view_platform_dependency_violations="$(count_matches '(UserDefaults\.standard|FileManager\.default|NSWorkspace\.shared|NSPasteboard\.general|MPRemoteCommandCenter\.shared|URLSession\.shared|NotificationCenter\.default|ImageCache\.shared)' KinoPubAppleClient/Views -g '*.swift')"
defaulted_live_dependency_violations="$(count_matches '((Service|Repository|Store|Clock|Preferences|Metadata|Command|Notification|Platform|Session|UserDefaults|FileManager)[^=]*= \.(live|continuous|shared|default)|startMonitoring[^=]*= true|URLSessionImpl\(session: \.shared\))' KinoPubAppleClient Packages/*/Sources -g '*.swift')"
implicit_preview_environment_violations="$(count_matches 'appPreviewEnvironment\(\)' KinoPubAppleClient -g '*.swift')"
live_image_environment_defaults="$(count_matches 'defaultValue.*ImageCache\.shared' Packages/KinoPubUI/Sources -g '*.swift')"
live_video_environment_defaults="$(count_matches 'defaultValue = true' Packages/KinoPubUI/Sources/KinoPubUI/Components/Hero/HeroBackdrop.swift)"
dependency_lifecycle_docs="$(if [[ -s docs/dependency-lifecycle.md ]]; then echo 1; else echo 0; fi)"
phase5_view_storage="$(count_matches '@AppStorage|UserDefaults' KinoPubAppleClient/Views/MediaItem KinoPubAppleClient/Views/Search KinoPubAppleClient/Views/Auth -g '*.swift')"
phase5_view_filesystem="$(count_matches 'FileManager|NSHomeDirectory|attributesOfItem|enumerator' KinoPubAppleClient/Views/MediaItem KinoPubAppleClient/Views/Search KinoPubAppleClient/Views/Auth -g '*.swift')"
phase5_view_network="$(count_matches 'URLSession|NSWorkspace|NSPasteboard' KinoPubAppleClient/Views/MediaItem KinoPubAppleClient/Views/Search KinoPubAppleClient/Views/Auth -g '*.swift')"
oversized_screen_files="$({ find KinoPubAppleClient/Views -type f -name '*View.swift' -print0 | xargs -0 wc -l | awk '$1 > 500 && $2 != "total" { print $1 " " $2 }' | sort -nr; } || true)"
oversized_screen_count="$(if [[ -n "$oversized_screen_files" ]]; then printf '%s\n' "$oversized_screen_files" | wc -l | tr -d ' '; else echo 0; fi)"

large_files="$({ find KinoPubAppleClient Packages \
  -path '*/.build' -prune -o -type f -name '*.swift' -print0 \
  | xargs -0 wc -l \
  | awk '$1 > 500 && $2 != "total" { print $1 " " $2 }' \
  | sort -nr; } || true)"
large_file_count="$(if [[ -n "$large_files" ]]; then printf '%s\n' "$large_files" | wc -l | tr -d ' '; else echo 0; fi)"

cat <<REPORT
## Architecture baseline

| Metric | Count |
|---|---:|
| \`AppContext.shared\` references in app code | $app_context_refs |
| Views importing \`KinoPubBackend\` (transitional, max $view_backend_import_limit) | $view_backend_imports |
| KinoPubUI files importing \`KinoPubBackend\` | $ui_backend_imports |
| Potential force unwraps in transport sources | $transport_force_unwraps |
| Production force casts/unwraps (blocking) | $production_force_operations |
| Comments boundary violations (blocking) | $comments_boundary_violations |
| Search boundary violations (blocking) | $search_boundary_violations |
| Collections boundary violations (blocking) | $collections_boundary_violations |
| Provider branches in Presentation (blocking) | $view_provider_branch_violations |
| Service implementations tied to concrete APIClient (blocking) | $concrete_service_transport_dependencies |
| Direct library mutation bypasses (blocking) | $library_mutation_bypasses |
| Library repository transport dependencies (blocking) | $library_repository_transport_violations |
| Service-locator/environment-bag violations (blocking) | $service_locator_violations |
| Ambient feature-model dependencies (blocking) | $feature_ambient_dependency_violations |
| Ambient view platform dependencies (blocking) | $view_platform_dependency_violations |
| Defaulted live dependencies (blocking) | $defaulted_live_dependency_violations |
| Implicit preview environments (blocking) | $implicit_preview_environment_violations |
| Live image-loader environment defaults (blocking) | $live_image_environment_defaults |
| Live video-playback environment defaults (blocking) | $live_video_environment_defaults |
| Dependency lifecycle documents | $dependency_lifecycle_docs |
| Phase-5 view UserDefaults/@AppStorage (blocking) | $phase5_view_storage |
| Phase-5 view filesystem calls (blocking) | $phase5_view_filesystem |
| Phase-5 view network/platform calls (blocking) | $phase5_view_network |
| SwiftUI screen files over 500 lines (blocking) | $oversized_screen_count |
| Swift source files over 500 lines | $large_file_count |

### SwiftUI screen files over 500 lines

\`\`\`
${oversized_screen_files:-None}
\`\`\`

### Files over 500 lines

\`\`\`
${large_files:-None}
\`\`\`
REPORT

if (( view_backend_imports > view_backend_import_limit )); then
  echo "Views must not add KinoPubBackend imports; migrate features and lower the ceiling" >&2
  exit 1
fi

if [[ "$ui_backend_imports" != "0" ]]; then
  echo "KinoPubUI must not import KinoPubBackend" >&2
  exit 1
fi

if [[ "$production_force_operations" != "0" ]]; then
  echo "Production sources must not use force casts, force tries, or force unwraps" >&2
  exit 1
fi

if [[ "$comments_boundary_violations" != "0" ]]; then
  echo "Comments must not import KinoPubBackend or access AppContext.shared" >&2
  exit 1
fi

if [[ "$search_boundary_violations" != "0" ]]; then
  echo "Search must not import KinoPubBackend or access AppContext.shared" >&2
  exit 1
fi

if [[ "$collections_boundary_violations" != "0" ]]; then
  echo "Collections must not import KinoPubBackend or access AppContext.shared" >&2
  exit 1
fi

if [[ "$view_provider_branch_violations" != "0" ]]; then
  echo "Presentation must dispatch through provider-neutral capabilities, not concrete providers" >&2
  exit 1
fi

if [[ "$concrete_service_transport_dependencies" != "0" ]]; then
  echo "Service implementations must depend on the HTTPClient contract, not concrete APIClient" >&2
  exit 1
fi

if [[ "$library_mutation_bypasses" != "0" ]]; then
  echo "Features must route bookmark/watch/watchlist/vote mutations through LibraryViewState" >&2
  exit 1
fi

if [[ "$library_repository_transport_violations" != "0" ]]; then
  echo "LibraryRepository must synchronize through Domain capabilities, not provider transport" >&2
  exit 1
fi

if [[ "$service_locator_violations" != "0" ]]; then
  echo "App code must use scoped feature factories, not service locators or the full dependency bag" >&2
  exit 1
fi

if [[ "$feature_ambient_dependency_violations" != "0" ]]; then
  echo "Feature models must receive platform, persistence, filesystem, and network capabilities" >&2
  exit 1
fi

if [[ "$view_platform_dependency_violations" != "0" ]]; then
  echo "Views must receive persistence, filesystem, URL-opening, clipboard, and network capabilities" >&2
  exit 1
fi

if [[ "$defaulted_live_dependency_violations" != "0" ]]; then
  echo "Feature and factory initializers must require live-capability dependencies explicitly" >&2
  exit 1
fi

if [[ "$implicit_preview_environment_violations" != "0" ]]; then
  echo "App previews must pass one explicit AppDependencies.preview() graph" >&2
  exit 1
fi

if [[ "$live_image_environment_defaults" != "0" ]]; then
  echo "Remote image loading must be enabled explicitly by app bootstrap" >&2
  exit 1
fi

if [[ "$live_video_environment_defaults" != "0" ]]; then
  echo "Remote video playback must be enabled explicitly by app bootstrap" >&2
  exit 1
fi

if [[ "$dependency_lifecycle_docs" != "1" ]]; then
  echo "Dependency lifecycles must be documented" >&2
  exit 1
fi

if [[ "$phase5_view_storage" != "0" ]]; then
  echo "Phase-5 views must not touch UserDefaults/@AppStorage" >&2
  exit 1
fi

if [[ "$phase5_view_filesystem" != "0" ]]; then
  echo "Phase-5 views must not touch the filesystem" >&2
  exit 1
fi

if [[ "$phase5_view_network" != "0" ]]; then
  echo "Phase-5 views must not perform network/platform calls" >&2
  exit 1
fi

if [[ "$oversized_screen_count" != "0" ]]; then
  echo "Production SwiftUI screen files must stay at or below 500 lines" >&2
  exit 1
fi
