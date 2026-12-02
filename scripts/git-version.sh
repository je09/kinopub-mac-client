#!/usr/bin/env bash
# Shared Git-derived build identity. Source this file from packaging scripts.
set -euo pipefail

ROOT_DIR="${ROOT_DIR:-$(git rev-parse --show-toplevel)}"
cd "${ROOT_DIR}"

GIT_REVISION="$(git rev-parse --short=8 HEAD)"
BUILD_NUMBER="$(git rev-list --count HEAD)"
EXACT_TAG="$(git tag --points-at HEAD --list 'v[0-9]*' --sort=-version:refname | head -1)"
if [[ -n "${EXACT_TAG}" ]]; then
  MARKETING_VERSION="${EXACT_TAG#v}"
  ARTIFACT_VERSION="${MARKETING_VERSION}"
else
  # Untagged builds identify themselves by revision without borrowing a stale release version.
  MARKETING_VERSION="0.0.0"
  ARTIFACT_VERSION="g${GIT_REVISION}"
fi

if [[ -n "$(git status --porcelain --untracked-files=normal)" ]]; then
  ARTIFACT_VERSION="${ARTIFACT_VERSION}-dirty"
fi

export MARKETING_VERSION BUILD_NUMBER GIT_REVISION ARTIFACT_VERSION EXACT_TAG
