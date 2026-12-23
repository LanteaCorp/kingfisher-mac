#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
server="$(cd "${KINGFISHER_SERVER_DIR:-$repo/../silo-server}" && pwd)"
manifest="$repo/build/bundle-manifest.tsv"
out="$repo/Binaries/bundle"
. "$repo/scripts/brand.sh"
[ -s "$manifest" ] && [ -d "$out" ] || { echo "run scripts/bundle-runtime.sh first" >&2; exit 1; }

ffsource="$out/Resources/ffmpeg/share/licenses/silo-ffmpeg/SOURCE"
[ -f "$ffsource" ] || { echo "missing $ffsource" >&2; exit 1; }
formulae="$( { sed -nE 's#.*/Cellar/([^/]+)/.*#\1#p' "$manifest"; sed -nE 's/^  ([^ ]+) [^ ]+$/\1/p' "$ffsource"; } | sort -u)"
brew info --json=v2 $formulae > "$repo/build/brew-info.json"

python3 -I - "$manifest" "$repo/build/brew-info.json" "$(brew --prefix)" "$out/Resources/licenses" "$server" "$repo/THIRD_PARTY_NOTICES.md" "$ffsource" "$brand_name" "$brand_slug" <<'PY'
import json, os, re, shutil, sys
manifest, info, brew, lic, server, notices, ffsource, name_, slug = sys.argv[1:]
groups = {'Server libraries': f'Helpers/{slug}-server, Frameworks/, Resources/vips/',
          'PostgreSQL': 'Resources/postgres/', 'FFmpeg': 'Resources/ffmpeg/'}
def group(dst):
    return 'PostgreSQL' if dst.startswith('Resources/postgres/') else 'FFmpeg' if dst.startswith('Resources/ffmpeg/') else 'Server libraries'
found = {g: {} for g in groups}
for line in open(manifest):
    dst, src = line.rstrip('\n').split('\t')
    m = re.search(r'/Cellar/([^/]+)/([^/]+)/', src)
    if m: found[group(dst)].setdefault(m.group(1), m.group(2))
src = open(ffsource).read()
ffver, ffcommit = re.search(r'^silo-ffmpeg (\S+) (\S+)$', src, re.M).groups()
jf = re.search(r'^jellyfin-ffmpeg (\S+) (\S+)$', src, re.M).groups()
found['FFmpeg'] = dict(re.findall(r'^  (\S+) (\S+)$', src, re.M))
data = {f['name']: f for f in json.load(open(info))['formulae']}
shutil.rmtree(lic, ignore_errors=True)
pat = re.compile(r'^(LICEN[CS]E|COPYING|COPYRIGHT|NOTICE|AUTHORS)', re.I)
nolic, nulls, sizes = [], [], 0
def copy(name, files):
    global sizes
    d = os.path.join(lic, name); os.makedirs(d, exist_ok=True)
    for f in files:
        shutil.copyfile(f, os.path.join(d, os.path.basename(f))); sizes += os.path.getsize(f)
rows = {}
for g, fs in found.items():
    for name, kegver in sorted(fs.items()):
        f = data[name]; keg = os.path.join(brew, 'Cellar', name, kegver)
        if g == 'FFmpeg': files = None
        else: files = [os.path.join(keg, x) for x in sorted(os.listdir(keg)) if pat.match(x) and os.path.isfile(os.path.join(keg, x))]
        if files is None: pass
        elif files: copy(name, files)
        elif name not in nolic:
            nolic.append(name); os.makedirs(os.path.join(lic, name), exist_ok=True)
            with open(os.path.join(lic, name, 'LICENSE.txt'), 'w') as t:
                t.write(f"{name} {kegver} is licensed under {f['license']}.\nLicence text: https://spdx.org/licenses/\nSource: {f['urls']['stable']['url']}\n")
        if f['license'] is None: nulls.append(name)
        url = f['urls']['stable']['url'] if f['versions']['stable'] == re.sub(r'_\d+$', '', kegver) else f"{f['homepage']} (Homebrew {name} {kegver})"
        rows.setdefault(g, []).append(f"| {name} | {re.sub(r'_[0-9]+$', '', kegver)} | {f['license'] or 'UNKNOWN (unset in Homebrew)'} | {f['homepage']} | {url} |")
for x in ('LICENSE', 'THIRD_PARTY_NOTICES.md'):
    copy('server', [os.path.join(server, x)])
with open(notices, 'w') as o:
    o.write(f"""# Third-party notices

{name_} Server for macOS bundles the programs and libraries below. Each is used under its own licence; the full licence texts ship inside the app in `Contents/Resources/licenses/<name>/`.

- **Silo server** (`Contents/Helpers/{slug}-server`): AGPL-3.0-or-later, built from unmodified [Silo](https://github.com/Silo-Server/silo-server) source. Source: https://github.com/Silo-Server/silo-server. The Go and web dependencies compiled into it are listed in that repository's `THIRD_PARTY_NOTICES.md`, shipped as `Contents/Resources/licenses/{slug}-server/THIRD_PARTY_NOTICES.md`.
- **FFmpeg** (`Contents/Resources/ffmpeg/`) is Silo FFmpeg {ffver}, an unmodified release build of https://github.com/Silo-Server/silo-ffmpeg (tag `v{ffver}`, commit `{ffcommit}`), based on jellyfin-ffmpeg {jf[0]} (commit `{jf[1]}`). It is configured with `--enable-gpl --enable-version3`, so `ffmpeg` and `ffprobe` are licensed GPL-3.0-or-later as a whole. Its own licence texts, notices and `SOURCE` file ship in `Contents/Resources/ffmpeg/share/licenses/silo-ffmpeg/`; the libraries it bundles are listed in the FFmpeg section below.
- LGPL-licensed libraries are dynamically linked as separate `.dylib` files and can be replaced by the user.
- The other third-party components are unmodified builds of the Homebrew formulae at the versions listed. Corresponding source is available from the source URLs below, or from the Homebrew formula of the same name and version (https://github.com/Homebrew/homebrew-core).
""")
    for g, where in groups.items():
        o.write(f"\n## {g}\n\nShipped in `Contents/{where.replace(', ', '`, `Contents/')}`.\n\n| Component | Version | Licence (SPDX) | Homepage | Source |\n|---|---|---|---|---|\n")
        if g == 'FFmpeg': o.write(f"| silo-ffmpeg | {ffver} | GPL-3.0-or-later | https://github.com/Silo-Server/silo-ffmpeg | https://github.com/Silo-Server/silo-ffmpeg/tree/v{ffver} |\n")
        o.write('\n'.join(rows.get(g, [])) + '\n')
print(f"components: {sum(len(v) for v in found.values())} rows, {len(set().union(*found.values()))} formulae")
print('licence unset in Homebrew:', ' '.join(sorted(set(nulls))) or 'none')
print('no licence file in keg:', ' '.join(sorted(set(nolic))) or 'none')
print(f'licence texts copied: {sizes // 1024} KiB')
print('GPL/LGPL outside FFmpeg:')
for g in ('Server libraries', 'PostgreSQL'):
    for name, v in sorted(found[g].items()):
        if 'GPL' in (data[name]['license'] or ''): print(f"  {g}: {name} {v} {data[name]['license']}")
PY
