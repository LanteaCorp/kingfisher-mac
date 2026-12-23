# Third-party notices

Kingfisher Server for macOS bundles the programs and libraries below. Each is used under its own licence; the full licence texts ship inside the app in `Contents/Resources/licenses/<name>/`.

- **Silo server** (`Contents/Helpers/kingfisher-server`): AGPL-3.0-or-later, built from unmodified [Silo](https://github.com/Silo-Server/silo-server) source. Source: https://github.com/Silo-Server/silo-server. The Go and web dependencies compiled into it are listed in that repository's `THIRD_PARTY_NOTICES.md`, shipped as `Contents/Resources/licenses/kingfisher-server/THIRD_PARTY_NOTICES.md`.
- **FFmpeg** (`Contents/Resources/ffmpeg/`) is Silo FFmpeg 8.1.3-silo8, an unmodified release build of https://github.com/Silo-Server/silo-ffmpeg (tag `v8.1.3-silo8`, commit `60dc9850fa8b7e6255a9035b2fe78553edf81b51`), based on jellyfin-ffmpeg v8.1.3-2 (commit `7250de8375a4959ac1c25c139ce9789fdac199fb`). It is configured with `--enable-gpl --enable-version3`, so `ffmpeg` and `ffprobe` are licensed GPL-3.0-or-later as a whole. Its own licence texts, notices and `SOURCE` file ship in `Contents/Resources/ffmpeg/share/licenses/silo-ffmpeg/`; the libraries it bundles are listed in the FFmpeg section below.
- LGPL-licensed libraries are dynamically linked as separate `.dylib` files and can be replaced by the user.
- The other third-party components are unmodified builds of the Homebrew formulae at the versions listed. Corresponding source is available from the source URLs below, or from the Homebrew formula of the same name and version (https://github.com/Homebrew/homebrew-core).

## Server libraries

Shipped in `Contents/Helpers/kingfisher-server`, `Contents/Frameworks/`, `Contents/Resources/vips/`.

| Component | Version | Licence (SPDX) | Homepage | Source |
|---|---|---|---|---|
| aom | 3.15.3 | BSD-2-Clause | https://aomedia.googlesource.com/aom | https://aomedia.googlesource.com/aom.git |
| brotli | 1.2.1 | MIT | https://github.com/google/brotli | https://github.com/google/brotli/archive/refs/tags/v1.2.1.tar.gz |
| cairo | 1.18.6 | LGPL-2.1-only OR MPL-1.1 | https://cairographics.org/ | https://cairographics.org/releases/cairo-1.18.6.tar.xz |
| cfitsio | 4.7.0 | CFITSIO | https://heasarc.gsfc.nasa.gov/docs/software/fitsio/fitsio.html | https://heasarc.gsfc.nasa.gov/FTP/software/fitsio/c/cfitsio-4.7.0.tar.gz |
| cgif | 0.5.4 | MIT | https://github.com/dloebl/cgif | https://github.com/dloebl/cgif/archive/refs/tags/v0.5.4.tar.gz |
| fftw | 3.3.11 | GPL-2.0-or-later AND BSD-2-Clause | https://fftw.org | https://fftw.org/fftw-3.3.11.tar.gz |
| fontconfig | 2.18.4 | HPND-sell-variant AND Unicode-3.0 AND MIT-Modern-Variant AND MIT AND LicenseRef-Homebrew-public-domain | https://wiki.freedesktop.org/www/Software/fontconfig/ | https://gitlab.freedesktop.org/fontconfig/fontconfig/-/archive/2.18.4/fontconfig-2.18.4.tar.gz |
| freetype | 2.15.0 | FTL | https://www.freetype.org/ | https://downloads.sourceforge.net/project/freetype/freetype2/2.15.0/freetype-2.15.0.tar.xz |
| fribidi | 1.0.18 | GPL-2.0-or-later AND LGPL-2.1-or-later | https://github.com/fribidi/fribidi | https://github.com/fribidi/fribidi/releases/download/v1.0.18/fribidi-1.0.18.tar.xz |
| gdk-pixbuf | 2.44.8 | LGPL-2.1-or-later | https://gtk.org | https://download.gnome.org/sources/gdk-pixbuf/2.44/gdk-pixbuf-2.44.8.tar.xz |
| gettext | 1.0 | GPL-3.0-or-later AND LGPL-2.1-or-later | https://www.gnu.org/software/gettext/ | https://ftpmirror.gnu.org/gettext/gettext-1.0.tar.gz |
| glib | 2.90.2 | LGPL-2.1-or-later | https://docs.gtk.org/glib/ | https://download.gnome.org/sources/glib/2.90/glib-2.90.2.tar.xz |
| graphite2 | 1.3.15 | MIT OR MPL-2.0 OR LGPL-2.1-or-later OR GPL-2.0-or-later | https://graphite.sil.org/ | https://github.com/silnrsi/graphite/releases/download/1.3.15/graphite2-1.3.15.tgz |
| harfbuzz | 15.2.0 | MIT | https://github.com/harfbuzz/harfbuzz | https://github.com/harfbuzz/harfbuzz/releases/download/15.2.0/harfbuzz-15.2.0.tar.xz |
| hdf5 | 2.3.0 | BSD-3-Clause | https://www.hdfgroup.org/solutions/hdf5/ | https://github.com/HDFGroup/hdf5/releases/download/2.3.0/hdf5-2.3.0.tar.gz |
| highway | 1.4.0 | Apache-2.0 OR BSD-3-Clause | https://github.com/google/highway | https://github.com/google/highway/archive/refs/tags/1.4.0.tar.gz |
| imath | 3.2.3 | BSD-3-Clause | https://imath.readthedocs.io/en/latest/ | https://github.com/AcademySoftwareFoundation/Imath/archive/refs/tags/v3.2.3.tar.gz |
| jpeg-turbo | 3.2.1 | IJG AND Zlib AND BSD-3-Clause | https://www.libjpeg-turbo.org/ | https://github.com/libjpeg-turbo/libjpeg-turbo/releases/download/3.2.1/libjpeg-turbo-3.2.1.tar.gz |
| libaec | 1.1.8 | BSD-2-Clause | https://github.com/Deutsches-Klimarechenzentrum/libaec | https://github.com/Deutsches-Klimarechenzentrum/libaec/releases/download/v1.1.8/libaec-1.1.8.tar.gz |
| libarchive | 3.8.11 | BSD-2-Clause | https://www.libarchive.org | https://www.libarchive.org/downloads/libarchive-3.8.11.tar.xz |
| libb2 | 0.98.1 | CC0-1.0 | https://blake2.net/ | https://github.com/BLAKE2/libb2/releases/download/v0.98.1/libb2-0.98.1.tar.gz |
| libdatrie | 0.2.14 | LGPL-2.1-or-later | https://github.com/tlwg/libdatrie | https://github.com/tlwg/libdatrie/releases/download/v0.2.14/libdatrie-0.2.14.tar.xz |
| libde265 | 1.1.3 | LGPL-3.0-or-later | https://github.com/strukturag/libde265 | https://github.com/strukturag/libde265/releases/download/v1.1.3/libde265-1.1.3.tar.gz |
| libdeflate | 1.27 | MIT | https://github.com/ebiggers/libdeflate | https://github.com/ebiggers/libdeflate/archive/refs/tags/v1.27.tar.gz |
| libexif | 0.6.26 | LGPL-2.1-or-later AND LGPL-2.0-or-later | https://libexif.github.io/ | https://github.com/libexif/libexif/releases/download/v0.6.26/libexif-0.6.26.tar.bz2 |
| libheif | 1.23.7 | LGPL-3.0-or-later | https://www.libde265.org/ | https://github.com/strukturag/libheif/releases/download/v1.23.7/libheif-1.23.7.tar.gz |
| libimagequant | 4.4.1 | GPL-3.0-or-later AND HPND | https://pngquant.org/lib/ | https://github.com/ImageOptim/libimagequant/archive/refs/tags/4.4.1.tar.gz |
| libmatio | 1.6.0 | BSD-2-Clause | https://matio.sourceforge.net/ | https://github.com/tbeu/matio/releases/download/v1.6.0/matio-1.6.0.tar.gz |
| libomp | 23.1.8 | MIT | https://openmp.llvm.org/ | https://github.com/llvm/llvm-project/releases/download/llvmorg-23.1.8/llvm-project-23.1.8.src.tar.xz |
| libpng | 1.6.59 | libpng-2.0 | https://www.libpng.org/pub/png/libpng.html | https://downloads.sourceforge.net/project/libpng/libpng16/1.6.59/libpng-1.6.59.tar.xz |
| libraw | 0.22.3 | LGPL-2.1-only OR CDDL-1.0 | https://www.libraw.org/ | https://www.libraw.org/data/LibRaw-0.22.3.tar.gz |
| librsvg | 2.63.5 | LGPL-2.1-or-later | https://wiki.gnome.org/Projects/LibRsvg | https://download.gnome.org/sources/librsvg/2.63/librsvg-2.63.5.tar.xz |
| libthai | 0.1.30 | LGPL-2.1-or-later | https://linux.thai.net/projects/libthai | https://linux.thai.net/pub/thailinux/software/libthai/libthai-0.1.30.tar.xz |
| libtiff | 4.7.2 | libtiff | https://libtiff.gitlab.io/libtiff/ | https://download.osgeo.org/libtiff/tiff-4.7.2.tar.gz |
| libultrahdr | 2.0.2 | Apache-2.0 | https://developer.android.com/media/platform/hdr-image-format | https://github.com/google/libultrahdr/archive/refs/tags/v2.0.2.tar.gz |
| libvmaf | 3.2.1 | BSD-2-Clause-Patent | https://github.com/Netflix/vmaf | https://github.com/Netflix/vmaf/archive/refs/tags/v3.2.1.tar.gz |
| libx11 | 1.8.14 | MIT | https://www.x.org/ | https://xorg.freedesktop.org/archive/individual/lib/libX11-1.8.14.tar.gz |
| libxau | 1.0.12 | MIT | https://www.x.org/ | https://xorg.freedesktop.org/archive/individual/lib/libXau-1.0.12.tar.xz |
| libxcb | 1.17.0 | MIT | https://www.x.org/ | https://xorg.freedesktop.org/archive/individual/lib/libxcb-1.17.0.tar.xz |
| libxdmcp | 1.1.5 | MIT | https://www.x.org/ | https://xorg.freedesktop.org/archive/individual/lib/libXdmcp-1.1.5.tar.xz |
| libxext | 1.3.7 | MIT | https://www.x.org/ | https://xorg.freedesktop.org/archive/individual/lib/libXext-1.3.7.tar.gz |
| libxrender | 0.9.13 | MIT | https://www.x.org/ | https://xorg.freedesktop.org/archive/individual/lib/libXrender-0.9.13.tar.gz |
| little-cms2 | 2.20 | MIT | https://www.littlecms.com/ | https://downloads.sourceforge.net/project/lcms/lcms/2.20/lcms2-2.20.tar.gz |
| lz4 | 1.11.1 | BSD-2-Clause | https://lz4.github.io/lz4/ | https://github.com/lz4/lz4/archive/refs/tags/v1.11.1.tar.gz |
| mozjpeg | 4.1.5 | IJG AND Zlib AND BSD-3-Clause | https://github.com/mozilla/mozjpeg | https://github.com/mozilla/mozjpeg/archive/refs/tags/v4.1.5.tar.gz |
| openexr | 3.5.5 | BSD-3-Clause | https://www.openexr.com/ | https://github.com/AcademySoftwareFoundation/openexr/archive/refs/tags/v3.5.5.tar.gz |
| openjpeg | 2.5.4 | BSD-2-Clause | https://www.openjpeg.org/ | https://github.com/uclouvain/openjpeg/archive/refs/tags/v2.5.4.tar.gz |
| openjph | 0.33.0 | BSD-2-Clause | https://github.com/aous72/OpenJPH | https://github.com/aous72/OpenJPH/archive/refs/tags/0.33.0.tar.gz |
| pango | 1.59.0 | LGPL-2.0-or-later | https://www.gtk.org/docs/architecture/pango | https://download.gnome.org/sources/pango/1.59/pango-1.59.0.tar.xz |
| pcre2 | 10.49 | BSD-3-Clause | https://www.pcre.org/ | https://github.com/PCRE2Project/pcre2/releases/download/pcre2-10.49/pcre2-10.49.tar.bz2 |
| pixman | 0.46.4 | MIT | https://cairographics.org/ | https://cairographics.org/releases/pixman-0.46.4.tar.gz |
| vips | 8.19.0 | LGPL-2.1-or-later | https://github.com/libvips/libvips | https://github.com/libvips/libvips/releases/download/v8.19.0/vips-8.19.0.tar.xz |
| webp | 1.6.0 | BSD-3-Clause | https://developers.google.com/speed/webp/ | https://storage.googleapis.com/downloads.webmproject.org/releases/webp/libwebp-1.6.0.tar.gz |
| x265 | 4.4 | GPL-2.0-or-later | https://github.com/Multicorewareinc/x265 | https://github.com/Multicorewareinc/x265/releases/download/4.4/x265_4.4.tar.gz |
| xz | 5.8.5 | 0BSD AND GPL-2.0-or-later | https://tukaani.org/xz/ | https://github.com/tukaani-project/xz/releases/download/v5.8.5/xz-5.8.5.tar.gz |
| zstd | 1.6.0 | (BSD-3-Clause OR GPL-2.0-only) AND BSD-2-Clause AND MIT | https://meta.github.io/zstd/ | https://github.com/meta/zstd/archive/refs/tags/v1.6.0.tar.gz |

## PostgreSQL

Shipped in `Contents/Resources/postgres/`.

| Component | Version | Licence (SPDX) | Homepage | Source |
|---|---|---|---|---|
| gettext | 1.0 | GPL-3.0-or-later AND LGPL-2.1-or-later | https://www.gnu.org/software/gettext/ | https://ftpmirror.gnu.org/gettext/gettext-1.0.tar.gz |
| icu4c@79 | 79.1 | Unicode-3.0 | https://icu.unicode.org/home | https://github.com/unicode-org/icu/releases/download/release-79.1/icu4c-79.1-sources.tgz |
| krb5 | 1.22.4 | BSD-2-Clause AND BSD-2-Clause-first-lines AND BSD-3-Clause AND BSD-4-Clause AND Brian-Gladman-2-Clause AND CMU-Mach-nodoc AND FSFULLRWD AND HPND AND HPND-export2-US AND HPND-export-US AND HPND-export-US-acknowledgement AND HPND-export-US-modify AND ISC AND MIT AND MIT-CMU AND OLDAP-2.8 AND OpenVision AND (BSD-2-Clause OR GPL-2.0-or-later) | https://web.mit.edu/kerberos/ | https://kerberos.org/dist/krb5/1.22/krb5-1.22.4.tar.gz |
| lz4 | 1.11.1 | BSD-2-Clause | https://lz4.github.io/lz4/ | https://github.com/lz4/lz4/archive/refs/tags/v1.11.1.tar.gz |
| openssl@4 | 4.1.1 | Apache-2.0 | https://openssl-library.org | https://github.com/openssl/openssl/releases/download/openssl-4.1.1/openssl-4.1.1.tar.gz |
| pgvector | 1.0.0 | PostgreSQL | https://github.com/pgvector/pgvector | https://github.com/pgvector/pgvector/archive/refs/tags/v1.0.0.tar.gz |
| postgresql@18 | 18.7 | PostgreSQL | https://www.postgresql.org/ | https://ftp.postgresql.org/pub/source/v18.7/postgresql-18.7.tar.bz2 |
| zstd | 1.6.0 | (BSD-3-Clause OR GPL-2.0-only) AND BSD-2-Clause AND MIT | https://meta.github.io/zstd/ | https://github.com/meta/zstd/archive/refs/tags/v1.6.0.tar.gz |

## FFmpeg

Shipped in `Contents/Resources/ffmpeg/`.

| Component | Version | Licence (SPDX) | Homepage | Source |
|---|---|---|---|---|
| silo-ffmpeg | 8.1.3-silo8 | GPL-3.0-or-later | https://github.com/Silo-Server/silo-ffmpeg | https://github.com/Silo-Server/silo-ffmpeg/tree/v8.1.3-silo8 |
| brotli | 1.2.1 | MIT | https://github.com/google/brotli | https://github.com/google/brotli/archive/refs/tags/v1.2.1.tar.gz |
| dav1d | 1.5.5 | BSD-2-Clause | https://code.videolan.org/videolan/dav1d | https://code.videolan.org/videolan/dav1d/-/archive/1.5.5/dav1d-1.5.5.tar.bz2 |
| freetype | 2.15.0 | FTL | https://www.freetype.org/ | https://downloads.sourceforge.net/project/freetype/freetype2/2.15.0/freetype-2.15.0.tar.xz |
| fribidi | 1.0.18 | GPL-2.0-or-later AND LGPL-2.1-or-later | https://github.com/fribidi/fribidi | https://github.com/fribidi/fribidi/releases/download/v1.0.18/fribidi-1.0.18.tar.xz |
| gettext | 1.0 | GPL-3.0-or-later AND LGPL-2.1-or-later | https://www.gnu.org/software/gettext/ | https://ftpmirror.gnu.org/gettext/gettext-1.0.tar.gz |
| glib | 2.90.2 | LGPL-2.1-or-later | https://docs.gtk.org/glib/ | https://download.gnome.org/sources/glib/2.90/glib-2.90.2.tar.xz |
| graphite2 | 1.3.15 | MIT OR MPL-2.0 OR LGPL-2.1-or-later OR GPL-2.0-or-later | https://graphite.sil.org/ | https://github.com/silnrsi/graphite/releases/download/1.3.15/graphite2-1.3.15.tgz |
| harfbuzz | 15.2.0 | MIT | https://github.com/harfbuzz/harfbuzz | https://github.com/harfbuzz/harfbuzz/releases/download/15.2.0/harfbuzz-15.2.0.tar.xz |
| lame | 4.1 | LGPL-2.0-or-later | https://lame.sourceforge.io/ | https://downloads.sourceforge.net/project/lame/lame/4.1/lame-4.1.tar.gz |
| libass | 0.17.5 | ISC | https://github.com/libass/libass | https://github.com/libass/libass/releases/download/0.17.5/libass-0.17.5.tar.xz |
| libogg | 1.3.6 | BSD-3-Clause | https://www.xiph.org/ogg/ | https://ftp.osuosl.org/pub/xiph/releases/ogg/libogg-1.3.6.tar.gz |
| libpng | 1.6.59 | libpng-2.0 | https://www.libpng.org/pub/png/libpng.html | https://downloads.sourceforge.net/project/libpng/libpng16/1.6.59/libpng-1.6.59.tar.xz |
| libunibreak | 8.0.1 | Zlib | https://github.com/adah1972/libunibreak | https://github.com/adah1972/libunibreak/releases/download/libunibreak_8_0_1/libunibreak-8.0.1.tar.gz |
| libvorbis | 1.3.7 | BSD-3-Clause | https://xiph.org/vorbis/ | https://ftp.osuosl.org/pub/xiph/releases/vorbis/libvorbis-1.3.7.tar.xz |
| libvpx | 1.17.0 | BSD-3-Clause | https://www.webmproject.org/code/ | https://github.com/webmproject/libvpx/archive/refs/tags/v1.17.0.tar.gz |
| mpg123 | 1.34.1 | LGPL-2.1-only | https://www.mpg123.de/ | https://www.mpg123.de/download/mpg123-1.34.1.tar.bz2 |
| opus | 1.6.1 | BSD-3-Clause | https://www.opus-codec.org/ | https://ftp.osuosl.org/pub/xiph/releases/opus/opus-1.6.1.tar.gz |
| pcre2 | 10.49 | BSD-3-Clause | https://www.pcre.org/ | https://github.com/PCRE2Project/pcre2/releases/download/pcre2-10.49/pcre2-10.49.tar.bz2 |
| webp | 1.6.0 | BSD-3-Clause | https://developers.google.com/speed/webp/ | https://storage.googleapis.com/downloads.webmproject.org/releases/webp/libwebp-1.6.0.tar.gz |
| x264 | r3222 | GPL-2.0-or-later | https://www.videolan.org/developers/x264.html | https://code.videolan.org/videolan/x264.git |
| x265 | 4.4 | GPL-2.0-or-later | https://github.com/Multicorewareinc/x265 | https://github.com/Multicorewareinc/x265/releases/download/4.4/x265_4.4.tar.gz |
| zimg | 3.0.6 | WTFPL | https://github.com/sekrit-twc/zimg | https://github.com/sekrit-twc/zimg/archive/refs/tags/release-3.0.6.tar.gz |
