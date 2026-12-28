#!/usr/bin/env bash
# Joins the per-platform images into multi-platform images and tags them.
# Env: IMAGE_REPO, TAG, IS_LATEST, DIGESTS_DIR (one subdirectory per platform)
set -euo pipefail
shopt -s nullglob

EXPECTED_PLATFORMS=2

publish() { # <target> <tag>...
  local target="$1"; shift
  local args=() sources=() tag file
  for tag in "$@"; do args+=(--tag "${IMAGE_REPO}:${tag}"); done
  for file in "$DIGESTS_DIR"/*/"$target"; do sources+=("${IMAGE_REPO}@$(cat "$file")"); done
  if [ "${#sources[@]}" -ne "$EXPECTED_PLATFORMS" ]; then
    echo "::error::${target}: expected ${EXPECTED_PLATFORMS} platforms, found ${#sources[@]}"
    exit 1
  fi
  docker buildx imagetools create "${args[@]}" "${sources[@]}"
}

v2_1_tags=("${TAG}-2.1" "${TAG}-2" "$TAG")
if [ "$IS_LATEST" = "true" ]; then v2_1_tags+=(latest); fi

publish v1_2 "${TAG}-1.2"
publish v1_3 "${TAG}-1.3" "${TAG}-1"
publish v2_0 "${TAG}-2.0"
publish v2_1 "${v2_1_tags[@]}"
