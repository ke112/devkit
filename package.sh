#!/bin/bash
set -euo pipefail

OUTPUT_DIR=""
if [[ $# -ne 0 ]]; then
  if [[ $# -ne 2 || "${1:-}" != --output-dir || ! -d "${2:-}" ]]; then
    echo "Usage: bash package.sh [--output-dir existing-directory]" >&2
    exit 2
  fi
  OUTPUT_DIR="$(cd "$2" && pwd -P)"
fi

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
# All package and install operations lock the project directory, including manual runs.
exec 8<"$ROOT_DIR"
if ! /usr/bin/python3 -c 'import fcntl; fcntl.flock(8, fcntl.LOCK_EX | fcntl.LOCK_NB)' 2>/dev/null; then
  echo "Could not acquire DevKit packaging lock." >&2
  exit 75
fi
APP_NAME="DevKit.app"
BUILD_DIR="$ROOT_DIR/build"
ZIP_PATH="$BUILD_DIR/DevKit.zip"
INSTALL_APP_PATH="/Applications/$APP_NAME"
BUNDLE_IDENTIFIER="com.zhihua.devkit"
XCODE_DERIVED_DATA_DIR="${HOME}/Library/Developer/Xcode/DerivedData"
PACKAGE_DIR="$(mktemp -d /tmp/DevKitPackage.XXXXXX)"
ARCHIVE_PATH="$PACKAGE_DIR/DevKit.xcarchive"
ARCHIVED_APP_PATH="$ARCHIVE_PATH/Products/Applications/$APP_NAME"
INSTALL_STAGE=""
PUBLISHED=0
NEEDS_SUDO=0

destination_command() {
  if [[ "$NEEDS_SUDO" == 1 ]]; then sudo "$@"; else "$@"; fi
}

cleanup() {
  local result=$?
  rm -rf "$PACKAGE_DIR"
  if [[ -n "$INSTALL_STAGE" && -d "$INSTALL_STAGE" ]]; then
    if [[ "$PUBLISHED" == 0 && -d "$INSTALL_STAGE/previous.app" ]]; then
      if [[ -e "$INSTALL_APP_PATH" || -L "$INSTALL_APP_PATH" ]] ||
         ! destination_command mv "$INSTALL_STAGE/previous.app" "$INSTALL_APP_PATH"; then
        echo "Previous app retained for recovery at $INSTALL_STAGE/previous.app" >&2
        return 1
      fi
    fi
    destination_command rm -rf "$INSTALL_STAGE"
  fi
  return "$result"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

cleanup_non_installed_apps() {
  local search_root app_path bundle_id

  for search_root in "$ROOT_DIR" "$XCODE_DERIVED_DATA_DIR"; do
    [[ -d "$search_root" ]] || continue
    while IFS= read -r app_path; do
      [[ -n "$app_path" ]] || continue
      [[ "$app_path" == "$INSTALL_APP_PATH" ]] && continue
      [[ -f "$app_path/Contents/Info.plist" ]] || continue

      bundle_id=$(
        /usr/libexec/PlistBuddy \
          -c 'Print :CFBundleIdentifier' \
          "$app_path/Contents/Info.plist" 2>/dev/null || true
      )
      [[ "$bundle_id" == "$BUNDLE_IDENTIFIER" ]] || continue

      rm -rf "$app_path"
      echo "Removed non-installed app: $app_path"
    done < <(
      find "$search_root" -type d -name "$APP_NAME" -prune -print 2>/dev/null
    )
  done
}

cd "$ROOT_DIR"

xcodebuild \
  -project devkit.xcodeproj \
  -scheme devkit \
  -configuration Release \
  -destination "generic/platform=macOS" \
  -archivePath "$ARCHIVE_PATH" \
  archive 8<&-

if [[ ! -d "$ARCHIVED_APP_PATH" ]]; then
  echo "Archived app not found: $ARCHIVED_APP_PATH" >&2
  exit 1
fi

codesign --verify --deep --strict "$ARCHIVED_APP_PATH"
if [[ -n "$OUTPUT_DIR" ]]; then
  output="$OUTPUT_DIR/$APP_NAME"
  if [[ ! -w "$OUTPUT_DIR" || -e "$output" || -L "$output" ]]; then
    echo "Need a writable directory without $APP_NAME" >&2
    exit 1
  fi
  ditto "$ARCHIVED_APP_PATH" "$output"
  codesign --verify --deep --strict "$output"
  echo "Packaged $output"
  exit 0
fi

mkdir -p "$BUILD_DIR"
ZIP_TEMP="$PACKAGE_DIR/DevKit.zip"
ditto -c -k --sequesterRsrc --keepParent "$ARCHIVED_APP_PATH" "$ZIP_TEMP"
mv -f "$ZIP_TEMP" "$ZIP_PATH"

if [[ ! -w /Applications ]]; then
  sudo -v
  NEEDS_SUDO=1
fi
INSTALL_STAGE="$(destination_command mktemp -d /Applications/.devkit-output.XXXXXX)"
if [[ "$NEEDS_SUDO" == 1 ]]; then sudo chown "$(id -u):$(id -g)" "$INSTALL_STAGE"; fi
ditto "$ARCHIVED_APP_PATH" "$INSTALL_STAGE/$APP_NAME"
codesign --verify --deep --strict "$INSTALL_STAGE/$APP_NAME"
if [[ -L "$INSTALL_APP_PATH" ]]; then
  echo "Refusing symlink destination: $INSTALL_APP_PATH" >&2
  exit 1
fi
if [[ -e "$INSTALL_APP_PATH" ]]; then
  bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$INSTALL_APP_PATH/Contents/Info.plist")"
  if [[ "$bundle_id" != "$BUNDLE_IDENTIFIER" ]]; then
    echo "Refusing to replace a non-DevKit destination: $INSTALL_APP_PATH" >&2
    exit 1
  fi
  destination_command mv "$INSTALL_APP_PATH" "$INSTALL_STAGE/previous.app"
fi
destination_command mv "$INSTALL_STAGE/$APP_NAME" "$INSTALL_APP_PATH"
PUBLISHED=1

cleanup_non_installed_apps

echo "Repository zip: $ZIP_PATH"
echo "Installed app: $INSTALL_APP_PATH"
