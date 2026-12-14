#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${1:-release}"
APP_NAME="Whisperloom"
APP_BUNDLE="${ROOT_DIR}/build/${APP_NAME}.app"
CONTENTS="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS}/MacOS"
RESOURCES_DIR="${CONTENTS}/Resources"
FRAMEWORKS_DIR="${CONTENTS}/Frameworks"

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
swift build -c "${CONFIG}" "${CACHE_ARGS[@]}" "${EXTRA_FLAGS[@]}"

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

# Ad-hoc sign frameworks & app bundle so macOS tracks Accessibility, Microphone, and System Audio permissions cleanly
codesign --force --deep --sign - --identifier com.whisperloom.dictation "${APP_BUNDLE}"

echo "Built ${APP_BUNDLE}"
echo "Run with: open \"${APP_BUNDLE}\""
