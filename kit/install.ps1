# Installs (or removes) Claude Code desktop notifications on Windows.
# Install:    powershell -ExecutionPolicy Bypass -File .\install.ps1
# Uninstall:  powershell -ExecutionPolicy Bypass -File .\install.ps1 -Uninstall
param(
    [string]$ClaudeDir = (Join-Path $env:USERPROFILE '.claude'),
    [switch]$Uninstall
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Web.Extensions
$kitDir = $PSScriptRoot
$ClaudeDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ClaudeDir)   # hooks need a full path
$hooksDir = Join-Path $ClaudeDir 'hooks'
$settingsPath = Join-Path $ClaudeDir 'settings.json'
$scriptPath = Join-Path $hooksDir 'notify.ps1'
$powershellExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$kitFiles = @('notify.ps1', 'notify-common.ps1', 'open-chat.ps1', 'icon.png', 'sound-done.wav', 'sound-needs-you.wav')
$appKey = 'HKCU:\Software\Classes\AppUserModelId\ClaudeNotifyKit'
$linkKey = 'HKCU:\Software\Classes\claude-code-notify'

# Left over from versions before 1.0.0
function Remove-OldVersion {
    $oldKey = 'HKCU:\Software\Classes\AppUserModelId\Anthropic.ClaudeCode.Notify'
    if (Test-Path $oldKey) { Remove-Item $oldKey -Recurse -Force -ErrorAction SilentlyContinue }
    $oldLogo = Join-Path $hooksDir 'claude-logo.png'
    if (Test-Path -LiteralPath $oldLogo) { Remove-Item -LiteralPath $oldLogo -Force }
}

$wanted = [ordered]@{
    Stop         = 'Done - Claude finished, your turn'
    Notification = 'Claude needs your input'
    StopFailure  = 'Claude stopped because of an error or usage limit'
}

# ---------- settings.json as text ----------
# Only the "hooks" part is rewritten. Everything else in the file stays exactly as it was, character for character.

$tokenPattern = [regex]'"(?:[^"\\]|\\.)*"|[{}\[\],:]|[^\s{}\[\],:"]+'

function Assert-Json([string]$text) {
    $reader = New-Object System.Web.Script.Serialization.JavaScriptSerializer
    $reader.MaxJsonLength = [int]::MaxValue
    if ($reader.DeserializeObject($text) -isnot [System.Collections.IDictionary]) { throw 'it is not a JSON object' }
}

# Finds the top-level "hooks" value and the places a new one could go.
function Find-Hooks([string]$json) {
    $found = [PSCustomObject]@{ Start = -1; End = -1; FirstBrace = -1; LastValueEnd = -1 }
    $depth = 0; $isKey = $false; $key = ''; $valueStart = -1; $previousEnd = -1
    foreach ($token in $tokenPattern.Matches($json)) {
        $text = $token.Value
        if ($depth -eq 1 -and ($text -eq ',' -or $text -eq '}') -and $valueStart -ge 0) {
            $found.LastValueEnd = $previousEnd
            if ($key -eq '"hooks"') { $found.Start = $valueStart; $found.End = $previousEnd }
            $valueStart = -1
        }
        if ($text -eq '{' -or $text -eq '[') {
            if ($depth -eq 1 -and $valueStart -lt 0 -and -not $isKey) { $valueStart = $token.Index }
            $depth++
            if ($depth -eq 1) { $found.FirstBrace = $token.Index; $isKey = $true }
        } elseif ($text -eq '}' -or $text -eq ']') { $depth-- }
        elseif ($depth -eq 1) {
            if ($text -eq ',') { $isKey = $true }
            elseif ($text -eq ':') { }
            elseif ($isKey) { $key = $text; $isKey = $false }
            elseif ($valueStart -lt 0) { $valueStart = $token.Index }
        }
        $previousEnd = $token.Index + $token.Length
    }
    return $found
}

# PowerShell's own layout is hard to read and writes & as \u0026. This gives the usual two-space layout.
function Format-Json($value, [string]$newLine) {
    $compact = ConvertTo-Json $value -Depth 100 -Compress
    $compact = [regex]::Replace($compact, '(?<!\\)((?:\\\\)*)\\u00(26|27|3c|3e)', {
        param($m) $m.Groups[1].Value + [string][char][Convert]::ToInt32($m.Groups[2].Value, 16) })
    $out = New-Object Text.StringBuilder
    $level = 1; $previous = ''
    foreach ($token in $tokenPattern.Matches($compact)) {
        $text = $token.Value
        $closes = $text -eq '}' -or $text -eq ']'
        if ($closes) { $level-- }
        $isEmpty = $closes -and ($previous -eq '{' -or $previous -eq '[')
        if (-not $isEmpty -and ($closes -or $previous -eq '{' -or $previous -eq '[' -or $previous -eq ',')) {
            [void]$out.Append($newLine).Append('  ' * $level)
        }
        [void]$out.Append($text)
        if ($text -eq ':') { [void]$out.Append(' ') }
        if ($text -eq '{' -or $text -eq '[') { $level++ }
        $previous = $text
    }
    return $out.ToString()
}

function Set-HooksText([string]$json, $hooks) {
    $newLine = if ($json.Contains("`r`n")) { "`r`n" } else { "`n" }
    $value = Format-Json $hooks $newLine
    $place = Find-Hooks $json
    if ($place.Start -ge 0) { return $json.Substring(0, $place.Start) + $value + $json.Substring($place.End) }
    if ($place.LastValueEnd -ge 0) { return $json.Insert($place.LastValueEnd, ",$newLine  `"hooks`": $value") }
    return "{$newLine  `"hooks`": $value$newLine}$newLine"
}

# ---------- Hooks ----------

# Ours means: it runs exactly the notify.ps1 this installer manages. Any other script is left alone, whatever its name.
function Test-IsKitHook($hook) {
    if ($null -eq $hook) { return $false }
    $text = (@([string]$hook.command) + @($hook.args | ForEach-Object { [string]$_ })) -join "`n"
    $text = ($text -replace '\\', '/') -replace '/+', '/'
    $ours = ($scriptPath -replace '\\', '/') -replace '/+', '/'
    $pattern = '(?i)(^|[\s"''])' + [regex]::Escape($ours) + '($|[\s"''])'
    return $text -match $pattern
}

function Get-KitHooks($groups) {
    return , @(@($groups) | Where-Object { $_ } | ForEach-Object { $_.hooks } | Where-Object { Test-IsKitHook $_ })
}

# Takes our hooks out of one event's groups. Other hooks stay, even when they share a group with ours.
function Get-GroupsWithoutKit($groups) {
    $kept = @()
    foreach ($group in @($groups)) {
        if ($null -eq $group) { continue }
        $all = @($group.hooks)
        $others = @($all | Where-Object { -not (Test-IsKitHook $_) })
        if ($others.Count -eq $all.Count) { $kept += $group; continue }
        if ($others.Count -gt 0) { $group.hooks = $others; $kept += $group }
    }
    return , $kept
}

function New-NotifyHook([string]$message) {
    return [PSCustomObject]@{
        type    = 'command'
        command = ($powershellExe -replace '\\', '/')
        args    = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ($scriptPath -replace '\\', '/'), '-Message', $message)
        async   = $true
    }
}

function Test-SameHook($a, $b) {
    foreach ($name in 'type', 'command', 'async') { if ([string]$a.$name -cne [string]$b.$name) { return $false } }
    return (@($a.args) -join "`n") -ceq (@($b.args) -join "`n")
}

# ---------- Read settings.json before touching anything ----------

$rawSettings = '{}'
$settingsExist = Test-Path -LiteralPath $settingsPath
if ($settingsExist) {
    $text = [IO.File]::ReadAllText($settingsPath)
    if ($text.Trim()) { $rawSettings = $text }
}
try {
    Assert-Json $rawSettings
    $place = Find-Hooks $rawSettings
    $hooks = $null
    if ($place.Start -ge 0) { $hooks = $rawSettings.Substring($place.Start, $place.End - $place.Start) | ConvertFrom-Json }
    if ($null -eq $hooks) { $hooks = New-Object PSObject }
} catch {
    throw "Could not read settings.json, nothing changed: $settingsPath ($($_.Exception.Message))"
}

function Save-Hooks {
    $newSettings = Set-HooksText $rawSettings $hooks
    Assert-Json $newSettings   # never write something that cannot be read back
    if ($settingsExist) {
        $backupPath = "$settingsPath.bak-" + (Get-Date -Format 'yyyyMMdd-HHmmss')
        Copy-Item -LiteralPath $settingsPath $backupPath
        Write-Host "Backed up settings.json to $backupPath"
    }
    [IO.File]::WriteAllText($settingsPath, $newSettings, (New-Object Text.UTF8Encoding $false))
}

# ---------- Uninstall ----------

if ($Uninstall) {
    $changed = $false
    foreach ($eventName in @($hooks.PSObject.Properties | ForEach-Object { $_.Name })) {
        if (-not (Get-KitHooks $hooks.$eventName).Count) { continue }
        $changed = $true
        $kept = Get-GroupsWithoutKit $hooks.$eventName
        if ($kept.Count) { $hooks.$eventName = $kept } else { $hooks.PSObject.Properties.Remove($eventName) }
    }
    if ($changed) { Save-Hooks }
    foreach ($file in ($kitFiles + 'notify-native.dll' + 'notify-last-problem.txt')) {
        $path = Join-Path $hooksDir $file
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
    }
    $chatsDir = Join-Path $hooksDir 'notify-chats'
    if (Test-Path -LiteralPath $chatsDir) {
        Get-ChildItem -LiteralPath $chatsDir -Filter '*.json' | Remove-Item -Force
        if (-not (Get-ChildItem -LiteralPath $chatsDir -Force)) { Remove-Item -LiteralPath $chatsDir -Force }
    }
    Remove-OldVersion
    foreach ($key in $appKey, $linkKey) { if (Test-Path $key) { Remove-Item $key -Recurse -Force -ErrorAction SilentlyContinue } }
    Write-Host 'Removed the notifications. All your other hooks and settings were kept.'
    return
}

# ---------- Install ----------

foreach ($file in $kitFiles) {
    if (-not (Test-Path -LiteralPath (Join-Path $kitDir $file))) { throw "Missing $file next to install.ps1" }
}
New-Item -ItemType Directory -Force -Path $hooksDir | Out-Null
foreach ($file in $kitFiles) { Copy-Item -LiteralPath (Join-Path $kitDir $file) $hooksDir -Force }
Write-Host "Copied the scripts, icon and sounds to $hooksDir"

Remove-OldVersion

# Compile the helpers once, so alerts and clicks start faster. They also work without this file.
$nativePath = Join-Path $hooksDir 'notify-native.dll'
try {
    if (Test-Path -LiteralPath $nativePath) { Remove-Item -LiteralPath $nativePath -Force }
    & { . (Join-Path $hooksDir 'notify-common.ps1'); Add-NativeType @{ OutputAssembly = $nativePath } }
} catch { Write-Warning "Could not prepare the fast helpers, so alerts start a little slower: $($_.Exception.Message)" }

# Clicking a pop-up runs open-chat.ps1, without a console window.
New-Item "$linkKey\shell\open\command" -Force | Out-Null
Set-Item $linkKey 'URL:Claude Code notification'
Set-ItemProperty $linkKey 'URL Protocol' ''
Set-Item "$linkKey\shell\open\command" ('"{0}" --headless "{1}" -NoProfile -ExecutionPolicy Bypass -File "{2}" "%1"' -f (Join-Path $env:SystemRoot 'System32\conhost.exe'), $powershellExe, (Join-Path $hooksDir 'open-chat.ps1'))

$changed = $false
foreach ($eventName in $wanted.Keys) {
    $hook = New-NotifyHook $wanted[$eventName]
    $current = Get-KitHooks $hooks.$eventName
    if ($current.Count -eq 1 -and (Test-SameHook $current[0] $hook)) { continue }
    $changed = $true
    $groups = Get-GroupsWithoutKit $hooks.$eventName
    $groups += [PSCustomObject]@{ hooks = @($hook) }
    if ($hooks.PSObject.Properties[$eventName]) { $hooks.$eventName = $groups }   # keeps its place in the file
    else { $hooks | Add-Member -NotePropertyName $eventName -NotePropertyValue $groups }
}
if ($changed) {
    Save-Hooks
    Write-Host "Added the $($wanted.Keys -join ', ') hooks to $settingsPath"
} else {
    Write-Host 'The hooks were already in place, so settings.json was not touched.'
}
if ($rawSettings -match '"disableAllHooks"\s*:\s*true') { Write-Warning '"disableAllHooks" is on in settings.json, so Claude Code will not send any alerts.' }

# Test pop-up (also registers the name and icon with Windows)
'{"hook_event_name":"Stop","message":"Claude Code notifications are set up"}' |
    & $powershellExe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -Message 'Test'
Write-Host ''
Write-Host 'Done. You should have seen a "Claude Code" pop-up and heard a chime.'
Write-Host 'If later alerts do not appear, restart VS Code so the hooks are loaded.'
