#!/usr/bin/env bash
# Resolve an exact lightweight or annotated tag in the public source repository.
set -euo pipefail
[[ $# = 1 && $1 =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 2
repo=maxxxbond/pentad
object=$(gh api "repos/$repo/git/ref/tags/$1" --jq .object)
for depth in 1 2 3 4 5; do
  sha=$(jq -er .sha <<< "$object"); type=$(jq -er .type <<< "$object")
  [[ "$sha" =~ ^[0-9a-f]{40}$ ]] || exit 1
  case "$type" in
    commit) printf '%s\n' "$sha"; exit 0 ;;
    tag) object=$(gh api "repos/$repo/git/tags/$sha" --jq .object) ;;
    *) exit 1 ;;
  esac
done
exit 1
