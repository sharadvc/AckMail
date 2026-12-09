# AckMail 1.0.4 / build 7 release gates

Scope is Tier 1 in [V1_Checklist.md](V1_Checklist.md). This is a local signed release, intentionally un-notarized. No release upload, hosted CI result, real-provider certification or full graphical/VoiceOver acceptance is implied by a local artifact.

For a Gatekeeper-ready direct public release, the existing local packaging path is insufficient. See [Public_Distribution_Plan.md](Public_Distribution_Plan.md) for the missing Developer ID, notarization, stapling and clean-machine acceptance work.

## Rebuild and verify

```sh
swift package clean
swift build -c release
python3 -B Tests/local_regressions.py
cargo test --locked --manifest-path rust/boop-core/Cargo.toml
```

The clean build must have zero compiler warnings. The local runner includes privacy/TLS/OAuth/deadline/HTML/credential/storage/restore/mutation/parser/flag/wake/network/IDLE tests and feature/search/composer/AI fixtures. Historical deliberately failing baseline drivers are not release acceptance gates. Current status and test evidence are in V1_Checklist.md and Phase0b.md. Hosted CI is configured in `.github/workflows/ci.yml`; remote execution is unverified until actually run.

## Disposable Dovecot matrix

Start only the dedicated fixture VM; never use a real mailbox or another Docker context:

```sh
colima start --profile ackmail-phase0b --vm-type vz --cpu 2 --memory 2 --disk 10 --activate=false
python3 -B Tests/dovecot_live_test.py --docker-host "unix://$HOME/.colima/ackmail-phase0b/docker.sock" --output /tmp/ackmail-rc1-dovecot-default.json
for variant in no-move neither no-copyuid; do
  python3 -B Tests/dovecot_live_test.py --docker-host "unix://$HOME/.colima/ackmail-phase0b/docker.sock" --variant "$variant" --baseline /tmp/ackmail-rc1-dovecot-default.json --output "/tmp/ackmail-rc1-dovecot-$variant.json"
done
colima delete --profile ackmail-phase0b --force --data
```

Each test removes its labelled container even on failure. Always tear down the dedicated VM/data afterward, including after a failed scenario. Twenty-six scenarios cover native moves, legacy UIDPLUS fallback, safe refusal with neither extension, mark-read, undo, omitted COPYUID/ambiguous identity, UIDVALIDITY recreation and queued local-reset actions. Provider certification remains unverified.

## Build and package locally

```sh
mkdir -p dist
ackmail_output=$(mktemp -d "$PWD/dist/1.0.4.XXXXXX")
bash release.sh "$ackmail_output/AckMail-1.0.4-arm64.zip"
```

The script builds Rust/Swift, assembles an app in private staging, relocates the Rust install name, signs with an available Apple Development identity (ad-hoc when unavailable), verifies signature/Info.plist/resources and runs bundled `--coretest` and `--featuretest`. It verifies the extracted ZIP signature and produces the ZIP, adjacent `.sha256`, and `AckMail.app`. Existing artifacts are refused. Check the checksum with `shasum -a 256 -c` in the output directory.

`ACKMAIL_SIGN_IDENTITY=-` explicitly exercises the ad-hoc path. Its native Rust loader requires the documented ad-hoc-only library-validation entitlement; development signing retains full library validation. A specific valid Apple Development certificate hash can be selected with `ACKMAIL_SIGN_IDENTITY`; other certificate types are refused. `ACKMAIL_APP_PATH=/absolute/path/AckMail.app bash build.sh` builds a bundle without packaging. No online signing/notarization/distribution acceptance is attempted. Packaging checks local integrity only.

Before handoff: all Tier 1 slices committed, clean working tree, final clean build/tests at HEAD, signed artifact checks and Dovecot matrix passing, limitations/support/install/decisions docs accurate. Tier 2 remains optional and unstarted. External acceptance steps are listed in Support.md. Installation and the security trade-off of opening this release are in Install.md.
