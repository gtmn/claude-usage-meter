#!/bin/bash
# Builds build/UsageMeter.app (ad-hoc signed, this Mac only).
# Usage: ./build.sh [--install]   (--install copies it to ~/Applications and launches it)
# USAGE_METER_VERSION=0.1.3 ./build.sh   stamps that version into the app (the Homebrew formula
# passes its own); without it, the app gets the version in Info.plist.
# USAGE_METER_ARCHS="arm64 x86_64" ./build.sh   builds one app for both kinds of Mac (the release
# workflow does); without it, just this Mac's.
# USAGE_METER_OPT=-Onone ./build.sh   builds unoptimised, about three times faster (dev.sh does);
# without it, optimised (-O), as Homebrew and the releases build.
set -euo pipefail
cd "$(dirname "$0")"

APP=build/UsageMeter.app
rm -rf build
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/"
if [ -n "${USAGE_METER_VERSION:-}" ]; then
    for key in CFBundleShortVersionString CFBundleVersion; do
        /usr/libexec/PlistBuddy -c "Set :$key $USAGE_METER_VERSION" "$APP/Contents/Info.plist"
    done
fi

# The macOS 27 SDK makes @State a macro whose plugin only Xcode has; Homebrew builds with the
# Command Line Tools. Use @ViewState (see Views.swift) instead.
if grep -nE '@State[[:space:]]' Sources/*.swift ../*.swift; then
    echo "error: use @ViewState instead of @State (builds without Xcode)" >&2
    exit 1
fi

ARCHS=(${USAGE_METER_ARCHS:-$(uname -m)})
slices=()
for arch in "${ARCHS[@]}"; do
    swiftc "${USAGE_METER_OPT:--O}" -swift-version 5 -parse-as-library \
        -target "$arch-apple-macos14.0" \
        -o "build/UsageMeter-$arch" \
        ../UsageReader.swift ../History.swift ../Accounts.swift ../Marks.swift ../ClaudeCodeLogs.swift ../LoginNudge.swift ../UpdateCheck.swift Sources/*.swift
    slices+=("build/UsageMeter-$arch")
done
lipo -create "${slices[@]}" -output "$APP/Contents/MacOS/UsageMeter"
rm "${slices[@]}"

# Date >= / <= can compile to Foundation symbols macOS lacks (see Date.isAtOrAfter in UsageReader.swift).
if nm -u "$APP/Contents/MacOS/UsageMeter" | grep -qE 'DateV2(ge|le)oiy'; then
    echo "error: the binary uses Date >= or <=; use isAtOrAfter / isAtOrBefore" >&2
    exit 1
fi

codesign --force --sign - "$APP"
echo "Built $APP"

if [ "${1:-}" = "--install" ]; then
    mkdir -p "$HOME/Applications"
    pkill -x UsageMeter 2>/dev/null || true
    rm -rf "$HOME/Applications/UsageMeter.app"
    cp -R "$APP" "$HOME/Applications/"
    open "$HOME/Applications/UsageMeter.app"
    echo "Installed and launched ~/Applications/UsageMeter.app"
fi
