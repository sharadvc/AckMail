# AckMail 1.0.3

Build 6. Apple Silicon, macOS 14 or later.

- Add an eye button to native notch notifications and the expanded notch inbox. Read original email text in a scrollable popup without opening the main window or marking mail read.
- Keep the compact notification, code copying and quick reply. Pause dismissal while previewing and queue the next arrival. Back returns to the compact notification; Close, Escape and focus loss dismiss the preview.
- Verify mailbox generation, UID, Message-ID and local epoch before displaying a fetched message. Matching offline bodies work without a network fetch. Oversized previews show an explicit notice; attachments and complete HTML layout remain in the main reader.
- Correct AckAI’s daily brief and follow-up prompts to use invitations found in selected email accounts. System-calendar access is separate and requires an explicit request and permission.

See [notch preview behavior](NotchPreview.md), [installation](Install.md) and [known limitations](KNOWN_LIMITATIONS.md). Signed with Apple Development and intentionally not notarized. Real-provider certification, human VoiceOver acceptance and manual notch focus/pointer acceptance remain unverified.
