# Runs when you click a pop-up: brings the right window to the front, then opens the chat in it.
# Links look like  claude-code-notify:<session id>  and carry nothing else. Any program could send such a link,
# so the folder and window come only from the file notify.ps1 saved for that chat.
param([string]$Link)

. (Join-Path $PSScriptRoot 'notify-common.ps1')

$sessionId = ($Link -replace '^claude-code-notify:/*', '').TrimEnd('/')
if ($sessionId -notmatch $sessionPattern) { exit 1 }
$chatFile = Join-Path $chatsDir "$sessionId.json"
if (-not (Test-Path -LiteralPath $chatFile)) { exit 1 }

function Get-CodeExe {
    foreach ($root in 'HKCU:', 'HKLM:') {
        try {
            $command = (Get-Item "$root\Software\Classes\vscode\shell\open\command" -ErrorAction Stop).GetValue('')
            if ($command -match '^"([^"]+\.exe)"' -and (Test-Path -LiteralPath $Matches[1])) { return $Matches[1] }
        } catch {}
    }
    return $null
}

# The folder to open: the open window's own folder when the chat runs inside it, otherwise the chat's folder.
function Get-FolderToOpen([string]$cwd) {
    $best = $null
    foreach ($window in (Get-OpenWindowFolders $ideDir)) {
        if ($window.Folders.Count -ne 1) { continue }   # opening one folder of a multi-folder window would start a new window
        $folder = $window.Folders[0].TrimEnd('\', '/')
        $inside = $cwd -eq $folder -or $cwd.StartsWith("$folder\", [StringComparison]::OrdinalIgnoreCase)
        if ($inside -and (-not $best -or $folder.Length -gt $best.Length)) { $best = $folder }
    }
    if ($best) { return $best }
    return $cwd
}

function Test-ChatWindowInFront([string]$cwd) {
    $front = [ClaudeNotify.Native]::GetForegroundWindow()
    return (Test-IsVSCodeWindow $front) -and (Test-WindowShowsChatFolder ([ClaudeNotify.Native]::Title($front)) $cwd)
}

function Show-ChatWindow([string]$cwd, [string]$codeExe) {
    if (Test-ChatWindowInFront $cwd) { return }
    # Fast way: the window is already open, so switch to it.
    foreach ($window in (Get-VSCodeWindows)) {
        if (Test-WindowShowsChatFolder ([ClaudeNotify.Native]::Title($window)) $cwd) {
            if ([ClaudeNotify.Native]::BringToFront($window)) { return }
        }
    }
    # Otherwise let VS Code open the folder. Chats in the user folder come from windows without a folder, so skip those.
    if (-not $codeExe -or -not $cwd -or $cwd.StartsWith('\\') -or $cwd.TrimEnd('\') -eq $env:USERPROFILE) { return }
    $folder = Get-FolderToOpen $cwd
    if (-not (Test-Path -LiteralPath $folder -PathType Container)) { return }
    Start-Process -FilePath $codeExe -ArgumentList ('"' + $folder.TrimEnd('\') + '"')
    $deadline = (Get-Date).AddSeconds(15)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 250
        if (Test-ChatWindowInFront $cwd) { Start-Sleep -Milliseconds 500; return }
    }
}

try {
    $chat = Get-Content -LiteralPath $chatFile -Raw -Encoding UTF8 | ConvertFrom-Json
    $cwd = ([string]$chat.cwd) -replace '/', '\'
    Initialize-Native

    if ($chat.kind -eq 'terminal') {
        $window = [IntPtr][long]$chat.window
        if ([ClaudeNotify.Native]::OwnerPid($window) -eq [uint32]$chat.windowPid) {
            [void][ClaudeNotify.Native]::BringToFront($window)
            exit 0
        }
        # The terminal was closed. The chat can still be resumed in VS Code, so carry on.
    }

    $codeExe = Get-CodeExe
    Show-ChatWindow $cwd $codeExe
    if ($chat.kind -ne 'vscode-terminal') {
        # VS Code gives links to its front window, which is now the right one.
        $uri = "vscode://anthropic.claude-code/open?session=$sessionId"
        if ($codeExe) { Start-Process -FilePath $codeExe -ArgumentList '--open-url', '--', "`"$uri`"" } else { Start-Process $uri }
    }
} catch {
    Write-Problem "Could not open the chat: $($_.Exception.Message)"
    Start-Process "vscode://anthropic.claude-code/open?session=$sessionId"
}
