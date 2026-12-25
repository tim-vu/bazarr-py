# Maintaining bazarr-py

## What is generated

`./generate.sh` writes everything under `bazarr/` and the packaging files
(`README.md`, `pyproject.toml`, `setup.py`, `requirements.txt`, `tox.ini`, `.gitignore`,
`.openapi-generator*`, ...). Never edit these by hand. CI regenerates and fails
if the tree differs.

Maintained by hand:

| Path | Purpose |
| --- | --- |
| `versions.env` | Generator version and the pinned Bazarr image (tag + digest). Renovate edits it. |
| `spec/bazarr-<version>.json` | The spec as Bazarr serves it, pretty-printed with sorted keys and otherwise unmodified. Written by `scripts/export-spec.sh`. |
| `spec/overlay.jq` | Every change made to that spec, each with a comment. |
| `scripts/` | `export-spec.sh`, `with-bazarr.sh`, `mark-version.sh` (post-processing of generator output). |
| `tests/` | Unit tests, plus integration tests that run against the pinned image. |

## Generating

```sh
./generate.sh
```

Needs a JRE (CI uses Temurin 25) and jq. The first run downloads the generator
jar into `${XDG_CACHE_HOME:-~/.cache}/bazarr-py/`. Later runs work offline.
No Bazarr is needed. The pipeline:

1. `spec/bazarr-<BAZARR_VERSION>.json` (Swagger 2.0) is converted to OpenAPI
   3.0 by the generator itself (`-g openapi`).
2. `spec/overlay.jq` patches the 3.0 document. It targets 3.0 because the
   2.0→3.0 converter drops `collectionFormat: multi` on form fields, and only a
   3.0 `encoding` (`style: form`, `explode: true`) makes the client send
   `languages-enabled` as repeated keys.
3. The python generator runs; `scripts/mark-version.sh` sets the distribution
   name and the description (package metadata and the README line under the
   title) and adds the release-please version markers.

No template overrides are used. The jellyfin-py template carried a patched
`api.mustache` for openapi-generator #16071 (`.value` on enum-typed path/query
parameters). The bug is still in 7.29.0, but it only affects parameters that
`$ref` an enum schema, and this spec has none. If a future spec or overlay adds
one, the generated code fails with `'str' object has no attribute 'value'`.

## Exporting the spec

Bazarr publishes no static spec. flask-restx serves it from the running app
at `/api/swagger.json` (no authentication needed).

```sh
scripts/export-spec.sh
```

This starts the image pinned in `versions.env` with `scripts/with-bazarr.sh`:
docker (or podman, or `$CONTAINER_ENGINE`), bound to 127.0.0.1 on a random
port, with a random API key and no volumes. The script checks that
`info.version` equals `BAZARR_VERSION`, writes `spec/bazarr-<version>.json`,
deletes specs of other versions, and removes the container. The CI
`integration` job re-exports the spec and fails if it differs from the
committed one.

The image is linuxserver.io's `lscr.io/linuxserver/bazarr`. Its bare version
tag (`1.6.2`) is tracked, and the digest pins one build of it.

## Tests

```sh
pytest tests                                   # unit tests; integration tests skip
scripts/with-bazarr.sh pytest -m integration tests
```

The integration tests need `BAZARR_URL` and `BAZARR_API_KEY`, which
`with-bazarr.sh` exports.

## New Bazarr release

1. Renovate sees a new version tag of the Bazarr image and opens a PR that
   bumps `BAZARR_VERSION` and `BAZARR_DIGEST`. Its commit is
   `feat: update Bazarr to <version>` with the footer `Release-As: <version>`.
   Rebuilds of the same version (digest-only updates) are ignored.
2. `regenerate.yml` runs on that branch. It exports `spec/bazarr-<version>.json`
   from the new image, runs `generate.sh` and the tests against that image,
   and commits the result.
3. Review the spec diff. Endpoints that the overlay patches may have changed
   shape, so check `bazarr/api/system/settings.py`, `app/config.py`
   (validators, `save_settings`) and `app/database.py` for the new version, and
   adjust `spec/overlay.jq` if needed. The overlay stops `generate.sh` with
   an error if the endpoints it patches gain a response schema, disappear, or
   if `/system/settings` stops being hidden. Other shape changes, such as a
   renamed form key, only show up in the integration tests.
4. Merge with **rebase** or a merge commit so the `Release-As:` footer reaches
   `main`. A squash merge drops it.

This replaces jellyfin-py's daily spec poll (`sync-spec.yml`). Bazarr's spec
only changes with a Bazarr release, and every release ships a versioned image.
Renovate already tracks the generator version, so it watches the image tag
too, and the existing `regenerate.yml` gains an export step. No extra
scheduled workflow or PR-opening token is needed.

## Version policy

The package version is the Bazarr version.

- A new Bazarr version releases through `Release-As` (above).
- Renovate bumps `GENERATOR_VERSION`, and `regenerate.yml` commits the
  regenerated client. These are `chore(deps)` commits and do not release by
  themselves.
- For a client-only fix that must ship before Bazarr moves, push a commit
  with the footer `Release-As: <version>.post1`.
- release-please then opens a release PR. Merging it tags the release, and
  `release.yml` publishes to PyPI.

## One-time setup

1. Create the GitHub repository `tim-vu/bazarr-py` and push `main`.
2. Install the Renovate GitHub App on the repository.
3. Allow GitHub Actions to create and approve pull requests (Settings →
   Actions → General → Workflow permissions), which release-please needs.
   PRs and commits made with `GITHUB_TOKEN` do not trigger CI. For checks on
   them, use a PAT or GitHub App token.
4. Allow rebase merging (Settings → General → Pull Requests). You can disable
   squash merging so `Release-As:` footers cannot be lost.
5. On PyPI, add a pending trusted publisher for project `bazarr-py`: owner
   `tim-vu`, repository `bazarr-py`, workflow `release.yml`, environment
   `pypi`. Then create the `pypi` environment in the GitHub repository
   settings.
