#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
NDK="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-$ROOT/deps/android-ndk-r30}}"
SDK="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-$ROOT/deps/sdk}}"
API="${ANDROID_API:-24}"
ABI="armeabi-v7a"
TRIPLE="armv7-linux-androideabi"
HOST_TAG="linux-x86_64"
TOOLBIN="$NDK/toolchains/llvm/prebuilt/$HOST_TAG/bin"
CC="$TOOLBIN/armv7a-linux-androideabi${API}-clang"
CXX="$TOOLBIN/armv7a-linux-androideabi${API}-clang++"
AR="$TOOLBIN/llvm-ar"
STRIP="$TOOLBIN/llvm-strip"
SYSROOT="$NDK/toolchains/llvm/prebuilt/$HOST_TAG/sysroot"

BUILD="$ROOT/build/android/$ABI"
DEPS="$BUILD/deps"
OBJ="$BUILD/obj"
BIN="$BUILD/bin"
mkdir -p "$DEPS" "$OBJ" "$BIN"

# LDC ImportC использует cc -E; подменяем на NDK clang для Android-заголовков.
FAKEBIN="$BUILD/fakebin"
mkdir -p "$FAKEBIN"
printf '#!/usr/bin/env bash\nexec "%s" "$@"\n' "$CC" > "$FAKEBIN/cc"
chmod +x "$FAKEBIN/cc"
export PATH="$FAKEBIN:$PATH"

SDL_SRC="${SDL3_SRC:-$ROOT/deps/SDL}"
SDL_BUILD="$BUILD/sdl3"
SDL_PREFIX="$DEPS/sdl3"

# SDL3
if [ ! -f "$SDL_PREFIX/lib/libSDL3.so" ]; then
  echo "== build SDL3 =="
  cmake -S "$SDL_SRC" -B "$SDL_BUILD" -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
    -DANDROID_ABI="$ABI" -DANDROID_PLATFORM="android-$API" \
    -DANDROID_NDK="$NDK" \
    -DCMAKE_BUILD_TYPE=Release \
    -DSDL_SHARED=ON -DSDL_STATIC=OFF \
    -DSDL_TESTS=OFF -DSDL_EXAMPLES=OFF \
    -DCMAKE_INSTALL_PREFIX="$SDL_PREFIX"
  cmake --build "$SDL_BUILD" -j"$(nproc)"
  cmake --install "$SDL_BUILD"
fi

# utf8proc (small single-file lib)
UTF8_DIR="$DEPS/utf8proc"
if [ ! -f "$UTF8_DIR/libutf8proc.a" ]; then
  echo "== build utf8proc =="
  mkdir -p "$UTF8_DIR/src" "$UTF8_DIR/include"
  if [ ! -f "$UTF8_DIR/src/utf8proc.c" ]; then
    curl -L -o /tmp/opencode/utf8proc-2.9.0.tar.gz https://github.com/JuliaStrings/utf8proc/releases/download/v2.9.0/utf8proc-2.9.0.tar.gz
    tar -xzf /tmp/opencode/utf8proc-2.9.0.tar.gz -C /tmp/opencode
  fi
  cp /tmp/opencode/utf8proc-2.9.0/utf8proc.c /tmp/opencode/utf8proc-2.9.0/utf8proc_data.c "$UTF8_DIR/src/"
  cp /tmp/opencode/utf8proc-2.9.0/utf8proc.h "$UTF8_DIR/include/"
  "$CC" -O2 -fPIC -DUTF8PROC_STATIC -I"$UTF8_DIR/include" -c "$UTF8_DIR/src/utf8proc.c" -o "$UTF8_DIR/utf8proc.o"
  "$AR" rcs "$UTF8_DIR/libutf8proc.a" "$UTF8_DIR/utf8proc.o"
fi

# libcsv
CSV_DIR="$DEPS/libcsv"
if [ ! -f "$CSV_DIR/libcsv.a" ]; then
  echo "== build libcsv =="
  mkdir -p "$CSV_DIR/src" "$CSV_DIR/include"
  if [ ! -f /tmp/opencode/libcsv-3.0.3/libcsv.c ]; then
    curl -L -o /tmp/opencode/libcsv.tar.gz https://downloads.sourceforge.net/project/libcsv/libcsv/libcsv-3.0.3/libcsv-3.0.3.tar.gz
    tar -xzf /tmp/opencode/libcsv.tar.gz -C /tmp/opencode
  fi
  cp /tmp/opencode/libcsv-3.0.3/libcsv.c "$CSV_DIR/src/"
  cp /tmp/opencode/libcsv-3.0.3/csv.h "$CSV_DIR/include/"
  "$CC" -O2 -fPIC -I"$CSV_DIR/include" -c "$CSV_DIR/src/libcsv.c" -o "$CSV_DIR/libcsv.o"
  "$AR" rcs "$CSV_DIR/libcsv.a" "$CSV_DIR/libcsv.o"
fi

# libpng + zlib (for demo client image)
ZLIB_DIR="$DEPS/zlib"
if [ ! -f "$ZLIB_DIR/lib/libz.a" ]; then
  echo "== build zlib =="
  if [ ! -d /tmp/opencode/zlib-1.3.1 ]; then
    curl -L -o /tmp/opencode/zlib.tar.gz https://github.com/madler/zlib/releases/download/v1.3.1/zlib-1.3.1.tar.gz
    tar -xzf /tmp/opencode/zlib.tar.gz -C /tmp/opencode
  fi
  cmake -S /tmp/opencode/zlib-1.3.1 -B "$BUILD/zlib" -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
    -DANDROID_ABI="$ABI" -DANDROID_PLATFORM="android-$API" -DANDROID_NDK="$NDK" \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$ZLIB_DIR"
  cmake --build "$BUILD/zlib" -j"$(nproc)"
  cmake --install "$BUILD/zlib"
fi

PNG_DIR="$DEPS/libpng"
if [ ! -f "$PNG_DIR/lib/libpng16.a" ]; then
  echo "== build libpng =="
  if [ ! -d /tmp/opencode/libpng-1.6.43 ]; then
    curl -L -o /tmp/opencode/libpng.tar.gz https://download.sourceforge.net/libpng/libpng-1.6.43.tar.gz
    tar -xzf /tmp/opencode/libpng.tar.gz -C /tmp/opencode
  fi
  cmake -S /tmp/opencode/libpng-1.6.43 -B "$BUILD/libpng" -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
    -DANDROID_ABI="$ABI" -DANDROID_PLATFORM="android-$API" -DANDROID_NDK="$NDK" \
    -DCMAKE_BUILD_TYPE=Release -DPNG_SHARED=OFF -DPNG_TESTS=OFF \
    -DZLIB_ROOT="$ZLIB_DIR" -DCMAKE_PREFIX_PATH="$ZLIB_DIR" \
    -DCMAKE_INSTALL_PREFIX="$PNG_DIR"
  cmake --build "$BUILD/libpng" -j"$(nproc)"
  cmake --install "$BUILD/libpng"
fi

echo "== compile C helpers =="
"$CC" -O2 -fPIC -D__ANDROID_API__=$API -I"$ROOT" -I"$ROOT/server" -I"$ROOT/protocol" -I"$SDL_PREFIX/include" -I"$SYSROOT/usr/include" -I"$SYSROOT/usr/include" -I"$UTF8_DIR/include" -I"$CSV_DIR/include" -I"$PNG_DIR/include" -I"$ZLIB_DIR/include" \
  -c "$ROOT/server/socket_poller.c" -o "$OBJ/socket_poller.o"
"$CC" -O2 -fPIC -D__ANDROID_API__=$API -I"$ROOT" -I"$ROOT/server" -I"$ROOT/protocol" -I"$SDL_PREFIX/include" -I"$SYSROOT/usr/include" -I"$UTF8_DIR/include" -I"$CSV_DIR/include" -I"$PNG_DIR/include" -I"$ZLIB_DIR/include" \
  -c "$ROOT/cimports.c" -o "$OBJ/cimports_c.o"

# D-модуль cimports для Android (без ImportC/NDK headers parsing)
cp "$ROOT/android/cimports.d" "$OBJ/cimports.d"
CIMPORTS_D="$OBJ/cimports.d"

# Common D flags
DFLAGS=(-mtriple=armv7-none-linux-android$API -mcpu=cortex-a7 -mattr=+vfp3,-neon -float-abi=soft --relocation-model=pic -betterC -O2 -I="$OBJ" -I="$ROOT" \
  -P=-I"$SYSROOT/usr/include" -P=-I"$SYSROOT/usr/include/arm-linux-androideabi" \
  -P=-D__ANDROID__ -P=-D__ANDROID_API__=$API \
  -P=-D__IMPORTC__ \
  -P=-I"$ROOT" -P=-I"$ROOT/protocol" -P=-I"$ROOT/server" \
  -P=-I"$SDL_PREFIX/include" -P=-I"$UTF8_DIR/include" -P=-I"$CSV_DIR/include" -P=-I"$PNG_DIR/include" -P=-I"$ZLIB_DIR/include")

NDK_LIB="$SYSROOT/usr/lib/arm-linux-androideabi/$API"
LDFLAGS_COMMON=(-L=-Wl,--gc-sections -L=-Wl,--as-needed -L=-L$NDK_LIB -L=-landroid -L=-llog -L=-lm -L=-ldl)
SDL_LIBS=("$SDL_PREFIX/lib/libSDL3.so" -lGLESv2 -lEGL)

echo "== build services =="
ldc2 "${DFLAGS[@]}" -c \
  "$ROOT/service/contact/service.d" "$ROOT/service/contact/store.d" \
  "$ROOT/service/runtime/service_runtime.d" "$ROOT/sys/ipc.d" "$ROOT/sys/net.d" "$ROOT/sys/paths.d" "$CIMPORTS_D" "$OBJ/cimports_c.o" \
  -of="$OBJ/contact_service.o"
"$CC" -O2 -fPIC -D__ANDROID_API__=$API -I"$ROOT" -I"$ROOT/protocol" -I"$CSV_DIR/include" -I"$UTF8_DIR/include" -c "$CIMPORTS_D" "$OBJ/cimports_c.o" -o "$OBJ/cimports_c.o" || true
# Link D objects: ldc2 emits one object when multiple sources? easier compile per-binary in one shot.
# Use single-shot compile+link via gcc linker.
ldc2 "${DFLAGS[@]}" \
  "$ROOT/service/contact/service.d" "$ROOT/service/contact/store.d" \
  "$ROOT/service/runtime/service_runtime.d" "$ROOT/sys/ipc.d" "$ROOT/sys/net.d" "$ROOT/sys/paths.d" "$ROOT/sys/utf8.d" "$CIMPORTS_D" "$OBJ/cimports_c.o" \
  -of="$BIN/contact_service" \
  -Xcc=-I"$CSV_DIR/include" -Xcc=-I"$UTF8_DIR/include" \
  -gcc="$CC" -L=-L"$CSV_DIR" -L=-lcsv "${LDFLAGS_COMMON[@]}"

ldc2 "${DFLAGS[@]}" \
  "$ROOT/service/phone/service.d" "$ROOT/service/phone/state.d" \
  "$ROOT/service/runtime/service_runtime.d" "$ROOT/sys/ipc.d" "$ROOT/sys/net.d" "$ROOT/sys/paths.d" "$ROOT/sys/utf8.d" "$CIMPORTS_D" "$OBJ/cimports_c.o" \
  -of="$BIN/phone_service" \
  -gcc="$CC" "${LDFLAGS_COMMON[@]}"

echo "== build clients =="
CLIENT_COMMON=("$ROOT/client/runtime/types.d" "$ROOT/client/runtime/scene_writer.d" "$ROOT/client/runtime/session.d" "$ROOT/client/runtime/loop.d" \
  "$ROOT/ui_core/text.d" "$ROOT/ui_core/color.d" "$ROOT/ui_core/canvas.d" "$ROOT/ui_core/scene.d" \
  "$ROOT/sys/ipc.d" "$ROOT/sys/utf8.d" "$ROOT/sys/net.d" "$ROOT/sys/paths.d" "$CIMPORTS_D" "$OBJ/cimports_c.o")
WIDGET_SRCS=("$ROOT/ui_widget/style.d" "$ROOT/ui_widget/types.d" "$ROOT/ui_widget/rect.d" "$ROOT/ui_widget/text.d" "$ROOT/ui_widget/image.d" "$ROOT/ui_widget/button.d" "$ROOT/ui_widget/textline.d" "$ROOT/ui_widget/listview.d" "$ROOT/ui_widget/ops.d")
LAYOUT_SRCS=("$ROOT/ui_layout/types.d" "$ROOT/ui_layout/column.d" "$ROOT/ui_layout/row.d" "$ROOT/ui_layout/stack.d" "$ROOT/ui_layout/grid.d" "$ROOT/ui_layout/flex.d" "$ROOT/ui_layout/absolute.d" "$ROOT/ui_layout/ops.d" "$ROOT/ui_layout/engine.d")
UIKIT=("$ROOT/client/ui_kit/theme.d" "$ROOT/client/ui_kit/layout.d")
LINKS=("$ROOT/client/links/contact.d" "$ROOT/client/links/phone.d")

ldc2 "${DFLAGS[@]}" "$ROOT/client/screen/contacts.d" "${CLIENT_COMMON[@]}" "${LINKS[@]}" "${UIKIT[@]}" "${LAYOUT_SRCS[@]}" "${WIDGET_SRCS[@]}" \
  -of="$BIN/app_client2" -gcc="$CC" -L=-L"$UTF8_DIR" -L=-lutf8proc "${LDFLAGS_COMMON[@]}"

ldc2 "${DFLAGS[@]}" "$ROOT/client/screen/call.d" "${CLIENT_COMMON[@]}" "${LINKS[@]}" "${UIKIT[@]}" "${LAYOUT_SRCS[@]}" "${WIDGET_SRCS[@]}" \
  -of="$BIN/app_client3" -gcc="$CC" -L=-L"$UTF8_DIR" -L=-lutf8proc "${LDFLAGS_COMMON[@]}"

ldc2 "${DFLAGS[@]}" "$ROOT/client/screen/new_contact.d" "${CLIENT_COMMON[@]}" "${LINKS[@]}" "${UIKIT[@]}" "${LAYOUT_SRCS[@]}" "${WIDGET_SRCS[@]}" \
  -of="$BIN/app_client4" -gcc="$CC" -L=-L"$UTF8_DIR" -L=-lutf8proc "${LDFLAGS_COMMON[@]}"

# demo client (needs png) - optional
ldc2 "${DFLAGS[@]}" "$ROOT/client/screen/demo.d" "$ROOT/client/runtime/image.d" "${CLIENT_COMMON[@]}" "${UIKIT[@]}" "${LAYOUT_SRCS[@]}" "${WIDGET_SRCS[@]}" \
  -of="$BIN/app_client" -gcc="$CC" -L=-L"$UTF8_DIR" -L=-lutf8proc -L=-L"$PNG_DIR/lib" -L=-lpng16 -L=-L"$ZLIB_DIR/lib" -L=-lz "${LDFLAGS_COMMON[@]}" || echo "WARN: app_client (demo) build failed"

echo "== build gui server =="
GUI_SRCS=(
  "$ROOT/server/font_loader.d" "$ROOT/server/client_slots.d" "$ROOT/server/client_protocol.d"
  "$ROOT/server/scene_layout.d" "$ROOT/server/scene_query.d" "$ROOT/server/listview_controller.d"
  "$ROOT/server/input.d" "$ROOT/server/server.d" "$ROOT/server/frame.d" "$ROOT/server/main.d"
  "$ROOT/ui_layout/types.d" "$ROOT/ui_layout/column.d" "$ROOT/ui_layout/row.d" "$ROOT/ui_layout/stack.d"
  "$ROOT/ui_layout/grid.d" "$ROOT/ui_layout/flex.d" "$ROOT/ui_layout/absolute.d" "$ROOT/ui_layout/ops.d" "$ROOT/ui_layout/engine.d"
  "$ROOT/ui_widget/style.d" "$ROOT/ui_widget/types.d" "$ROOT/ui_widget/rect.d" "$ROOT/ui_widget/text.d" "$ROOT/ui_widget/image.d"
  "$ROOT/ui_widget/button.d" "$ROOT/ui_widget/textline.d" "$ROOT/ui_widget/listview.d" "$ROOT/ui_widget/ops.d"
  "$ROOT/ui_core/text.d" "$ROOT/ui_core/color.d" "$ROOT/ui_core/canvas.d" "$ROOT/ui_core/scene.d"
  "$ROOT/gfx/renderer.d" "$ROOT/sys/ipc.d" "$ROOT/sys/utf8.d" "$ROOT/sys/net.d" "$ROOT/sys/paths.d" "$CIMPORTS_D" "$OBJ/cimports_c.o"
  "$OBJ/socket_poller.o"
)
# Shared library for SDLActivity (APK)
ldc2 "${DFLAGS[@]}" -shared   "${GUI_SRCS[@]}"   -of="$BIN/libmain.so"   -gcc="$CC" -L-L"$UTF8_DIR" -L-lutf8proc -L-L"$PNG_DIR/lib" -L-lpng16 -L-L"$ZLIB_DIR/lib" -L-lz   -L-L"$SDL_PREFIX/lib" -L-lSDL3 -L-lGLESv2 -L-lEGL -L-llog -L-landroid -L-lm -L-ldl

# Executable for adb shell / debugging
ldc2 "${DFLAGS[@]}"   "${GUI_SRCS[@]}"   -of="$BIN/gui_server"   -gcc="$CC" -L-L"$UTF8_DIR" -L-lutf8proc -L-L"$PNG_DIR/lib" -L-lpng16 -L-L"$ZLIB_DIR/lib" -L-lz   -L-L"$SDL_PREFIX/lib" -L-lSDL3 -L-lGLESv2 -L-lEGL -L-llog -L-landroid -L-lm -L-ldl

echo "== done =="
ls -lh "$BIN"
