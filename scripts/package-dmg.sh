#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Whisperloom"
APP_BUNDLE="${ROOT_DIR}/build/${APP_NAME}.app"

if [[ ! -d "${APP_BUNDLE}" ]]; then
    "${ROOT_DIR}/scripts/build-app.sh" release
fi

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "${APP_BUNDLE}/Contents/Info.plist" 2>/dev/null || echo "1.0.0")"
DMG_PATH="${ROOT_DIR}/build/${APP_NAME}-${VERSION}-arm64.dmg"
STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "${STAGE_DIR}"' EXIT

echo "Staging ${APP_NAME} ${VERSION} for DMG packaging..."
ditto "${APP_BUNDLE}" "${STAGE_DIR}/${APP_NAME}.app"
ln -s /Applications "${STAGE_DIR}/Applications"

rm -f "${DMG_PATH}"
hdiutil create \
    -volname "${APP_NAME}" \
    -srcfolder "${STAGE_DIR}" \
    -ov \
    -format UDZO \
    "${DMG_PATH}" >/dev/null

# Sign DMG if a non-adhoc signing identity is available
IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
if echo "${IDENTITIES}" | grep -Fq "Developer ID Application:"; then
    DEV_ID="$(echo "${IDENTITIES}" | grep "Developer ID Application:" | head -n1 | sed -E 's/.*"([^"]+)".*/\1/')"
    codesign --force --sign "${DEV_ID}" --timestamp "${DMG_PATH}"
elif echo "${IDENTITIES}" | grep -Fq "\"Whisperloom Local Dev\""; then
    codesign --force --sign "Whisperloom Local Dev" "${DMG_PATH}" || true
fi

if [[ -n "${APPLE_NOTARY_PROFILE:-}" ]]; then
    echo "Submitting ${DMG_PATH} for Apple notarization (profile: ${APPLE_NOTARY_PROFILE})..."
    xcrun notarytool submit "${DMG_PATH}" --keychain-profile "${APPLE_NOTARY_PROFILE}" --wait
    xcrun stapler staple "${DMG_PATH}"
fi

echo "Packaged DMG: ${DMG_PATH} ($(du -h "${DMG_PATH}" | awk '{print $1}'))"
