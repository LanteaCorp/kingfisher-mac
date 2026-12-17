#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

identity="${DEVELOPER_ID_APPLICATION:-}"
if [ -z "$identity" ]; then
  identity="$(security find-identity -v -p codesigning | sed -nE 's/.*"(Developer ID Application:[^"]*)".*/\1/p' | head -1)"
fi
if [ -z "$identity" ]; then
  echo "error: no \"Developer ID Application\" identity found in the keychain." >&2
  echo "Create one (Xcode > Settings > Accounts > Manage Certificates) or set DEVELOPER_ID_APPLICATION." >&2
  exit 1
fi

profile="${NOTARY_PROFILE:-kingfisher-notary}"
team="$(security find-certificate -c "$identity" -p | openssl x509 -noout -subject -nameopt multiline | awk '/organizationalUnitName/{print $3; exit}')"
derived="build/release"
app="$derived/Build/Products/Release/Kingfisher Server.app"

xcodegen generate
rm -rf "$derived"
xcodebuild -project KingfisherServer.xcodeproj -scheme KingfisherServer -configuration Release \
  -derivedDataPath "$derived" \
  ${KINGFISHER_BINARIES_DIR:+KINGFISHER_BINARIES_DIR="$KINGFISHER_BINARIES_DIR"} \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$identity" DEVELOPMENT_TEAM="$team" \
  OTHER_CODE_SIGN_FLAGS=--timestamp \
  build

codesign --verify --deep --strict --verbose=2 "$app"
spctl -a -t exec -vv "$app" || true

if [ -n "${SKIP_NOTARIZE:-}" ]; then
  echo "SKIP_NOTARIZE set: built and verified $app"
  exit 0
fi

version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")"
submit_zip="$derived/KingfisherServer-submit.zip"
final_zip="build/Kingfisher-Server-$version.zip"

ditto -c -k --keepParent "$app" "$submit_zip"
xcrun notarytool submit "$submit_zip" --keychain-profile "$profile" --wait
xcrun stapler staple "$app"
rm -f "$final_zip"
ditto -c -k --keepParent "$app" "$final_zip"
echo "Release ready: $final_zip"
