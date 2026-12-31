#!/usr/bin/env bash
set -euo pipefail

fail() {
  printf '::error::%s\n' "$1" >&2
  exit 1
}

repo="$GITHUB_REPOSITORY"
[[ "$repo" =~ ^[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+$ ]] || fail "Invalid repository"
api="repos/$repo"

if [[ -n "$WINDOWS_TAG" || -n "$MACOS_TAG" ]]; then
  # Normal release: both native jobs returned the source they actually built.
  [[ "$WINDOWS_TAG" == "$MACOS_TAG" && "$WINDOWS_SHA" == "$MACOS_SHA" ]] ||
    fail "The two native builds used different sources"
  tag="$WINDOWS_TAG"
  sha="$WINDOWS_SHA"
  run="$GITHUB_RUN_ID"
else
  # Recovery: only accept an existing Release Beta run in this repository.
  # Never use a PR artifact or infer the source from the current branch tip.
  [[ "$GITHUB_REF" == refs/heads/main ]] || fail "Recover a build from the main branch only"
  run="$RETRY_RUN"
  if [[ "$GITHUB_EVENT_NAME" == push ]]; then
    read -r run < .github/beta-publish-run
  fi
  [[ "$run" =~ ^[1-9][0-9]{0,18}$ ]] || fail "Invalid build ID"
  metadata=$(gh api "$api/actions/runs/$run")
  jq -e --arg repo "$repo" '
    .path == ".github/workflows/release-beta.yml" and .event == "push" and
    .head_repository.full_name == $repo and .status == "completed"
  ' <<< "$metadata" >/dev/null || fail "Not a completed Release Beta push in this repository"
  head=$(jq -r .head_sha <<< "$metadata")
  branch=$(jq -r .head_branch <<< "$metadata")
  [[ "$head" =~ ^[a-f0-9]{40}$ ]] || fail "Invalid workflow commit"
  if [[ "$branch" == main ]]; then
    pin=$(gh api -H 'Accept: application/vnd.github.raw+json' "$api/contents/.github/beta-version?ref=$head")
    { read -r tag; read -r sha; } <<< "$pin"
  else
    tag="$branch"
    sha="$head"
  fi
  gh api "$api/actions/runs/$run/jobs?filter=latest&per_page=100" |
    jq -e '[.jobs[] | select(.conclusion == "success") | .name] |
      index("windows / build") != null and index("macos / build") != null' >/dev/null ||
    fail "Both native build jobs must have succeeded"
fi

[[ "$run" =~ ^[1-9][0-9]{0,18}$ ]] || fail "Invalid build ID"
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+-beta\.[0-9]+$ && "$sha" =~ ^[a-f0-9]{40}$ ]] ||
  fail "Invalid Beta tag or source commit"
[[ "$(gh api "$api/commits/$tag" --jq .sha)" == "$sha" ]] || fail "The tag no longer matches the build"
echo "Publishing $tag from run $run ($sha)"
files=(SanFenTianXia-win64.zip SanFenTianXia-macos-universal.zip)
if gh release view "$tag" --repo "$repo" >/dev/null 2>&1; then
  echo 'The release already exists. No files were overwritten.'
else
  artifacts=$(gh api "$api/actions/runs/$run/artifacts?per_page=100")
  for file in "${files[@]}"; do
    record=$(jq -er --arg file "$file" '
      [.artifacts[] | select(.name == $file and .expired == false)] |
      select(length == 1) | .[0] | [.id, .size_in_bytes, .digest] | @tsv
    ' <<< "$artifacts") || fail "Missing, expired or ambiguous build artifact"
    read -r id size digest <<< "$record"
    [[ "$id" =~ ^[0-9]+$ && "$size" =~ ^[1-9][0-9]{0,9}$ && "$size" -lt 2147483648 ]] ||
      fail "Invalid artifact ID or file size"
    [[ "$digest" =~ ^sha256:[a-f0-9]{64}$ ]] || fail "Missing artifact SHA-256"
    # The build workflows upload one raw ZIP per artifact (archive: false).
    echo "Downloading $file from artifact $id"
    gh api "$api/actions/artifacts/$id/zip" > "$file"
    [[ "$(wc -c < "$file" | tr -d ' ')" == "$size" ]] || fail "Incomplete download"
    printf '%s  %s\n' "${digest#sha256:}" "$file" | sha256sum --check -
    unzip -tq "$file"
  done
  sha256sum "${files[@]}" > SHA256SUMS.txt
  [[ "$(gh api "$api/commits/$tag" --jq .sha)" == "$sha" ]] || fail "The tag changed during download"
  gh release create "$tag" --repo "$repo" --verify-tag --prerelease --latest=false \
    --title "三分天下 3D $tag" --notes-file .github/beta-notes.md \
    "${files[@]}" SHA256SUMS.txt
fi

base="https://github.com/$repo/releases"
release=$(gh api "$api/releases/tags/$tag")
jq -e '.draft == false and .prerelease == true' <<< "$release" >/dev/null
printf '## [%s](%s/tag/%s)\n\n' "$tag" "$base" "$tag" >> "$GITHUB_STEP_SUMMARY"
for file in "${files[@]}" SHA256SUMS.txt; do
  url="$base/download/$tag/$file"
  jq -e --arg url "$url" 'any(.assets[]; .state == "uploaded" and .size > 0 and .browser_download_url == $url)' \
    <<< "$release" >/dev/null
  # Check the same public URLs that players see, without sending GitHub credentials.
  curl -q -fsSIL --proto '=https' --retry 4 --retry-all-errors --retry-delay 5 \
    --max-time 60 --output /dev/null "$url"
  printf -- '- [%s](%s)\n' "$file" "$url" >> "$GITHUB_STEP_SUMMARY"
done
