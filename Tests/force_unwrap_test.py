"""Release guard for reviewed, externally influenced force unwraps."""
from pathlib import Path
root = Path(__file__).resolve().parent.parent
for name, patterns in {
    'Conn.swift': ('baseAddress!',),
    'GeminiACPClient.swift': ('baseAddress!',),
    'Models.swift': ('baseAddress!',),
    'App.swift': ('NSStatusItem!',),
    'AppModel.swift': ('jsonMtime!',),
    'Agent.swift': ('aiEngine!',),
    'Views.swift': ('aiEngine!', 'URL(string: u)!', 'bridge-install")!'),
    'MainUI.swift': ('aiEngine!', 'email!', 'html!'),
    'AttachmentsAndCalendar.swift': ('ev.location!',),
    'AssistantQuotaReader.swift': ('url.host!', 'usage")!'),
    'ContactPhotoStore.swift': ('d=404")!',),
}.items():
    text = (root/'Sources/Boop'/name).read_text()
    for pattern in patterns:
        assert pattern not in text, f'{name}: reviewed unsafe unwrap {pattern}'
assert (root/'Docs/Force_Unwrap_Audit.md').is_file()
print('Reviewed production unwrap guard passed; retained fixture constants are documented')
