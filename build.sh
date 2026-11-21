#!/bin/bash
# Builds AckMail.app into ~/Applications
set -e
cd "$(dirname "$0")"
cargo build --release --manifest-path rust/boop-core/Cargo.toml
swift build -c release
APP="$HOME/Applications/AckMail.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks" "$APP/Contents/Resources"
cp Assets/Boop.icns "$APP/Contents/Resources/Boop.icns"
cp Assets/BoopLogo.png "$APP/Contents/Resources/BoopLogo.png"
cp Assets/AckMascot.png "$APP/Contents/Resources/AckMascot.png"
for localization in Assets/Localizations/*.lproj; do
  mkdir -p "$APP/Contents/Resources/$(basename "$localization")"
  cp "$localization/Localizable.strings" "$APP/Contents/Resources/$(basename "$localization")/Localizable.strings"
done
mkdir -p "$APP/Contents/Resources/Providers"
cp Assets/Providers/*.png "$APP/Contents/Resources/Providers/"
cp rust/boop-core/target/release/libboop_core.dylib "$APP/Contents/Frameworks/libboop_core.dylib"
cp .build/release/AckMail "$APP/Contents/MacOS/AckMail"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>AckMail</string>
<key>CFBundleDisplayName</key><string>AckMail</string>
<key>CFBundleIdentifier</key><string>com.sharad.boop</string>
<key>CFBundleExecutable</key><string>AckMail</string>
<key>CFBundleIconFile</key><string>Boop.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>es</string><string>pt</string><string>fr</string><string>de</string><string>it</string><string>nl</string><string>tr</string><string>ru</string><string>ar</string><string>zh-Hans</string><string>zh-Hant</string><string>ja</string><string>ko</string><string>vi</string><string>id</string><string>bn</string><string>hi</string></array>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><false/>
<key>NSHighResolutionCapable</key><true/>
<key>NSCalendarsWriteOnlyAccessUsageDescription</key><string>AckMail adds an invitation to your calendar only when you click Add to Calendar. Existing events are not read.</string>
<key>NSContactsUsageDescription</key><string>AckMail uses local Contacts photos to help you recognize email senders. Contact details and images stay on this Mac.</string>
</dict></plist>
PLIST
# Sign with a stable identity so Keychain access survives rebuilds. Ad-hoc signing ("-") changes every build.
IDENTITY=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Apple Development[^"]*\)".*/\1/p' | head -1)
if [ -n "$IDENTITY" ]; then
  codesign --force --options runtime --sign "$IDENTITY" "$APP/Contents/Frameworks/libboop_core.dylib"
  codesign --force --options runtime --sign "$IDENTITY" "$APP"
else
  echo "warning: no Apple Development identity found; falling back to ad-hoc signing"
  codesign --force --options runtime --sign - "$APP/Contents/Frameworks/libboop_core.dylib"
  codesign --force --options runtime --sign - "$APP"
fi
echo "Built $APP"
