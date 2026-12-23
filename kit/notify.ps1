# Shows a "Claude Code" pop-up with its own sound. Claude Code runs this through the hooks install.ps1 adds.
param(
    [string]$Message = "Claude Code"
)

# You count as "looking at the chat" when its window is in front
# and the mouse or keyboard was used within this many seconds.
$ActiveSeconds = 60

$appId = 'ClaudeNotifyKit'
$linkScheme = 'claude-code-notify'
$toastGroup = 'claude-chat'

. (Join-Path $PSScriptRoot 'notify-common.ps1')

# ---------- Wording ----------

# Terminal colour codes and other control characters are illegal in toast XML and would stop the pop-up.
function ConvertTo-ToastText([string]$text, [int]$max = 300) {
    $text = $text -replace '\x1b\[[0-9;?]*[ -/]*[@-~]', ''
    $text = $text -replace '[\x00-\x08\x0B\x0C\x0E-\x1F\uFFFE\uFFFF]', ''
    $text = $text.Trim()
    if ($text.Length -gt $max) {
        $cut = $max
        if ([char]::IsHighSurrogate($text[$cut - 1])) { $cut-- }   # do not cut an emoji in half
        $text = $text.Substring(0, $cut) + '...'
    }
    return [System.Security.SecurityElement]::Escape($text)
}

# First real line of Claude's reply, without Markdown marks, code blocks or tables.
function Get-ReplySummary([string]$reply) {
    $inCode = $false
    $heading = ''
    foreach ($line in ($reply -split '\r?\n')) {
        $line = $line.Trim()
        if ($line -match '^(```|~~~)') { $inCode = -not $inCode; continue }
        if ($inCode -or -not $line -or $line -match '^\|' -or $line -match '^([-*_]\s*){3,}$') { continue }
        $isHeading = $line -match '^#{1,6}\s'
        $line = $line -replace '^(#{1,6}\s+|>\s*|[-*+]\s+|\d+[.)]\s+)+', ''
        $line = $line -replace '!?\[([^\]]*)\]\([^)]*\)', '$1' -replace '(\*\*|__|`)', ''
        $line = $line.Trim()
        if (-not $line) { continue }
        if ($isHeading) { if (-not $heading) { $heading = $line }; continue }
        return $line
    }
    return $heading
}

function Get-StopMessage($data, [string]$default) {
    $summary = Get-ReplySummary ([string]$data.last_assistant_message)
    $running = @($data.background_tasks | Where-Object { $_ -and $_.status -notin 'completed', 'failed', 'killed', 'stopped', 'cancelled' }).Count
    if ($running) {
        $tasks = if ($running -eq 1) { '1 background task' } else { "$running background tasks" }
        $text = "Replied, $tasks still running"
    } elseif ($summary) { $text = 'Done' } else { return $default }
    if ($summary) { return "$text - $summary" }
    return $text
}

function Get-NoticeMessage([string]$text) {
    if ($text -notmatch '^Claude needs your permission to use (\S+)$') { return $text }
    $tool = $Matches[1]
    if ($tool -eq 'AskUserQuestion') { return 'Claude has a question for you' }
    if ($tool -eq 'ExitPlanMode') { return 'Claude has a plan ready for you to review' }
    if ($tool -match '^mcp__(.+?)__(.+)$') { return "Claude needs your permission to use $($Matches[2]) ($($Matches[1] -replace '_', ' '))" }
    return $text
}

# ---------- Is the user already looking? ----------

function Get-FrontWindow {
    $handle = [ClaudeNotify.Native]::GetForegroundWindow()
    return [PSCustomObject]@{
        Handle      = $handle
        Title       = [ClaudeNotify.Native]::Title($handle)
        IsVSCode    = Test-IsVSCodeWindow $handle
        IdleSeconds = [ClaudeNotify.Native]::IdleSeconds()
    }
}

# If anything here fails, the answer is "not looking", so an alert is never lost by mistake.
function Test-UserIsLooking($chat) {
    try {
        $front = Get-FrontWindow
        if ($front.IdleSeconds -ge $ActiveSeconds) { return $false }
        if ($chat.kind -eq 'terminal') { return [long]$front.Handle -eq $chat.window }
        return $front.IsVSCode -and (Test-WindowShowsChatFolder $front.Title $chat.cwd)
    } catch { return $false }
}

# ---------- Sound ----------

# Windows cannot play a custom sound for this kind of app, so the script plays it and has to check Do Not Disturb itself.
function Test-SoundAllowed {
    try {
        $state = 0
        # 2 = full-screen app, 3 = full-screen game, 4 = presenting
        if ([ClaudeNotify.Native]::SHQueryUserNotificationState([ref]$state) -eq 0 -and $state -in 2, 3, 4) { return $false }
    } catch {}
    try {
        # Do Not Disturb state. Undocumented by Microsoft; if it stops working, sounds simply play.
        $name = [Convert]::ToUInt64('0D83063EA3BF1C75', 16)
        $stamp = [uint32]0; $mode = [uint32]0; $size = [uint32]4
        $status = [ClaudeNotify.Native]::NtQueryWnfStateData([ref]$name, [IntPtr]::Zero, [IntPtr]::Zero, [ref]$stamp, [ref]$mode, [ref]$size)
        if ($status -eq 0 -and $size -eq 4 -and $mode -in 1, 2) { return $false }
    } catch {}
    return $true
}

function Invoke-Sound([string]$name) {
    foreach ($file in @((Join-Path $PSScriptRoot $name), (Join-Path $env:SystemRoot 'Media\notify.wav'))) {
        try {
            if (Test-Path -LiteralPath $file) { (New-Object System.Media.SoundPlayer $file).PlaySync(); return }
        } catch {}
    }
}

# ---------- Where the chat runs ----------

function Get-ChatPlace([string]$cwd) {
    $chat = [PSCustomObject]@{ cwd = $cwd; kind = 'vscode'; window = [long]0; windowPid = [long]0 }
    if (-not $env:CLAUDE_CODE_ENTRYPOINT -or $env:CLAUDE_CODE_ENTRYPOINT -eq 'claude-vscode') { return $chat }
    if ($env:TERM_PROGRAM -eq 'vscode') { $chat.kind = 'vscode-terminal'; return $chat }
    try {
        $window = [ClaudeNotify.Native]::ParentTerminalWindow()
        if ($window -ne [IntPtr]::Zero) {
            $chat.kind = 'terminal'
            $chat.window = [long]$window
            $chat.windowPid = [long][ClaudeNotify.Native]::OwnerPid($window)
        }
    } catch {}
    return $chat
}

# Saves where the chat runs, for open-chat.ps1. Returns false when the click should use the plain VS Code link.
function Save-ChatPlace([string]$sessionId, $chat) {
    if ($sessionId -notmatch $sessionPattern) { return $false }
    if (-not (Test-Path "HKCU:\Software\Classes\$linkScheme\shell\open\command")) { return $false }
    try {
        [void](New-Item -ItemType Directory -Force -Path $chatsDir)
        $json = $chat | ConvertTo-Json -Compress
        [IO.File]::WriteAllText((Join-Path $chatsDir "$sessionId.json"), $json, (New-Object Text.UTF8Encoding $false))
        # Windows drops pop-ups after 3 days, so older files are of no use.
        Get-ChildItem -LiteralPath $chatsDir -Filter '*.json' | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-4) } | Remove-Item -Force
        return $true
    } catch { return $false }
}

# ---------- Read the hook input ----------

$project = ""
$cwd = ""
$sessionId = ""
$eventName = ""
$noticeType = ""
try {
    $raw = ""
    if ([Console]::IsInputRedirected) {   # nothing to read when started by hand
        # Claude Code sends UTF-8. [Console]::In would decode it with the old DOS code page and garble non-English text.
        $reader = New-Object IO.StreamReader([Console]::OpenStandardInput(), (New-Object Text.UTF8Encoding $false))
        $reading = $reader.ReadToEndAsync()
        if ($reading.Wait(5000)) { $raw = $reading.Result } else { Write-Problem 'The hook input never ended, so the alert had no details.' }
    }
    if ($raw) {
        $data = $raw | ConvertFrom-Json
        if ($data.hook_event_name) { $eventName = [string]$data.hook_event_name }
        if ($data.notification_type) { $noticeType = [string]$data.notification_type }
        if ($data.cwd) { $cwd = [string]$data.cwd; $project = Split-Path -Leaf $cwd }
        # "cwd" moves when Claude changes folder during a chat. The chat itself belongs to the folder it started in.
        if ($env:CLAUDE_PROJECT_DIR) {
            $cwd = $env:CLAUDE_PROJECT_DIR -replace '/', '\'
            # Chats without an open folder start in the user folder; there, the current folder says more in the title.
            if (-not $project -or $cwd.TrimEnd('\') -ne $env:USERPROFILE) { $project = Split-Path -Leaf $cwd }
        }
        if ($data.session_id) { $sessionId = [string]$data.session_id }
        if ($data.message) { $Message = Get-NoticeMessage ([string]$data.message) }
        elseif ($eventName -eq 'Stop') { $Message = Get-StopMessage $data $Message }
        elseif ($eventName -eq 'StopFailure') {
            # e.g. "You've hit your limit", "API Error: ..."
            $reason = if ($data.last_assistant_message) { $data.last_assistant_message } elseif ($data.error_details) { $data.error_details } else { $data.error }
            if ($reason) { $Message = "Stopped - $reason" }
        }
    }
} catch {
    Write-Problem "Could not read the hook input: $($_.Exception.Message)"
}

# Not worth an alert: the reminder that repeats "Done" after 60 seconds, and confirmations of something you just did.
if ($noticeType -in 'idle_prompt', 'auth_success', 'elicitation_complete', 'elicitation_response') { exit 0 }

$isDone = $eventName -eq 'Stop' -or $noticeType -in 'agent_completed', 'quota_auto_resume_fired'
$soundFile = if ($isDone) { 'sound-done.wav' } else { 'sound-needs-you.wav' }

try { Initialize-Native } catch { Write-Problem "Could not load the Windows helpers: $($_.Exception.Message)" }
$chat = Get-ChatPlace $cwd
$isLooking = Test-UserIsLooking $chat

# ---------- Build and show the pop-up ----------

# Click target: open-chat.ps1, which first brings the chat's own window forward.
# Without it, VS Code's link opens the chat in whichever VS Code window was used last.
if (Save-ChatPlace $sessionId $chat) {
    $launchUri = "${linkScheme}:$sessionId"
} elseif ($sessionId) {
    $launchUri = "vscode://anthropic.claude-code/open?session=" + [Uri]::EscapeDataString($sessionId)
} elseif ($cwd) {
    $launchUri = "vscode://file/" + [Uri]::EscapeUriString(($cwd -replace '\\', '/')).Replace('#', '%23').Replace('?', '%3F')
} else {
    $launchUri = "vscode://"
}
$safeLaunch = [System.Security.SecurityElement]::Escape($launchUri)

$title = "Claude Code"
if ($project) { $title = "Claude Code - $project" }
$safeTitle = ConvertTo-ToastText $title 120
$safeMessage = ConvertTo-ToastText $Message

# Own app id with a name and icon, registered per user (no admin needed) on first run.
$logo = Join-Path $PSScriptRoot 'icon.png'
try {
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey("Software\Classes\AppUserModelId\$appId")   # opens it if it exists
    $key.SetValue('DisplayName', 'Claude Notify Kit')
    if (Test-Path $logo) { $key.SetValue('IconUri', $logo) }
    $key.Close()
} catch {}

$logoXml = ""
if (Test-Path $logo) {
    $safeLogo = [System.Security.SecurityElement]::Escape(([Uri]$logo).AbsoluteUri)
    $logoXml = "<image placement='appLogoOverride' src='$safeLogo'/>"
}

try {
    [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
    [void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]

    # One pop-up per chat: a new one replaces the old one instead of piling up.
    $tag = if ($sessionId.Length -gt 64) { $sessionId.Substring(0, 64) } else { $sessionId }

    if ($isDone -and $isLooking) {
        # You can already see it finished. Just clear this chat's older pop-up.
        if ($tag) { try { [Windows.UI.Notifications.ToastNotificationManager]::History.Remove($tag, $toastGroup, $appId) } catch {} }
        exit 0
    }

    $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
    $xml.LoadXml("<toast activationType='protocol' launch='$safeLaunch'><visual><binding template='ToastGeneric'><text>$safeTitle</text><text>$safeMessage</text>$logoXml</binding></visual><actions><action content='Open chat' activationType='protocol' arguments='$safeLaunch'/></actions><audio silent='true'/></toast>")
    $toast = [Windows.UI.Notifications.ToastNotification]::new($xml)
    if ($tag) { $toast.Tag = $tag; $toast.Group = $toastGroup }
    $notifier = [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($appId)

    # Show() gives no error when Windows blocks the app, so ask first.
    $setting = ''
    try { $setting = [string]$notifier.Setting } catch {}   # empty until the app's first pop-up
    if ($setting -and $setting -ne 'Enabled') {
        Write-Problem "Windows is blocking the pop-ups ($setting). Turn on 'Claude Notify Kit' in Settings > System > Notifications."
    }
    $notifier.Show($toast)
} catch {
    Write-Problem "Could not show the pop-up: $($_.Exception.Message)"
}

# Still sounds when the pop-up was blocked or failed. Quiet when you are already looking, or in Do Not Disturb.
if (-not $isLooking -and (Test-SoundAllowed)) { Invoke-Sound $soundFile }
exit 0
