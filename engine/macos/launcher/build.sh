#!/bin/bash
# Builds Play.app at the top of the larp-macos folder from Play.swift and Info.plist (maintainers: the
# repository ships it built). Needs Apple's Command Line Tools (swiftc) and nothing else; Xcode is not used
# even where it is installed. The app is signed ad hoc, as every Apple Silicon program must be; the build's
# own folder is mapped away, so the program names no folder of this Mac (checked at the end).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../../.." && pwd)"
clt=/Library/Developer/CommandLineTools
[ -x "$clt/usr/bin/swiftc" ] || { echo "no swiftc: install Apple's Command Line Tools (xcode-select --install)" >&2; exit 1; }
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
app="$work/Play.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$here/Info.plist" "$app/Contents/Info.plist"
cp "$here/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"   # original artwork, drawn by make-icon.swift
DEVELOPER_DIR="$clt" "$clt/usr/bin/swiftc" -sdk "$clt/SDKs/MacOSX.sdk" -target arm64-apple-macos27.0 \
  -swift-version 5 -parse-as-library -O -file-prefix-map "$here=launcher" -file-prefix-map "$HOME=~" \
  -o "$app/Contents/MacOS/Play" "$here/Play.swift"
/usr/bin/codesign --force --sign - "$app"
if LC_ALL=C grep -a -q -F -e "$HOME" -e "$(id -un)" "$app/Contents/MacOS/Play"; then
  echo "Play names this Mac's home folder or user: not built" >&2; exit 1
fi
rm -rf "$root/Play.app"; mv "$app" "$root/Play.app"
echo "built $root/Play.app"
