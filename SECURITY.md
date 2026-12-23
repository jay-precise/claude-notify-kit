# Security policy

## Supported versions

Only the [latest release](https://github.com/jay-precise/claude-notify-kit/releases/latest) gets security fixes.

## Report a vulnerability

Please do not open a public issue. Use
[private vulnerability reporting](https://github.com/jay-precise/claude-notify-kit/security/advisories/new) on GitHub and
include:

- the kit version and your Windows version
- steps to reproduce the problem
- what an attacker could do with it

You will get a reply in the advisory, and credit in the release notes if you want it.

## Worth knowing

- The kit runs with your normal user rights. It never asks for administrator rights.
- The installer registers `claude-code-notify:` links so that a click on a pop-up works. Any program or website can try
  to open such a link, so it carries only a chat ID. The folder and window come from a file the kit saved itself, and
  unknown or malformed IDs are ignored.
- The scripts are not signed. That is why the install command uses `-ExecutionPolicy Bypass`, which applies only to that
  one run. Read the scripts before you install them.
