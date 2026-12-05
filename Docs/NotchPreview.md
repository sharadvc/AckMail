# Mail previews in the AckMail notch

The usual compact notification remains. Click its eye button to read the original email in a scrollable popup. There is also an eye button beside messages in the expanded notch inbox. No hover-to-read or AI summarization is involved.

- The preview does not open the main window or mark the message read.
- The up-chevron returns to the compact notification. Close, Escape, clicking elsewhere or locking the session dismisses the preview.
- While reading, the notification timer is paused and the next arrival is queued.
- Open in AckMail explicitly opens the normal reader and applies its usual read behavior.
- An identity-matched offline body works without a network fetch. Otherwise the app uses read-only EXAMINE and BODY.PEEK with a 15-second connection deadline, checking UIDVALIDITY, UID, Message-ID and the local epoch.
- Body content is plain text: no scripts, trackers, remote images or web view. Attachments are opened through the main reader. This is a text preview, not an HTML layout preview.
- Very long bodies display up to 200,000 characters with an explicit notice to open the rest in AckMail. Missing, stale, unavailable or oversized mail shows an error and Retry/Open actions.

The optional external NotchKit relay remains metadata-only. These controls belong to AckMail’s native notch panel.

Automated proof: Tests/notch_preview_test.py covers original plain/HTML text, generation and Message-ID mismatches, missing mail, reset and cancellation during fetch, offline content, bounded display text, no read/write IMAP commands and unchanged main-reader state. Visual panel sizing, pointer traversal and keyboard focus require manual macOS acceptance.
