#!/usr/bin/env bash
# Run on Linux with Swift, LLD, Python 3, and an iPhoneSimulator SDK.
set -euo pipefail

sdk=${SDKROOT:?Set SDKROOT to the iPhoneSimulator SDK directory}
src=$(cd "$(dirname "$0")/../../src/ios" && pwd)
out=${1:?Pass an output directory}
mkdir -p "$out"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Use the SDK's Darwin Swift modules and the Linux compiler's builtin headers.
mkdir "$tmp/resources"
ln -s "$(clang -print-resource-dir)" "$tmp/resources/clang"
swiftc -parse-as-library -target arm64-apple-ios18.0-simulator -sdk "$sdk" \
    -resource-dir "$tmp/resources" -I "$sdk/usr/lib/swift/shims" \
    -c "$src/UptimeApp.swift" -o "$tmp/UptimeApp.o"

app="$tmp/Uptime.app"
mkdir "$app"
clang -target arm64-apple-ios18.0-simulator -isysroot "$sdk" -fuse-ld=lld \
    "$tmp/UptimeApp.o" -L"$sdk/usr/lib/swift" -lswiftCore -o "$app/Uptime"

python3 - "$src/Info.plist" "$app/Info.plist" <<'PY'
import plistlib
import sys

with open(sys.argv[1], "rb") as source:
    info = plistlib.load(source)
info.update(
    CFBundleExecutable="Uptime",
    CFBundleIdentifier="ca.macops.uptime",
    CFBundleName="Uptime",
    CFBundlePackageType="APPL",
    CFBundleSupportedPlatforms=["iPhoneSimulator"],
    MinimumOSVersion="18.0",
    UIDeviceFamily=[1],
)
with open(sys.argv[2], "wb") as dest:
    plistlib.dump(info, dest, fmt=plistlib.FMT_BINARY)
PY

cp -R "$app" "$out/"
