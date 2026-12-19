#!/usr/bin/env bash
set -euo pipefail
#
# Orca Needs You: build the Debug app, install it as ~/Applications/Orca Needs You Debug.app and
# launch it.
#
# Usage: bash scripts/run.sh <build-number> <commit-date>
#
#   git rev-list --count HEAD                            # prints e.g. 12
#   git log -1 --format=%cI                              # prints e.g. 2026-12-18T16:55:11+08:00
#   bash scripts/run.sh 12 2026-12-18T16:55:11+08:00     # then, as its own command
#
# or in one line: bash scripts/run.sh "$(git rev-list --count HEAD)" "$(git log -1 --format=%cI)"
#
# Build only, with no install and no launch (for a headless build check):
#
#   bash scripts/run.sh --build-only /tmp/orca-needs-you-debug-12 12 2026-12-18T16:55:11+08:00
#
# writes "Orca Needs You Debug.app" and "Orca Needs You Debug.zip" into that new folder (it must
# not exist yet) and prints the binary's SHA256 and the signature's CDHash.
#
# The build number and commit date come in as arguments, so the script itself never runs git.
#
# The Debug build gets its OWN identity ("Orca Needs You Debug", a fixed .debug bundle id) so its
# notification permission, settings and menu bar slot never collide with an installed release
# copy. It is signed with the shared "ClipMenu Dev" certificate, never ad hoc, so the designated
# requirement (and with it the notification permission) stays the same from build to build.
APP_NAME="Orca Needs You Debug"
BIN_NAME="OrcaNeedsYou"               # SwiftPM product name (what `swift build` produces)
EXEC_NAME="Orca Needs You Debug"      # the executable inside the bundle, so pkill can't hit Release
DEBUG_ID="com.dragonapp.orca-needs-you.debug"
SIGN_IDENTITY="ClipMenu Dev"
INPUTS="App"                          # Info.plist (and later AppIcon.icns), CONFORMANCE §R16

if [[ ! -f Package.swift || ! -f scripts/run.sh || ! -d "$INPUTS" ]]; then
  echo "error: run this from the repository root: bash scripts/run.sh …" >&2
  exit 2
fi

EXPORT_DIR=""
if [[ "${1:-}" == "--build-only" ]]; then
  if [[ $# -ne 4 ]]; then
    echo "usage: bash scripts/run.sh --build-only <export-dir> <build-number> <commit-date>" >&2
    exit 2
  fi
  EXPORT_DIR="$2"
  shift 2
  if [[ -z "$EXPORT_DIR" || -e "$EXPORT_DIR" ]]; then
    echo "error: the export folder must be a new path, got '$EXPORT_DIR'." >&2
    exit 2
  fi
fi

if [[ $# -ne 2 ]]; then
  echo "usage: bash scripts/run.sh <build-number> <commit-date>" >&2
  echo "       bash scripts/run.sh --build-only <export-dir> <build-number> <commit-date>" >&2
  echo "       the commit count and the commit's ISO 8601 date; see the Usage note at the top." >&2
  exit 2
fi
BUILD="$1"
COMMIT_DATE="$2"
if [[ ! "$BUILD" =~ ^[0-9]+$ ]]; then
  echo "error: build number must be the git commit count, got '$BUILD'." >&2
  exit 2
fi
commit_date_form='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(Z|[+-][0-9]{2}:[0-9]{2})$'
if [[ ! "$COMMIT_DATE" =~ $commit_date_form ]]; then
  echo "error: commit date must be the commit's ISO 8601 timestamp (git log -1 --format=%cI), got '$COMMIT_DATE'." >&2
  exit 2
fi

# The install goes under $HOME: refuse an empty, relative or dotted HOME and a symlinked
# ~/Applications, so it can never land in /Applications or outside the home folder.
absolute_path_form='^[/][^/]'
if [[ ! "$HOME" =~ $absolute_path_form ]]; then
  echo "error: HOME must be set to an absolute path." >&2
  exit 2
fi
dot_component_form='(^|[/])[.][.]?([/]|$)'
if [[ "$HOME" =~ $dot_component_form ]]; then
  echo "error: HOME must not hold a . or .. path component." >&2
  exit 2
fi
if [[ -L "$HOME/Applications" ]]; then
  echo "error: refusing to install through a symlinked Applications folder." >&2
  exit 2
fi

# No -v: the self-signed certificate is not trusted for code signing by default, codesign still
# signs with it, and -v would hide it.
identities=$(security find-identity -p codesigning 2>/dev/null || true)
if [[ "$identities" != *"\"$SIGN_IDENTITY\""* ]]; then
  echo "error: code-signing identity '$SIGN_IDENTITY' not found in the keychain." >&2
  echo "       This script never signs ad hoc: every rebuild would lose the notification permission." >&2
  exit 1
fi

swift build -c debug
BIN_DIR="$(swift build -c debug --show-bin-path)"

APP="$BIN_DIR/$APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN_DIR/$BIN_NAME" "$APP/Contents/MacOS/$EXEC_NAME"
cp "$INPUTS/Info.plist" "$APP/Contents/Info.plist"
PLIST="$APP/Contents/Info.plist"

stamp() {  # Set, or Add when the key is not in the source plist yet
  /usr/libexec/PlistBuddy -c "Set :$1 $2" "$PLIST" 2>/dev/null \
    || /usr/libexec/PlistBuddy -c "Add :$1 string $2" "$PLIST"
}

stamp CFBundleIdentifier "$DEBUG_ID"
stamp CFBundleName "$APP_NAME"
stamp CFBundleDisplayName "$APP_NAME"
stamp CFBundleExecutable "$EXEC_NAME"
# Build number = git commit count; commit date = that commit's own timestamp (CONFORMANCE §R12),
# so About's version line describes one exact commit.
stamp CFBundleVersion "$BUILD"
stamp DragonCommitDate "$COMMIT_DATE"

# The version stays the numeric candidate for the next public release; "Debug" is a channel label.
SHORT=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")
if [[ ! "$SHORT" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "error: CFBundleShortVersionString must be a numeric X.Y.Z candidate, got '$SHORT'" >&2
  exit 1
fi
stamp DragonBuildChannel Debug

# Debug never touches the production appcast: no automatic checks, and no feed at all. The app
# also skips starting the updater and drops Check for Updates from its menu in a Debug build.
/usr/libexec/PlistBuddy -c "Set :SUEnableAutomaticChecks false" "$PLIST" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Add :SUEnableAutomaticChecks bool false" "$PLIST"
/usr/libexec/PlistBuddy -c "Delete :SUFeedURL" "$PLIST" 2>/dev/null || true

# SwiftPM resource bundles (the kit's strings and the app's own) go in Contents/Resources.
cp -R "$BIN_DIR"/*.bundle "$APP/Contents/Resources/" 2>/dev/null || true

# App icon (CFBundleIconFile = AppIcon); scripts/make-app-icon.py draws it.
if [[ -f "$INPUTS/AppIcon.icns" ]]; then
  cp "$INPUTS/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
  stamp CFBundleIconFile AppIcon
fi

# Sparkle.framework (linked by DragonKitUpdates) must sit in Contents/Frameworks. SwiftPM copies
# the copy it linked against next to the binary.
SPARKLE_FW="$BIN_DIR/Sparkle.framework"
if [[ ! -d "$SPARKLE_FW" ]]; then
  echo "error: Sparkle.framework not found in $BIN_DIR; the app cannot launch without it." >&2
  exit 1
fi
cp -R "$SPARKLE_FW" "$APP/Contents/Frameworks/"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/$EXEC_NAME" 2>/dev/null || true

# No --options runtime: a self-signed build with the hardened runtime cannot load Sparkle.
codesign --force --deep --sign "$SIGN_IDENTITY" "$APP"
echo "Signed with '$SIGN_IDENTITY'."

if [[ -n "$EXPORT_DIR" ]]; then
  mkdir -p "$EXPORT_DIR"
  EXPORTED="$EXPORT_DIR/$APP_NAME.app"
  ZIP="$EXPORT_DIR/$APP_NAME.zip"
  ditto "$APP" "$EXPORTED"
  rm -rf "$APP"
  ditto -c -k --sequesterRsrc --keepParent "$EXPORTED" "$ZIP"
  codesign --verify --deep --strict "$EXPORTED"
  PLIST="$EXPORTED/Contents/Info.plist"
  echo
  echo "Built \"$APP_NAME\" (not installed, not launched)"
  echo "  App:            $EXPORTED"
  echo "  Zip:            $ZIP"
  echo "  id:             $(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$PLIST")"
  echo "  version:        $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
  echo "  build:          $(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
  echo "  commit date:    $(/usr/libexec/PlistBuddy -c 'Print :DragonCommitDate' "$PLIST")"
  echo "  signed by:      $(codesign -dvv "$EXPORTED" 2>&1 | sed -n 's/^Authority=//p' | head -1)"
  echo "  requirement:    $(codesign -d -r - "$EXPORTED" 2>&1 | sed -n 's/^designated => //p')"
  echo "  CDHash:         $(codesign -dvvv "$EXPORTED" 2>&1 | sed -n 's/^CDHash=//p')"
  echo "  binary SHA256:  $(/sbin/sha256sum "$EXPORTED/Contents/MacOS/$EXEC_NAME" | cut -d' ' -f1)"
  exit 0
fi

# Guards before anything is stopped or replaced: only ever the Debug name and id.
if [[ "$APP_NAME" != "Orca Needs You Debug" || "$EXEC_NAME" != "Orca Needs You Debug" ]]; then
  echo "error: refusing to stop or replace a non-Debug name: $APP_NAME / $EXEC_NAME" >&2
  exit 1
fi
if [[ "$DEBUG_ID" != "com.dragonapp.orca-needs-you.debug" ]]; then
  echo "error: refusing to stop or replace a non-Debug bundle id: $DEBUG_ID" >&2
  exit 1
fi
echo "==> Quitting any running ${APP_NAME}…"
if pgrep -x "$EXEC_NAME" >/dev/null; then
  pkill -x "$EXEC_NAME" || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    pgrep -x "$EXEC_NAME" >/dev/null || break
    sleep 0.5
  done
  pkill -9 -x "$EXEC_NAME" 2>/dev/null || true
fi

INSTALLED="$HOME/Applications/$APP_NAME.app"
echo "==> Installing $INSTALLED"
mkdir -p "$HOME/Applications"
if [[ "$HOME/Applications" -ef /Applications ]]; then
  echo "error: HOME/Applications resolves to the system Applications folder; refusing to install there." >&2
  exit 2
fi
if [[ -e "$INSTALLED" ]]; then
  installed_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$INSTALLED/Contents/Info.plist" 2>/dev/null || true)
  if [[ "$installed_id" != "$DEBUG_ID" ]]; then
    echo "error: $INSTALLED has bundle id '$installed_id', not '$DEBUG_ID'; refusing to replace it." >&2
    exit 1
  fi
fi
rm -rf "$INSTALLED"
ditto "$APP" "$INSTALLED"
rm -rf "$APP"   # one bundle per checkout: the installed copy
open -n "$INSTALLED"

PLIST="$INSTALLED/Contents/Info.plist"
echo
echo "Launched \"$APP_NAME\""
echo "  id:          $(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$PLIST")"
echo "  name:        $(/usr/libexec/PlistBuddy -c 'Print :CFBundleName' "$PLIST")"
echo "  version:     $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
echo "  build:       $(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
echo "  commit date: $(/usr/libexec/PlistBuddy -c 'Print :DragonCommitDate' "$PLIST")"
echo "  channel:     $(/usr/libexec/PlistBuddy -c 'Print :DragonBuildChannel' "$PLIST")"
echo "  executable:  $(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$PLIST")"
if codesign --verify --deep --strict "$INSTALLED" 2>/dev/null; then
  echo "  signature:   OK"
else
  echo "  signature:   FAILED"
fi
echo "  requirement: $(codesign -d -r - "$INSTALLED" 2>&1 | sed -n 's/^designated => //p')"
echo "  path:        $INSTALLED"
echo
echo "Notifications are allowed for \"$APP_NAME\" separately from the installed release copy."
