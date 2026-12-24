#!/bin/bash
# Compila el ffmpeg que JustTools lleva dentro: universal (Apple Silicon e Intel), sin partes GPL
# y solo con lo que usa la app. Resultado: vendor/ffmpeg/bin/{ffmpeg,ffprobe}
#
# Requiere Xcode, python3 y pkg-config. Las fuentes verificadas quedan en vendor/sources.
set -euo pipefail
cd "$(dirname "$0")/.."

export MACOSX_DEPLOYMENT_TARGET=14.0
ROOT="$PWD/vendor"
SOURCES="$ROOT/sources"
# ffmpeg guarda en el binario las rutas de compilación: fuera de la carpeta del usuario no revelan su nombre.
WORK="$(cd "$(mktemp -d)" && pwd -P)"
OUT="$ROOT/ffmpeg"

# nombre | URL | SHA-256
PACKAGES="
ffmpeg|https://ffmpeg.org/releases/ffmpeg-9.1.tar.xz|1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433
lame|https://downloads.sourceforge.net/project/lame/lame/4.1/lame-4.1.tar.gz|9e429838b6f7d222c1c8b13aba22adf51a3dbb5e85ef835a1a9dc3d17967bb11
libvpx|https://github.com/webmproject/libvpx/archive/refs/tags/v1.17.0.tar.gz|1020f184046187baa2985dbde38e0691f49c44088bca7a1842b0236c6081dc0a
opus|https://ftp.osuosl.org/pub/xiph/releases/opus/opus-1.6.1.tar.gz|6ffcb593207be92584df15b32466ed64bbec99109f007c82205f0194572411a1
libwebp|https://storage.googleapis.com/downloads.webmproject.org/releases/webp/libwebp-1.6.0.tar.gz|e4ab7009bf0629fd11982d4c2aa83964cf244cffba7347ecd39019a9e38c4564
dav1d|https://code.videolan.org/videolan/dav1d/-/archive/1.5.5/dav1d-1.5.5.tar.bz2|afc5378daba30eafd11d7b4f0ec863270d7b175f38393a2e1e0ff76f3a45c8b9
nasm|https://www.nasm.us/pub/nasm/releasebuilds/3.02/nasm-3.02.tar.xz|87336eba53b4acfe917424ab5d500d2b0054d9f5148d35c2273ccf2cfb712f0d
"

download() {
  local name=$1 url=$2 sum=$3 file
  file="$SOURCES/$name-$(basename "$url")"
  [[ -f "$file" ]] || { curl -fsSL --connect-timeout 20 --retry 3 -o "$file.part" "$url" && mv "$file.part" "$file"; }
  echo "$sum  $file" | shasum -a 256 -c - >/dev/null || { echo "El hash de $name no coincide" >&2; exit 1; }
}

unpack() { # nombre destino
  mkdir -p "$2"
  tar -xf "$SOURCES/$1"-* -C "$2" --strip-components 1
}

step() { # etiqueta orden…: guarda la salida y solo la muestra si falla
  local label=$1; shift
  echo "$(date +%T) $label"
  "$@" >"$WORK/log-${label// /-}.txt" 2>&1 || { echo "Falló: $label" >&2; tail -30 "$WORK/log-${label// /-}.txt" >&2; exit 1; }
}

build_arch() {
  local arch=$1 jobs=$2
  local dir="$WORK/$arch" prefix="$WORK/$arch/prefix" host cpu vpx
  if [[ $arch == arm64 ]]; then host=aarch64-apple-darwin cpu=aarch64 vpx=arm64-darwin23-gcc
  else host=x86_64-apple-darwin cpu=x86_64 vpx=x86_64-darwin23-gcc; fi
  mkdir -p "$prefix"
  # Solo se ven las bibliotecas compiladas aquí, nunca las de Homebrew.
  export PKG_CONFIG_LIBDIR="$prefix/lib/pkgconfig" PKG_CONFIG_PATH=
  export PATH="$WORK/tools/bin:$WORK/venv/bin:$PATH"
  local flags="-arch $arch -mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET"
  local name
  for name in lame libvpx opus libwebp dav1d ffmpeg; do unpack $name "$dir/$name"; done

  autotools() { # carpeta opciones…
    cd "$dir/$1"; shift
    ./configure --host=$host --prefix="$prefix" --disable-shared --enable-static CC=clang CFLAGS="-O2 $flags" LDFLAGS="$flags" "$@"
    make -j"$jobs"
    make install
  }
  vpx() {
    cd "$dir/libvpx"
    ./configure --target=$vpx --prefix="$prefix" --disable-shared --enable-static --enable-pic --disable-examples --disable-tools \
      --disable-docs --disable-unit-tests --disable-vp8 --disable-vp9-decoder --enable-runtime-cpu-detect \
      --extra-cflags="-mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET"
    make -j"$jobs"
    make install
  }
  dav1d() {
    cd "$dir/dav1d"
    cat > cross.ini <<INI
[binaries]
c = ['clang', '-arch', '$arch']
ar = 'ar'
strip = 'strip'
nasm = '$WORK/tools/bin/nasm'
[built-in options]
c_args = ['-mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET']
c_link_args = ['-mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET']
[host_machine]
system = 'darwin'
cpu_family = '$cpu'
cpu = '$cpu'
endian = 'little'
INI
    meson setup out --cross-file cross.ini --prefix "$prefix" --libdir lib --buildtype release --default-library static \
      -Denable_tools=false -Denable_tests=false
    ninja -C out -j "$jobs" install
  }
  ff() {
    cd "$dir/ffmpeg"
    # Lee casi cualquier archivo; escribe solo los formatos de «Multimedia». Sin --enable-gpl: queda en LGPL.
    ./configure --prefix="$prefix" --arch=$cpu --target-os=darwin --enable-cross-compile --cc="clang -arch $arch" \
      --extra-cflags="-I$prefix/include -mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET" \
      --extra-ldflags="-L$prefix/lib -mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET" \
      --pkg-config=pkg-config --pkg-config-flags=--static \
      --disable-autodetect --disable-shared --enable-static --disable-doc --disable-debug --disable-ffplay --disable-network \
      --enable-zlib --enable-bzlib --enable-videotoolbox \
      --enable-libmp3lame --enable-libvpx --enable-libopus --enable-libwebp --enable-libdav1d \
      --disable-encoders --enable-encoder=h264_videotoolbox,hevc_videotoolbox,libvpx_vp9,gif,aac,libmp3lame,libopus,pcm_s16le,flac,libwebp,png,wrapped_avframe \
      --disable-muxers --enable-muxer=mp4,mov,ipod,webm,gif,mp3,wav,flac,webp,image2,null \
      --disable-protocols --enable-protocol=file,pipe \
      --disable-indevs --enable-indev=lavfi --disable-outdevs \
      --disable-filters --enable-filter=scale,crop,transpose,hflip,vflip,rotate,fps,split,palettegen,paletteuse,format,null,copy,setsar,trim,setpts,aresample,aformat,anull,atrim,asetpts,testsrc,sine
    make -j"$jobs" ffmpeg ffprobe
    strip -x ffmpeg ffprobe
  }

  step "lame $arch" autotools lame --disable-frontend --disable-decoder --disable-gtktest
  step "opus $arch" autotools opus --disable-doc --disable-extra-programs
  step "libwebp $arch" autotools libwebp --disable-png --disable-jpeg --disable-tiff --disable-gif --disable-gl --disable-sdl --disable-wic
  step "libvpx $arch" vpx
  step "dav1d $arch" dav1d
  step "ffmpeg $arch" ff
}

mkdir -p "$SOURCES"
while IFS='|' read -r name url sum; do
  [[ -z "$name" ]] || download "$name" "$url" "$sum" &
done <<<"$PACKAGES"
wait
for name in ffmpeg lame libvpx opus libwebp dav1d nasm; do ls "$SOURCES/$name"-* >/dev/null; done

JOBS=$(sysctl -n hw.ncpu)
nasm_build() {
  unpack nasm "$WORK/nasm"
  cd "$WORK/nasm"
  ./configure --prefix="$WORK/tools"
  make -j"$JOBS" nasm
  mkdir -p "$WORK/tools/bin" && cp nasm "$WORK/tools/bin/"
}
meson_env() {
  python3 -m venv "$WORK/venv"
  "$WORK/venv/bin/pip" install --disable-pip-version-check 'meson==1.9.1' 'ninja==1.13.0'
}
step "nasm" nasm_build
step "meson" meson_env

# Las dos arquitecturas a la vez, repartiendo los núcleos.
build_arch arm64 $((JOBS / 2)) & ARM=$!
build_arch x86_64 $((JOBS / 2)) & INTEL=$!
wait $ARM; wait $INTEL

rm -rf "$OUT" && mkdir -p "$OUT/bin" "$OUT/licenses"
for tool in ffmpeg ffprobe; do
  lipo -create "$WORK/arm64/ffmpeg/$tool" "$WORK/x86_64/ffmpeg/$tool" -output "$OUT/bin/$tool"
  codesign --force --sign - "$OUT/bin/$tool"
done
cp "$WORK/arm64/ffmpeg/COPYING.LGPLv2.1" "$OUT/licenses/ffmpeg.txt"
cp "$WORK/arm64/lame/COPYING" "$OUT/licenses/lame.txt"
cp "$WORK/arm64/libvpx/LICENSE" "$OUT/licenses/libvpx.txt"
cp "$WORK/arm64/opus/COPYING" "$OUT/licenses/opus.txt"
cp "$WORK/arm64/libwebp/COPYING" "$OUT/licenses/libwebp.txt"
cp "$WORK/arm64/dav1d/COPYING" "$OUT/licenses/dav1d.txt"
if "$OUT/bin/ffmpeg" -hide_banner -buildconf | grep -qE -- '--enable-(gpl|nonfree|version3)'; then
  echo "La compilación incluye partes que no son LGPL 2.1" >&2; exit 1
fi
if strings -a "$OUT/bin/ffmpeg" "$OUT/bin/ffprobe" | grep -qF "$HOME"; then
  echo "El binario contiene rutas de tu carpeta de usuario" >&2; exit 1
fi
rm -rf "$WORK"
echo "$(date +%T) Listo: $OUT ($(du -sh "$OUT/bin" | cut -f1))"
