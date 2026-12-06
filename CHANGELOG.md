# Changelog

## Unreleased

### Added

- The iMessage Relay menu-bar app for macOS: forwards new incoming Messages (iMessage, SMS and RCS) to an HTTPS webhook, without sending texts or writing to `chat.db`.
- Read-only access to `~/Library/Messages/chat.db` with a saved high-water mark, so existing history is not sent on first launch.
- Detail levels Ping, Sender and Full, with Ping the default.
- One-time-code skipping on by default; a skipped row still advances the high-water mark.
- Webhook URL and auth header stored in the Keychain; a **Test webhook** button.
- Settings for poll interval, Show in Dock, and Launch at login (`SMAppService`), plus Skip missed / Catch up when re-enabling.
- A log file that never contains message text, and masked sender handles.
- **Forward sent messages**, an opt-in setting (menu item, Settings, and `include_outgoing` in a config file) that also POSTs each message the account sends as `message.sent` with `direction: "outgoing"`, the chat GUID, the message GUID, `reply_to_guid`, and for a tapback the target `associated_message_guid`. Messages sent from other devices are included once Messages syncs them. Each row is POSTed once. **Include my tapbacks** (`outgoing_tapbacks`) and **Sent messages in** (`outgoing_chats`) narrow what is forwarded. ([#6](https://github.com/jamesalmeida/imessage-relay/issues/6))
- A command-line dry run (`--dry-run --once --config …`) with `--show-text`, and an **Import config.json…** button in Settings.
