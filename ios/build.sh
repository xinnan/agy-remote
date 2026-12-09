#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"

if [ "$(uname -s)" != "Darwin" ]; then
  echo "ERROR: Building an iOS .ipa requires macOS with Xcode (or Codemagic macOS runner)." >&2
  exit 1
fi

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "ERROR: xcodebuild not found. Install Xcode and select it with xcode-select." >&2
  exit 1
fi

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "ERROR: xcodegen not found. Install it via: HOMEBREW_NO_AUTO_UPDATE=1 brew install xcodegen" >&2
  exit 1
fi

# Load single-source version metadata
# shellcheck disable=SC1091
source "$DIR/version.properties"
APP_ID="${AGY_IOS_BUNDLE_ID:-${APP_ID:-dev.agyremote.app}}"
VERSION_CODE="${VERSION_CODE:-1}"
VERSION_NAME="${VERSION_NAME:-1.0.0}"

# Detect installed iPhoneOS SDK version and clamp deployment target if needed
SDK_VER="$(xcrun --sdk iphoneos --show-sdk-version 2>/dev/null || echo "27.0")"
REQ_TARGET="${AGY_IOS_DEPLOYMENT_TARGET:-27.0}"
SDK_MAJOR="${SDK_VER%%.*}"
REQ_MAJOR="${REQ_TARGET%%.*}"
if [ -n "$SDK_MAJOR" ] && [ -n "$REQ_MAJOR" ] && [ "$SDK_MAJOR" -lt "$REQ_MAJOR" ]; then
  echo "NOTE: Installed iphoneos SDK is ${SDK_VER} (< ${REQ_TARGET}); using deployment target ${SDK_VER}."
  DEPLOY_TARGET="$SDK_VER"
else
  DEPLOY_TARGET="$REQ_TARGET"
fi

echo "Generating Xcode project (v${VERSION_NAME}, build=${VERSION_CODE}, bundle=${APP_ID}, iOS ${DEPLOY_TARGET}, SDK ${SDK_VER})"
(
  cd "$DIR"
  xcodegen generate --spec "$DIR/project.yml" --project "$DIR"
)

if [ "${AGY_IOS_GENERATE_ONLY:-0}" = "1" ]; then
  echo "AGY_IOS_GENERATE_ONLY=1: Xcode project generated at $DIR/AGYRemote.xcodeproj"
  exit 0
fi

WORK="$DIR/build"
DIST="$DIR/dist"
OUT_IPA="${AGY_IPA_OUT:-$DIST/agy-remote-v${VERSION_NAME}-unsigned.ipa}"

rm -rf "$WORK"
mkdir -p "$WORK/DerivedData" "$WORK/Payload" "$DIST"

echo "Building unsigned Release iphoneos app..."
xcodebuild \
  -project "$DIR/AGYRemote.xcodeproj" \
  -scheme AGYRemote \
  -sdk iphoneos \
  -configuration Release \
  -derivedDataPath "$WORK/DerivedData" \
  PRODUCT_BUNDLE_IDENTIFIER="$APP_ID" \
  MARKETING_VERSION="$VERSION_NAME" \
  CURRENT_PROJECT_VERSION="$VERSION_CODE" \
  IPHONEOS_DEPLOYMENT_TARGET="$DEPLOY_TARGET" \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  build

APP_PATH="$WORK/DerivedData/Build/Products/Release-iphoneos/AGYRemote.app"
if [ ! -d "$APP_PATH" ] || [ ! -f "$APP_PATH/AGYRemote" ]; then
  echo "ERROR: Built AGYRemote.app not found at $APP_PATH" >&2
  exit 1
fi

cp -R "$APP_PATH" "$WORK/Payload/AGYRemote.app"
rm -f "$OUT_IPA"
(
  cd "$WORK"
  zip -qry "$OUT_IPA" Payload
)

echo "Verifying IPA bundle..."
file "$WORK/Payload/AGYRemote.app/AGYRemote"
plutil -lint "$WORK/Payload/AGYRemote.app/Info.plist"
(
  cd "$DIST"
  shasum -a 256 "$(basename "$OUT_IPA")" > SHA256SUMS.txt
  cat SHA256SUMS.txt
)
ls -lh "$OUT_IPA"
