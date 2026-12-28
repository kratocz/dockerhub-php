#!/usr/bin/env bash
# Joins the per-platform images into multi-platform images and tags them.
#
# Uploads the image index directly instead of using "docker buildx imagetools create", which
# downloads 32 manifests per image. Docker Hub counts them as pulls (limit 200 per 6 hours).
#
# Env: IMAGE_REPO, TAG, IS_LATEST, DESCRIPTORS_DIR (one subdirectory per platform),
#      DOCKER_USERNAME, DOCKER_PASSWORD, REGISTRY_URL and AUTH_URL (optional, for tests)
set -euo pipefail
shopt -s nullglob

EXPECTED_PLATFORMS=2
INDEX_TYPE="application/vnd.oci.image.index.v1+json"
REGISTRY_URL="${REGISTRY_URL:-https://registry-1.docker.io}"
AUTH_URL="${AUTH_URL:-https://auth.docker.io/token?service=registry.docker.io}"

# Secrets go to curl through stdin, so they are not visible in the process list.
token="$(printf 'user = "%s:%s"\n' "$DOCKER_USERNAME" "$DOCKER_PASSWORD" \
  | curl -fsS --retry 5 -K - "${AUTH_URL}&scope=repository:${IMAGE_REPO}:pull,push" | jq -er .token)"

publish() { # <target> <tag>...
  local target="$1"; shift
  local files=("$DESCRIPTORS_DIR"/*/"$target.json") index tag status
  if [ "${#files[@]}" -ne "$EXPECTED_PLATFORMS" ]; then
    echo "::error::${target}: expected ${EXPECTED_PLATFORMS} platforms, found ${#files[@]}"
    exit 1
  fi
  index="$(jq -cs --arg type "$INDEX_TYPE" '{schemaVersion: 2, mediaType: $type, manifests: .}' "${files[@]}")"
  for tag in "$@"; do
    status="$(printf 'header = "Authorization: Bearer %s"\n' "$token" \
      | curl -sS --retry 5 -K - -X PUT -H "Content-Type: ${INDEX_TYPE}" --data-binary "$index" \
        -o /dev/null -w '%{http_code}' "${REGISTRY_URL}/v2/${IMAGE_REPO}/manifests/${tag}")"
    if [ "$status" != 201 ]; then
      echo "::error::${tag}: Docker Hub answered ${status}, expected 201"
      exit 1
    fi
    echo "Published ${IMAGE_REPO}:${tag}"
  done
}

v2_1_tags=("${TAG}-2.1" "${TAG}-2" "$TAG")
if [ "$IS_LATEST" = "true" ]; then v2_1_tags+=(latest); fi

publish v1_2 "${TAG}-1.2"
publish v1_3 "${TAG}-1.3" "${TAG}-1"
publish v2_0 "${TAG}-2.0"
publish v2_1 "${v2_1_tags[@]}"
