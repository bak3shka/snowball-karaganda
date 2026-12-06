#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
root="$PWD"
godot="${GODOT_BIN:-godot}"

if ! command -v "$godot" >/dev/null 2>&1; then
  printf 'Godot executable missing. Set GODOT_BIN to Godot 4.7.2 Standard.\n' >&2
  exit 1
fi
test -f web/vercel.json
if [[ -L web ]]; then
  printf 'web/ must be a directory in this project, not a symbolic link.\n' >&2
  exit 1
fi

# Build outside web/ so Godot cannot import its own output. Keep the previous
# release available until the new export passes the file and size checks.
mkdir -p build
stage="$(mktemp -d "$root/build/web-release.XXXXXXXX")"
cleanup() {
  if [[ -d "$stage/previous" && ! -e "$root/web" ]]; then
    mv -- "$stage/previous" "$root/web"
  fi
  rm -rf -- "$stage"
}
trap cleanup EXIT

mkdir "$stage/site"
"$godot" --headless --path "$root" --import
"$godot" --headless --path "$root" --export-release Web "$stage/site/index.html"
for ext in html js wasm pck; do
  test -s "$stage/site/index.$ext"
done
if ! grep -q '"ensureCrossOriginIsolationHeaders":false' "$stage/site/index.html"; then
  printf 'The Web export must leave cross-origin isolation disabled.\n' >&2
  exit 1
fi

cp web/vercel.json "$stage/site/"
touch "$stage/site/.gdignore"
cp LICENSE "$stage/site/SNOWBALL-LICENSE.txt"
cp ui/fonts/LICENSE.txt "$stage/site/NOTO-LICENSE.txt"

bytes=0
for file in "$stage/site/"*; do
  count="$(wc -c < "$file")"
  bytes=$((bytes + count))
done
if (( bytes > 100000000 )); then
  printf 'Web export exceeds 100 MB (%s bytes).\n' "$bytes" >&2
  exit 1
fi

mv -- web "$stage/previous"
mv -- "$stage/site" web
printf 'Web export ready: %s bytes in %s/web/\n' "$bytes" "$root"
