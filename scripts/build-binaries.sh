#!/usr/bin/env bash
set -euo pipefail

target="${1:-server}"
repo="$(cd "$(dirname "$0")/.." && pwd)"
server="$(cd "${KINGFISHER_SERVER_DIR:-$repo/../kingfisher-server}" && pwd)"
out="$repo/Binaries"
mkdir -p "$out"

build_node() {
  make -C "$server" build-node-darwin NODE_DARWIN_OUT="$out/kingfisher-node"
}

build_server() {
  local pc="$(brew --prefix libarchive)/lib/pkgconfig"
  export PKG_CONFIG_PATH="$pc${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
  local inc
  inc="$(pkg-config --variable=includedir vips)"
  if [ ! -f "$inc/vips/vips7compat.h" ]; then
    mkdir -p "$repo/build/vips-compat/vips"
    echo '#define im__print_all vips_object_print_all' > "$repo/build/vips-compat/vips/vips7compat.h"
    export CGO_CFLAGS="-I$repo/build/vips-compat ${CGO_CFLAGS:-}"
  fi
  export CGO_ENABLED=1
  local min
  min="$(sed -n 's/^ *macOS: "\(.*\)"/\1/p' "$repo/project.yml")"
  export MACOSX_DEPLOYMENT_TARGET="$min"
  export CGO_CFLAGS="${CGO_CFLAGS:-} -O2 -g -mmacosx-version-min=$min"
  export CGO_CXXFLAGS="${CGO_CXXFLAGS:-} -O2 -g -mmacosx-version-min=$min"
  export CGO_LDFLAGS="${CGO_LDFLAGS:-} -O2 -g -mmacosx-version-min=$min"
  local pv
  pv="$(sed -n 's/.*"packageManager": *"pnpm@\([^"]*\)".*/\1/p' "$server/web/package.json")"
  mkdir -p "$repo/build/pnpm-shim"
  printf '#!/bin/sh\nexec npx --yes pnpm@%s "$@"\n' "$pv" > "$repo/build/pnpm-shim/pnpm"
  chmod +x "$repo/build/pnpm-shim/pnpm"
  export PATH="$repo/build/pnpm-shim:$PATH"
  make -C "$server" build GO_LDFLAGS='-s -w -X $(BUILDINFO_PKG).revisionOverride=$(BUILD_REVISION) -X $(BUILDINFO_PKG).dirtyOverride=$(BUILD_DIRTY) -X $(BUILDINFO_PKG).buildNumberOverride=$(BUILD_NUMBER) -X $(BUILDINFO_PKG).builtAtOverride=$(BUILD_DATE)'
  mv "$server/silo" "$out/kingfisher-server"
  local rev dirty=false migration
  rev="$(git -C "$server" rev-parse HEAD)"
  [ -z "$(git -C "$server" status --porcelain)" ] || dirty=true
  migration="$(ls "$server/migrations/sql" | sed -n 's/^\([0-9][0-9]*\)_.*\.sql$/\1/p' | awk '{ sub(/^0+/, ""); if ($0 == "") $0 = "0"; print length($0), $0 }' | sort -k1,1n -k2,2 | tail -1 | cut -d' ' -f2)"
  printf '{\n  "revision": "%s",\n  "dirty": %s,\n  "latestMigration": "%s",\n  "builtAt": "%s"\n}\n' \
    "$rev" "$dirty" "$migration" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$out/server-build.json"
}

case "$target" in
  node) build_node ;;
  server) build_server ;;
  all) build_node; build_server ;;
  *) echo "usage: $0 [node|server|all]" >&2; exit 2 ;;
esac

for b in kingfisher-node kingfisher-server; do
  [ -f "$out/$b" ] || continue
  ls -lh "$out/$b" | awk '{print $5, $9}'
  file "$out/$b"
  if [ "$b" = kingfisher-server ]; then
    otool -L "$out/$b" | tail -n +2 | awk '{print $1}' | grep -vE '^(/usr/lib|/System)' || true
  fi
done
