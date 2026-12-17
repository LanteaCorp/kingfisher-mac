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
  local pv
  pv="$(sed -n 's/.*"packageManager": *"pnpm@\([^"]*\)".*/\1/p' "$server/web/package.json")"
  mkdir -p "$repo/build/pnpm-shim"
  printf '#!/bin/sh\nexec npx --yes pnpm@%s "$@"\n' "$pv" > "$repo/build/pnpm-shim/pnpm"
  chmod +x "$repo/build/pnpm-shim/pnpm"
  export PATH="$repo/build/pnpm-shim:$PATH"
  make -C "$server" build GO_LDFLAGS='-s -w -X $(BUILDINFO_PKG).revisionOverride=$(BUILD_REVISION) -X $(BUILDINFO_PKG).dirtyOverride=$(BUILD_DIRTY) -X $(BUILDINFO_PKG).buildNumberOverride=$(BUILD_NUMBER) -X $(BUILDINFO_PKG).builtAtOverride=$(BUILD_DATE)'
  mv "$server/silo" "$out/kingfisher-server"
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
