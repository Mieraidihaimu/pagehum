#!/bin/bash
# Mac regression tests followed by an ad hoc signed Release archive.
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo"
derived="${PAGEHUM_BUILD_DIR:-$repo/.build/macos-verification}"
artifacts="${PAGEHUM_VERIFY_OUTPUT:-$repo/.build/macos-verification-results/$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$artifacts"
# Library validation rejects ad hoc signed frameworks when the hardened runtime is on.
common=(-project Pagehum.xcodeproj -scheme Pagehum-macOS -derivedDataPath "$derived"
  -onlyUsePackageVersionsFromResolvedFile ARCHS=arm64
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= ENABLE_HARDENED_RUNTIME=NO)
xcodebuild "${common[@]}" -destination 'platform=macOS,arch=arm64' -configuration Debug \
  CODE_SIGN_ENTITLEMENTS= ENABLE_APP_SANDBOX=NO ENABLE_DEBUG_DYLIB=NO \
  -collect-test-diagnostics never -parallel-testing-enabled NO \
  -test-timeouts-enabled YES -maximum-test-execution-time-allowance 120 \
  -resultBundlePath "$artifacts/Tests.xcresult" \
  'EXCLUDED_SOURCE_FILE_NAMES=kokoro-v1_0.safetensors voices.npz' test
xcodebuild "${common[@]}" -destination 'generic/platform=macOS' -configuration Release \
  -archivePath "$artifacts/Pagehum.xcarchive" archive
python3 scripts/verify-macos-app.py "$artifacts/Pagehum.xcarchive/Products/Applications/Pagehum.app"
printf '\nVerification artifacts: %s\n' "$artifacts"
