#!/usr/bin/env bash
# Builds the universal, locally signed notification test app on a Mac with Xcode and XcodeGen.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
output=${1:-"$root/build/notification-dmg"}
mkdir -p "$output"
output=$(cd "$output" && pwd)
if ! command -v xcodegen >/dev/null; then
    echo 'This build needs XcodeGen. Install it with brew install xcodegen.' >&2
    exit 1
fi
if [[ ! -f ThirdParty/mediaremote-adapter/bin/mediaremote-adapter.pl ]]; then
    git submodule update --init --recursive
fi

scratch=$(mktemp -d "${TMPDIR:-/tmp}/ILoveNotch-notifications.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
commit=$(git rev-parse --short HEAD 2>/dev/null || echo local)
xcodegen generate --spec project-compact-player.yml --quiet
xcodebuild -project OpenNotch.xcodeproj -scheme OpenNotch -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$scratch/DerivedData" \
    'ARCHS=arm64 x86_64' ONLY_ACTIVE_ARCH=NO OPENNOTCH_SOURCE= \
    OPENNOTCH_COMMIT="$commit+notifications" -quiet build
app="$scratch/DerivedData/Build/Products/Release/ILoveNotch.app"
lipo "$app/Contents/MacOS/ILoveNotch" -verify_arch arm64 x86_64
codesign --verify --deep --strict "$app"

mkdir "$scratch/volume"
ditto "$app" "$scratch/volume/ILoveNotch.app"
ln -s /Applications "$scratch/volume/Applications"
name=ILoveNotch-Notifications.dmg
hdiutil create -volname "ILoveNotch Notifications" -srcfolder "$scratch/volume" -fs HFS+ -format UDZO "$scratch/$name"
hdiutil verify "$scratch/$name"
(cd "$scratch" && shasum -a 256 "$name" > SHA256SUMS)
mv "$scratch/$name" "$scratch/SHA256SUMS" "$output/"
echo "$output/$name"
