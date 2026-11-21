# First-run setup and mail organization

## Setup

New installs have three resumable steps: accounts, AI and privacy/sync status. A successful account connection advances to AI setup instead of closing onboarding. Users can skip AI, retry sync and finish while history downloads.

AI discovery checks executable files in known install locations, PATH and Node version directories. It rejects directories and non-executable files. It does not run login shells, import tokens or inspect credential files. Installation and authenticated access are labelled separately. An optional test sends a fixed prompt with no mail and a thirty-second timeout. Stop waiting ignores late results; a CLI can continue cleanup until its timeout. Ollama models are listed only on request and never downloaded. CLIs use their own configured model unless the user chose an override.

Existing AckMail accounts load normally. Other mail apps' credentials cannot be silently imported: connect with provider authentication or an app password. Contacts permission is requested only after a user click. Sync status uses actual errors, successful inbox sync and indexing counts; it does not invent a completion percentage.

## Categories

Primary, Updates and Promos are local estimates. They never move mail into Junk or another server folder. Transactional subjects are Updates, including verification messages with unsubscribe headers. Promotional wording needs mailing-list or automation evidence before it becomes a Promo. Non-promotional mailing lists and automated messages are Updates. Uncertain mail stays in Primary. Primary does not imply importance or sender verification.

Phrase matching uses word boundaries, so Salesforce is not mistaken for sale. Subject phrases are language-limited; list and automation headers also work across languages. Category corrections remain available from message menus.

## Important

Previously Important meant every non-promotional message. Now it uses explicit importance corrections, provider stars/flags, or non-automated messages addressed to a connected address/alias with reply-thread metadata or a review/approval/reply request. The reason appears in the message menu. Mark as Important, Not Important and automatic reset are available. Manual corrections follow Message-ID across folders within an account.

These estimates do not authenticate senders or guarantee a reply is required. Other contains the remaining loaded inbox mail. Category tabs are independent. Home lists recent important unread messages and explicitly allows for other unread mail in its empty state. Inbox and notch retain all unread mail.

## Migration and checks

New metadata and importance preferences are optional when decoding older data. Existing labels and category corrections are preserved. Background indexing obtains automation headers and flags using metadata version 2. Recent flag changes update cached messages without requiring new headers. Older mail is conservatively classified until metadata refreshes.

The local regression suite covers classification false positives, recipient scope, automation, flags, legacy decoding, setup progress, executable discovery and the existing IMAP/SMTP, queue, draft and backup fixtures. It does not certify live sign-in, first-run permission dialogs or every onboarding layout at runtime.

## Assistant scope, reads and scheduling

The assistant captures the account picker at the start of a request. A single-account request cannot search, read, compose or schedule under another account, even if the sidebar changes while it runs. All Accounts allows every connected account and can be narrowed by a tool. Switching account scope starts a separate saved conversation; older unscoped conversations are separated on the next request.

Bodies are cached on disk and parsed in a bounded memory cache. Both verify the actual RFC Message-ID; folded headers are supported and a Message-ID appearing only in the body is rejected. Missing/moved UIDs can be recovered by exact identity in the original mailbox and up to two known inbox/archive mailboxes. Long AI body reads are paginated in 8,000-character pages. Provider authentication, deleted messages and unavailable networks still produce honest errors; cached text is never substituted from an unrelated message.

Recent small inbox bodies prefetch in a bounded background queue using BODY.PEEK, with a size check and a short timeout. Explicit message opens take priority. Remote-image toggles retain tracking-pixel removal and reuse sanitized HTML rather than reparsing it on every SwiftUI update.

Scheduling opens a native review form with sender, recipient, subject, body and a date/time picker. Known details are prefilled; missing details remain editable. The confirmed form values are queued and recorded in chat, replacing the AI's draft. Only one scheduling review is allowed per AI turn; repeated model calls cannot silently duplicate it. Cancel queues nothing. A direct calendar action opens the same form without an AI round trip. AckMail must remain running and connected for queued delivery; failed and uncertain sends remain visible for review.

Home shows actual recent inbox entries, conservative priority items, saved drafts, scheduled-send state and per-account sync/indexing status. These are local indexed counts, not a claim that every historical message has finished downloading.

### Scheduling with less form entry

Scheduling now starts from a natural-language instruction. AckAI drafts missing subject/body and interprets requested date/time before showing a compact preview. The calendar action also consumes text already typed into the chat composer. When a recipient is named rather than addressed, the assistant is instructed to look them up within the selected account scope; ambiguous recipients are not guessed.

The review shows sender, recipient, message preview and a concise send-time summary. One-hour and tomorrow-at-nine shortcuts avoid calendar entry; custom date/time and manual email fields are available on demand. An incomplete draft asks for one instruction with a Prepare email action instead of forcing all fields to be filled separately. Existing explicit subject/body/recipient/time values survive autofill. Generated recipient addresses must occur in the request or conversation; unrecognized addresses and sender overrides are rejected. Drafting never queues or sends mail. Confirmation remains the only scheduling action.

## Reader summaries and translation performance

Summaries now ask for the email's purpose/outcome, material details, dates/amounts/conditions and actual next steps, scaled to message substance. They distinguish promotions from obligations and do not infer unseen attachments. The former three-bullet/1,200-byte ceiling is removed. The configured interface language is requested for summaries. CLI summaries use 24 KB sections (instead of 4 KB), retaining up to 12 KB of prior summary and splitting further on context errors. Native summaries use bounded 8 KB sections and a 900-token response allowance. For example, a 16 KB message needs one normal CLI generation rather than four. Per-message/body/language/model memoization and in-flight task sharing avoid repeating successful requests.

Native email translation batches up to 40 meaningful HTML sections, retains paragraph context and formatting, and caches complete results as well as individual translations. Switching target languages cancels stale work and cannot store a result under the new target by mistake. Rejected segment translations are not cached as successful translations. New translation-memory entries are capped at 300 with an individual 250 KB bound. Initial language-model downloads and AI/provider latency remain outside AckMail's control.

## German interface

German is selectable as Deutsch. The German catalog covers the Spanish baseline, directly declared UI strings, audited custom Home/reader labels and additional dynamic labels. An automated audit checks missing static keys and formatting placeholders; new keys fail the regression suite until translated. Runtime Home titles, reader tool help, category labels, command descriptions and count/date formats use localization explicitly. Email contents, user-created labels/addresses, product names, technical commands and external/provider diagnostics can retain their original language. Coverage of arbitrary dynamically assembled errors is not certified by a static-key audit.

Runtime verification caught an on-device model returning a rewritten letter and misstating a discount. Summaries now prefer the configured/available AI provider, using on-device generation only when no provider is available. Both paths reject obvious letter/draft output instead of showing it as a summary. Summary input removes tracking queries, fragments and extremely long URL paths while preserving surrounding facts. This reduces unnecessary model tokens and excludes signed tracking URLs. Runtime German checks also cover Settings, sidebar tooltips, Home headings, relative sync dates and localized numeric controls; product names, mailbox content and external messages remain exceptions.

A live newsletter translation exposed nested protection placeholders: the uppercase-code matcher reprotected amount tokens. Protection tokens now use a lowercase namespace so subsequent pattern passes cannot reinterpret them as codes. Complete-result cache keys were versioned to discard old partial outputs. The local regression executes the reader’s Swift protection implementation with prices, percentages, codes, URLs, addresses and glossary entries and verifies an exact round trip.
