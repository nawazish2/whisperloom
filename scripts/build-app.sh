#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${1:-release}"
INSTALL_TO_APPLICATIONS="${INSTALL_TO_APPLICATIONS:-0}"
if [[ "${2:-}" == "--install" ]]; then
    INSTALL_TO_APPLICATIONS=1
fi

APP_NAME="Whisperloom"
APP_BUNDLE="${ROOT_DIR}/build/${APP_NAME}.app"
CONTENTS="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS}/MacOS"
RESOURCES_DIR="${CONTENTS}/Resources"
FRAMEWORKS_DIR="${CONTENTS}/Frameworks"
ENTITLEMENTS="${ROOT_DIR}/Resources/Whisperloom.entitlements"

CACHE_ARGS=()
if [[ -d "${ROOT_DIR}/.spm-cache" ]]; then
    CACHE_ARGS=(--cache-path "${ROOT_DIR}/.spm-cache")
fi

EXTRA_FLAGS=()
if [[ -n "${SWIFT_BUILD_FLAGS:-}" ]]; then
    read -r -a EXTRA_FLAGS <<< "${SWIFT_BUILD_FLAGS}"
fi

echo "Building ${APP_NAME} (${CONFIG})..."
cd "${ROOT_DIR}"
swift build -c "${CONFIG}" --product "${APP_NAME}" "${CACHE_ARGS[@]}" "${EXTRA_FLAGS[@]}"

BIN_DIR="$(swift build -c "${CONFIG}" "${CACHE_ARGS[@]}" "${EXTRA_FLAGS[@]}" --show-bin-path)"
BIN_PATH="${BIN_DIR}/${APP_NAME}"

if [[ ! -f "${BIN_PATH}" ]]; then
    echo "Error: Binary not found at ${BIN_PATH}"
    exit 1
fi

rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}" "${FRAMEWORKS_DIR}"

cp "${BIN_PATH}" "${MACOS_DIR}/${APP_NAME}"
cp "${ROOT_DIR}/Resources/Info.plist" "${CONTENTS}/Info.plist"
if [[ -f "${ROOT_DIR}/Resources/AppIcon.icns" ]]; then
    cp "${ROOT_DIR}/Resources/AppIcon.icns" "${RESOURCES_DIR}/AppIcon.icns"
fi

# Copy any SwiftPM resource bundles (e.g. FluidAudio resource bundles)
shopt -s nullglob
for bundle in "${BIN_DIR}"/*.bundle; do
    cp -R "${bundle}" "${RESOURCES_DIR}/"
done

# Copy any dynamic frameworks if emitted by binary targets
if [[ -d "${BIN_DIR}/PackageFrameworks" ]]; then
    for fw in "${BIN_DIR}/PackageFrameworks"/*.framework; do
        cp -R "${fw}" "${FRAMEWORKS_DIR}/"
    done
fi
for fw in "${BIN_DIR}"/*.framework; do
    cp -R "${fw}" "${FRAMEWORKS_DIR}/"
done
shopt -u nullglob

# Ensure @executable_path/../Frameworks is in rpath if Frameworks is non-empty
if [[ -n "$(ls -A "${FRAMEWORKS_DIR}" 2>/dev/null)" ]]; then
    install_name_tool -add_rpath "@executable_path/../Frameworks" "${MACOS_DIR}/${APP_NAME}" 2>/dev/null || true
fi

# Auto-resolve strongest available code-signing identity so TCC permissions persist across rebuilds
SIGN_ID="${CODESIGN_IDENTITY:-}"
USE_HARDENED_RUNTIME=0

if [[ -z "${SIGN_ID}" ]]; then
    IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
    if echo "${IDENTITIES}" | grep -Fq "Developer ID Application:"; then
        SIGN_ID="$(echo "${IDENTITIES}" | grep "Developer ID Application:" | head -n1 | sed -E 's/.*"([^"]+)".*/\1/')"
        USE_HARDENED_RUNTIME=1
    elif echo "${IDENTITIES}" | grep -Fq "Apple Development:"; then
        SIGN_ID="$(echo "${IDENTITIES}" | grep "Apple Development:" | head -n1 | sed -E 's/.*"([^"]+)".*/\1/')"
    elif echo "${IDENTITIES}" | grep -Fq "\"Whisperloom Local Dev\""; then
        SIGN_ID="Whisperloom Local Dev"
    else
        SIGN_ID="-"
    fi
fi

SIGN_ARGS=(--force --deep --identifier com.whisperloom.dictation)
if [[ -f "${ENTITLEMENTS}" ]]; then
    SIGN_ARGS+=(--entitlements "${ENTITLEMENTS}")
fi
if [[ "${USE_HARDENED_RUNTIME}" == "1" ]]; then
    SIGN_ARGS+=(--options runtime --timestamp)
fi

echo "Signing ${APP_NAME}.app with identity: ${SIGN_ID}"
if ! codesign "${SIGN_ARGS[@]}" --sign "${SIGN_ID}" "${APP_BUNDLE}"; then
    echo "Fallback: signing ad-hoc (-)"
    codesign --force --deep --identifier com.whisperloom.dictation --sign - "${APP_BUNDLE}"
fi

if [[ "${INSTALL_TO_APPLICATIONS}" == "1" ]]; then
    DEST_APP="/Applications/${APP_NAME}.app"
    echo "Installing to ${DEST_APP}..."
    rm -rf "${DEST_APP}"
    ditto "${APP_BUNDLE}" "${DEST_APP}"
    echo "Installed ${DEST_APP}"
fi

echo "Built ${APP_BUNDLE}"
echo "Run with: open \"${APP_BUNDLE}\""
