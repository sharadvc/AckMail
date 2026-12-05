# Install AckMail 1.0.0-rc1 (build 2)

This is a directly used, locally signed, intentionally un-notarized release. The provided artifact is built for the build Mac's architecture (the rc1 artifact is arm64), targeting macOS 14 or later. Intel users must build on Intel; this is not a universal binary. Graphical operation on every supported macOS version is unverified.

1. Obtain the ZIP and `.sha256` file from a trusted source. In their directory, run `shasum -a 256 -c AckMail-1.0.0-rc1-build2.zip.sha256`. A checksum detects a changed download; it does not authenticate an untrusted source.
2. Unzip, quit any older AckMail (including MCP helpers), and drag `AckMail.app` to `/Applications` or `~/Applications`. Updating the app bundle does not replace `~/Library/Application Support/Boop` or Keychain items. Keep a backup before upgrading an rc.
3. Right-click the app and choose **Open**, then confirm if macOS offers that choice. Some macOS versions require **System Settings → Privacy & Security → Open Anyway** after an initial blocked launch.
4. For a copy you have independently trusted, the explicit alternative is:

   ```sh
   xattr -dr com.apple.quarantine /Applications/AckMail.app
   ```

   Then open the app. This removes the downloaded-file quarantine marker for that app. It bypasses that origin-based warning and gives the app normal user-process access; it is not evidence that Apple reviewed it. Do not apply the command to unrelated downloads or disable system-wide security protections.

Signature integrity can be checked with `codesign --verify --strict --deep /Applications/AckMail.app`. Local Apple Development signing is preferred and retains hardened library validation. Ad-hoc signing provides no developer identity, requires a library-validation exception to load the bundled Rust library, and may require Keychain authorization again after a rebuild. That fallback keeps other hardened-runtime protections but has weaker library-authentication protection. No online trust-acceptance assessment is part of this release process.

Connect accounts in Settings → Accounts. Keep certificate validation enabled; an explicit per-account exception exposes credentials and mail to interception. Enable FileVault for local mail, history and backup protection. See [Support.md](Support.md), [KNOWN_LIMITATIONS.md](KNOWN_LIMITATIONS.md) and [Release_Checklist.md](Release_Checklist.md).
