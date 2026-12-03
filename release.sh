#!/bin/bash
# Build, notarize and verify an archive for direct distribution.
set -euo pipefail
cd "$(dirname "$0")"

: "${ACKMAIL_DEVELOPER_ID:?Set ACKMAIL_DEVELOPER_ID to the Developer ID Application identity hash in Keychain.}"
: "${ACKMAIL_NOTARY_PROFILE:?Set ACKMAIL_NOTARY_PROFILE to an existing notarytool Keychain profile.}"
if [[ $# != 1 || "$1" != /*.zip ]]; then
  echo "Usage: bash release.sh /absolute/path/AckMail.zip" >&2
  exit 2
fi
archive=$1
if [[ -e "$archive" || -L "$archive" || ! -d "$(dirname "$archive")" ]]; then
  echo "Choose a new archive path in an existing output directory." >&2
  exit 2
fi

# Stage beside the output so publication is a single filesystem operation.
stage=$(mktemp -d "$(dirname "$archive")/.ackmail-release.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
app="$stage/AckMail.app"
ACKMAIL_APP_PATH="$app" bash build.sh
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" "$stage/submission.zip"
xcrun notarytool submit "$stage/submission.zip" --keychain-profile "$ACKMAIL_NOTARY_PROFILE" --wait
xcrun stapler staple "$app"
xcrun stapler validate "$app"
spctl --assess --type execute --verbose=2 "$app"
ditto -c -k --keepParent "$app" "$stage/AckMail.zip"
# Link to the exact path, even if a directory appeared there during notarization.
python3 -c 'import os, sys; os.link(sys.argv[1], sys.argv[2])' "$stage/AckMail.zip" "$archive"
echo "Verified release archive at $archive"
