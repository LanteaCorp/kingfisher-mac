#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
brew="$(brew --prefix)"
pgc="$brew/opt/postgresql@18/bin/pg_config"
siloffmpeg="$(cd "${KINGFISHER_SERVER_DIR:-$repo/../kingfisher-server}" && pwd)/internal/siloffmpeg/siloffmpeg.go"
out="$repo/Binaries/bundle"
manifest="$repo/build/bundle-manifest.tsv"
server="$repo/Binaries/kingfisher-server"
[ -x "$server" ] && [ -x "$pgc" ] && [ -f "$siloffmpeg" ] || { echo "missing kingfisher-server, postgresql@18 or $siloffmpeg" >&2; exit 1; }
[ -f "$repo/Binaries/server-build.json" ] || { echo "missing Binaries/server-build.json, run scripts/build-binaries.sh server" >&2; exit 1; }

rm -rf "$out"
mkdir -p "$out/Helpers" "$out/Frameworks" "$(dirname "$manifest")"
: > "$manifest"

relocate() {
  python3 -I - "$out" "$manifest" "$@" <<'PY'
import os, shutil, subprocess, sys
out, manifest, libdir, pairs = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4:]
def run(*a): return subprocess.check_output(a, text=True)
def refs(f):
    ident = run('otool', '-D', f).splitlines()[1:]
    lines = [l.strip().rsplit(' (', 1)[0] for l in run('otool', '-L', f).splitlines()[1:]]
    return [r for r in lines if r not in ident]
def rpaths(f):
    l = run('otool', '-l', f).splitlines()
    return [l[i + 2].split()[1] for i, x in enumerate(l) if x.strip() == 'cmd LC_RPATH']
def resolve(ref, src):
    d = os.path.dirname(src)
    if ref.startswith('@rpath/'):
        cands = [os.path.join(p.replace('@loader_path', d).replace('@executable_path', d), ref[7:]) for p in rpaths(src)]
    else:
        cands = [ref.replace('@loader_path', d).replace('@executable_path', d)]
    for c in cands:
        if os.path.exists(c): return os.path.realpath(c)
    sys.exit(f'unresolved {ref} in {src}')
seen, queue = {}, [(pairs[i], pairs[i + 1]) for i in range(0, len(pairs), 2)]
while queue:
    dst, src = queue.pop()
    with open(manifest, 'a') as m: m.write(f'{os.path.relpath(dst, out)}\t{src}\n')
    os.chmod(dst, 0o755)
    args = []
    if dst.startswith(libdir + '/') and os.path.dirname(dst) == libdir:
        args += ['-id', '@rpath/' + os.path.basename(dst)]
    for r in refs(dst):
        if r.startswith(('/usr/lib/', '/System/')): continue
        real, name = resolve(r, src), os.path.basename(r)
        if seen.setdefault(name, real) != real: sys.exit(f'name clash {name}: {seen[name]} vs {real}')
        target = os.path.join(libdir, name)
        if not os.path.exists(target):
            shutil.copyfile(real, target)
            queue.append((target, real))
        args += ['-change', r, '@loader_path/' + os.path.relpath(target, os.path.dirname(dst))]
    for p in rpaths(dst):
        if not p.startswith('@'): args += ['-delete_rpath', p]
    if args: subprocess.run(['install_name_tool', *args, dst], check=True, stderr=subprocess.DEVNULL)
    subprocess.run(['codesign', '--force', '--sign', '-', dst], check=True, stderr=subprocess.DEVNULL)
PY
}

check() {
  python3 -I - "$out" <<'PY'
import os, subprocess, sys
bad = 0
for root, _, files in os.walk(sys.argv[1]):
    for n in files:
        f = os.path.join(root, n)
        if os.path.islink(f): continue
        with open(f, 'rb') as h:
            if h.read(4) not in (b'\xcf\xfa\xed\xfe', b'\xca\xfe\xba\xbe'): continue
        out = subprocess.check_output(['otool', '-L', '-l', f], text=True)
        for l in out.splitlines():
            l = l.strip()
            if '/opt/homebrew' in l or '/usr/local' in l:
                print(f'homebrew ref {f}: {l}'); bad = 1
            p = l.rsplit(' (', 1)[0]
            if p.startswith(('@loader_path/', '@executable_path/')):
                t = os.path.join(os.path.dirname(f), p.split('/', 1)[1])
                if not os.path.isfile(t): print(f'dangling {f}: {p}'); bad = 1
        if subprocess.run(['codesign', '-v', f], capture_output=True).returncode:
            print(f'bad signature {f}'); bad = 1
sys.exit(bad)
PY
}

vmods="$(echo "$brew"/opt/vips/lib/vips-modules-*)"
vmo="$out/Resources/vips/lib/$(basename "$vmods")"
mkdir -p "$vmo"
cp "$server" "$out/Helpers/kingfisher-server"
mkdir -p "$out/Resources"
cp "$repo/Binaries/server-build.json" "$out/Resources/server-build.json"
cp "$vmods/vips-heif.dylib" "$vmo/"
relocate "$out/Frameworks" "$out/Helpers/kingfisher-server" "$server" "$vmo/vips-heif.dylib" "$(realpath "$vmods/vips-heif.dylib")"

pg="$out/Resources/postgres"
bindir="$("$pgc" --bindir)" sharedir="$("$pgc" --sharedir)" pkglibdir="$("$pgc" --pkglibdir)"
for d in "$bindir" "$sharedir" "$pkglibdir"; do [[ "$d" == "$brew/"* ]] || { echo "unexpected postgres dir $d" >&2; exit 1; }; done
pgbin="$pg/${bindir#"$brew/"}" pgmod="$pg/${pkglibdir#"$brew/"}"
mkdir -p "$pgbin" "$pgmod" "$pg/${sharedir#"$brew/"}"
cp -RL "$sharedir/." "$pg/${sharedir#"$brew/"}"
ln -s "${bindir#"$brew/"}" "$pg/bin"
set --
for b in postgres initdb pg_ctl pg_isready createdb pg_dump pg_restore; do
  cp "$bindir/$b" "$pgbin/$b"; set -- "$@" "$pgbin/$b" "$bindir/$b"
done
for m in "$pkglibdir"/*.dylib; do
  n="$(basename "$m")"
  [[ "$n" == lib* || "$n" == *pl*perl* || "$n" == pltcl* ]] && continue
  cp -L "$m" "$pgmod/$n"; set -- "$@" "$pgmod/$n" "$(realpath "$m")"
done
relocate "$pg/lib" "$@"

read -r ffver ffurl ffsha < <(python3 -I - "$siloffmpeg" <<'PY'
import re, sys
src = open(sys.argv[1]).read()
def const(name):
    m = re.search(r'const ' + name + r' = ((?:"[^"]*"|\w+)(?:\s*\+\s*(?:"[^"]*"|\w+))*)', src)
    if not m: sys.exit(f'cannot parse {name}')
    return ''.join(t[1:-1] if t.startswith('"') else const(t) for t in re.findall(r'"[^"]*"|\w+', m.group(1)))
print(const('MacOSVersion'), const('MacOSArchiveURL'), const('MacOSArchiveSHA256'))
PY
)
[[ "$ffsha" =~ ^[0-9a-f]{64}$ ]] || { echo "bad Silo FFmpeg SHA-256 '$ffsha'" >&2; exit 1; }
ffcache="$repo/build/silo-ffmpeg"
ffarc="$ffcache/$(basename "$ffurl")"
mkdir -p "$ffcache"
if [ ! -f "$ffarc" ]; then curl -fL --retry 3 -o "$ffarc.part" "$ffurl"; mv "$ffarc.part" "$ffarc"; fi
got="$(shasum -a 256 "$ffarc" | cut -d' ' -f1)"
[ "$got" = "$ffsha" ] || { rm -f "$ffarc"; echo "Silo FFmpeg $ffver: SHA-256 $got, expected $ffsha" >&2; exit 1; }
ffx="$ffcache/extract"
rm -rf "$ffx"; mkdir -p "$ffx"
python3 -I - "$ffarc" "$ffx" <<'PY'
import os, sys, tarfile
with tarfile.open(sys.argv[1], 'r:gz') as t:
    for m in t.getmembers():
        n = os.path.normpath(m.name)
        if not (n == 'silo-ffmpeg' or n.startswith('silo-ffmpeg/')) or n.startswith('/') or '..' in n.split('/') or not (m.isdir() or m.isfile()):
            sys.exit(f'unexpected archive entry {m.name}')
        m.mode &= 0o755
    t.extractall(sys.argv[2])
PY
ffo="$out/Resources/ffmpeg"
mkdir -p "$ffo/bin" "$ffo/lib" "$out/Resources/etc"
cp -R "$ffx/silo-ffmpeg/share" "$ffo/share"
echo "$ffver" > "$ffo/VERSION"
set --
for b in ffmpeg ffprobe; do cp "$ffx/silo-ffmpeg/bin/$b" "$ffo/bin/$b"; set -- "$@" "$ffo/bin/$b" "$ffx/silo-ffmpeg/bin/$b"; done
relocate "$ffo/lib" "$@"
rm -rf "$ffx"
cp -RL "$brew/etc/fonts" "$out/Resources/etc/fonts"
fc="$out/Resources/etc/fonts"
sed -i '' -e "s#<cachedir>$brew/var/cache/fontconfig</cachedir>#<cachedir>~/Library/Caches/fontconfig</cachedir>#" \
  -e 's#<dir prefix="xdg">fonts</dir>#<dir>~/.local/share/fonts</dir>#' \
  -e 's#<include ignore_missing="yes">conf.d</include>#<include ignore_missing="yes" prefix="relative">conf.d</include>#' "$fc/fonts.conf"
printf '<?xml version="1.0"?>\n<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">\n<fontconfig/>\n' > "$fc/local.conf"
mkdir -p "$out/Resources/etc/no-modules"
rm "$fc/conf.d/README"
: > "$out/Resources/etc/openssl.cnf"

check
for d in Frameworks Resources/postgres Resources/ffmpeg; do du -sh "$out/$d"; done
find "$out" -name '*.dylib' -type f | wc -l | xargs echo dylibs:
