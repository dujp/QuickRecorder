#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${1:-${ROOT_DIR}/dist}"
APP_BUNDLE="${OUT_DIR}/QuickRecorder RS.app"

UNIVERSAL=false
if [[ "${2:-}" == "--universal" || "${1:-}" == "--universal" ]]; then
    UNIVERSAL=true
    if [[ "${1:-}" == "--universal" ]]; then
        OUT_DIR="${ROOT_DIR}/dist"
        APP_BUNDLE="${OUT_DIR}/QuickRecorder RS.app"
    fi
fi

echo "==> 1. Building Rust engine (qr-rs)"
if [[ "${UNIVERSAL}" == "true" ]]; then
    echo "    Target: Universal (x86_64 + aarch64)"
    (cd "${ROOT_DIR}" && cargo build --release --target x86_64-apple-darwin && cargo build --release --target aarch64-apple-darwin)
    mkdir -p "${ROOT_DIR}/target/universal/release"
    lipo -create \
        "${ROOT_DIR}/target/x86_64-apple-darwin/release/qr-rs" \
        "${ROOT_DIR}/target/aarch64-apple-darwin/release/qr-rs" \
        -output "${ROOT_DIR}/target/universal/release/qr-rs"
    ENGINE_BIN_SRC="${ROOT_DIR}/target/universal/release/qr-rs"
else
    echo "    Target: host ($(uname -m))"
    (cd "${ROOT_DIR}" && MACOSX_DEPLOYMENT_TARGET=12.3 cargo build --release --offline)
    ENGINE_BIN_SRC="${ROOT_DIR}/target/release/qr-rs"
fi

echo "==> 2. Building SwiftUI macOS shell"
if [[ "${UNIVERSAL}" == "true" ]]; then
    (cd "${ROOT_DIR}/app" && swift build -c release --arch x86_64 --arch arm64)
    APP_BIN_SRC="${ROOT_DIR}/app/.build/apple/Products/Release/QuickRecorderRS"
else
    (cd "${ROOT_DIR}/app" && swift build -c release --disable-sandbox)
    APP_BIN_SRC="${ROOT_DIR}/app/.build/release/QuickRecorderRS"
fi

echo "==> 3. Assembling app bundle -> ${APP_BUNDLE}"
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources/Tools"

cp "${ROOT_DIR}/app/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"
cp "${APP_BIN_SRC}" "${APP_BUNDLE}/Contents/MacOS/QuickRecorderRS"
cp "${ENGINE_BIN_SRC}" "${APP_BUNDLE}/Contents/Resources/Tools/qr-rs"
if [[ -f "${ROOT_DIR}/app/Resources/AppIcon.icns" ]]; then
    cp "${ROOT_DIR}/app/Resources/AppIcon.icns" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
fi
chmod +x "${APP_BUNDLE}/Contents/MacOS/QuickRecorderRS" "${APP_BUNDLE}/Contents/Resources/Tools/qr-rs"
cp "${ROOT_DIR}/LICENSE" "${APP_BUNDLE}/Contents/Resources/LICENSE"

echo "==> 4. Signing app bundle"
SIGN=(--force --options runtime)
if [[ -n "${APPLE_SIGN_IDENTITY:-}" ]]; then
    SIGN+=(--timestamp --sign "${APPLE_SIGN_IDENTITY}")
else
    SIGN+=(--sign -)
fi
codesign "${SIGN[@]}" "${APP_BUNDLE}/Contents/Resources/Tools/qr-rs"
codesign "${SIGN[@]}" --entitlements "${ROOT_DIR}/app/QuickRecorderRS.entitlements" "${APP_BUNDLE}"
codesign --verify --deep --strict --verbose=2 "${APP_BUNDLE}"

echo "==> Done: ${APP_BUNDLE}"
du -sh "${APP_BUNDLE}"
file "${APP_BUNDLE}/Contents/MacOS/QuickRecorderRS" "${APP_BUNDLE}/Contents/Resources/Tools/qr-rs"
