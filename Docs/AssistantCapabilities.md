# AckAI execution and approval boundaries

AckAI executes a registered native tool inventory. Search/body review and app activity are available without changing mail; the assistant does not need the user to open each message. Requested reviews retrieve scoped, verified body excerpts; no Home dashboard or automatic review is required. Date searches use today's local date through tomorrow and locally exclude undated/out-of-day entries from that review. Server match counts, unique reviewed messages, excerpt limits and search failures remain explicit.

## Read and inspect

- Search provider folders; list messages and provider Drafts; read bodies in pages and attached PDFs.
- Review matching mail in bounded parallel batches, with content and coverage included together.
- Inspect scheduled sends, follow-up reminders, snoozed mail, local drafts, category/importance reasons, labels and sync state.
- Discover calendar invitations, inspect mailing-list subscriptions, refresh mail and open native app sections.

Body and attachment reads continue to respect the user's AI privacy setting. Listings respect the frozen selected-account scope; All Accounts allows all connected accounts. Body review uses read-only IMAP fetches and exact Message-ID verification. A bounded excerpt does not certify that every attachment or every character has been analyzed.

## Approval required

Sending new mail/replies, scheduling/cancelling/rescheduling a send, moving or changing read state, unsubscribe requests, RSVP responses, snoozing/waking, label/category/importance changes, reminder changes, forwarding, saving provider reply drafts, and replacing the composer draft all require native approval. Scheduling has its own editable review form. Drafting does not send mail. New-email sends use the app's delivery queue and undo delay; "queued" is distinct from provider acceptance.

The dispatcher enforces approval before calling mutating handlers. A model-provided `approved` field has no authority. A native capability is tied to exact canonical arguments, selected account scope and displayed action context, expires after two minutes and can be consumed once. Changed context, mismatched arguments, stale scope and replay fail closed. Identical actions are not re-executed in the same turn, even after a model retries. Mail and tool output cannot grant permissions.

Permanent deletion, arbitrary commands, credential access, privacy-setting changes and unregistered tools are not exposed. Existing account sign-in and native permission flows remain under user control.

## Verification

Local tests cover the registered critical-tool gate, forged approval flags, replay, mismatched actions, expiry, scope changes, queue listing/cancellation and isolation, verified combined body review, body-privacy denial, and existing IMAP/SMTP fixtures. Tests use loopback providers and temporary app stores. Live provider/network availability and model reasoning remain fallible; failures are reported rather than presented as completed work.

## Inline commands

Type `/` in the chat composer for a searchable command picker. Choose a command and append a plain-language request, then press Return. Common aliases include `/review`, `/search`, `/read`, `/compose`, `/reply`, `/send`, `/schedule`, `/scheduled`, `/reminders`, `/snooze`, `/labels`, `/label`, `/forward`, `/calendar`, `/rsvp`, `/sync`, `/activity`, `/cancel`, and `/reschedule`. Every registered native tool also has a command using its exact tool name. `/help` lists commands locally without requiring an AI connection. Unknown commands fail without executing an action.

Commands express intent to the configured assistant; they do not directly execute arbitrary JSON or bypass scope, privacy, validation or native approval. The assistant resolves real message/event/queue IDs through scoped searches and asks for missing or ambiguous information. Approval badges identify commands that can change mail. Selecting a suggestion only inserts its name; it never submits an action.

## Provider warnings and limits

CLI/API failures are classified into provider limit, authentication, connection, timeout, context-window and diagnostic-output warnings. Raw execution transcripts, prompts, work directories and session IDs are not displayed as warnings. A provider-reported reset phrase is retained only when present; otherwise AckAI states that the provider supplied no reset time.

The small Claude/Codex/Gemini strip opens separate status rows, including API connections. This is reported connection status, not a fabricated quota percentage: CLIs do not universally expose account allowances. Gray bars mean usage unavailable. A limit warning means the last attempt reported a limit; a later successful request clears it. Status is session-local and does not read provider credential files or store raw diagnostics.

### Live account limits (CodeNotch-style sources)

AckAI now reads Codex's `auth.json` sign-in to query `https://chatgpt.com/backend-api/wham/usage` and the existing Claude Code OAuth sign-in to query `https://api.anthropic.com/api/oauth/usage`. Credential handling is read-only, in memory, and never refreshes or writes another tool's tokens. Claude Keychain reads prohibit background authorization prompts, with the existing CLI credential file as a fallback. Requests are ephemeral, cookie-free, fixed-host, reject redirects and appear in Connections. Polling is throttled to five minutes, with additional backoff for 429 responses.

Supported short-term and weekly windows display actual used percentages and provider reset dates. Missing or inaccessible sign-ins, API-key-only accounts and unsupported quota schemas remain explicitly unavailable. Gemini CLI account-quota access is not inferred from token-count logs. Failed refreshes are timestamped; no quota percentages are invented. These readers follow the endpoint approach inspected in [CodeNotch](https://github.com/vinzdg/codenotch/tree/main/Sources/Providers), with independently implemented code. The previous note about not reading credential files applies to the older warning-only indicator and is superseded by this explicitly requested live-quota feature.

## 1.0.4 release limits

All mutations continue to require native approval. Automatic triage and rule application are unavailable; saved rules are templates. Legacy unscoped contact/style memory is excluded. Historical chats remain viewable but continuation starts fresh context; body-privacy reduction and mailbox reset also invalidate model context. See [known limitations](KNOWN_LIMITATIONS.md) for the unfinished typed-outcome migration and unsupported task tools.
