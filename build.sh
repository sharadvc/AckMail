#!/bin/bash
# Build a local Apple Development-signed bundle; use ad-hoc when unavailable.
set -euo pipefail
umask 077
cd "$(dirname "$0")"
ackmail_app="${ACKMAIL_APP_PATH:-$HOME/Applications/AckMail.app}"
if [[ "$ackmail_app" != /*.app || -L "$ackmail_app" ]]; then
  echo "ACKMAIL_APP_PATH must be an absolute, non-symlink .app path." >&2; exit 2
fi
ackmail_version=$(tr -d '\r\n' < VERSION)
ackmail_build=$(tr -d '\r\n' < BUILD_NUMBER)
[[ "$ackmail_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-rc[0-9]+)?$ && "$ackmail_build" =~ ^[1-9][0-9]*$ ]] || { echo "Invalid release metadata." >&2; exit 2; }
ackmail_revision=$(git rev-parse HEAD 2>/dev/null || true)
[[ "$ackmail_revision" =~ ^[a-f0-9]{40}$ ]] || ackmail_revision=UNKNOWN
ackmail_identities=$(security find-identity -v -p codesigning 2>/dev/null || true)
ackmail_identity="${ACKMAIL_SIGN_IDENTITY:-}"
if [[ -z "$ackmail_identity" ]]; then
  ackmail_identity=$(printf '%s\n' "$ackmail_identities" | awk '/"Apple Development/ && chosen == "" { chosen=$2 } END { print chosen }')
  if [[ -z "$ackmail_identity" ]]; then ackmail_identity=-; fi
elif [[ "$ackmail_identity" != - ]]; then
  ackmail_match=$(printf '%s\n' "$ackmail_identities" | awk -v wanted="$ackmail_identity" '$2 == wanted && /"Apple Development/ { print $2 }')
  [[ "$ackmail_match" == "$ackmail_identity" ]] || { echo "Choose a valid Apple Development identity hash, or - for ad-hoc." >&2; exit 2; }
fi
mkdir -p "$(dirname "$ackmail_app")"
ackmail_stage=$(mktemp -d "$(dirname "$ackmail_app")/.ackmail-build.XXXXXX")
ackmail_bundle="$ackmail_stage/AckMail.app"
ackmail_previous="$ackmail_stage/previous.app"
ackmail_cleanup() {
  ackmail_status=$?
  if [[ -e "$ackmail_previous" && ! -e "$ackmail_app" ]]; then
    if ! mv "$ackmail_previous" "$ackmail_app"; then
      echo "Previous bundle preserved at $ackmail_previous; restore it manually." >&2
      exit 1
    fi
  fi
  rm -rf -- "$ackmail_stage"
  exit "$ackmail_status"
}
trap ackmail_cleanup EXIT
if [[ -e "$ackmail_app" ]]; then
  ackmail_existing=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$ackmail_app/Contents/Info.plist" 2>/dev/null || true)
  [[ "$ackmail_existing" == com.sharad.boop ]] || { echo "Refusing to replace a non-AckMail bundle." >&2; exit 2; }
fi
cargo build --locked --release --manifest-path rust/boop-core/Cargo.toml
swift build -c release
mkdir -p "$ackmail_bundle/Contents/MacOS" "$ackmail_bundle/Contents/Frameworks" "$ackmail_bundle/Contents/Resources"
cp Assets/Boop.icns "$ackmail_bundle/Contents/Resources/Boop.icns"
cp Assets/BoopLogo.png "$ackmail_bundle/Contents/Resources/BoopLogo.png"
cp Assets/AckMascot.png "$ackmail_bundle/Contents/Resources/AckMascot.png"
for localization in Assets/Localizations/*.lproj; do
  mkdir -p "$ackmail_bundle/Contents/Resources/$(basename "$localization")"
  cp "$localization/Localizable.strings" "$ackmail_bundle/Contents/Resources/$(basename "$localization")/Localizable.strings"
done
mkdir -p "$ackmail_bundle/Contents/Resources/Providers"
cp Assets/Providers/*.png "$ackmail_bundle/Contents/Resources/Providers/"
cp rust/boop-core/target/release/libboop_core.dylib "$ackmail_bundle/Contents/Frameworks/libboop_core.dylib"
cp .build/release/AckMail "$ackmail_bundle/Contents/MacOS/AckMail"
cat > "$ackmail_bundle/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>AckMail</string>
<key>CFBundleDisplayName</key><string>AckMail</string>
<key>CFBundleIdentifier</key><string>com.sharad.boop</string>
<key>CFBundleExecutable</key><string>AckMail</string>
<key>CFBundleIconFile</key><string>Boop.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$ackmail_version</string>
<key>CFBundleVersion</key><string>$ackmail_build</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>es</string><string>pt</string><string>fr</string><string>de</string><string>it</string><string>nl</string><string>tr</string><string>ru</string><string>ar</string><string>zh-Hans</string><string>zh-Hant</string><string>ja</string><string>ko</string><string>vi</string><string>id</string><string>bn</string><string>hi</string></array>
<key>AckMailSourceRevision</key><string>$ackmail_revision</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><false/>
<key>NSHighResolutionCapable</key><true/>
<key>NSCalendarsFullAccessUsageDescription</key><string>AckMail reads your Apple Calendar to check availability and adds events when you approve them.</string>
<key>NSCalendarsWriteOnlyAccessUsageDescription</key><string>AckMail adds an invitation to your calendar only when you click Add to Calendar.</string>
<key>NSContactsUsageDescription</key><string>AckMail uses local Contacts photos to help you recognize email senders. Contact details and images stay on this Mac.</string>
</dict></plist>
PLIST
# Strip staged code before relocating/signing; source build products stay intact.
for ackmail_code in "$ackmail_bundle/Contents/MacOS/AckMail" "$ackmail_bundle/Contents/Frameworks/libboop_core.dylib"; do
  if codesign -d "$ackmail_code" >/dev/null 2>&1; then codesign --remove-signature "$ackmail_code"; fi
  strip -x "$ackmail_code"
done
install_name_tool -id @rpath/libboop_core.dylib "$ackmail_bundle/Contents/Frameworks/libboop_core.dylib"
xattr -cr "$ackmail_bundle"
chmod -R u+rwX,go+rX "$ackmail_bundle"
plutil -lint "$ackmail_bundle/Contents/Info.plist"
codesign --force --options runtime --timestamp=none --sign "$ackmail_identity" "$ackmail_bundle/Contents/Frameworks/libboop_core.dylib"
if [[ "$ackmail_identity" == - ]]; then
  # Ad-hoc code has no Team ID for matching its own native library. Keep the
  # other runtime protections and scope this exception to the fallback app.
  cat > "$ackmail_stage/adhoc-entitlements.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>com.apple.security.cs.disable-library-validation</key><true/></dict></plist>
PLIST
  codesign --force --options runtime --timestamp=none --sign - --entitlements "$ackmail_stage/adhoc-entitlements.plist" "$ackmail_bundle"
else
  codesign --force --options runtime --timestamp=none --sign "$ackmail_identity" "$ackmail_bundle"
fi
codesign --verify --strict --deep "$ackmail_bundle"
if [[ -e "$ackmail_app" ]]; then mv "$ackmail_app" "$ackmail_previous"; fi
mv "$ackmail_bundle" "$ackmail_app"
if [[ "$ackmail_identity" == - ]]; then
  echo "Built $ackmail_app (ad-hoc signed)"
else
  echo "Built $ackmail_app (Apple Development signed)"
fi
