"""Exercise the reader's actual Swift protection code without a translation download."""
from pathlib import Path
import subprocess
import tempfile

source = Path('Sources/Boop/MainUI.swift').read_text()
start = source.index('    private struct ProtectedTranslationText')
end = source.index('    private func htmlEscape', start)
regex_start = source.index('    private static let protectRegexes:')
regex_end = source.index('    private func translateHTML', regex_start)
implementation = source[regex_start:regex_end] + source[start:end]
harness = r'''import Foundation
struct Harness {
    let translationTerms = "Acme = Acme"
''' + implementation + r'''
    func run() {
        let original = "Pay $200 or €400, save 25%, code PROMO2026. Open https://example.com/a and email test@example.com. Acme API."
        let protected = protectForTranslation(original)
        assert(!protected.source.contains("⟦⟦"), "Nested protection tokens")
        assert(protected.restore(protected.source) == original, "Protection must round trip exactly")
        assert(passesQualityChecks(source: original, translation: protected.restore(protected.source)))
        assert(!passesQualityChecks(source: original, translation: protected.source), "Reject surviving placeholders")
        print("Reader translation amounts, codes, links, glossary and placeholder round trip OK")
    }
}
Harness().run()
'''
with tempfile.TemporaryDirectory() as directory:
    script = Path(directory) / 'TranslationProtection.swift'
    script.write_text(harness)
    subprocess.run(['swift', str(script)], check=True, timeout=60)
