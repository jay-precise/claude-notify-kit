<div align="center">
  <img src="kit/icon.png" width="96" height="96" alt="Claude Notify Kit logo">
  <h1>Claude Notify Kit</h1>
  <p><strong>Windows pop-ups and chimes for Claude Code: know when it is done, and when it needs you.</strong></p>

  <a href="https://github.com/jay-precise/claude-notify-kit/actions/workflows/ci.yml"><img src="https://github.com/jay-precise/claude-notify-kit/actions/workflows/ci.yml/badge.svg" alt="CI status"></a>
  <a href="https://github.com/jay-precise/claude-notify-kit/releases/latest"><img src="https://img.shields.io/github/v/release/jay-precise/claude-notify-kit?label=release" alt="Latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/jay-precise/claude-notify-kit" alt="MIT license"></a>
  <br>
  <a href="https://github.com/jay-precise/claude-notify-kit/stargazers"><img src="https://img.shields.io/github/stars/jay-precise/claude-notify-kit?style=flat&logo=github&label=stars" alt="GitHub stars"></a>
  <a href="https://github.com/jay-precise/claude-notify-kit/forks"><img src="https://img.shields.io/github/forks/jay-precise/claude-notify-kit?style=flat&logo=github&label=forks" alt="GitHub forks"></a>
  <a href="https://hits.sh/github.com/jay-precise/claude-notify-kit/"><img src="https://hits.sh/github.com/jay-precise/claude-notify-kit.svg?label=visits" alt="Repository visits"></a>
  <a href="https://github.com/jay-precise/claude-notify-kit/releases"><img src="https://img.shields.io/github/downloads/jay-precise/claude-notify-kit/total?label=downloads" alt="Release downloads"></a>

  <p>
    <a href="#install">Install</a> |
    <a href="#when-it-stays-quiet">When it stays quiet</a> |
    <a href="#troubleshooting">Troubleshooting</a> |
    <a href="CONTRIBUTING.md">Contributing</a> |
    <a href="#support-claude-notify-kit">Support</a>
  </p>
</div>

![Drawing of three pop-ups: a finished task, a question from Claude and a reached usage limit](docs/images/popups.png)

Claude Code can work for minutes at a time, and it is easy to miss that it finished or is waiting for an answer. This kit
adds Windows notifications with their own sounds, and a click takes you back to the right chat.

## Features

- Alerts when Claude **finishes**, **needs you** (a permission, a question, a plan to review) or **stops** because of an
  error or usage limit.
- Pop-ups say what happened: the first line of Claude's reply, or what it is asking for.
- Two chimes, so you can tell "done" from "needs you" without looking.
- A click brings the chat's own VS Code window forward and opens the chat. For chats in a terminal, it brings that
  terminal forward.
- Tells you when Claude replied but a background task is still running.
- One pop-up per chat. A new one replaces the old one.
- Plain PowerShell. No administrator rights, no extra software and no network requests.

## Install

You need Windows 10 or 11 and Claude Code, in VS Code or in a terminal. The kit was developed and tested on Windows 11.

1. Download the zip from the [latest release](https://github.com/jay-precise/claude-notify-kit/releases/latest) and
   extract it.
2. Right-click inside the folder and choose **Open in Terminal**.
3. Run:

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\install.ps1
   ```

A test pop-up appears with a chime. If later alerts do not show up, restart VS Code. To update, do the same with the new
version.

### What the installer changes

- Copies its files to `%USERPROFILE%\.claude\hooks`.
- Adds three hooks (`Stop`, `Notification` and `StopFailure`) to `%USERPROFILE%\.claude\settings.json`. Your other hooks
  and settings are kept, and a backup is made first.
- Registers a notification name and a `claude-code-notify:` link for your Windows user, so clicks work.

### Uninstall

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Uninstall
```

This removes only the kit.

## When it stays quiet

| Situation | Claude is done | Claude needs you |
| --- | --- | --- |
| You are using the chat's window | Nothing | Pop-up without sound |
| Do Not Disturb is on | No sound | No sound |
| A full-screen app is open | No sound | No sound |

"Using" means the window is in front and you touched the mouse or keyboard in the last 60 seconds. Change
`$ActiveSeconds` in `notify.ps1` and run the installer again to adjust it. In Do Not Disturb, Windows itself decides
whether the pop-up appears.

## Your own sounds

Replace `sound-done.wav` or `sound-needs-you.wav` in the kit folder with another PCM `.wav` file of the same name, then run
the installer again.

## Good to know

- **Opening a chat takes a few seconds.** The window comes forward quickly, but VS Code needs a moment to hand the link to
  the chat.
- **Several chats in one window.** The kit sees which window is in front, not which chat tab. A second chat in that window
  also finishes quietly.
- **Windows Terminal.** A click brings the window forward, not the exact tab.
- **Folder not open.** If the chat's folder is not open in VS Code, the click opens it first, and VS Code may ask whether
  you trust it.
- **Other editors.** Clicks open Visual Studio Code. Cursor and other editors based on it are not supported yet.
- **One-off commands.** `claude -p` usually exits before the alert can appear.
- **Lock screen.** Pop-ups contain the first line of Claude's reply. See the [privacy policy](PRIVACY.md) for how to hide
  it.

## Troubleshooting

### No pop-up appears

- Open **Settings > System > Notifications** in Windows. Turn notifications on, also for **Claude Notify Kit**, and check
  Do Not Disturb.
- Restart VS Code so that Claude Code loads the hooks.
- Look for `"disableAllHooks": true` in your `settings.json`. It turns off all hooks.
- Read `%USERPROFILE%\.claude\hooks\notify-last-problem.txt` if it exists.

### There is a pop-up but no sound

Do Not Disturb or a full-screen app keeps it silent. Check that Windows is not muted.

### The installer cannot read `settings.json`

The file is not valid JSON, for example because of a missing comma. The message says what is wrong, and nothing was
changed. Fix the file and run the installer again.

## Development

There is no build step. The tests need only Windows PowerShell:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\run.ps1
```

[CONTRIBUTING.md](CONTRIBUTING.md) explains the code layout and how to send a pull request. Changes are listed in
[CHANGELOG.md](CHANGELOG.md). Report security problems as described in [SECURITY.md](SECURITY.md).

## Support Claude Notify Kit

If the kit saves you time, a star helps other people find it.

<a href="https://www.star-history.com/#jay-precise/claude-notify-kit&Date"><img src="https://api.star-history.com/svg?repos=jay-precise/claude-notify-kit&type=Date" alt="Star history chart" width="600"></a>

## License

[MIT](LICENSE). Made by [Jay Gajjar](https://www.linkedin.com/in/jaygajjar-dev).

Claude Notify Kit is an independent project. It is not affiliated with or endorsed by Anthropic. Claude and Claude Code
are trademarks of Anthropic.
