"""Check German UI catalog coverage and preserve interpolation placeholders."""
import pathlib
import plistlib
import re
root = pathlib.Path(__file__).resolve().parents[1]
catalog = plistlib.loads((root / 'Assets/Localizations/de.lproj/Localizable.strings').read_bytes())
baseline = plistlib.loads((root / 'Assets/Localizations/es.lproj/Localizable.strings').read_bytes())
keys = set(baseline)
# Match UI constructors, not identifiers ending in Text (e.g. agentRunText).
pattern = r'(?<![A-Za-z0-9_])(?:Text|Button|Label|Section|Toggle|Picker|TextField|ContentUnavailableView|Menu|DatePicker|GroupBox|homeCard|sectionLabel|actionButton|\.help|\.accessibilityLabel|\.navigationTitle)\(\s*"((?:[^"\\]|\\.)*)"'
assert re.search(pattern, 'await model.agentRunText("read_message", [:])') is None
assert re.search(pattern, 'Text("A UI label")').group(1) == 'A UI label'
for file in (root / 'Sources/Boop').glob('*.swift'):
    for match in re.finditer(pattern, file.read_text()):
        key = match.group(1)
        if '\\(' in key:
            continue  # Runtime data/interpolated templates need an explicit format key.
        key = key.replace('\\n', '\n').replace('\\"', '"')
        if key.strip() and re.search('[A-Za-z]{2}', key):
            keys.add(key)
missing = sorted(keys - catalog.keys())
assert not missing, 'Missing German UI strings:\n' + '\n'.join(missing)
for key, translated in catalog.items():
    assert translated.strip(), f'Empty translation: {key}'
    fmt = r'%(?:\d+\$)?(?:lld|ld|d|@|f)'
    assert sorted(re.findall(fmt, key)) == sorted(re.findall(fmt, translated)), f'Placeholder mismatch: {key}'
print(f'German static UI/catalog coverage OK: {len(keys)} keys; {len(catalog)} translations checked')
