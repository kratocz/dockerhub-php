#!/usr/bin/env bash
# Builds all versioned targets for the platform of this machine.
# With PUSH=true, pushes them without a tag and stores their descriptors in DESCRIPTORS_DIR.
# Env: BASE_IMAGE, IMAGE_REPO, ARCH, PUSH, DESCRIPTORS_DIR
set -euo pipefail

output="type=cacheonly"
if [ "$PUSH" = "true" ]; then
  output="type=image,name=${IMAGE_REPO},push-by-digest=true,name-canonical=true,push=true"
fi

mkdir -p "$DESCRIPTORS_DIR"
for target in v1_2 v1_3 v2_0 v2_1; do
  echo "::group::Build ${target}"
  metadata="$(mktemp)"
  docker buildx build --progress plain --provenance=false \
    --build-arg "PHP_IMAGE=${BASE_IMAGE}" --target "$target" \
    --output "$output" --metadata-file "$metadata" .
  if [ "$PUSH" = "true" ]; then
    jq -e --arg arch "$ARCH" '."containerimage.descriptor"
      | {mediaType, digest, size, platform: {os: "linux", architecture: $arch}}
      | select(.digest and .size)' "$metadata" > "${DESCRIPTORS_DIR}/${target}.json"
  fi
  echo "::endgroup::"
done
