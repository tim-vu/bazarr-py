#!/usr/bin/env bash
# Regenerate the Bazarr OpenAPI client in this repository.
#
# The spec is the committed export spec/bazarr-<BAZARR_VERSION>.json,
# converted to OpenAPI 3.0 and patched by spec/overlay.jq; no running Bazarr
# is needed. The generator version comes
# from versions.env. The package version comes from
# .release-please-manifest.json so regenerating never clobbers a version bump
# made by release-please. Requires a JRE and jq. The generator jar is
# downloaded once into ${XDG_CACHE_HOME:-~/.cache}/bazarr-py and reused, so
# later runs work offline.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# shellcheck source=versions.env
source "$here/versions.env"
package_version="$(jq -er '.["."]' "$here/.release-please-manifest.json")"
spec="$here/spec/bazarr-${BAZARR_VERSION}.json"

cache="${XDG_CACHE_HOME:-$HOME/.cache}/bazarr-py"
jar="$cache/openapi-generator-cli-${GENERATOR_VERSION}.jar"
if [ ! -f "$jar" ]; then
  mkdir -p "$cache"
  jar_url="https://repo1.maven.org/maven2/org/openapitools/openapi-generator-cli/${GENERATOR_VERSION}/openapi-generator-cli-${GENERATOR_VERSION}.jar"
  curl -sSfL -o "$jar.partial" "$jar_url"
  mv "$jar.partial" "$jar"
fi

# Convert Bazarr's Swagger 2.0 spec to OpenAPI 3.0 first: the overlay targets
# 3.0 (see spec/overlay.jq for why).
java -jar "$jar" generate -i "$spec" -g openapi -o "$tmp/oas3" >/dev/null
jq -f "$here/spec/overlay.jq" "$tmp/oas3/openapi.json" > "$tmp/spec.json"

java -jar "$jar" generate \
  -i "$tmp/spec.json" \
  -g python \
  -o "$tmp/out" \
  --git-user-id=tim-vu \
  --git-repo-id=bazarr-py \
  --additional-properties="packageName=bazarr,projectName=bazarr-py,packageVersion=${package_version},library=urllib3,packageUrl=https://github.com/tim-vu/bazarr-py" \
  --global-property=apiTests=false,modelTests=false,apiDocs=false,modelDocs=false

# Generated CI and publishing scaffolding is replaced by our own workflows.
rm -rf "$tmp/out/.github" "$tmp/out/.travis.yml" "$tmp/out/.gitlab-ci.yml" "$tmp/out/git_push.sh"

# Set package metadata, and let release-please bump the version on the lines
# that carry it.
"$here/scripts/mark-version.sh" "$tmp/out" "$package_version"

# Replace the generated client. Only top-level entries the generator produced
# are removed, so files we own (workflows, scripts, spec, tests) survive.
for generated in "$tmp"/out/* "$tmp"/out/.[!.]*; do
  rm -rf "${here:?}/$(basename "$generated")"
done
cp -a "$tmp/out/." "$here/"

echo "Regenerated Bazarr client ${package_version} (Bazarr ${BAZARR_VERSION}) in $here"
