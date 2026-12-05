# rc1 force-unwrap review

The earlier count of 19 was a historical snapshot. The rc1 review searched every Swift source file for postfix unwraps, `try!`, `as!` and implicitly unwrapped stored properties, then inspected each result (excluding `!` in strings/comments and Boolean negation). No retained unwrap is on a server-controlled parsing, network-buffer or ordinary UI input path.

| Path | Review / disposition |
| --- | --- |
| Sources/Boop/Conn.swift | Both fixed-size buffer addresses now have explicit nonempty/address guards. |
| Sources/Boop/GeminiACPClient.swift | Process pipe buffer address is guarded; unavailable buffer returns failure. |
| Sources/Boop/Models.swift | All four binary-reader pointer offsets now guard bounds/address; empty strings return without dereferencing. Every truncated flagged-cache prefix is tested. |
| Sources/Boop/App.swift | Status item is optional; pre-launch callbacks can safely find no item. |
| Sources/Boop/AppModel.swift | Cache timestamp comparison uses optional mapping. Retained dictionary unwraps exist only in `phase0bResetProbe`: the synthetic fixture inserts those exact account/INBOX/UID=1 entries before reading them. This path requires an isolated test directory and is exercised by reset tests. |
| Sources/Boop/Agent.swift; MainUI.swift; Views.swift | Engine labels, email/HTML choices and setup-link URLs use optional values/guards. |
| Sources/Boop/AttachmentsAndCalendar.swift | Calendar location is read once; missing start/end/calendar metadata is tolerated, including SDK implicit optionals. Retained base64 ZIP unwrap is a fixed self-test fixture, decoded/extracted by `--phase6test`. |
| Sources/Boop/AssistantQuotaReader.swift | Fixed quota URL and host are guarded; malformed future configuration produces an unavailable reading. |
| Sources/Boop/ContactPhotoStore.swift | Gravatar URL is guarded; failure drains coalesced callbacks without leaving an in-flight entry. |
| Sources/Boop/SelfTest.swift | Remaining unwraps/cast/try are synthetic fixture assertions: scheduled.last follows an asserted successful insertion; fixed JSON-encoded Organization is an object; constant HTTP URLs, a constant GIF, and a `[String: Bool]` JSON object are valid. Covered by feature/model/reset fixtures. None consumes real account/network input. |
| Sources/Boop/Assistant.swift | Fixed example.test URLs and an HTTP 302 response are confined to `selfTest` redirect-policy assertions, exercised by the local suite. |

`Tests/force_unwrap_test.py` failed before the guard changes and now prevents the reviewed production patterns from returning. It is a source audit, not a claim that every removed unwrap was reproducibly crashing. Release/local tests exercise network buffers, malformed cache prefixes, provider UI feature models, ACP pipe reads and calendar helpers. Human calendar/VoiceOver presentation remains unverified.
