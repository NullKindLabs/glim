#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
rev=13d3c78010cf0d6e04cbfd5875cf55c2eaa2d5c7
version="${GLIM_VERSION:-0.0.1}"
build_number="${GLIM_BUILD_NUMBER:-1}"
if [[ ! -d .build/m1ddc ]]; then
  git clone https://github.com/waydabber/m1ddc.git .build/m1ddc
  git -C .build/m1ddc checkout --detach "$rev"
fi
[[ $(git -C .build/m1ddc rev-parse HEAD) == "$rev" ]]
make -C .build/m1ddc
patch -s -o .build/glim-ddc.m .build/m1ddc/sources/m1ddc.m < m1ddc.patch
clang -fmodules -I.build/m1ddc/headers .build/glim-ddc.m .build/m1ddc/.objects/{avservice,i2c,ioregistry}.o -framework CoreDisplay -o .build/glim-ddc
swift build -c release
app=.build/Glim.app/Contents
mkdir -p "$app/MacOS" "$app/Resources"
cp .build/release/Glim "$app/MacOS/"
cp .build/glim-ddc "$app/MacOS/m1ddc"
cp .build/m1ddc/LICENSE "$app/Resources/m1ddc-LICENSE"
cp assets/glim/Glim.icns "$app/Resources/Glim.icns"
cp assets/glim/lockup-dark.png assets/glim/mark.png assets/glim/mark-ink.png "$app/Resources/"
cat > "$app/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.glim.monitor</string>
<key>CFBundleExecutable</key><string>Glim</string>
<key>CFBundleName</key><string>Glim</string>
<key>CFBundleDisplayName</key><string>Glim</string>
<key>CFBundleShortVersionString</key><string>${version}</string>
<key>CFBundleVersion</key><string>${build_number}</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>CFBundleIconFile</key><string>Glim</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
# Set GLIM_SIGN_IDENTITY=- for public ad-hoc release builds.
# Local dev builds default to "Glim Local Signing" to preserve Accessibility grants.
if [[ -n "${GLIM_SIGN_IDENTITY:-}" ]]; then
  identity="$GLIM_SIGN_IDENTITY"
else
  identity="Glim Local Signing"
  if ! security find-identity -p codesigning | grep -qF "\"$identity\""; then
    echo "note: \"$identity\" not found, signing ad-hoc (Accessibility must be re-granted after install)"
    identity=-
  fi
fi
codesign -fs "$identity" "$app/MacOS/m1ddc"
codesign -fs "$identity" .build/Glim.app
codesign --verify --deep --strict .build/Glim.app
