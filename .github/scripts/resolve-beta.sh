#!/usr/bin/env bash
set -euo pipefail

# Resolve a tag locally on each native runner so neither build waits on a third VM.
expected=""
if [[ "$GITHUB_EVENT_NAME" == workflow_dispatch ]]; then
  tag="$REQUESTED_TAG"
elif [[ "$GITHUB_REF_TYPE" == tag ]]; then
  tag="$GITHUB_REF_NAME"
else
  {
    read -r tag
    read -r expected
  } < .github/beta-version
  [[ "$expected" =~ ^[0-9a-f]{40}$ ]]
fi
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+-beta\.[0-9]+$ ]]
git fetch --no-tags --depth=1 origin "refs/tags/$tag"
sha=$(git rev-parse --verify 'FETCH_HEAD^{commit}')
[[ -z "$expected" || "$sha" == "$expected" ]]
printf 'tag=%s\nsha=%s\n' "$tag" "$sha" >> "$GITHUB_OUTPUT"
