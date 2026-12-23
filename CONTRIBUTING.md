# Contributing to Claude Notify Kit

Bug reports, ideas and pull requests are welcome. By taking part you agree to the
[Code of Conduct](CODE_OF_CONDUCT.md).

## Report a bug or suggest a feature

Search the [existing issues](https://github.com/jay-precise/claude-notify-kit/issues) first, then open a new one with the
matching form. Replace private folder names and chat text.

Do not report security problems in an issue. See [SECURITY.md](SECURITY.md).

## Set up

You need Windows 10 or 11. There is nothing to install and no build step.

```powershell
git clone https://github.com/jay-precise/claude-notify-kit.git
cd claude-notify-kit
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\run.ps1
```

The tests take about a minute. They use a temporary folder and their own registry names, so they do not touch your
installed kit and show no pop-ups. To try a change for real, run `kit\install.ps1`.

## Where things are

| Path | What it does |
| --- | --- |
| `kit/install.ps1` | Installs, updates and uninstalls; edits the hooks in `settings.json` |
| `kit/notify.ps1` | Runs on every alert: wording, sound and pop-up |
| `kit/open-chat.ps1` | Runs when a pop-up is clicked |
| `kit/notify-common.ps1` | Windows functions and window matching, shared by both |
| `scripts/make-sounds.py` | Makes the two chimes: `python scripts/make-sounds.py kit` |
| `docs/images/icon.svg` | Source of `kit/icon.png` |
| `tests/run.ps1` | All tests |

## Pull requests

1. Create a branch from `main` and keep the change to one topic.
2. Add or update a test when behaviour changes.
3. Run the tests in Windows PowerShell 5.1, which is what the hooks use.
4. Keep the scripts plain ASCII. Windows PowerShell misreads other characters in files without a byte order mark.
5. Add a line under **Unreleased** in [CHANGELOG.md](CHANGELOG.md).

Please keep the kit free of dependencies and network requests. An alert must never block Claude or fail loudly.

## Release (maintainer)

1. Set the new version in `VERSION`, and move the **Unreleased** notes in `CHANGELOG.md` under it.
2. Commit, then tag and push: `git tag v1.0.1 && git push origin main v1.0.1`.

The release workflow checks the version, runs the tests and publishes the zip with its checksum.
