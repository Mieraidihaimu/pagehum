#!/bin/bash
# Build, sign with Developer ID, notarize, and package Pagehum.app. Does not publish.
set -euo pipefail
usage='Usage: release-macos.sh VERSION
Required environment:
  PAGEHUM_NOTARY_PROFILE   notarytool keychain profile name
Optional environment:
  PAGEHUM_SIGNING_IDENTITY  default: Developer ID Application
  PAGEHUM_TEAM_ID           default: B25LW5K7BX
  PAGEHUM_BUILD_NUMBER      default: the project build number
  PAGEHUM_NOTARY_KEYCHAIN   keychain that holds the notarytool profile'
version="${1:-}"
[[ "$version" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || { printf '%s\n' "$usage" >&2; exit 2; }
[ -n "${PAGEHUM_NOTARY_PROFILE:-}" ] || { printf '%s\n' "$usage" >&2; exit 2; }
repo="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo"
identity="${PAGEHUM_SIGNING_IDENTITY:-Developer ID Application}"
team="${PAGEHUM_TEAM_ID:-B25LW5K7BX}"
derived="${PAGEHUM_BUILD_DIR:-$repo/.build/macos-release}"
release="$repo/.build/releases"
mkdir -p "$release"
staging="$(mktemp -d "$repo/.build/pagehum-mac-release.XXXXXX")"
trap 'rm -rf "$staging"' EXIT

settings=(MARKETING_VERSION="$version" ARCHS=arm64 CODE_SIGN_STYLE=Manual
  CODE_SIGN_IDENTITY="$identity" DEVELOPMENT_TEAM="$team"
  OTHER_CODE_SIGN_FLAGS=--timestamp CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO)
[ -z "${PAGEHUM_BUILD_NUMBER:-}" ] || settings+=(CURRENT_PROJECT_VERSION="$PAGEHUM_BUILD_NUMBER")
xcodebuild -project Pagehum.xcodeproj -scheme Pagehum-macOS -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$derived" \
  -onlyUsePackageVersionsFromResolvedFile -archivePath "$staging/Pagehum.xcarchive" \
  "${settings[@]}" archive
app="$staging/Pagehum.app"
ditto "$staging/Pagehum.xcarchive/Products/Applications/Pagehum.app" "$app"

notices="$app/Contents/Resources/Notices"
checkouts="$derived/SourcePackages/checkouts"
[ -d "$checkouts" ] || { printf 'Missing dependency sources for license notices\n' >&2; exit 1; }
mkdir -p "$notices/Pagehum"
cp LICENSE NOTICE "$notices/Pagehum/"
while IFS= read -r -d '' license; do
  relative="${license#"$checkouts/"}"
  mkdir -p "$notices/$(dirname "$relative")"
  cp "$license" "$notices/$relative"
done < <(find "$checkouts" -type f \( -name 'LICENSE*' -o -name 'COPYING*' -o -name 'NOTICE*' \) -print0)

# Adding notices invalidates the outer signature; nested frameworks keep theirs.
codesign --force --options runtime --timestamp --entitlements Pagehum/Pagehum.entitlements \
  --sign "$identity" "$app"
python3 scripts/verify-macos-app.py "$app" --version "$version" --distribution

notary=(--keychain-profile "$PAGEHUM_NOTARY_PROFILE")
[ -z "${PAGEHUM_NOTARY_KEYCHAIN:-}" ] || notary+=(--keychain "$PAGEHUM_NOTARY_KEYCHAIN")
ditto -c -k --keepParent "$app" "$staging/notarize.zip"
xcrun notarytool submit "$staging/notarize.zip" "${notary[@]}" --wait --timeout 1h \
  --output-format json > "$staging/notary.json"
read -r submission status < <(python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); print(r["id"], r["status"])' "$staging/notary.json")
if [ "$status" != Accepted ]; then
  xcrun notarytool log "$submission" "${notary[@]}" >&2 || true
  printf 'Notarization %s: %s\n' "$submission" "$status" >&2
  exit 1
fi
xcrun stapler staple "$app"
xcrun stapler validate "$app"
spctl --assess --type execute --verbose=2 "$app"

archive="Pagehum-$version-macOS-arm64.app.zip"
ditto -c -k --keepParent "$app" "$release/$archive"
(cd "$release" && shasum -a 256 "$archive" > "$archive.sha256")
printf 'Packaged %s/%s\n' "$release" "$archive"
