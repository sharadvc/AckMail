"""Stable release contract; artifact checks run separately after build.sh."""
from pathlib import Path
root = Path(__file__).resolve().parent.parent
assert (root/'VERSION').read_text().strip() == '1.0.3'
assert (root/'BUILD_NUMBER').read_text().strip() == '6'
for name in ('Install.md', 'Support.md', 'Release_Checklist.md', 'KNOWN_LIMITATIONS.md', 'Decisions.md'):
    assert (root/'Docs'/name).is_file(), name
for name in ('build.sh', 'release.sh'):
    text = (root/name).read_text()
    for forbidden in ('notarytool', 'stapler', 'spctl', 'ACKMAIL_DEVELOPER_ID', 'Developer ID Application'):
        assert forbidden not in text, (name, forbidden)
ci = (root/'.github/workflows/ci.yml').read_text()
for command in ('swift build -c release', 'Tests/local_regressions.py', 'cargo test --locked'):
    assert command in ci, command
assert 'Check for updates' in (root/'Sources/Boop/App.swift').read_text()
assert 'https://github.com/sharadvc/AckMail/releases' in (root/'Sources/Boop/ReleaseLinks.swift').read_text()
assert 'Docs/Install.md' in (root/'README.md').read_text()

readme = (root/"README.md").read_text()
assert "\u2014" not in readme, "README must not contain em dashes"
assert "releases/download/v1.0.3/AckMail-1.0.3-arm64.zip" in readme
assert (root/"Docs/Release_1.0.3.md").is_file()
assert 'AckMail-Releases' not in readme
print('Stable release metadata, documentation and CI contract passed')

# Older CI SDKs must not type-check the macOS 26.4 Translation overload.
translation = (root/"Sources/Boop/MainUI.swift").read_text()
start = translation.index("private struct EmailTranslationView")
assert "#if compiler(>=6.3)" in translation[start:translation.index("private var translationContent", start)]
