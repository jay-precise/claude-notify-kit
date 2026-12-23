# Privacy policy

Last updated: 23 December 2026

Claude Notify Kit does not collect, sell or share any data. It has no analytics and makes no network requests.

**What it reads.** Claude Code passes details about the chat to the kit when an event happens: the folder, the chat ID and
the text of the notice or of Claude's last reply. The kit also reads Claude Code's list of open VS Code windows, the title
of the window in front, and how long ago you last used the mouse or keyboard. It does not record what you type.

**What it shows.** Pop-ups contain the project's folder name and the first line of Claude's reply or notice. Windows keeps
them in the notification centre for up to three days and may show them on the lock screen. You can change that for
**Claude Notify Kit** under **Settings > System > Notifications**.

**What it stores.** In `%USERPROFILE%\.claude\hooks\notify-chats`, one small file per chat with its folder and window
number, so that a click opens the right window. Files older than four days are deleted at the next alert. If something goes
wrong, the last problem is written to `notify-last-problem.txt`.

**Remove your data.** Uninstalling deletes the scripts, these files and the registry entries. Backups of your
`settings.json` stay in the `.claude` folder until you delete them.

Questions: [open an issue](https://github.com/jay-precise/claude-notify-kit/issues).
