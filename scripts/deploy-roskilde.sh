#!/bin/bash
# Used by cloud-init and SSM. The optional second argument allows isolated checks.
set -euo pipefail

revision=${1:?Usage: bash deploy-roskilde.sh FULL_COMMIT_SHA [DEPLOYMENT_BASE]}
deployment_base=${2:-/srv}
if [[ ! "$revision" =~ ^[0-9a-f]{40}$ ]]; then
  echo "Expected a full 40-character lowercase Git commit SHA." >&2
  exit 1
fi
if [[ "$deployment_base" != /* || "$deployment_base" = / ]]; then
  echo "Deployment base must be an absolute directory other than /." >&2
  exit 1
fi
command -v curl >/dev/null
command -v unzip >/dev/null

mkdir -p "$deployment_base/roskilde-releases"
deployment_base=$(realpath "$deployment_base")
release_root="$deployment_base/roskilde-releases"
release="$release_root/$revision"
workdir=$(mktemp -d "$release_root/.download.XXXXXXXX")
cleanup() {
  # Only remove the exact directory created by mktemp inside this release root.
  if [[ "$workdir" == "$release_root"/.download.* && -d "$workdir" ]]; then
    rm -rf -- "$workdir"
  fi
}
trap cleanup EXIT

if [[ ! -d "$release" ]]; then
  curl --fail --show-error --silent --location --retry 4 --retry-delay 3 \
    --connect-timeout 15 --max-time 120 \
    "https://codeload.github.com/pau-arasa/Roskilde-landingpage/zip/$revision" \
    -o "$workdir/source.zip"
  unzip -q "$workdir/source.zip" -d "$workdir/source"
  source_root="$workdir/source/Roskilde-landingpage-$revision"
  mkdir "$workdir/site"
  # Publish only the main site, excluding preview alternatives and server scripts.
  install -m 0644 "$source_root/index.html" "$source_root"/*.css \
    "$source_root"/*.js "$workdir/site/"
  cp -R "$source_root/assets" "$workdir/site/assets"
  printf 'ready\n' > "$workdir/site/healthz"
  printf '%s\n' "$revision" > "$workdir/site/deployment-revision.txt"
  find "$workdir/site" -type d -exec chmod 0755 {} +
  find "$workdir/site" -type f -exec chmod 0644 {} +
  mv "$workdir/site" "$release"
fi

test -s "$release/index.html"
test -s "$release/script.js"
test -s "$release/assets/hero.png"
test "$(cat "$release/deployment-revision.txt")" = "$revision"
test "$(cat "$release/healthz")" = ready

current="$deployment_base/roskilde"
next="$workdir/current"
ln -s "$release" "$next"
if [[ -e "$current" && ! -L "$current" ]]; then
  # Keep the original bootstrap page or earlier manual deployment recoverable.
  mv "$current" "$release_root/pre-repository-$(date -u +%Y%m%dT%H%M%S)-$$"
fi
mv -Tf "$next" "$current"
echo "Roskilde deployed: $revision -> $current"
