#!/usr/bin/env bash
# Cut an Insomnia release: build the single-file win-x64 exe, tag, and publish a Release
# with Insomnia.exe + SHA256SUMS on Forgejo (source of truth) and GitHub (mirror).
# Usage: tools/release.sh <version>   e.g. tools/release.sh 1.2.0
# Run from a clean clone on main. Needs: dotnet SDK 8+, gt (Forgejo CLI, logged in), gh (logged in), jq.
# No secrets are read or printed here; gt and gh use their own stored logins.
set -euo pipefail

VER="${1:?usage: tools/release.sh <version>}"
TAG="v${VER}"
REPO="arpeake/Insomnia"
FORGEJO_HOST="https://git.airi-usa.com"
export GITEA_CLI_CONFIG_DIR="${GITEA_CLI_CONFIG_DIR:-$HOME/.config/gitea-cli}"
GT="${GT:-$HOME/.local/bin/gt}"
GITC=(-c "credential.${FORGEJO_HOST}.helper=!${GT} auth git-credential --host ${FORGEJO_HOST}")

cd "$(git rev-parse --show-toplevel)"
CSPROJ=src/Insomnia/Insomnia.csproj
OUT="${OUT:-$HOME/rudy-scratch/tmp/insomnia-release-$VER}"

[ "$(git rev-parse --abbrev-ref HEAD)" = main ] || { echo "not on main" >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "working tree not clean" >&2; exit 1; }
git "${GITC[@]}" fetch -q origin main
git merge-base --is-ancestor origin/main HEAD || { echo "origin/main has commits you do not have (pull first)" >&2; exit 1; }
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then echo "tag $TAG already exists" >&2; exit 1; fi

# Bump the version in the csproj if it differs, and commit it.
CUR=$(sed -n 's|.*<Version>\(.*\)</Version>.*|\1|p' "$CSPROJ")
if [ "$CUR" != "$VER" ]; then
  sed -i -E "s|<Version>[^<]*</Version>|<Version>${VER}</Version>|; s|<AssemblyVersion>[^<]*</AssemblyVersion>|<AssemblyVersion>${VER}.0</AssemblyVersion>|; s|<FileVersion>[^<]*</FileVersion>|<FileVersion>${VER}.0</FileVersion>|" "$CSPROJ"
  git add "$CSPROJ"
  git commit -q -m "Version ${VER}"
fi

# Build
rm -rf "$OUT"; mkdir -p "$OUT"
dotnet publish src/Insomnia -c Release -r win-x64 --self-contained true \
  -p:PublishSingleFile=true -p:EnableCompressionInSingleFile=true \
  -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableWindowsTargeting=true -o "$OUT"
[ -s "$OUT/Insomnia.exe" ] || { echo "build produced no Insomnia.exe" >&2; exit 1; }
(cd "$OUT" && sha256sum Insomnia.exe > SHA256SUMS && cat SHA256SUMS)

# Notes: commits since the previous tag (or all commits for the first release)
PREV=$(git describe --tags --abbrev=0 2>/dev/null || true)
NOTES="$OUT/notes.md"
{ echo "Insomnia ${VER}. Windows x64, self-contained single file (no .NET install needed)."; echo
  echo "Changes:"; git log --format='- %s' ${PREV:+"$PREV"..}HEAD; echo
  echo "Verify: sha256sum -c SHA256SUMS"; } > "$NOTES"

# Tag and push to Forgejo (the push mirror copies main and tags to GitHub)
git tag -a "$TAG" -m "Insomnia ${VER}"
git "${GITC[@]}" push origin HEAD:main
git "${GITC[@]}" push origin "$TAG"

# Make sure GitHub has the tag before creating its release
HEAD_SHA=$(git rev-parse HEAD)
ok=0
for i in $(seq 1 24); do
  GH_SHA=$(gh api "repos/${REPO}/git/ref/tags/${TAG}" --jq .object.sha 2>/dev/null || true)
  [ -n "$GH_SHA" ] && { ok=1; break; }
  sleep 5
done
if [ "$ok" != 1 ]; then
  echo "tag not on GitHub after 2 min; pushing directly" >&2
  git -c credential.helper= -c "credential.helper=!gh auth git-credential" push "https://github.com/${REPO}.git" HEAD:main "$TAG"
fi

# Forgejo release
"$GT" release create "$TAG" -R "$REPO" --title "Insomnia ${VER}" -F "$NOTES" --verify-tag \
  --asset "$OUT/Insomnia.exe" --asset "$OUT/SHA256SUMS"
# GitHub release
# GitHub can lag a few seconds after the ref API shows the tag, so retry
for i in 1 2 3 4 5 6; do
  if gh release create "$TAG" -R "$REPO" --title "Insomnia ${VER}" --notes-file "$NOTES" --verify-tag \
       "$OUT/Insomnia.exe" "$OUT/SHA256SUMS"; then break; fi
  [ "$i" = 6 ] && { echo "GitHub release failed" >&2; exit 1; }
  sleep 10
done

echo "Forgejo: ${FORGEJO_HOST}/${REPO}/releases/tag/${TAG}"
echo "GitHub:  https://github.com/${REPO}/releases/tag/${TAG}"
echo "commit:  ${HEAD_SHA}"
