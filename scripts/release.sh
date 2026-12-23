#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
repo="$PWD"
. scripts/brand.sh

identity="${DEVELOPER_ID_APPLICATION:-}"
if [ -z "$identity" ]; then
  identity="$(security find-identity -v -p codesigning | sed -nE 's/.*"(Developer ID Application:[^"]*)".*/\1/p' | head -1)"
fi
if [ -z "$identity" ]; then
  echo "error: no \"Developer ID Application\" identity found in the keychain." >&2
  echo "Create one (Xcode > Settings > Accounts > Manage Certificates) or set DEVELOPER_ID_APPLICATION." >&2
  exit 1
fi

profile="${NOTARY_PROFILE:-$brand_slug-notary}"
if [ -n "${NOTARY_KEY:-}" ]; then
  notary_auth=(--key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER")
else
  notary_auth=(--keychain-profile "$profile")
fi
team="$(security find-certificate -c "$identity" -p | openssl x509 -noout -subject -nameopt multiline | awk '/organizationalUnitName/{print $3; exit}')"
derived="build/release"
app="$derived/Build/Products/Release/$brand_name Server.app"

xcodegen generate
rm -rf "$derived"
xcodebuild -project KingfisherServer.xcodeproj -scheme KingfisherServer -configuration Release \
  -xcconfig "$brand_file" \
  -derivedDataPath "$derived" \
  ${KINGFISHER_BINARIES_DIR:+KINGFISHER_BINARIES_DIR="$KINGFISHER_BINARIES_DIR"} \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$identity" DEVELOPMENT_TEAM="$team" \
  OTHER_CODE_SIGN_FLAGS=--timestamp CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
  build

codesign --verify --deep --strict --verbose=2 "$app"
spctl -a -t exec -vv "$app" || true

dmg="build/$brand_name Server.dmg"

build_dmg() {
  DEVELOPER_ID_APPLICATION="$identity" scripts/make-dmg.sh "$app" "$dmg"
}

if [ "${SKIP_NOTARIZE:-}" = "dmg-only" ]; then
  build_dmg
  echo "SKIP_NOTARIZE=dmg-only: built $dmg from the existing app without uploading"
  exit 0
fi

if [ -n "${SKIP_NOTARIZE:-}" ]; then
  echo "SKIP_NOTARIZE set: built and verified $app"
  exit 0
fi

submit_zip="$derived/${brand_name}Server-submit.zip"

notarize() {
  xcrun notarytool submit "$1" "${notary_auth[@]}" --wait | tee "$derived/notary.log"
  grep -q "status: Accepted" "$derived/notary.log" || { echo "error: notarisation was not accepted; see xcrun notarytool log <id>" >&2; exit 1; }
}

ditto -c -k --keepParent "$app" "$submit_zip"
notarize "$submit_zip"
xcrun stapler staple "$app"

build_dmg
notarize "$dmg"
xcrun stapler staple "$dmg"
spctl -a -t open --context context:primary-signature -vv "$dmg"
xcrun stapler validate "$dmg"
echo "Release ready: $dmg"
