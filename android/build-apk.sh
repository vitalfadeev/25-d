#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/build/android/armeabi-v7a"
APK_DIR="$BUILD/apk"
SDL_SRC="${SDL3_SRC:-$ROOT/deps/SDL}"
SDK="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-$ROOT/deps/sdk}}"
# Для компиляции Java SDL3 нужен compile-SDK >= 34 (символы API 26+).
ANDROID_JAR="${ANDROID_JAR:-${ANDROID_PLATFORM_JAR:-}}"
if [ -z "$ANDROID_JAR" ] || [ "$(basename "$(dirname "$ANDROID_JAR")")" = "android-24" ]; then
  if [ -f "$SDK/platforms/android-34/android.jar" ]; then
    ANDROID_JAR="$SDK/platforms/android-34/android.jar"
  elif [ -f "$ROOT/build/android/android-34.jar" ]; then
    ANDROID_JAR="$ROOT/build/android/android-34.jar"
  elif [ -z "$ANDROID_JAR" ]; then
    ANDROID_JAR="$SDK/platforms/android-24/android.jar"
  fi
fi
BUILD_TOOLS="${ANDROID_BUILD_TOOLS:-$SDK/build-tools/34.0.0}"
AAPT2="${AAPT2:-$BUILD_TOOLS/aapt2}"
APKSIGNER="${APKSIGNER:-$BUILD_TOOLS/apksigner}"
# d8: предпочитаем cmdline-tools (новее), иначе build-tools.
if [ -z "${D8:-}" ]; then
  if [ -x "$SDK/cmdline-tools/latest/bin/d8" ]; then
    D8="$SDK/cmdline-tools/latest/bin/d8"
  else
    D8="$BUILD_TOOLS/d8"
  fi
fi
# javac: для d8 34.0.0 надёжнее JDK 17 (javac 21 даёт class-файлы, на которых d8 падает NPE).
if [ -z "${JAVAC:-}" ]; then
  if [ -x /usr/lib/jvm/java-17-openjdk-amd64/bin/javac ]; then
    JAVAC=/usr/lib/jvm/java-17-openjdk-amd64/bin/javac
  elif command -v javac >/dev/null 2>&1; then
    JAVAC="$(command -v javac)"
  elif [ -n "${JAVA_HOME:-}" ] && [ -x "$JAVA_HOME/bin/javac" ]; then
    JAVAC="$JAVA_HOME/bin/javac"
  else
    JAVAC=javac
  fi
fi
KEYSTORE="${KEYSTORE:-$BUILD/debug.keystore}"

if [ ! -f "$ANDROID_JAR" ]; then
  echo "ANDROID_JAR is required (path to android.jar, API 24+)." >&2
  echo "Example: ANDROID_JAR=/path/to/platforms/android-24/android.jar $0" >&2
  exit 2
fi

rm -rf "$APK_DIR"
mkdir -p "$APK_DIR/classes" "$APK_DIR/lib/armeabi-v7a" "$APK_DIR/assets"

# Java sources: SDLActivity from SDL3 source checkout (full SDL3 source with android java)
SDL_JAVA=""
for d in "$SDL_SRC/android-project/app/src/main/java" "$ROOT/third_party/SDL/android-project/app/src/main/java"; do
  if [ -f "$d/org/libsdl/app/SDLActivity.java" ]; then SDL_JAVA="$d"; break; fi
done
if [ -z "$SDL_JAVA" ]; then
  echo "SDLActivity.java not found. Set SDL3_SRC to a full SDL3 source tree with android-project." >&2
  exit 2
fi

find "$SDL_JAVA" -name '*.java' > "$APK_DIR/sources.txt"
"$JAVAC" -source 8 -target 8 -classpath "$ANDROID_JAR" -d "$APK_DIR/classes" @"$APK_DIR/sources.txt"
# HIDDeviceBLESteamController вызывает внутренний NPE в d8 34.0.0; класс не нужен для GUI.
rm -f "$APK_DIR/classes"/org/libsdl/app/HIDDeviceBLESteamController*.class
(cd "$APK_DIR/classes" && jar cf ../classes.jar .)
D8_LIB="$ANDROID_JAR"
if [ -f "$SDK/platforms/android-24/android.jar" ]; then D8_LIB="$SDK/platforms/android-24/android.jar"; fi
# d8 (build-tools 34) стабильно работает на Java 17.
D8_JAVA_HOME="${D8_JAVA_HOME:-}"
if [ -z "$D8_JAVA_HOME" ] && [ -d /usr/lib/jvm/java-17-openjdk-amd64 ]; then
  D8_JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64
fi
if [ -n "$D8_JAVA_HOME" ]; then
  JAVA_HOME="$D8_JAVA_HOME" "$D8" --min-api 24 --lib "$D8_LIB" --output "$APK_DIR" "$APK_DIR/classes.jar"
else
  "$D8" --min-api 24 --lib "$D8_LIB" --output "$APK_DIR" "$APK_DIR/classes.jar"
fi

"$AAPT2" link -I "$ANDROID_JAR" \
  --manifest "$ROOT/android/AndroidManifest.xml" \
  -o "$APK_DIR/app-unsigned.apk" \
  --java "$APK_DIR/gen"

# Native libs: SDL3 + gui_server as libmain.so + executables as lib*.so (extractNativeLibs)
cp "$BUILD/deps/sdl3/lib/libSDL3.so" "$APK_DIR/lib/armeabi-v7a/"
cp "$BUILD/bin/gui_server" "$APK_DIR/lib/armeabi-v7a/libmain.so"
for x in contact_service phone_service app_client app_client2 app_client3 app_client4; do
  if [ -f "$BUILD/bin/$x" ]; then cp "$BUILD/bin/$x" "$APK_DIR/lib/armeabi-v7a/lib${x}.so"; fi
done

# Assets
cp "$ROOT/my_font.fnt" "$APK_DIR/assets/" 2>/dev/null || true
cp "$ROOT/my_font_0.png" "$APK_DIR/assets/" 2>/dev/null || true
cp "$ROOT/contact.csv" "$APK_DIR/assets/" 2>/dev/null || true

(cd "$APK_DIR" && python3 - <<'PYZ'
import zipfile, os
with zipfile.ZipFile('app-unsigned.apk','a',zipfile.ZIP_DEFLATED) as z:
    for root,_,files in os.walk('lib'):
        for f in files:
            p=os.path.join(root,f); z.write(p,p)
    for root,_,files in os.walk('assets'):
        for f in files:
            p=os.path.join(root,f); z.write(p,p)
PYZ
)

if [ ! -f "$KEYSTORE" ]; then
  keytool -genkeypair -keystore "$KEYSTORE" -storepass android -keypass android \
    -alias androiddebugkey -dname "CN=Debug,O=Debug,C=US" -validity 10000 -keyalg RSA -keysize 2048
fi
"$APKSIGNER" sign --ks "$KEYSTORE" --ks-pass pass:android --key-pass pass:android \
  --out "$BUILD/gui25d.apk" "$APK_DIR/app-unsigned.apk"
echo "APK: $BUILD/gui25d.apk"
