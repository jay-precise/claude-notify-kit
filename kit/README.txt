CLAUDE NOTIFY KIT
=================

Windows pop-ups for Claude Code.
https://github.com/jay-precise/claude-notify-kit

What you get
- A "Claude Code" pop-up when Claude finishes, needs you, or stops because of
  an error or usage limit. It says what was done, or what Claude is asking for.
- Two sounds: a rising chime for "done", and a double tap for "needs you".
- Clicking the pop-up brings the right window forward and opens that chat.
  For chats in a terminal, it brings that terminal forward.

Needs
- Windows 10 or 11 (tested on Windows 11)
- Claude Code, in VS Code or in a terminal

Install or update
1. Right-click inside this folder > "Open in Terminal".
2. Run:
     powershell -ExecutionPolicy Bypass -File .\install.ps1
   A test pop-up appears with a chime.

When it stays quiet
- You are using that chat's window: no "done" alert. If Claude needs you, the
  pop-up still shows, but without sound.
  "Using" means the window is in front and you touched the mouse or keyboard in
  the last 60 seconds. Change $ActiveSeconds in notify.ps1 to adjust this, then
  run install.ps1 again.
- Do Not Disturb is on, or a full-screen app is open: no sound.
- Each chat keeps one pop-up. A new one replaces the old one.

Good to know
- "Done" pop-ups show the first line of Claude's reply. If others can see your
  lock screen, hide "Claude Notify Kit" there in Windows Settings > Notifications.
- If the chat's folder is not open in VS Code, the click opens it first. VS Code
  may ask whether you trust the folder.
- Windows Terminal: the click brings the window forward, not the exact tab.

Your own sounds
- Replace sound-done.wav or sound-needs-you.wav (keep the names, use normal
  PCM .wav files), then run install.ps1 again.

No pop-up?
- Windows Settings > System > Notifications: turn it on, also for "Claude Notify Kit".
- Read %USERPROFILE%\.claude\hooks\notify-last-problem.txt if it exists.
- Restart VS Code.

Uninstall
     powershell -ExecutionPolicy Bypass -File .\install.ps1 -Uninstall
- Removes only this kit. Your other hooks and settings are kept.

Your settings.json
- Only its "hooks" part is changed. A backup (settings.json.bak-<date>) is made
  only when something really changes.

MIT license. An independent project, not affiliated with or endorsed by Anthropic.
