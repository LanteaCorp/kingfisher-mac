# Kingfisher Server (macOS)

Menu-bar app that runs the Kingfisher server and its private PostgreSQL 18 instance as child processes. It has no window and no Dock icon; everything is in the menu: status, Open Kingfisher, Start/Stop Server, Show Logs, Launch at Login and Quit. The server starts when the app opens.

## Build

Requires Xcode 26+, XcodeGen, Go, Node with npx, and Homebrew with `vips`, `libarchive`, `postgresql@18` and `pgvector`. The built app needs none of them at runtime. The server source is expected at `../kingfisher-server` (override with `KINGFISHER_SERVER_DIR`).

1. `scripts/build-binaries.sh server` builds `Binaries/kingfisher-server` from the server checkout.
2. `scripts/bundle-runtime.sh` builds `Binaries/bundle/`: the server relinked against bundled libraries, PostgreSQL with pgvector, and Silo FFmpeg (downloaded and checked against the SHA-256 pinned in the server source).
3. `scripts/third-party-notices.sh` regenerates `THIRD_PARTY_NOTICES.md` and the bundled licence texts. Run it after every `bundle-runtime.sh`.
4. `xcodegen generate`
5. Open `KingfisherServer.xcodeproj` and run, or build from the command line:

   `xcodebuild -project KingfisherServer.xcodeproj -scheme KingfisherServer -configuration Debug -derivedDataPath build build`

Signing defaults live in `Signing/KingfisherServer.xcconfig`; copy `Signing/Local.xcconfig.sample` to `Signing/Local.xcconfig` to override them.

## Run

Data is kept in `~/Library/Application Support/Kingfisher/` and logs (`server.log`, `postgres.log`) in `~/Library/Logs/Kingfisher/`.

Hidden defaults:

    defaults write com.lanteacorp.kingfisher.server autoStartServer -bool false
    defaults write com.lanteacorp.kingfisher.server port -int 8080

`autoStartServer` defaults to true and `port` to 8080.

## Release

Signing and notarisation need a Developer ID certificate, which the repo does not create. Once, you:

1. Create a "Developer ID Application" certificate (Xcode > Settings > Accounts > Manage Certificates, or developer.apple.com) and keep it in the login keychain.
2. Store notarisation credentials with `xcrun notarytool store-credentials kingfisher-notary` (app-specific password or App Store Connect API key).

No App ID registration is needed: the app uses no capabilities or provisioning profile, and its entitlements file is empty (hardened runtime needs none for the app, the Go binary, PostgreSQL, libvips modules or ffmpeg).

Then run `scripts/release.sh`. It builds Release, signs every nested binary and the app with hardened runtime, verifies, notarises, staples and writes `build/Kingfisher-Server-<version>.zip`. Environment overrides: `DEVELOPER_ID_APPLICATION` (identity name), `NOTARY_PROFILE`, `KINGFISHER_BINARIES_DIR`, and `SKIP_NOTARIZE=1` to stop after verification.
