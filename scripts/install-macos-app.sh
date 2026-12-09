#!/bin/bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SOURCE_APP="${1:-$REPO_ROOT/.build/AutoSkin.app}"
INSTALL_ROOT="$HOME/Applications"
TARGET_APP="$INSTALL_ROOT/AutoSkin.app"
LEGACY_APP="$INSTALL_ROOT/CodexSkin.app"
BUNDLE_ID="app.autoskin.codex"

die() {
  echo "$*" >&2
  exit 1
}

bundle_id() {
  /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null
}

[ -x "$SOURCE_APP/Contents/MacOS/AutoSkin" ] ||
  die "AutoSkin.app has not been built: $SOURCE_APP"
[ "$(bundle_id "$SOURCE_APP")" = "$BUNDLE_ID" ] ||
  die "Unexpected source app identity: $SOURCE_APP"

mkdir -p "$INSTALL_ROOT"
# Share the staging lock with the preceding installer so upgrades cannot overlap.
STAGING="$INSTALL_ROOT/.codexskin-install"
mkdir "$STAGING" || die "Another installation is active or left recovery files at $STAGING"
STAGED_APP="$STAGING/AutoSkin.app"
LEGACY_BACKUP="$STAGING/previous-legacy.app"
TARGET_BACKUP="$STAGING/previous-installed.app"

restore_app() {
  local backup="$1" destination="$2"
  [ -e "$backup" ] || return 0
  [ ! -e "$destination" ] && [ ! -L "$destination" ] && mv "$backup" "$destination"
}

cleanup() {
  local status=$?
  if [ "$status" -ne 0 ]; then
    if ! restore_app "$LEGACY_BACKUP" "$LEGACY_APP"; then
      echo "Could not restore $LEGACY_APP" >&2
    fi
    if ! restore_app "$TARGET_BACKUP" "$TARGET_APP"; then
      echo "Could not restore $TARGET_APP" >&2
    fi
    if [ -e "$LEGACY_BACKUP" ] || [ -e "$TARGET_BACKUP" ]; then
      echo "Previous app copies are at $STAGING" >&2
      return
    fi
  fi
  rm -rf "$STAGING"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

for existing_app in "$LEGACY_APP" "$TARGET_APP"; do
  [ -e "$existing_app" ] || [ -L "$existing_app" ] || continue
  [ -d "$existing_app" ] && [ ! -L "$existing_app" ] ||
    die "Refusing to replace an unexpected path: $existing_app"
  existing_id="$(bundle_id "$existing_app" || true)"
  case "$existing_app:$existing_id" in
    "$TARGET_APP:$BUNDLE_ID"|"$LEGACY_APP:$BUNDLE_ID"|"$LEGACY_APP:app.codexskin.codex") ;;
    *) die "Refusing to replace an unrecognized app: $existing_app" ;;
  esac
done

/usr/bin/ditto "$SOURCE_APP" "$STAGED_APP"
/usr/bin/codesign --verify --deep --strict "$STAGED_APP"

if [ -d "$LEGACY_APP" ] || [ -d "$TARGET_APP" ]; then
  "$STAGED_APP/Contents/MacOS/AutoSkin" --prepare-install "$LEGACY_APP" "$TARGET_APP"
fi
if [ -d "$LEGACY_APP" ]; then
  mv "$LEGACY_APP" "$LEGACY_BACKUP"
fi
if [ -d "$TARGET_APP" ]; then
  mv "$TARGET_APP" "$TARGET_BACKUP"
fi
mv "$STAGED_APP" "$TARGET_APP"

echo "$TARGET_APP"
