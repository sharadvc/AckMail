#!/bin/bash
# Prepare a Developer ID-signed, notarized ZIP. This script never uploads a release.
set -euo pipefail
umask 077
cd "$(dirname "$0")"

if [[ $# != 1 || "$1" != /*.zip ]]; then
  echo "Usage: ACKMAIL_DEVELOPER_ID=<identity hash> ACKMAIL_NOTARY_PROFILE=<keychain profile> bash release-public.sh /absolute/new/output/AckMail.zip" >&2
  exit 2
fi
archive=$1
output=$(dirname "$archive")
name=$(basename "$archive")
checksum="$archive.sha256"
provenance="$archive.provenance.json"
[[ "$name" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*\.zip$ && -d "$output" ]] || { echo "Choose a valid ZIP name in an existing directory." >&2; exit 2; }
for target in "$archive" "$checksum" "$provenance"; do
  [[ ! -e "$target" && ! -L "$target" ]] || { echo "Existing release artifacts are preserved." >&2; exit 2; }
done
identity=${ACKMAIL_DEVELOPER_ID:-}
profile=${ACKMAIL_NOTARY_PROFILE:-}
[[ "$identity" =~ ^[a-fA-F0-9]{40}$ && -n "$profile" && "$profile" != -* ]] || { echo "A Developer ID Application identity hash and Keychain profile are required." >&2; exit 2; }
identity=$(printf '%s' "$identity" | tr '[:lower:]' '[:upper:]')
identities=$(/usr/bin/security find-identity -v -p codesigning)
printf '%s\n' "$identities" | awk -v wanted="$identity" '$2 == wanted && /"Developer ID Application:/ { found=1 } END { exit !found }' || { echo "The specified Developer ID Application identity is unavailable." >&2; exit 2; }

require_clean() {
  local status
  status=$(git status --porcelain=v1 --untracked-files=all) || { echo "Cannot verify source status." >&2; exit 2; }
  [[ -z "$status" ]] || { echo "Public packaging requires a clean working tree." >&2; exit 2; }
  status=$(git ls-files --others --ignored --exclude-standard -- Sources/Boop Assets .cargo rust/boop-core/src rust/boop-core/.cargo rust/boop-core/build.rs Package.swift Package.resolved rust/boop-core/Cargo.toml rust/boop-core/Cargo.lock) || exit 2
  [[ -z "$status" ]] || { echo "Ignored files exist in release inputs." >&2; exit 2; }
}
require_clean
revision=$(git rev-parse HEAD)
stage=$(mktemp -d "$output/.ackmail-public.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
app="$stage/AckMail.app"
ACKMAIL_APP_PATH="$app" /bin/bash build.sh
python3 -B Tests/release_artifact_test.py "$app"
require_clean
[[ "$(git rev-parse HEAD)" == "$revision" ]] || { echo "Source revision changed during packaging." >&2; exit 2; }

# Replace development/ad-hoc signatures, with no inherited entitlements.
/usr/bin/codesign --force --timestamp --options runtime --sign "$identity" "$app/Contents/Frameworks/libboop_core.dylib"
/usr/bin/codesign --force --timestamp --options runtime --sign "$identity" "$app"
/usr/bin/codesign --verify --strict --deep "$app"
/usr/bin/codesign -d --verbose=2 "$app" 2> "$stage/signature.txt"
grep -Fq 'Authority=Developer ID Application:' "$stage/signature.txt" || { echo "Developer ID signing was not verified." >&2; exit 1; }
grep -Fq 'runtime' "$stage/signature.txt" || { echo "Hardened runtime is missing." >&2; exit 1; }
/usr/bin/codesign -d --entitlements - --xml "$app" > "$stage/entitlements.plist" 2>/dev/null
python3 - "$stage/entitlements.plist" <<'PY'
import pathlib, plistlib, sys
data = pathlib.Path(sys.argv[1]).read_bytes()
entitlements = plistlib.loads(data) if data.strip() else {}
if entitlements:
    raise SystemExit('Unexpected entitlements in public build; inspect before release.')
PY
"$app/Contents/MacOS/AckMail" --coretest
/usr/bin/ditto -c -k --keepParent "$app" "$stage/submission.zip"
submit_status=0
/usr/bin/xcrun notarytool submit "$stage/submission.zip" --keychain-profile "$profile" --wait --output-format json > "$stage/notary.json" || submit_status=$?
submission=$(python3 - "$stage/notary.json" <<'PY'
import json, sys, uuid
try:
    record = json.load(open(sys.argv[1]))
    identifier = record.get('id', '')
    uuid.UUID(identifier)
except (ValueError, TypeError, AttributeError, OSError):
    raise SystemExit('No valid notarization identifier was returned; no release was published.')
print(identifier)
PY
)
echo "Notarization submission: $submission"
/usr/bin/xcrun notarytool log "$submission" --keychain-profile "$profile" "$stage/notary-log.json"
python3 - "$stage/notary.json" "$stage/notary-log.json" "$submit_status" <<'PY'
import json, sys
submission = json.load(open(sys.argv[1]))
record = json.load(open(sys.argv[2]))
if int(sys.argv[3]) != 0 or submission.get('status') != 'Accepted':
    raise SystemExit('Notarization failed or was not accepted. Retrieve the log using the submission ID above; no release was published.')
issues = record.get('issues') or []
if any(str(item.get('severity', '')).lower() in ('error', 'warning') for item in issues):
    raise SystemExit('Notarization log contains issues. Retrieve it using the submission ID above before release.')
PY
/usr/bin/xcrun stapler staple "$app"
/usr/bin/xcrun stapler validate "$app"
/usr/sbin/spctl --assess --type execute "$app"
/usr/bin/ditto -c -k --keepParent "$app" "$stage/release.zip"
/usr/bin/ditto -x -k "$stage/release.zip" "$stage/extracted"
/usr/bin/codesign --verify --strict --deep "$stage/extracted/AckMail.app"
/usr/bin/xcrun stapler validate "$stage/extracted/AckMail.app"
/usr/sbin/spctl --assess --type execute "$stage/extracted/AckMail.app"
require_clean
[[ "$(git rev-parse HEAD)" == "$revision" ]] || { echo "Source revision changed during packaging." >&2; exit 2; }
python3 - "$stage" "$archive" "$checksum" "$provenance" "$revision" "$submission" <<'PY'
import hashlib, json, os, pathlib, sys
stage, archive, checksum, provenance = map(pathlib.Path, sys.argv[1:5])
revision, submission = sys.argv[5:]
source = stage / 'release.zip'
h = hashlib.sha256()
with source.open('rb') as stream:
    for chunk in iter(lambda: stream.read(1024 * 1024), b''): h.update(chunk)
(stage / 'checksum').write_text(h.hexdigest() + '  ' + archive.name + '\n')
(stage / 'provenance').write_text(json.dumps({'revision': revision, 'notarization_id': submission, 'sha256': h.hexdigest()}, sort_keys=True) + '\n')
created = []
try:
    for origin, target in [(source, archive), (stage / 'checksum', checksum), (stage / 'provenance', provenance)]:
        os.link(origin, target)
        created.append((origin, target))
except BaseException:
    for origin, target in reversed(created):
        try:
            if os.path.samestat(origin.stat(), target.lstat()): target.unlink()
        except OSError: pass
    raise
PY
(cd "$output" && shasum -a 256 -c "$(basename "$checksum")")
echo "Notarized ZIP: $archive"
echo "Checksum: $checksum"
echo "Provenance: $provenance"
