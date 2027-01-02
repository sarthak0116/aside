# Opens the built app on a real Windows desktop, asks a question and saves pictures of the box.
# It puts a fake claude in the install folder, so do not run it on a PC that has Claude Code.
param(
    [Parameter(Mandatory)] [string] $App,
    [Parameter(Mandatory)] [string] $FakeClaude,
    [Parameter(Mandatory)] [string] $Pictures
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing, UIAutomationClient, UIAutomationTypes
Add-Type -Namespace Smoke -Name Win -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowW(string type, string title);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr window);
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr window, out Rect rect);
[DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
[DllImport("user32.dll")] public static extern void mouse_event(uint flags, int x, int y, uint data, UIntPtr extra);
[DllImport("user32.dll")] public static extern void keybd_event(byte key, byte scan, uint flags, UIntPtr extra);
public struct Rect { public int Left, Top, Right, Bottom; }
'@

function Save-Picture([string] $name) {
    $screen = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bitmap = New-Object System.Drawing.Bitmap $screen.Width, $screen.Height
    [System.Drawing.Graphics]::FromImage($bitmap).CopyFromScreen($screen.Location, [System.Drawing.Point]::Empty, $screen.Size)
    $bitmap.Save((Join-Path $Pictures "$name.png"))
}

function Wait-Box([bool] $visible, [string] $after) {
    foreach ($try in 1..100) {
        if ($process.HasExited) {
            Get-Content $errors | Write-Host
            throw "Aside quit with code $($process.ExitCode) $after."
        }
        $window = [Smoke.Win]::FindWindowW([NullString]::Value, 'Aside')
        if ([Smoke.Win]::IsWindowVisible($window) -eq $visible) {
            Start-Sleep -Seconds 2
            return $window
        }
        Start-Sleep -Milliseconds 200
    }
    Save-Picture 'failed'
    throw "The box should be $(if ($visible) { 'open' } else { 'hidden' }) $after."
}

function Get-Height($window) {
    $rect = New-Object Smoke.Win+Rect
    [void][Smoke.Win]::GetWindowRect($window, [ref] $rect)
    Write-Host "Box: $($rect.Left), $($rect.Top) to $($rect.Right), $($rect.Bottom)"
    $rect.Bottom - $rect.Top
}

# Windows gives the keyboard to an app only when the user opens it, and here a script did.
function Click-Box($window) {
    $rect = New-Object Smoke.Win+Rect
    [void][Smoke.Win]::GetWindowRect($window, [ref] $rect)
    [void][Smoke.Win]::SetCursorPos($rect.Left + 60, $rect.Bottom - 40)
    foreach ($flag in 2, 4) { [Smoke.Win]::mouse_event($flag, 0, 0, 0, [UIntPtr]::Zero) }
    Start-Sleep -Milliseconds 500
}

function Move-Mouse([int] $x, [int] $y) {
    [void][Smoke.Win]::SetCursorPos($x - 1, $y)
    [Smoke.Win]::mouse_event(1, 1, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 300
}

# What a screen reader finds in the box.
function Wait-Text($window, [string] $text) {
    foreach ($try in 1..50) {
        $elements = [System.Windows.Automation.AutomationElement]::FromHandle($window).FindAll(
            [System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
        $names = $elements | ForEach-Object { $_.Current.Name }
        if ($names -like "*$text*") { return }
        Start-Sleep -Milliseconds 200
    }
    Save-Picture 'failed'
    throw "The box does not show '$text', only: $($names -join ' | ')"
}

$folder = Join-Path $env:USERPROFILE '.local\bin'
if (Test-Path (Join-Path $folder 'claude.exe')) { throw 'This PC has a claude already.' }
New-Item -ItemType Directory -Force $folder, $Pictures | Out-Null
Copy-Item (Join-Path $FakeClaude '*') $folder -Recurse

(New-Object -ComObject Shell.Application).MinimizeAll()
$errors = Join-Path $Pictures 'errors.txt'
$process = Start-Process $App -PassThru -RedirectStandardError $errors
try {
    $window = Wait-Box $true 'after the start'
    $empty = Get-Height $window
    Save-Picture '1-new'
    Click-Box $window

    [System.Windows.Forms.SendKeys]::SendWait('how do I reverse a string?{ENTER}')
    Start-Sleep -Seconds 3
    Save-Picture '2-answer'
    if ((Get-Height $window) -le $empty + 100) { throw 'The box did not grow with the answer.' }

    [System.Windows.Forms.SendKeys]::SendWait('offline{ENTER}')
    Start-Sleep -Seconds 2
    Save-Picture '3-problem'

    [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
    [void](Wait-Box $false 'after Esc')

    # Alt+Shift+Space
    foreach ($key in 0x12, 0x10, 0x20) { [Smoke.Win]::keybd_event($key, 0, 0, [UIntPtr]::Zero) }
    foreach ($key in 0x20, 0x10, 0x12) { [Smoke.Win]::keybd_event($key, 0, 2, [UIntPtr]::Zero) }
    [void](Wait-Box $true 'after the shortcut')

    [System.Windows.Forms.SendKeys]::SendWait('^n')
    Start-Sleep -Seconds 1
    if ((Get-Height $window) -ne $empty) { throw 'New chat did not clear the box.' }

    $notes = Join-Path $env:TEMP 'notes.txt'
    Set-Content $notes 'Some notes'
    $files = New-Object System.Collections.Specialized.StringCollection
    [void]$files.Add($notes)
    [System.Windows.Forms.Clipboard]::SetFileDropList($files)
    [System.Windows.Forms.SendKeys]::SendWait('^v')
    Wait-Text $window 'Attached file: notes.txt'
    [System.Windows.Forms.Clipboard]::SetImage([System.Drawing.Image]::FromFile((Join-Path $Pictures '1-new.png')))
    [System.Windows.Forms.SendKeys]::SendWait('^v')
    Wait-Text $window 'Attached file: Image'
    [System.Windows.Forms.SendKeys]::SendWait('^+s')
    [void](Wait-Box $false 'for the screenshot')
    Move-Mouse 300 200
    [Smoke.Win]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero)
    Move-Mouse 400 300
    Move-Mouse 700 400
    Save-Picture '4-screenshot'
    [Smoke.Win]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)
    [void](Wait-Box $true 'after the screenshot')
    Save-Picture '5-files'
    [System.Windows.Forms.SendKeys]::SendWait('which files{ENTER}')
    Wait-Text $window 'document notes.txt text/plain, image  image/png, image  image/png'
    Save-Picture '6-files-sent'

    [System.Windows.Forms.SendKeys]::SendWait('^+s')
    [void](Wait-Box $false 'for the screenshot')
    [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
    [void](Wait-Box $true 'after Esc in the screenshot')
    [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
    [void](Wait-Box $false 'after Esc')

    Start-Process $App -Wait
    [void](Wait-Box $true 'after opening Aside again')
    Save-Picture '7-opened-again'
}
finally {
    Stop-Process $process -Force -ErrorAction SilentlyContinue
}
