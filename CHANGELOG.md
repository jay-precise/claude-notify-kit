# Changelog

Notable changes to Claude Notify Kit are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.0.0] - 2026-12-23

First release on GitHub.

- Windows pop-ups when Claude Code finishes, needs you, or stops because of an error or usage limit.
- Two chimes, one for "done" and one for "needs you". Silent in Do Not Disturb and full-screen apps.
- Clicking a pop-up brings the chat's VS Code window or terminal forward and opens the chat.
- No "done" alert while you are using the chat's window, and one pop-up per chat.
- Installer that changes only its own hooks in `settings.json`, with a backup and an uninstall option.

[Unreleased]: https://github.com/jay-precise/claude-notify-kit/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/jay-precise/claude-notify-kit/releases/tag/v1.0.0
