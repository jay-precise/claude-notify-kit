# Runs all tests. Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tests\run.ps1
# Nothing outside a temporary folder is changed: the installer is tested on copies that use their own registry names.
param([string]$KitDir = (Join-Path (Split-Path -Parent $PSScriptRoot) 'kit'))

$ErrorActionPreference = 'Stop'
$powershellExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$work = Join-Path ([IO.Path]::GetTempPath()) ('notify kit ' + [Guid]::NewGuid().ToString('N').Substring(0, 8))   # with spaces on purpose
$utf8 = New-Object Text.UTF8Encoding $false
$script:passed = 0
$script:failed = 0

function Assert-That([string]$name, [bool]$ok, $details = '') {
    if ($ok) { $script:passed++; return }
    $script:failed++
    Write-Host "FAIL  $name  $details" -ForegroundColor Red
}
function Assert-Equal([string]$name, $actual, $expected) {
    Assert-That $name ([string]$actual -ceq [string]$expected) "got [$actual], expected [$expected]"
}
function Write-Text([string]$path, [string]$text) { [IO.File]::WriteAllText($path, $text, $utf8) }

# Starts a script the way Claude Code does: UTF-8 on standard input.
function Invoke-Script([string]$file, [string[]]$arguments, [string]$stdin, [hashtable]$environment = @{}) {
    $info = New-Object Diagnostics.ProcessStartInfo $powershellExe
    $quoted = $arguments | ForEach-Object { '"' + $_ + '"' }
    $info.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + $file + '" ' + ($quoted -join ' ')
    $info.UseShellExecute = $false; $info.CreateNoWindow = $true
    $info.RedirectStandardInput = $true; $info.RedirectStandardOutput = $true; $info.RedirectStandardError = $true
    foreach ($name in 'CLAUDE_PROJECT_DIR', 'CLAUDE_CODE_ENTRYPOINT', 'TERM_PROGRAM') { $info.EnvironmentVariables.Remove($name) }
    foreach ($name in $environment.Keys) { $info.EnvironmentVariables[$name] = $environment[$name] }
    $process = [Diagnostics.Process]::Start($info)
    $errorText = $process.StandardError.ReadToEndAsync()
    $bytes = $utf8.GetBytes($stdin)
    $process.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
    $process.StandardInput.Close()
    $output = $process.StandardOutput.ReadToEnd()
    $process.WaitForExit()
    return [PSCustomObject]@{ Code = $process.ExitCode; Output = $output.Trim(); Errors = $errorText.Result.Trim() }
}

New-Item -ItemType Directory -Force $work | Out-Null
try {
    # ---------- Files ----------
    foreach ($file in Get-ChildItem $KitDir -Filter '*.ps1') {
        $problems = $null
        $text = [IO.File]::ReadAllText($file.FullName)
        [void][Management.Automation.Language.Parser]::ParseInput($text, [ref]$null, [ref]$problems)
        Assert-That "$($file.Name) has valid syntax" (-not $problems.Count) ($problems -join '; ')
        # Windows PowerShell reads files without a byte order mark as ANSI, so other characters would break.
        Assert-That "$($file.Name) is plain ASCII" ($text -notmatch '[^\x00-\x7F]')
    }
    foreach ($name in 'sound-done.wav', 'sound-needs-you.wav') {
        $loaded = $false
        try { (New-Object System.Media.SoundPlayer (Join-Path $KitDir $name)).Load(); $loaded = $true } catch { Write-Host $_ }
        Assert-That "$name can be played" $loaded
    }

    # ---------- Functions of notify.ps1 ----------
    . (Join-Path $KitDir 'notify-common.ps1')
    $tree = [Management.Automation.Language.Parser]::ParseFile((Join-Path $KitDir 'notify.ps1'), [ref]$null, [ref]$null)
    foreach ($function in $tree.FindAll({ $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
        . ([scriptblock]::Create($function.Extent.Text))
    }
    Initialize-Native
    Assert-That 'Windows helpers compile and run' ([ClaudeNotify.Native]::IdleSeconds() -ge 0)

    $escape = [string][char]27
    $party = [char]::ConvertFromUtf32(0x1F389)
    Assert-Equal 'colour codes are removed' (ConvertTo-ToastText "red ${escape}[31mtext${escape}[0m$([char]7) ok") 'red text ok'
    Assert-Equal 'XML characters are escaped' (ConvertTo-ToastText 'a && b < "c"') 'a &amp;&amp; b &lt; &quot;c&quot;'
    Assert-Equal 'an emoji is never cut in half' (ConvertTo-ToastText (('x' * 299) + ($party * 3))) (('x' * 299) + '...')

    Assert-Equal 'summary: Markdown is removed' (Get-ReplySummary "## Summary`n`nThe **login** fix is in [auth.js](src/auth.js) and ``npm test`` passes.") 'The login fix is in auth.js and npm test passes.'
    Assert-Equal 'summary: code and tables are skipped' (Get-ReplySummary "``````js`nx=1`n```````n| a | b |`n---`n- First point") 'First point'
    Assert-Equal 'summary: a heading is better than nothing' (Get-ReplySummary '# All good') 'All good'
    Assert-Equal 'summary: names keep underscores and stars' (Get-ReplySummary 'Renamed my_var_name to x * y') 'Renamed my_var_name to x * y'

    $running = [PSCustomObject]@{ status = 'running' }
    Assert-Equal 'done, no text' (Get-StopMessage ([PSCustomObject]@{}) 'default') 'default'
    Assert-Equal 'done, one background task' (Get-StopMessage ([PSCustomObject]@{ last_assistant_message = 'Started.'; background_tasks = @($running) }) '') 'Replied, 1 background task still running - Started.'
    Assert-Equal 'done, two background tasks' (Get-StopMessage ([PSCustomObject]@{ background_tasks = @($running, $running) }) '') 'Replied, 2 background tasks still running'
    Assert-Equal 'done, background task finished' (Get-StopMessage ([PSCustomObject]@{ last_assistant_message = 'ok'; background_tasks = @([PSCustomObject]@{ status = 'completed' }) }) '') 'Done - ok'

    $permission = 'Claude needs your permission to use '
    Assert-Equal 'a question' (Get-NoticeMessage ($permission + 'AskUserQuestion')) 'Claude has a question for you'
    Assert-Equal 'a plan' (Get-NoticeMessage ($permission + 'ExitPlanMode')) 'Claude has a plan ready for you to review'
    Assert-Equal 'an MCP tool' (Get-NoticeMessage ($permission + 'mcp__my_server__do_it')) ($permission + 'do_it (my server)')
    Assert-Equal 'any other tool' (Get-NoticeMessage ($permission + 'Bash')) ($permission + 'Bash')

    # ---------- Is the user already looking? ----------
    $code = ' - Visual Studio Code'
    $dot = [string][char]0x25CF
    Assert-That 'title: folder open' (Test-TitleShowsFolder "$dot a.js - My App$code" 'C:\work\My App')
    Assert-That 'title: chat in a subfolder' (Test-TitleShowsFolder "a.js - My App$code" 'C:\work\My App\src')
    Assert-That 'title: other folder' (-not (Test-TitleShowsFolder "a.js - Other$code" 'C:\work\My App'))
    Assert-That 'title: similar name' (-not (Test-TitleShowsFolder "a.js - My App 2$code" 'C:\work\My App'))

    $ideDir = Join-Path $work 'ide'
    New-Item -ItemType Directory $ideDir | Out-Null
    Write-Text "$ideDir\1.lock" '{"workspaceFolders":[]}'
    Write-Text "$ideDir\2.lock" '{"workspaceFolders":["c:\\w\\Shop"]}'
    Assert-That 'no-folder window: its chat' (Test-WindowShowsChatFolder "My chat$code" $env:USERPROFILE)
    Assert-That 'no-folder window: a project window is not it' (-not (Test-WindowShowsChatFolder "Shop$code" $env:USERPROFILE))
    Assert-That 'no-folder window: a project chat is not in it' (-not (Test-WindowShowsChatFolder "My chat$code" 'C:\w\Shop'))

    $ActiveSeconds = 60
    $front = [PSCustomObject]@{ Handle = [IntPtr]5; Title = "a.js - Shop$code"; IsVSCode = $true; IdleSeconds = 5 }
    function Get-FrontWindow { return $front }
    $chat = [PSCustomObject]@{ cwd = 'C:\w\Shop'; kind = 'vscode'; window = 0 }
    Assert-That 'looking: window in front and in use' (Test-UserIsLooking $chat)
    $front.IdleSeconds = 90
    Assert-That 'looking: not after 60 idle seconds' (-not (Test-UserIsLooking $chat))
    $front.IdleSeconds = 5; $front.IsVSCode = $false
    Assert-That 'looking: not when another program has that title' (-not (Test-UserIsLooking $chat))
    $chat.kind = 'terminal'; $chat.window = 5
    Assert-That 'looking: the chat''s terminal' (Test-UserIsLooking $chat)
    $chat.window = 6
    Assert-That 'looking: another terminal' (-not (Test-UserIsLooking $chat))

    # ---------- Hook input ----------
    # The part that shows the pop-up is replaced by one that prints what would be shown.
    $inputDir = Join-Path $work 'input\hooks'
    New-Item -ItemType Directory $inputDir | Out-Null
    Copy-Item (Join-Path $KitDir 'notify-common.ps1') $inputDir
    $source = [IO.File]::ReadAllText((Join-Path $KitDir 'notify.ps1'))
    $marker = '# ---------- Build and show the pop-up ----------'
    Assert-That 'notify.ps1 has the marker the tests need' $source.Contains($marker)
    $source = $source.Substring(0, $source.IndexOf($marker)) + '
        $shown = @{ message = $Message; project = $project; cwd = $cwd; sound = $soundFile } | ConvertTo-Json -Compress
        [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($shown))'
    Write-Text "$inputDir\notify.ps1" $source
    function Get-Shown($hookInput, [hashtable]$environment = @{}) {
        $result = Invoke-Script "$inputDir\notify.ps1" @('-Message', 'default') ($hookInput | ConvertTo-Json -Compress) $environment
        if ($result.Errors) { Write-Host $result.Errors }
        if (-not $result.Output) { return $null }
        return [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($result.Output)) | ConvertFrom-Json
    }
    $gujarati = -join [char[]](0x0A97, 0x0AC1, 0x0A9C, 0x0AB0, 0x0ABE, 0x0AA4, 0x0AC0)
    $shown = Get-Shown @{ hook_event_name = 'Notification'; notification_type = 'permission_prompt'; cwd = "C:\w\$gujarati"; message = "caf$([char]0xE9) $party" }
    Assert-Equal 'input: non-English folder' $shown.project $gujarati
    Assert-Equal 'input: non-English message' $shown.message "caf$([char]0xE9) $party"
    Assert-Equal 'input: Claude needs you' $shown.sound 'sound-needs-you.wav'
    $shown = Get-Shown @{ hook_event_name = 'Stop'; cwd = 'C:\elsewhere\tmp' } @{ CLAUDE_PROJECT_DIR = 'C:\work\Shop' }
    Assert-Equal 'input: the chat keeps the folder it started in' $shown.cwd 'C:\work\Shop'
    Assert-Equal 'input: title after Claude changed folder' $shown.project 'Shop'
    Assert-Equal 'input: done' $shown.sound 'sound-done.wav'
    $shown = Get-Shown @{ hook_event_name = 'Stop'; cwd = 'C:\elsewhere\Shop' } @{ CLAUDE_PROJECT_DIR = $env:USERPROFILE }
    Assert-Equal 'input: title of a chat without a folder' $shown.project 'Shop'
    $shown = Get-Shown @{ hook_event_name = 'StopFailure'; error = 'rate_limit'; last_assistant_message = 'You hit your limit' }
    Assert-Equal 'input: usage limit' $shown.message 'Stopped - You hit your limit'
    Assert-Equal 'input: usage limit needs you' $shown.sound 'sound-needs-you.wav'
    Assert-Equal 'input: error without a text' (Get-Shown @{ hook_event_name = 'StopFailure'; error = 'server_error' }).message 'Stopped - server_error'
    foreach ($type in 'idle_prompt', 'auth_success') {
        Assert-That "input: $type is ignored" ($null -eq (Get-Shown @{ hook_event_name = 'Notification'; notification_type = $type; message = 'x' }))
    }

    # ---------- Links ----------
    foreach ($link in 'claude-code-notify:../../x', 'claude-code-notify:', 'claude-code-notify:00000000-0000-4000-8000-0000000000ff') {
        Assert-Equal "bad link is refused: $link" (Invoke-Script (Join-Path $KitDir 'open-chat.ps1') @($link) '').Code 1
    }

    # ---------- Installer ----------
    $claudeReview = '{"type":"command","command":"node","args":["C:/tools/review.js"],"timeout":60}'
    $cases = [ordered]@{
        'typical'        = "{`n  `"model`": `"opus`",`n  `"hooks`": {`n    `"Stop`": [ { `"hooks`": [ $claudeReview ] } ],`n    `"PreToolUse`": [ { `"matcher`": `"Bash`", `"hooks`": [ $claudeReview ] } ]`n  },`n  `"last`": true`n}`n"
        'shared group'   = '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"powershell -File \"@ME@\" -Message old"},{"type":"command","command":"node backup.js"}]},{"hooks":[{"type":"command","command":"powershell -File D:/w/slack-notify.ps1"}]}]}}'
        'case keys'      = '{"env":{"path":"a","PATH":"b"},"model":"x"}'
        'special text'   = '{"hooks":{"Stop":[],"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"a && b > c ''q'' \\u0026 \"d\""}]}]},"last":true}'
        'windows lines'  = "{`r`n  `"a`": `"x, \`"hooks\`": {}`",`r`n  `"z`": [1.10, 12345678901234567890]`r`n}`r`n"
        'hooks null'     = '{"hooks":null,"a":1}'
        'empty object'   = '{}'
        'empty file'     = ''
        'no file'        = $null
    }
    $number = 0
    function New-TestKit([string]$id) {
        $dir = Join-Path $work "kit $id"
        Copy-Item $KitDir $dir -Recurse
        $text = [IO.File]::ReadAllText("$dir\install.ps1").Replace("AppUserModelId\ClaudeNotifyKit'", "AppUserModelId\ClaudeNotifyKitTest$id'")
        $text = $text.Replace("Classes\claude-code-notify'", "Classes\claude-code-notify-test$id'").Replace('Anthropic.ClaudeCode.Notify', "ClaudeNotifyKitTestOld$id")
        Write-Text "$dir\install.ps1" $text
        Write-Text "$dir\notify.ps1" 'exit 0'   # no pop-ups or sounds during tests
        return $dir
    }
    # Every hook command that is not ours, in a form that can be compared
    function Get-OtherHooks([string]$json, [string]$ours) {
        $place = [regex]::Match($json, '"hooks"\s*:\s*(\{[\s\S]*\})')
        if (-not $place.Success) { return '' }
        $reader = New-Object System.Web.Script.Serialization.JavaScriptSerializer
        $hooks = $reader.DeserializeObject($json)['hooks']
        $all = foreach ($eventName in ($hooks.Keys | Sort-Object)) { foreach ($group in $hooks[$eventName]) { foreach ($hook in $group['hooks']) {
            $line = "$eventName|$($group['matcher'])|$($hook['command'])|$($hook['args'] -join ' ')|$($hook['timeout'])"
            if (-not $line.Replace('\', '/').Contains($ours)) { $line }
        } } }
        return ($all -join "`n")
    }
    Add-Type -AssemblyName System.Web.Extensions
    foreach ($name in $cases.Keys) {
        $number++
        $kit = New-TestKit $number
        $claude = Join-Path $work "claude $number"
        New-Item -ItemType Directory $claude | Out-Null
        $settings = "$claude\settings.json"
        $ours = ($claude -replace '\\', '/') + '/hooks/notify.ps1'
        $before = $cases[$name]
        if ($null -ne $before) { $before = $before.Replace('@ME@', $ours); Write-Text $settings $before }
        $othersBefore = if ($before) { Get-OtherHooks $before $ours } else { '' }

        $result = Invoke-Script "$kit\install.ps1" @('-ClaudeDir', $claude) ''
        Assert-That "install ($name): succeeds" ($result.Code -eq 0 -and -not $result.Errors) $result.Errors
        $after = [IO.File]::ReadAllText($settings)
        Assert-Equal "install ($name): three hooks" ([regex]::Matches($after, [regex]::Escape($ours)).Count) 3
        Assert-Equal "install ($name): other hooks are kept" (Get-OtherHooks $after $ours) $othersBefore
        if ($name -eq 'typical') {
            Assert-Equal 'install: text before the hooks is untouched' $after.Substring(0, $after.IndexOf('"hooks"')) $before.Substring(0, $before.IndexOf('"hooks"'))
            Assert-That 'install: text after the hooks is untouched' $after.EndsWith("},`n  `"last`": true`n}`n")
        }
        if ($name -eq 'windows lines') { Assert-That 'install: line endings are kept' ($after.Replace("`r`n", '') -notmatch '\n') }

        $backups = @(Get-ChildItem $claude -Filter '*.bak-*').Count
        $result = Invoke-Script "$kit\install.ps1" @('-ClaudeDir', $claude) ''
        Assert-That "reinstall ($name): changes nothing" ($result.Code -eq 0 -and [IO.File]::ReadAllText($settings) -ceq $after -and @(Get-ChildItem $claude -Filter '*.bak-*').Count -eq $backups) $result.Errors

        $result = Invoke-Script "$kit\install.ps1" @('-ClaudeDir', $claude, '-Uninstall') ''
        $end = [IO.File]::ReadAllText($settings)
        Assert-That "uninstall ($name): only the kit is gone" ($result.Code -eq 0 -and -not $end.Contains($ours) -and (Get-OtherHooks $end $ours) -ceq $othersBefore) $result.Errors
        Assert-Equal "uninstall ($name): no files left" @(Get-ChildItem "$claude\hooks" -Force).Count 0
        Assert-That "uninstall ($name): no registry entries left" (-not (Test-Path "HKCU:\Software\Classes\claude-code-notify-test$number"))
    }

    foreach ($broken in '{"a":1,', '[]') {
        $number++
        $kit = New-TestKit $number
        $claude = Join-Path $work "claude $number"
        New-Item -ItemType Directory $claude | Out-Null
        Write-Text "$claude\settings.json" $broken
        $result = Invoke-Script "$kit\install.ps1" @('-ClaudeDir', $claude) ''
        Assert-That "install (broken settings $broken): refuses and changes nothing" ($result.Code -ne 0 -and [IO.File]::ReadAllText("$claude\settings.json") -ceq $broken -and -not (Test-Path "$claude\hooks"))
    }
} finally {
    Get-ChildItem 'HKCU:\Software\Classes' | Where-Object { $_.PSChildName -like 'claude-code-notify-test*' } | Remove-Item -Recurse -Force
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "$script:passed passed, $script:failed failed"
if ($script:failed) { exit 1 }
