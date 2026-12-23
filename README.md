# Kingfisher Server (macOS)

Menu-bar app that runs the Kingfisher server and its private PostgreSQL 18 instance as child processes. It has no window and no Dock icon; everything is in the menu: status, Open Kingfisher, Start/Stop Server, Show Logs, Show Backups, Launch at Login and Quit. The server starts when the app opens.

## Build

Requires Xcode 26+, XcodeGen, Go, Node with npx, and Homebrew with `vips`, `libarchive`, `postgresql@18` and `pgvector`. The built app needs none of them at runtime. The server source is expected at `../silo-server` (override with `KINGFISHER_SERVER_DIR`).

1. `scripts/build-binaries.sh server` builds `Binaries/server` from the server checkout.
2. `scripts/bundle-runtime.sh` builds `Binaries/bundle/`: the server relinked against bundled libraries, PostgreSQL with pgvector, and Silo FFmpeg (downloaded and checked against the SHA-256 pinned in the server source).
3. `scripts/third-party-notices.sh` regenerates `THIRD_PARTY_NOTICES.md` and the bundled licence texts. Run it after every `bundle-runtime.sh`.
4. `xcodegen generate`
5. Open `KingfisherServer.xcodeproj` and run, or build from the command line:

   `xcodebuild -project KingfisherServer.xcodeproj -scheme KingfisherServer -configuration Debug -derivedDataPath build build`

Signing defaults live in `Signing/KingfisherServer.xcconfig`; copy `Signing/Local.xcconfig.sample` to `Signing/Local.xcconfig` to override them.

## Building for another brand

Everything brand-specific is in one file per brand, `Brand/<brand>.xcconfig`:

| Key | Meaning |
|---|---|
| `BRAND_NAME` | Display name. The app is `<name> Server.app`; data is in `~/Library/Application Support/<name>`, logs in `~/Library/Logs/<name>`. |
| `BRAND_SLUG` | Lower-case name for the helper binary (`<slug>-server`), PostgreSQL user and database, log prefix and notary profile (`<slug>-notary`). |
| `BRAND_BUNDLE_ID`, `BRAND_COPYRIGHT` | Bundle identifier and copyright line. |
| `BRAND_APPICON`, `BRAND_MENUBAR_ICON` | Asset catalog names. Empty means no app icon and an SF Symbol in the menu bar. |
| `BRAND_DMG_BACKGROUND` | Path of the disk image background without `.png`; `@2x.png` must exist too. Empty means a plain window. |
| `MACOSX_DEPLOYMENT_TARGET` | Oldest macOS the app declares. The bundled Homebrew libraries need at least the macOS of the Mac that built them. |
| `EXCLUDED_SOURCE_FILE_NAMES` | Files left out of the build. |

Kingfisher is the default. For another brand, set `BRAND` for the scripts and pass the brand file to `xcodebuild`:

    BRAND=silo scripts/build-binaries.sh server
    scripts/bundle-runtime.sh
    BRAND=silo scripts/third-party-notices.sh
    xcodegen generate
    xcodebuild -project KingfisherServer.xcodeproj -scheme KingfisherServer -configuration Debug -derivedDataPath build/silo -xcconfig Brand/silo.xcconfig build
    BRAND=silo scripts/release.sh

The Silo brand has no artwork and leaves out `KingfisherServer/Assets.xcassets`, which holds Kingfisher's icons. To give a brand icons, add an asset catalog for it to the target's `sources` in `project.yml`, set `BRAND_APPICON` and `BRAND_MENUBAR_ICON` to the names in it, and list the other brands' catalogs in their `EXCLUDED_SOURCE_FILE_NAMES`. Put a disk image background in `Packaging/` and name it in `BRAND_DMG_BACKGROUND`.

`scripts/migrate-from-silo.sh` is copied on its own, so it cannot read the brand file: change `BRAND_NAME`, `BRAND_SLUG` and `BRAND_BUNDLE_ID` at its top, or set them in the environment.

The `Build macOS app` workflow (`.github/workflows/build.yml`) builds a disk image on GitHub from a server repository and ref, by hand or called from another workflow. It signs and notarises when the secrets `MACOS_CERTIFICATE_P12` (base64), `MACOS_CERTIFICATE_PASSWORD`, `NOTARY_API_KEY_P8` (base64), `NOTARY_KEY_ID` and `NOTARY_ISSUER_ID` are set; otherwise the image is ad-hoc signed and not notarised.

## Run

Data is kept in `~/Library/Application Support/Kingfisher/` and logs (`server.log`, `postgres.log`) in `~/Library/Logs/Kingfisher/`.

Hidden defaults:

    defaults write com.lanteacorp.kingfisher.server autoStartServer -bool false
    defaults write com.lanteacorp.kingfisher.server port -int 8080

`autoStartServer` defaults to true and `port` to 8080.

## Updates and backups

The first time a new build starts against existing data, the app backs up the database before the server runs its migrations. Once PostgreSQL is up, it writes `~/Library/Application Support/Kingfisher/backups/pre-update-<date>-<old>-to-<new>.dump` (a `pg_dump` custom-format file, private to your user), keeps the three newest and deletes older ones, and then records the build in `last-run.json` next to it. A fresh install has nothing to back up. Show Backups in the menu opens the folder.

If the backup fails, for example because the disk is too full, the server does not start. The menu then offers Retry Backup and Start Without Backup. The server also refuses to start when an older app meets data last used by a newer one, because the older server cannot read a newer database; install the newer app instead.

The backup holds the database only. It does not include the secret key (`secret-key`) or artwork (`server/artwork`). An update does not change either, but copy them separately if you want a complete backup. The server also keeps its own backups (Admin > Backups, nightly, including uploaded artwork); those are a different set, taken on a schedule rather than before an update.

To undo an update, restore the backup with the older app:

1. Quit Kingfisher Server and copy the backup you will restore to another folder, because only the three newest are kept.
2. Put the older app back in Applications, but do not open it yet.
3. Start only PostgreSQL from the older app, restore the database, and stop PostgreSQL again. Replace `<file>` with the backup you want:

       app="/Applications/Kingfisher Server.app/Contents/Resources/postgres/bin"
       base="$HOME/Library/Application Support/Kingfisher/postgres"
       export LC_ALL=en_US.UTF-8
       "$app/pg_ctl" start -w -D "$base/data" -o "-c listen_addresses= -c unix_socket_directories='$base/run' -c port=5432"
       "$app/pg_restore" --create --clean --if-exists --no-owner -h "$base/run" -U kingfisher -d postgres "$HOME/Library/Application Support/Kingfisher/backups/<file>"
       "$app/pg_ctl" stop -D "$base/data" -m fast

   The bundle has no `psql` or `dropdb`, so `--create --clean` connected to the `postgres` database drops the `kingfisher` database, including anything the newer version added, and recreates it from the backup.
4. Delete `last-run.json`. It names the newer build, so the older app would otherwise refuse the data. Without it the older app treats the data as unrecorded, takes a fresh backup and starts.
5. Open the older app.

## Moving from Silo in Docker

`scripts/migrate-from-silo.sh` moves a Silo server that runs in Docker on the same Mac (the single-container image or separate Silo and PostgreSQL containers; local artwork storage) into the app. Copy that one file to the Mac and install the app in `/Applications`, but do not open it yet:

    ./migrate-from-silo.sh                 # checks only, changes nothing
    ./migrate-from-silo.sh migrate         # stops Silo, then copies database, artwork and SECRET_KEY
    ./migrate-from-silo.sh rollback        # starts the Silo containers again

In the single-container image the script first stops only the server inside the container, copies the data from the PostgreSQL that is still running there, and then stops the container. Stop Watchtower or a similar updater before migrating; the script refuses while one runs.

Add `--map /container/path=/host/path` when a library folder is not on a bind mount, for example a network share that Docker mounts itself, and `--replace-existing` to move existing Kingfisher data aside. The Silo containers and their files are left as they are. The database dump stays in `~/Kingfisher-migration`; it holds all accounts, so keep it private. If a run fails, it prints the one `docker` command that brings Silo back. Anything changed in Kingfisher after the move is not in Silo after a rollback.

On a network share (SMB) macOS lists accented names with separate accents and then opens only those, while Silo stored the combined form. The script therefore rewrites the paths on such a share to the Mac's spelling, so scans find the same files; paths on local drives and all titles stay as they are.

The app answers on port 8080 unless the `port` default is set; the script prints the command that keeps Silo's port. Jellyfin and Audiobookshelf apps always use 8096 and 13378.

## Release

Signing and notarisation need a Developer ID certificate, which the repo does not create. Once, you:

1. Create a "Developer ID Application" certificate (Xcode > Settings > Accounts > Manage Certificates, or developer.apple.com) and keep it in the login keychain.
2. Store notarisation credentials with `xcrun notarytool store-credentials kingfisher-notary` (app-specific password or App Store Connect API key).

No App ID registration is needed: the app uses no capabilities or provisioning profile, and its entitlements file is empty (hardened runtime needs none for the app, the Go binary, PostgreSQL, libvips modules or ffmpeg).

Then run `scripts/release.sh`. It builds Release, signs every nested binary and the app with hardened runtime, verifies, notarises and staples the app, packs it into a branded drag-and-drop disk image with `scripts/make-dmg.sh`, then signs, notarises and staples the image and writes `build/Kingfisher Server.dmg` (no version in the name; keep dated copies yourself). Environment overrides: `DEVELOPER_ID_APPLICATION` (identity name), `NOTARY_PROFILE`, `NOTARY_KEY` with `NOTARY_KEY_ID` and `NOTARY_ISSUER` (App Store Connect API key file instead of the profile), `KINGFISHER_BINARIES_DIR`, `SKIP_NOTARIZE=1` to stop after verification, and `SKIP_NOTARIZE=dmg-only` to build the unnotarised image from the existing app in `build/release` without uploading anything.

`scripts/make-dmg.sh <app> <output.dmg>` can also be run on its own. It lays out the image window by scripting Finder, so the first run makes macOS ask once to allow the calling app (Terminal, Claude, ...) to control Finder; allow it in System Settings > Privacy & Security > Automation. The script fails with a message naming this if the permission is denied. The window background is generated into `Packaging/` by `kingfisher-resources/Images/Scripts/generate_assets.py`.

## Licence

`AGPL-3.0-or-later` ([LICENSE](LICENSE)) with the platform library additional permission in [PLATFORM-EXCEPTION.md](PLATFORM-EXCEPTION.md), the same terms as Silo Server. Copyright (C) 2026 LanteaCorp, a Lantea LLC company, and contributors. The licences of the bundled components are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
