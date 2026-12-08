#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build="$PWD/.build"
dist="$PWD/dist"
signing_identity="${SIGNING_IDENTITY:--}"
installer_identity="${INSTALLER_SIGNING_IDENTITY:-}"
notary_profile="${NOTARY_PROFILE:-}"

if [[ -L "$build" || -L "$dist" || ( -e "$dist" && ! -d "$dist" ) ]]; then
    echo "Build and dist must be local project directories, not symbolic links." >&2
    exit 1
fi
if [[ -n "$notary_profile" && ( "$signing_identity" == "-" || -z "$installer_identity" ) ]]; then
    echo "Notarization requires SIGNING_IDENTITY and INSTALLER_SIGNING_IDENTITY." >&2
    exit 1
fi

mkdir -p "$build"
stage="$(mktemp -d "$build/release.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/Click.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"

sdk="$(xcrun --sdk macosx --show-sdk-path)"
for arch in arm64 x86_64; do
    xcrun swiftc -O -swift-version 5 -sdk "$sdk" -module-cache-path "$build/swift-cache" \
        -target "$arch-apple-macos13.0" Sources/*.swift -o "$stage/Click-$arch"
done
lipo -create "$stage/Click-arm64" "$stage/Click-x86_64" -output "$app/Contents/MacOS/Click"
cp Assets/Info.plist "$app/Contents/Info.plist"
swift -module-cache-path "$build/swift-cache" scripts/icon.swift "$stage/Click.iconset"
iconutil -c icns "$stage/Click.iconset" -o "$app/Contents/Resources/Click.icns"

if [[ "$signing_identity" == "-" ]]; then
    codesign --force --sign - --timestamp=none "$app"
    echo "Created a local ad-hoc signed build."
else
    codesign --force --sign "$signing_identity" --options runtime --timestamp "$app"
fi
codesign --verify --strict --all-architectures "$app"
archs=" $(lipo -archs "$app/Contents/MacOS/Click") "
[[ "$archs" == *" arm64 "* && "$archs" == *" x86_64 "* ]]

if [[ -n "$notary_profile" ]]; then
    ditto -c -k --keepParent "$app" "$stage/Click-notary.zip"
    xcrun notarytool submit "$stage/Click-notary.zip" --keychain-profile "$notary_profile" --wait
    xcrun stapler staple "$app"
fi

mkdir "$stage/package-root"
ditto "$app" "$stage/package-root/Click.app"
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Assets/Info.plist)"
package="$stage/Click-$version.pkg"
package_arguments=(--root "$stage/package-root" --component-plist Assets/Components.plist
    --install-location /Applications --identifier app.clickstudio.mac.pkg --version "$version")
if [[ -n "$installer_identity" ]]; then
    package_arguments+=(--sign "$installer_identity" --timestamp)
fi
pkgbuild "${package_arguments[@]}" "$package"

if [[ -n "$notary_profile" ]]; then
    xcrun notarytool submit "$package" --keychain-profile "$notary_profile" --wait
    xcrun stapler staple "$package"
fi

# Publish app and installer together after every build step succeeds. Existing
# versioned installers remain available, while the app bundle is always fresh.
incoming="$stage/published-dist"
if [[ -d "$dist" ]]; then
    ditto "$dist" "$incoming"
else
    mkdir "$incoming"
fi
rm -rf "$incoming/Click.app"
ditto "$app" "$incoming/Click.app"
rm -f "$incoming/Click-$version.pkg"
cp "$package" "$incoming/Click-$version.pkg"

# The incoming directory and dist are on the same filesystem. A directory swap
# keeps the previous release intact until the complete replacement is ready.
swift -module-cache-path "$build/swift-cache" - "$incoming" "$dist" <<'SWIFT'
import Foundation
import Darwin

let incoming = CommandLine.arguments[1]
let destination = CommandLine.arguments[2]
let status: Int32
if FileManager.default.fileExists(atPath: destination) {
    status = renamex_np(incoming, destination, UInt32(RENAME_SWAP))
} else {
    status = rename(incoming, destination)
}
guard status == 0 else {
    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
}
SWIFT
echo "Published $dist/Click.app and $dist/Click-$version.pkg"
