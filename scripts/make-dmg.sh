#!/bin/bash
set -euo pipefail

if [ $# -ne 2 ]; then
  echo "usage: $0 <path-to-.app> <output.dmg>" >&2
  exit 2
fi

cd "$(dirname "$0")/.."
repo="$PWD"
. scripts/brand.sh

app="$1"
out="$2"
volname="$brand_name Server"
background="$(brand_setting BRAND_DMG_BACKGROUND)"
appname="$(basename "$app")"

[ -d "$app" ] || { echo "error: $app not found" >&2; exit 1; }

work="$(mktemp -d "${TMPDIR:-/tmp}/$brand_slug-dmg.XXXXXX")"
mount="$work/mnt"
rw="$work/rw.dmg"
attached=0

cleanup() {
  if [ "$attached" = 1 ]; then
    hdiutil detach "$mount" -quiet || hdiutil detach "$mount" -force -quiet || true
  fi
  rm -rf "$work"
}
trap cleanup EXIT

if [ -n "$background" ]; then
  tiffutil -cathidpicheck "$background.png" "$background@2x.png" -out "$work/background.tiff"
fi

size_mb=$(( $(du -sm "$app" | awk '{print $1}') + 80 ))
hdiutil create -size "${size_mb}m" -fs HFS+ -volname "$volname" -type UDIF -layout NONE -ov "$rw" >/dev/null
mkdir -p "$mount"
hdiutil attach "$rw" -mountpoint "$mount" -nobrowse -noautoopen -noverify -quiet
attached=1

ditto "$app" "$mount/$appname"
ln -s /Applications "$mount/Applications"
set_background=""
if [ -n "$background" ]; then
  mkdir "$mount/.background"
  cp "$work/background.tiff" "$mount/.background/background.tiff"
  set_background="set background picture of opts to (POSIX file \"$mount/.background/background.tiff\") as alias"
fi

set +e
osa_err="$(osascript 2>&1 <<OSA
tell application "Finder"
  set d to (POSIX file "$mount") as alias
  open d
  set w to container window of d
  set current view of w to icon view
  set toolbar visible of w to false
  set statusbar visible of w to false
  set bounds of w to {200, 120, 860, 548}
  set opts to icon view options of w
  set arrangement of opts to not arranged
  set icon size of opts to 128
  set text size of opts to 13
  $set_background
  set position of item "$appname" of d to {180, 230}
  set position of item "Applications" of d to {480, 230}
  update d without registering applications
  delay 2
  close w
end tell
OSA
)"
osa_status=$?
set -e
if [ $osa_status -ne 0 ]; then
  echo "error: Finder layout step failed: $osa_err" >&2
  if printf '%s' "$osa_err" | grep -Eq -- '-1743|-600|-1712|not authori[sz]ed|timed out'; then
    echo "This usually means macOS has not allowed the calling app (Terminal, Claude, ...) to control Finder." >&2
    echo "Allow it in System Settings > Privacy & Security > Automation (a one-time permission) and run again." >&2
  fi
  exit 1
fi

for _ in $(seq 1 20); do
  [ -s "$mount/.DS_Store" ] && break
  sleep 1
done
[ -s "$mount/.DS_Store" ] || { echo "error: Finder did not write .DS_Store; layout was not saved" >&2; exit 1; }
sync

hdiutil detach "$mount" -quiet
attached=0

rm -f "$out"
mkdir -p "$(dirname "$out")"
hdiutil convert "$rw" -format UDZO -imagekey zlib-level=9 -o "$out" >/dev/null

identity="${DEVELOPER_ID_APPLICATION:-}"
if [ -n "$identity" ]; then
  codesign --force --sign "$identity" --timestamp "$out"
else
  echo "warning: DEVELOPER_ID_APPLICATION not set; $out is unsigned" >&2
fi
echo "Created $out"
