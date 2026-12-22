#!/bin/bash
# Brings the newest WinMac release into Sake Engine: the release goes onto the branch `upstream`, which is merged under
# Sake's commits, and the engine is built again. A release that clashes with Sake's changes, or does not build, leaves
# the engine as it was.
#   tools/macos/sake-update.sh
# SAKE_RELEASE_ZIP=<file> takes a release from disk; SAKE_UPDATE_BUILD=0 stops before the build (both for testing).
set -euo pipefail
cd "$(dirname "$0")/../.."
repo=https://api.github.com/repos/sahib453/WinMac/releases/latest
[ -z "$(git status --porcelain)" ] || { echo "The engine has changes that are not committed. Commit them first." >&2; exit 1; }
main=$(git symbolic-ref --short HEAD)
before=$(git rev-parse HEAD)
work=$(mktemp -d "${TMPDIR:-/tmp}/sake-update.XXXXXX")
cleanup() { git worktree remove --force "$work/tree" 2>/dev/null || true; rm -rf "$work"; }
trap cleanup EXIT

if [ -n "${SAKE_RELEASE_ZIP:-}" ]; then
    cp "$SAKE_RELEASE_ZIP" "$work/release.zip"
else
    curl -fsSL "$repo" > "$work/release.json"
    read -r tag url sum < <(/usr/bin/python3 -I -c '
import json, sys
d = json.load(open(sys.argv[1]))
a = next(x for x in d["assets"] if x["name"].endswith("-macOS-arm64.zip"))
print(d["tag_name"], a["browser_download_url"], a["digest"].split(":")[1])' "$work/release.json")
    # What the engine has, not what `upstream` has: an update that failed left its release there.
    have=$(git show HEAD:Cargo.toml | awk -F'"' '/^version = "/ {print $2; exit}')
    if [ "$tag" = "v$have" ]; then echo "Sake Engine already has WinMac $tag, the newest."; exit 0; fi
    echo "Downloading WinMac $tag..."
    curl -fsSL -o "$work/release.zip" "$url"
    echo "$sum  $work/release.zip" | shasum -a 256 -c -
fi
ditto -x -k "$work/release.zip" "$work/x"
[ -f "$work/x/WinMac/Cargo.toml" ] || { echo "The release does not look like WinMac's source." >&2; exit 1; }
version=$(awk -F'"' '/^version = "/ {print $2; exit}' "$work/x/WinMac/Cargo.toml")

git worktree add -q "$work/tree" upstream
rsync -a --delete --exclude .git "$work/x/WinMac/" "$work/tree/"
git -C "$work/tree" add -A
git -C "$work/tree" diff --cached --quiet || git -C "$work/tree" commit -q -m "WinMac $version release source"

echo "Merging WinMac $version under Sake's changes..."
if ! git merge -q -m "Merge WinMac $version" upstream; then
    echo "WinMac $version changed the same code as Sake:" >&2
    git diff --name-only --diff-filter=U >&2
    git merge --abort
    echo "Nothing was changed; the engine works as before. Sake needs an update for this release." >&2
    exit 1
fi
[ "${SAKE_UPDATE_BUILD:-1}" != 0 ] || exit 0
echo "Building (a few minutes)..."
if ! WINEMSYNC=1 WINMAC_SKIP_LAUNCHER_BUILD=1 ./setup.sh; then
    echo "WinMac $version did not build. Going back to the engine you had..." >&2
    # The tree was clean before the merge, so only the merge goes.
    git reset -q --hard "$before"
    WINEMSYNC=1 WINMAC_SKIP_LAUNCHER_BUILD=1 ./setup.sh || true
    exit 1
fi
echo "Sake Engine now includes WinMac $version."
