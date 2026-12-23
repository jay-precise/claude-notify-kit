# Shared by notify.ps1 (shows the pop-up) and open-chat.ps1 (handles the click). Not run on its own.

$chatsDir = Join-Path $PSScriptRoot 'notify-chats'                      # one small file per chat: where it runs
$ideDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'ide'            # Claude Code's list of open VS Code windows
$sessionPattern = '^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$'

# Records only the latest problem, so the file never grows.
function Write-Problem([string]$text) {
    try {
        $line = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + "  $text"
        Set-Content -Path (Join-Path $PSScriptRoot 'notify-last-problem.txt') -Value $line -Encoding UTF8 -ErrorAction Stop
    } catch {}
}

$nativeFile = Join-Path $PSScriptRoot 'notify-native.dll'
$nativeCode = @'
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int max);
[DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
[DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
[DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
[DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
[DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
[DllImport("user32.dll")] static extern void keybd_event(byte key, byte scan, uint flags, UIntPtr extra);
[DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr h, uint flags);
delegate bool EnumCallback(IntPtr h, IntPtr l);
[DllImport("user32.dll")] static extern bool EnumWindows(EnumCallback c, IntPtr l);
[StructLayout(LayoutKind.Sequential)] struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }
[DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LASTINPUTINFO i);
[DllImport("kernel32.dll")] static extern uint GetTickCount();
[DllImport("kernel32.dll")] static extern bool FreeConsole();
[DllImport("kernel32.dll")] static extern bool AttachConsole(uint pid);
[DllImport("kernel32.dll")] static extern IntPtr GetConsoleWindow();
[DllImport("shell32.dll")] public static extern int SHQueryUserNotificationState(out int state);
[DllImport("ntdll.dll")] public static extern int NtQueryWnfStateData(ref ulong name, IntPtr type, IntPtr scope, out uint stamp, out uint data, ref uint size);
[StructLayout(LayoutKind.Sequential)] struct BASICINFO { public IntPtr a, b, c, d, e, parent; }
[DllImport("ntdll.dll")] static extern int NtQueryInformationProcess(IntPtr p, int cls, ref BASICINFO info, int size, out int got);

public static uint IdleSeconds() {
    var i = new LASTINPUTINFO(); i.cbSize = (uint)Marshal.SizeOf(i);
    if (!GetLastInputInfo(ref i)) return uint.MaxValue;
    return unchecked(GetTickCount() - i.dwTime) / 1000;
}
public static string Title(IntPtr h) { var s = new StringBuilder(1024); GetWindowText(h, s, 1024); return s.ToString(); }
public static uint OwnerPid(IntPtr h) { uint p; GetWindowThreadProcessId(h, out p); return p; }   // 0 = window is gone
public static List<IntPtr> VisibleWindows() {
    var all = new List<IntPtr>();
    EnumWindows((h, l) => { if (IsWindowVisible(h)) all.Add(h); return true; }, IntPtr.Zero);
    return all;
}
// The terminal window that hosts the program that started us. Zero when there is none.
public static IntPtr ParentTerminalWindow() {
    var info = new BASICINFO(); int got;
    if (NtQueryInformationProcess(System.Diagnostics.Process.GetCurrentProcess().Handle, 0, ref info, Marshal.SizeOf(info), out got) != 0) return IntPtr.Zero;
    FreeConsole();
    if (!AttachConsole((uint)info.parent.ToInt64())) return IntPtr.Zero;
    IntPtr h = GetConsoleWindow();
    if (h != IntPtr.Zero) h = GetAncestor(h, 3);   // Windows Terminal owns a hidden console window; go up to the real one
    FreeConsole();
    return h != IntPtr.Zero && IsWindowVisible(h) ? h : IntPtr.Zero;
}
public static bool BringToFront(IntPtr h) {
    if (IsIconic(h)) ShowWindow(h, 9);
    if (GetForegroundWindow() == h) return true;
    SetForegroundWindow(h);
    if (WaitForFront(h)) return true;
    // Windows only lets the program you last typed in switch windows. An unassigned key press satisfies that rule.
    keybd_event(0xE8, 0, 0, UIntPtr.Zero); keybd_event(0xE8, 0, 2, UIntPtr.Zero);
    SetForegroundWindow(h);
    return WaitForFront(h);
}
static bool WaitForFront(IntPtr h) {
    for (int i = 0; i < 15; i++) {
        if (GetForegroundWindow() == h) return true;
        System.Threading.Thread.Sleep(10);
    }
    return false;
}
'@

function Add-NativeType([hashtable]$extra) {
    Add-Type -Namespace ClaudeNotify -Name Native -UsingNamespace System.Text, System.Collections.Generic -MemberDefinition $nativeCode @extra
}

# install.ps1 compiles the helpers once, which saves time on every alert and click. Without that file they are compiled now.
function Initialize-Native {
    try {
        [void][Reflection.Assembly]::Load([IO.File]::ReadAllBytes($nativeFile))   # from memory, so the file is never locked
        [void][ClaudeNotify.Native]
    } catch { Add-NativeType @{} }
}

# VS Code titles look like "file - folder - Visual Studio Code". The chat's folder may sit below the opened folder.
function Test-TitleShowsFolder([string]$windowTitle, [string]$folder) {
    if (-not $windowTitle -or -not $folder) { return $false }
    $names = @($folder -split '[\\/]' | Where-Object { $_ -and $_ -notmatch '^[A-Za-z]:$' })
    foreach ($part in ($windowTitle -split ' - ')) {
        $part = ($part -replace '^\W*\u25CF\s*', '' -replace '\s*\((Workspace|Administrator)\)$', '' -replace '\s*\[Administrator\]$', '').Trim()
        if ($part -and $names -contains $part) { return $true }
    }
    return $false
}

# One entry per open VS Code window that runs Claude Code; each entry lists that window's folders.
function Get-OpenWindowFolders([string]$dir) {
    if ($script:openWindows) { return , $script:openWindows }   # read once per run
    $windows = @()
    foreach ($file in @(Get-ChildItem -LiteralPath $dir -Filter '*.lock' -ErrorAction SilentlyContinue)) {
        try {
            $lock = Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
            $windows += [PSCustomObject]@{ Folders = @($lock.workspaceFolders | Where-Object { $_ }) }
        } catch {}
    }
    $script:openWindows = $windows
    return , $windows
}

# A VS Code window without a folder has no folder name in its title, and its chats run in your user folder.
function Test-TitleIsNoFolderWindow([string]$windowTitle, [string]$folder, [string]$dir) {
    if (([string]$folder).TrimEnd('\', '/') -ne $env:USERPROFILE) { return $false }
    $parts = @($windowTitle -split ' - ')
    if ($parts.Count -gt 2) { return $false }
    $noFolderWindowOpen = $false
    foreach ($window in (Get-OpenWindowFolders $dir)) {
        if (-not $window.Folders.Count) { $noFolderWindowOpen = $true }
        foreach ($open in $window.Folders) { if ((Split-Path -Leaf $open) -eq $parts[0].Trim()) { return $false } }
    }
    return $noFolderWindowOpen
}

function Test-IsVSCodeWindow([IntPtr]$window) {
    try {
        $name = (Get-Process -Id ([ClaudeNotify.Native]::OwnerPid($window)) -ErrorAction Stop).ProcessName
        return $name -match '^Code( - Insiders)?$'
    } catch { return $false }
}

function Get-VSCodeWindows {
    $ids = @(Get-Process -Name 'Code', 'Code - Insiders' -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
    return , @([ClaudeNotify.Native]::VisibleWindows() | Where-Object { $ids -contains [ClaudeNotify.Native]::OwnerPid($_) })
}

function Test-WindowShowsChatFolder([string]$windowTitle, [string]$folder) {
    return (Test-TitleShowsFolder $windowTitle $folder) -or (Test-TitleIsNoFolderWindow $windowTitle $folder $ideDir)
}
