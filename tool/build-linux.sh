#!/usr/bin/env bash
# Produce a redistributable Linux x86-64 bundle and check its ELF properties.
set -euo pipefail
export LC_ALL=C

check_bundle() {
    local bundle=$1 elf header notes symbols versions incompatible=0
    local glibc_versions=()
    if [[ ! -x $bundle/r2gui || ! -f $bundle/lib/libr2gui.so ]]; then
        printf 'Missing r2gui or libr2gui.so in %s\n' "$bundle" >&2
        return 1
    fi

    for elf in "$bundle/r2gui" "$bundle"/lib/*.so*; do
        [[ -f $elf ]] || continue
        header=$(readelf --file-header "$elf")
        if [[ $header != *'Advanced Micro Devices X86-64'* ]]; then
            printf '%s: expected an x86-64 ELF\n' "$elf" >&2
            return 1
        fi
        notes=$(readelf --wide --notes "$elf")
        if [[ $notes =~ x86\ ISA\ needed:[^$'\n']*x86-64-v[234] ]]; then
            printf '%s: %s\n' "$elf" "${BASH_REMATCH[0]}" >&2
            incompatible=1
        fi
        if [[ $elf == "$bundle/lib/libr2gui.so" ]]; then
            symbols=$(readelf --wide --dyn-syms "$elf")
            if [[ $symbols =~ [[:blank:]]UND[[:blank:]]+(_Unwind_|__gxx_personality_v0) ]]; then
                printf '%s: C++ exception symbols can bind to Flutter; rebuild the native library.\n' "$elf" >&2
                return 1
            fi
        fi
        versions=$(readelf --wide --version-info "$elf")
        while [[ $versions =~ GLIBC_([0-9]+(\.[0-9]+)+) ]]; do
            glibc_versions+=("${BASH_REMATCH[1]}")
            versions=${versions#*"${BASH_REMATCH[0]}"}
        done
    done

    if (( incompatible )); then
        printf 'Build the release in a generic x86-64 environment (see README.md).\n' >&2
        return 1
    fi
    if (( ${#glibc_versions[@]} )); then
        printf 'Highest referenced glibc version: %s\n' \
            "$(printf '%s\n' "${glibc_versions[@]}" | sort -Vu | tail -1)"
    fi
}

if [[ ${1:-} == --check && $# == 2 ]]; then
    check_bundle "$2"
    exit
fi
if [[ $# != 0 ]]; then
    printf 'Usage: %s [--check BUNDLE_DIRECTORY]\n' "$0" >&2
    exit 64
fi
if [[ $(uname -m) != x86_64 ]]; then
    printf 'This release script builds the Linux x86-64 package.\n' >&2
    exit 1
fi

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
# Use generic compiler defaults on the release host for startup objects and
# native hooks. Set the runner flags explicitly in a fresh CMake build tree.
export CFLAGS='-march=x86-64 -mtune=generic'
export CXXFLAGS="$CFLAGS"
flutter build linux --release
bundle=build/linux/x64/release/bundle
check_bundle "$bundle"
archive=build/R2Gui-linux-x86_64.tar.gz
tar -czf "$archive" -C "$(dirname -- "$bundle")" "$(basename -- "$bundle")"
printf 'Release archive: %s\n' "$archive"
