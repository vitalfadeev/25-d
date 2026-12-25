#!/usr/bin/env bash
# Локальные пути для сборки Android (INOI 2 / MT6580, armv7a, Android 7 / API 24).
_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export ANDROID_NDK_HOME="${ANDROID_NDK_HOME:-$_ROOT/deps/android-ndk-r30}"
export ANDROID_SDK_ROOT="${ANDROID_SDK_ROOT:-$_ROOT/deps/sdk}"
# ANDROID_PLATFORM_JAR: для компиляции SDL3 Java нужен API 34; по умолчанию скрипт выберет сам.
export ANDROID_PLATFORM_JAR="${ANDROID_PLATFORM_JAR:-}"
export ANDROID_BUILD_TOOLS="${ANDROID_BUILD_TOOLS:-$ANDROID_SDK_ROOT/build-tools/34.0.0}"
export PATH="$ANDROID_BUILD_TOOLS:$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin:$PATH"
# Исходники SDL3 (используются для сборки libSDL3.so):
export SDL3_SRC="${SDL3_SRC:-$_ROOT/deps/SDL}"
# В этом дереве есть android-project/app/src/main/java/org/libsdl/app/SDLActivity.java — подходит для APK.
