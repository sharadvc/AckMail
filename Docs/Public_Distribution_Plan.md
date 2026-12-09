# Public macOS distribution: remaining work

The existing `release.sh` deliberately creates a development-signed or ad-hoc, unnotarized local artifact. Do not upload that artifact as a Gatekeeper-ready public release. A Developer ID Application signing identity is not currently available on the build Mac.

Apple's [notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow) requires the signed app to be submitted in an archive and the returned ticket to be stapled to the app before creating the final ZIP. Apple's [Developer ID guidance](https://developer.apple.com/developer-id/) describes the certificate used for direct distribution.

Before a public build:

1. Obtain a Developer ID Application certificate and its private key through the Apple Developer account, and configure notarization credentials in a Keychain profile. Do not put passwords or private keys in the repository, logs, or command arguments.
2. Use `release-public.sh` from a clean, fixed Git revision, with the Developer ID identity hash and Keychain profile. It signs the nested library and app with hardened runtime and a secure timestamp, and verifies the resulting signature.
3. Create a submission ZIP, submit it with `notarytool` and wait for an Accepted result. The script prints any valid submission ID and retrieves the log even when the submission command fails; use that ID to retrieve diagnostics after a failure. It refuses publication on submission, signing, acceptance, or warning failure.
4. Staple and validate the ticket on the app, create a **new** distribution ZIP from the stapled app, extract the actual ZIP and verify its signature, ticket, Gatekeeper assessment and checksum. Preserve the submission identifier and non-secret build provenance.
5. Verify download, quarantine, first launch, upgrade, data and Keychain continuity, and rollback on a clean supported Mac. Complete provider, security, accessibility, and performance acceptance before distributing broadly.

The packaging workflow has only been tested with simulated Apple tools. It has not produced a Developer ID-signed or notarized artifact, and Apple acceptance and clean-Mac installation remain unverified.
