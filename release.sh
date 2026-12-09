#!/bin/bash
# Package a locally signed app and checksum without online distribution steps.
set -euo pipefail
umask 077
cd "$(dirname "$0")"
if [[ $# != 1 || "$1" != /*.zip ]]; then
  echo "Usage: bash release.sh /absolute/new/output/AckMail.zip" >&2; exit 2
fi
ackmail_archive=$1
ackmail_output=$(dirname "$ackmail_archive")
ackmail_checksum="$ackmail_archive.sha256"
ackmail_app="$ackmail_output/AckMail.app"
for ackmail_target in "$ackmail_archive" "$ackmail_checksum" "$ackmail_app"; do
  if [[ -e "$ackmail_target" || -L "$ackmail_target" ]]; then echo "Choose a new output directory; existing artifacts are preserved." >&2; exit 2; fi
done
[[ -d "$ackmail_output" ]] || { echo "Create the output directory first." >&2; exit 2; }
ackmail_require_clean_source() {
  local status
  status=$(git status --porcelain=v1 --untracked-files=all) || { echo "Cannot verify release source status." >&2; exit 2; }
  if [[ -n "$status" ]]; then
    echo "Release packaging requires a clean working tree, including untracked files." >&2; exit 2
  fi
  status=$(git ls-files --others --ignored --exclude-standard -- Sources/Boop Assets .cargo rust/boop-core/src rust/boop-core/.cargo rust/boop-core/build.rs Package.swift Package.resolved rust/boop-core/Cargo.toml rust/boop-core/Cargo.lock) || { echo "Cannot verify ignored release inputs." >&2; exit 2; }
  if [[ -n "$status" ]]; then
    echo "Release packaging requires clean source inputs; ignored files are present in build inputs." >&2; exit 2
  fi
}
ackmail_require_clean_source
ackmail_source_revision=$(git rev-parse HEAD)
ackmail_stage=$(mktemp -d "$ackmail_output/.ackmail-release.XXXXXX")
trap 'rm -rf -- "$ackmail_stage"' EXIT
ACKMAIL_APP_PATH="$ackmail_stage/AckMail.app" bash build.sh
python3 -B Tests/release_artifact_test.py "$ackmail_stage/AckMail.app"
ackmail_require_clean_source
[[ "$(git rev-parse HEAD)" == "$ackmail_source_revision" ]] || { echo "Release source revision changed during packaging." >&2; exit 2; }
ditto -c -k --keepParent "$ackmail_stage/AckMail.app" "$ackmail_stage/AckMail.zip"
# Check the actual archive payload, not just the pre-archive app.
ditto -x -k "$ackmail_stage/AckMail.zip" "$ackmail_stage/extracted"
codesign --verify --strict --deep "$ackmail_stage/extracted/AckMail.app"
python3 - "$ackmail_stage/AckMail.zip" "$ackmail_stage/checksum" "$(basename "$ackmail_archive")" <<'PY'
import hashlib, pathlib, sys
archive, output, name = map(pathlib.Path, sys.argv[1:])
with archive.open('rb') as stream:
    digest = hashlib.sha256()
    for chunk in iter(lambda: stream.read(1024 * 1024), b''):
        digest.update(chunk)
    checksum = digest.hexdigest()
output.write_text(checksum + '  ' + str(name) + '\n')
PY
ackmail_require_clean_source
[[ "$(git rev-parse HEAD)" == "$ackmail_source_revision" ]] || { echo "Release source revision changed during packaging." >&2; exit 2; }
# Exclusive publication refuses any path created by another process meanwhile.
python3 - "$ackmail_stage" "$ackmail_archive" "$ackmail_checksum" "$ackmail_app" <<'PY'
import os, pathlib, sys
stage, archive, checksum, app = map(pathlib.Path, sys.argv[1:])
if app.exists() or app.is_symlink():
    raise SystemExit('The app output appeared during packaging; nothing was replaced.')
app.mkdir(mode=0o755)
try:
    os.link(stage/'AckMail.zip', archive)
    os.link(stage/'checksum', checksum)
    os.rename(stage/'AckMail.app', app)
except BaseException:
    try:
        app.rmdir()
    except OSError:
        pass
    raise
PY
(cd "$ackmail_output" && shasum -a 256 -c "$(basename "$ackmail_checksum")")
echo "App: $ackmail_app"
echo "ZIP: $ackmail_archive"
echo "Checksum: $ackmail_checksum"
