#!/usr/bin/env bash
# Cut a release: update the version in README.md, commit, tag, push, and create a GitHub release.
#
# Usage:
#   scripts/release.sh <version> [--skip-tests] [--draft] [--yes]
#
#   <version>      Semantic version without a leading "v", e.g. 0.1.0 or 1.2.0-beta.1.
#   --skip-tests   Do not run `swift test` before releasing.
#   --draft        Create the GitHub release as a draft.
#   --yes          Do not ask for confirmation before pushing.
#
# Requires: git, swift, gh (logged in). Run from anywhere inside the repository.
set -euo pipefail

die() { echo "error: $*" >&2; exit 1; }

version=""
run_tests=1
draft=()
assume_yes=0
for arg in "$@"; do
    case "$arg" in
        --skip-tests) run_tests=0 ;;
        --draft) draft=(--draft) ;;
        --yes|-y) assume_yes=1 ;;
        -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        -*) die "unknown option: $arg" ;;
        *) [[ -z "$version" ]] || die "version given twice"; version="$arg" ;;
    esac
done

[[ -n "$version" ]] || die "missing version. Usage: scripts/release.sh <version> [--skip-tests] [--draft] [--yes]"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]] \
    || die "'$version' is not a semantic version like 1.2.3 (no leading 'v')"

cd "$(git rev-parse --show-toplevel)"

command -v gh >/dev/null || die "gh is not installed"
gh auth status >/dev/null 2>&1 || die "gh is not logged in. Run: gh auth login -h github.com"

# Repository state.
branch="$(git branch --show-current)"
[[ "$branch" == "main" ]] || die "releases are cut from main (current branch: $branch)"
[[ -z "$(git status --porcelain)" ]] || die "working tree is not clean"

git fetch --quiet --tags origin
[[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] \
    || die "local main and origin/main differ. Pull or push first"
! git rev-parse -q --verify "refs/tags/$version" >/dev/null || die "tag $version already exists"

latest="$(git tag --list --sort=-v:refname | head -n1)"
if [[ -n "$latest" ]]; then
    highest="$(printf '%s\n%s\n' "$latest" "$version" | sort -V | tail -n1)"
    [[ "$highest" == "$version" ]] || die "$version is not newer than the latest tag $latest"
fi

# Tests.
if (( run_tests )); then
    echo "==> swift test"
    swift test
fi

# Point the README's installation snippet at the new version.
readme="README.md"
sed -E -i '' \
    -e "s#(\.package\(url: \"https://github\.com/[^\"]+\", )(from: \"[^\"]*\"|branch: \"[^\"]*\")\)#\1from: \"$version\")#" \
    "$readme"
grep -q "from: \"$version\"" "$readme" || die "could not find the .package(url:...) line in $readme"

echo
echo "Release $version${latest:+ (previous: $latest)}"
git --no-pager diff --stat
if (( ! assume_yes )); then
    read -r -p "Commit, tag, push and publish the release? [y/N] " answer
    [[ "$answer" =~ ^[Yy]$ ]] || { git checkout -- "$readme"; die "aborted, README change reverted"; }
fi

if [[ -n "$(git status --porcelain "$readme")" ]]; then
    git add "$readme"
    git commit --quiet -m "Release $version"
fi
git tag -a "$version" -m "Release $version"
git push --quiet origin main
git push --quiet origin "refs/tags/$version"

prerelease=()
[[ "$version" == *-* ]] && prerelease=(--prerelease)

notes_start=()
[[ -n "$latest" ]] && notes_start=(--notes-start-tag "$latest")

gh release create "$version" \
    --title "$version" \
    --generate-notes \
    --verify-tag \
    ${notes_start[@]+"${notes_start[@]}"} \
    ${prerelease[@]+"${prerelease[@]}"} \
    ${draft[@]+"${draft[@]}"}

echo "==> Released $version"
