#!/usr/bin/env bash
# Build an unsigned iPhone/iPad IPA for local signing.
set -euo pipefail

PROJECT="PTV.xcodeproj"
SCHEME="PTV"
CONFIGURATION="Release"
APP_NAME="pTV"
BUNDLE_ID="${BUNDLE_ID:-com.ptv.app}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${ROOT_DIR}/build-ios"
DIST_DIR="${ROOT_DIR}/dist"
PRODUCTS_DIR="${BUILD_DIR}/Build/Products/${CONFIGURATION}-iphoneos"

cd "${ROOT_DIR}"
source "${ROOT_DIR}/scripts/git-version.sh"

rm -rf "${BUILD_DIR}"
mkdir -p "${DIST_DIR}"

xcodebuild \
  -project "${PROJECT}" \
  -scheme "${SCHEME}" \
  -configuration "${CONFIGURATION}" \
  -destination "generic/platform=iOS" \
  -derivedDataPath "${BUILD_DIR}" \
  -skipPackagePluginValidation \
  PTV_APP_BUNDLE_IDENTIFIER="${BUNDLE_ID}" \
  MARKETING_VERSION="${MARKETING_VERSION}" \
  CURRENT_PROJECT_VERSION="${BUILD_NUMBER}" \
  PTVGitRevision="${GIT_REVISION}" \
  CODE_SIGNING_ALLOWED=NO \
  DEVELOPMENT_TEAM="" \
  build

APP_PATH="${PRODUCTS_DIR}/${APP_NAME}.app"
if [[ ! -d "${APP_PATH}" ]]; then
  echo "Expected app not found at ${APP_PATH}" >&2
  exit 1
fi

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "${WORK_DIR}"' EXIT
mkdir -p "${WORK_DIR}/Payload"
/usr/bin/ditto "${APP_PATH}" "${WORK_DIR}/Payload/${APP_NAME}.app"

IPA_PATH="${DIST_DIR}/${APP_NAME}-iOS-${ARTIFACT_VERSION}-${BUILD_NUMBER}-unsigned.ipa"
rm -f "${IPA_PATH}"
(cd "${WORK_DIR}" && /usr/bin/zip -qry "${IPA_PATH}" Payload)
/usr/bin/unzip -tq "${IPA_PATH}"

echo "IPA: ${IPA_PATH}"
