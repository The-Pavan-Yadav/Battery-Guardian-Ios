#!/usr/bin/env bash
set -euo pipefail

APP_PATH="${1:?Usage: $0 <path-to-BatteryGuardian.app> <version> <output-dir>}"
VERSION="${2:?Usage: $0 <path-to-BatteryGuardian.app> <version> <output-dir>}"
OUTPUT_DIR="${3:?Usage: $0 <path-to-BatteryGuardian.app> <version> <output-dir>}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
ENTITLEMENTS="${REPO_ROOT}/BatteryGuardian/App/BatteryGuardian.entitlements"
APP_NAME="BatteryGuardian.app"
VOLUME_NAME="Battery Guardian"
DMG_NAME="BatteryGuardian-${VERSION}-beta-universal.dmg"
CHECKSUM_NAME="${DMG_NAME}.sha256"

mkdir -p "$OUTPUT_DIR"
OUTPUT_DIR="$(cd "$OUTPUT_DIR" && pwd)"
DMG_PATH="${OUTPUT_DIR}/${DMG_NAME}"
CHECKSUM_PATH="${OUTPUT_DIR}/${CHECKSUM_NAME}"
STATUS_PATH="${OUTPUT_DIR}/signing-and-notarization-status.txt"

if [ ! -d "$APP_PATH" ]; then
  echo "ERROR: App bundle not found at $APP_PATH" >&2
  exit 1
fi

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/bg-dmg.XXXXXX")"
STAGE_DIR="${WORK_DIR}/stage"
MOUNT_POINT="${WORK_DIR}/mount"
mkdir -p "$STAGE_DIR" "$MOUNT_POINT"

cleanup() {
  if mount | grep -Fq "on ${MOUNT_POINT} "; then
    hdiutil detach "$MOUNT_POINT" -quiet || hdiutil detach "$MOUNT_POINT" -force -quiet || true
  fi
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

echo "==> Staging ${APP_NAME}"
ditto "$APP_PATH" "${STAGE_DIR}/${APP_NAME}"
ln -s /Applications "${STAGE_DIR}/Applications"

# Verify Universal architectures before signing/packaging
BIN_PATH="${STAGE_DIR}/${APP_NAME}/Contents/MacOS/BatteryGuardian"
ARCHS="$(lipo -archs "$BIN_PATH")"
echo "==> Binary architectures: ${ARCHS}"
for required_arch in arm64 x86_64; do
  if ! echo " $ARCHS " | grep -Fq " ${required_arch} "; then
    echo "ERROR: Missing required architecture '${required_arch}' in ${BIN_PATH} (found: ${ARCHS})" >&2
    exit 1
  fi
done

# Inspect code signature; preserve Developer ID if provided, otherwise apply clean ad-hoc signature
# with app entitlements (no paid Apple credentials required for beta builds).
SIGNING_MODE="Ad-hoc signed (no Developer ID certificate)"
if codesign -dv "$STAGE_DIR/$APP_NAME" 2>&1 | grep -Fq "Authority=Developer ID Application:"; then
  SIGNING_MODE="Developer ID signed"
  echo "==> Preserving existing Developer ID signature"
else
  echo "==> Applying ad-hoc signature with sandbox entitlements (beta build)"
  codesign --force --options runtime --sign - \
    --entitlements "$ENTITLEMENTS" \
    "${STAGE_DIR}/${APP_NAME}"
fi

echo "==> Verifying staged application signature"
codesign --verify --deep --strict --verbose=2 "${STAGE_DIR}/${APP_NAME}"
SIGN_INFO="$(codesign -dv --verbose=4 "${STAGE_DIR}/${APP_NAME}" 2>&1)"
echo "$SIGN_INFO"

# Optional custom volume icon generated from AppIcon.appiconset (best effort, never hangs headless)
APP_ICNS="${STAGE_DIR}/${APP_NAME}/Contents/Resources/AppIcon.icns"
if [ -f "$APP_ICNS" ] && command -v SetFile >/dev/null 2>&1; then
  cp "$APP_ICNS" "${STAGE_DIR}/.VolumeIcon.icns"
  SetFile -c icnC "${STAGE_DIR}/.VolumeIcon.icns" || true
  SetFile -a C "${STAGE_DIR}" || true
fi

echo "==> Building compressed drag-and-drop DMG: ${DMG_NAME}"
rm -f "$DMG_PATH" "$CHECKSUM_PATH" "$STATUS_PATH"
hdiutil create \
  -volname "$VOLUME_NAME" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$DMG_PATH"

echo "==> Verifying DMG checksum/structure"
hdiutil verify "$DMG_PATH"

echo "==> Mounting DMG read-only to verify contents and integrity"
hdiutil attach "$DMG_PATH" -readonly -nobrowse -mountpoint "$MOUNT_POINT"

test -d "${MOUNT_POINT}/${APP_NAME}"
test "$(readlink "${MOUNT_POINT}/Applications")" = "/Applications"

MOUNTED_BIN="${MOUNT_POINT}/${APP_NAME}/Contents/MacOS/BatteryGuardian"
MOUNTED_PLIST="${MOUNT_POINT}/${APP_NAME}/Contents/Info.plist"
MOUNTED_ARCHS="$(lipo -archs "$MOUNTED_BIN")"
echo "==> Mounted binary architectures: ${MOUNTED_ARCHS}"
for required_arch in arm64 x86_64; do
  if ! echo " $MOUNTED_ARCHS " | grep -Fq " ${required_arch} "; then
    echo "ERROR: Mounted binary missing '${required_arch}' (found: ${MOUNTED_ARCHS})" >&2
    exit 1
  fi
done

plutil -lint "$MOUNTED_PLIST"
BUNDLE_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$MOUNTED_PLIST")"
BUNDLE_BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$MOUNTED_PLIST")"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$MOUNTED_PLIST")"
echo "==> Mounted bundle: ${BUNDLE_ID} v${BUNDLE_VERSION} (Build ${BUNDLE_BUILD})"
if [ "$BUNDLE_VERSION" != "$VERSION" ]; then
  echo "ERROR: Expected CFBundleShortVersionString=${VERSION}, got ${BUNDLE_VERSION}" >&2
  exit 1
fi

test -f "${MOUNT_POINT}/${APP_NAME}/Contents/Resources/AppIcon.icns"
echo "==> Verifying mounted app bundle signature"
codesign --verify --deep --strict --verbose=2 "${MOUNT_POINT}/${APP_NAME}"

# Assess Gatekeeper/notarization accurately (never fake success; non-notarized betas fail spctl)
SPCTL_OUTPUT="$(spctl --assess --type execute --verbose=4 "${MOUNT_POINT}/${APP_NAME}" 2>&1 || true)"
STAPLE_OUTPUT="$(xcrun stapler validate "${MOUNT_POINT}/${APP_NAME}" 2>&1 || true)"
NOTARIZATION_STATUS="Not notarized (no paid Apple credentials)"
if echo "$STAPLE_OUTPUT" | grep -Fq "The validate action worked!"; then
  NOTARIZATION_STATUS="Notarized and stapled"
fi

hdiutil detach "$MOUNT_POINT" -quiet

echo "==> Generating SHA-256 checksum"
(
  cd "$OUTPUT_DIR"
  shasum -a 256 "$DMG_NAME" > "$CHECKSUM_NAME"
  shasum -a 256 -c "$CHECKSUM_NAME"
)

DMG_SHA256="$(awk '{print $1}' "$CHECKSUM_PATH")"
DMG_SIZE="$(du -h "$DMG_PATH" | awk '{print $1}')"

{
  echo "Battery Guardian macOS v${VERSION} Beta — Signing & Notarization Status"
  echo "======================================================================="
  echo "DMG:            ${DMG_NAME} (${DMG_SIZE})"
  echo "SHA-256:        ${DMG_SHA256}"
  echo "Bundle ID:      ${BUNDLE_ID}"
  echo "Version:        ${BUNDLE_VERSION} (Build ${BUNDLE_BUILD})"
  echo "Architectures:  ${MOUNTED_ARCHS}"
  echo "Signing:        ${SIGNING_MODE}"
  echo "Notarization:   ${NOTARIZATION_STATUS}"
  echo "Gatekeeper:     ${SPCTL_OUTPUT}"
  echo "Stapler:        ${STAPLE_OUTPUT}"
} > "$STATUS_PATH"

cat "$STATUS_PATH"
