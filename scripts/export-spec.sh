#!/usr/bin/env bash
# Export Bazarr's OpenAPI (Swagger 2.0) spec from the image pinned in
# versions.env and write it to spec/bazarr-<version>.json, replacing any spec
# of another version.
#
# Bazarr publishes no static spec: flask-restx serves it at /api/swagger.json
# from the running app. The file is stored unpatched, only pretty-printed with
# sorted keys: flask-restx emits a path's methods in Python set order, which
# changes with every process, so the served bytes differ between runs. Sorting
# makes exports reproducible and diffs readable. Patches belong in
# spec/overlay.jq. Requires docker or podman, curl and jq.
set -euo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# shellcheck source=versions.env
source "$here/versions.env"

# shellcheck disable=SC2016 # expanded by the inner shell
"$here/scripts/with-bazarr.sh" sh -c 'curl -sSf -o "$1" "$BAZARR_URL/api/swagger.json"' sh "$tmp/raw.json"

served_version="$(jq -er '.info.version' "$tmp/raw.json")"
if [ "$served_version" != "$BAZARR_VERSION" ]; then
  echo "export-spec: image serves spec version ${served_version}, expected ${BAZARR_VERSION}" >&2
  exit 1
fi

find "$here/spec" -maxdepth 1 -name 'bazarr-*.json' ! -name "bazarr-${BAZARR_VERSION}.json" -delete
jq -S . "$tmp/raw.json" > "$here/spec/bazarr-${BAZARR_VERSION}.json"

echo "Exported spec/bazarr-${BAZARR_VERSION}.json"
