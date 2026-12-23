#!/usr/bin/env bash
# Build the same C ABI shipped by Flutter, without running Dart or Gradle.
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source_dir="$repo/packages/r2gui_ffi/native"
build_root="$repo/build/r2gui-native"
common=(-G Ninja -DCMAKE_BUILD_TYPE=Release "-DR2GUI_DOWNLOAD_DIR=$build_root/downloads")
archive=${R2GUI_SOURCE_ARCHIVE:-}
ghidra_archive=${R2GUI_GHIDRA_ARCHIVE:-}
if [[ -n $archive ]]; then
    archive=$(realpath -- "$archive")
fi
if [[ -n $ghidra_archive ]]; then
    ghidra_archive=$(realpath -- "$ghidra_archive")
fi
common+=("-DR2GUI_SOURCE_ARCHIVE=$archive" "-DR2GUI_GHIDRA_ARCHIVE=$ghidra_archive" "-DR2GUI_JOBS=${R2GUI_JOBS:-4}")

case "${1:-}" in
    linux)
        cmake -S "$source_dir" -B "$build_root/linux" "${common[@]}" -DBUILD_TESTING=ON
        cmake --build "$build_root/linux"
        ctest --test-dir "$build_root/linux" --output-on-failure
        ;;
    android)
        # Set ANDROID_NDK_HOME to use a specific side-by-side toolchain.
        sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}
        ndk=${ANDROID_NDK_HOME:-$sdk/ndk/30.0.16248370}
        toolchain="$ndk/build/cmake/android.toolchain.cmake"
        if [[ ! -f $toolchain ]]; then
            printf 'Android NDK toolchain missing: %s\n' "$toolchain" >&2
            exit 1
        fi
        for abi in arm64-v8a x86_64; do
            cmake -S "$source_dir" -B "$build_root/android-$abi" "${common[@]}" \
                "-DCMAKE_TOOLCHAIN_FILE=$toolchain" "-DANDROID_ABI=$abi" \
                -DANDROID_PLATFORM=android-24 -DBUILD_TESTING=OFF
            cmake --build "$build_root/android-$abi" --target r2gui
        done
        ;;
    *)
        printf 'Usage: %s {linux|android}\n' "$0" >&2
        exit 64
        ;;
esac
