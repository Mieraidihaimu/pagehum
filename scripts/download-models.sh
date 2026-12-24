#!/bin/bash
# Pagehum asset setup: Pagehum's own release first, then pinned upstream files; both SHA-256 verified.
# Keep sources and checksums in step with Pagehum/Speech/ModelStore.swift.
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
destination="${PAGEHUM_MODEL_DIR:-$repo/Resources}"
release="${PAGEHUM_MODEL_RELEASE_URL:-https://github.com/Mieraidihaimu/pagehum/releases/download/kokoro-v1.0}"
revision=9dcd3b06468a3c1ecee6d09a33ca687c8e708566
mkdir -p "$destination"
temporary=
trap 'rm -f "$temporary"' EXIT
checksum() { shasum -a 256 "$1" | awk '{print $1}'; }
fetch() {
  local name="$1" expected="$2" upstream="$3/$revision/Resources/$1" url
  if [ -f "$destination/$name" ] && [ "$(checksum "$destination/$name")" = "$expected" ]; then
    printf 'Verified %s\n' "$name"
    return
  fi
  temporary="$(mktemp "$destination/.download.XXXXXX")"
  for url in "$release/$name" "$upstream"; do
    if ! curl --fail --location --retry 3 --output "$temporary" "$url"; then
      printf 'Could not download %s from %s\n' "$name" "$url" >&2
    elif [ "$(checksum "$temporary")" != "$expected" ]; then
      printf 'Checksum mismatch for %s from %s\n' "$name" "$url" >&2
    else
      mv "$temporary" "$destination/$name"
      printf 'Downloaded and verified %s\n' "$name"
      return
    fi
  done
  printf 'No source provided a valid %s; any existing file was kept.\n' "$name" >&2
  return 1
}
fetch kokoro-v1_0.safetensors 4e9ecdf03b8b6cf906070390237feda473dc13327cb8d56a43deaa374c02acd8 https://media.githubusercontent.com/media/mlalma/KokoroTestApp
fetch voices.npz 56dbfa2f2970af2e395397020393d368c5f441d09b3de4e9b77f6222e790f10f https://raw.githubusercontent.com/mlalma/KokoroTestApp
