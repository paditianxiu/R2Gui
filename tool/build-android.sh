#!/usr/bin/env bash
# Flutter's default Android target list includes ARMv7. Use the same two
# architectures for Flutter AOT, the native build hook, and Gradle packaging.
set -euo pipefail

case "${1:-}" in
    apk|appbundle) artifact=$1; shift ;;
    *) printf 'Usage: %s {apk|appbundle} [flutter build options]\n' "$0" >&2; exit 64 ;;
esac

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
exec flutter build "$artifact" --target-platform=android-arm64,android-x64 "$@"
