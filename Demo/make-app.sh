#!/bin/sh
# Builds the demo and wraps it in an app bundle, so macOS attaches the Accessibility
# permission to the demo itself rather than to the terminal.
#
# The bundle is ad-hoc signed. macOS ties the permission to the signature, so after each
# rebuild you may have to remove the old entry in System Settings > Privacy & Security >
# Accessibility and grant access again.
set -eu

demo_dir="$(cd "$(dirname "$0")" && pwd)"
app_dir="$demo_dir/build/SimulatedTypingDemo.app"

swift build --package-path "$demo_dir" -c release
bin_dir="$(swift build --package-path "$demo_dir" -c release --show-bin-path)"

mkdir -p "$app_dir/Contents/MacOS"
cp "$bin_dir/SimulatedTypingDemo" "$app_dir/Contents/MacOS/SimulatedTypingDemo"
cp "$demo_dir/Info.plist" "$app_dir/Contents/Info.plist"
codesign --force --sign - "$app_dir"

echo "Built $app_dir"
echo "Run it with: open \"$app_dir\""
