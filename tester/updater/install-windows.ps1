# Nameplates on Hover - tester updater setup (Windows).
# Run it through "Install on Windows.cmd" (or "Uninstall on Windows.cmd" with -Uninstall).
# Installs the updater for your Windows user only: no administrator rights needed.
param([switch]$Uninstall)

$ErrorActionPreference = 'Stop'
$kit = Split-Path -Parent $MyInvocation.MyCommand.Path
$dest = Join-Path $env:LOCALAPPDATA 'NOH-Updater'
$taskName = 'NOH Updater'

Write-Host ''
Write-Host 'Nameplates on Hover - tester updater'
Write-Host '------------------------------------'

if ($Uninstall) {
    Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue
    if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
    Write-Host 'The updater is removed. The add-on itself is still in your AddOns folder:'
    Write-Host 'delete the NameplatesOnHover folder there if you want it gone too.'
    return
}

function Read-Config([string]$file) {
    $config = [ordered]@{}
    if (Test-Path $file) {
        foreach ($line in Get-Content $file) {
            if ($line -match '^\s*([A-Za-z]+)\s*=\s*(.*?)\s*$') { $config[$matches[1]] = $matches[2] }
        }
    }
    $config
}

$config = Read-Config (Join-Path $kit 'config.txt')
if (-not $config['key'] -or -not $config['url']) { throw 'config.txt in this kit is missing its url or key.' }

# Find the game's AddOns folder: the one from an earlier install, else the usual places, else ask.
$previous = Read-Config (Join-Path $dest 'config.txt')
$candidates = @()
if ($previous['addons']) { $candidates += $previous['addons'] }
foreach ($drive in 'C:', 'D:', 'E:') {
    foreach ($base in '\World of Warcraft', '\Program Files (x86)\World of Warcraft', '\Program Files\World of Warcraft', '\Games\World of Warcraft') {
        $candidates += "$drive$base\_forever_\Interface\AddOns"
    }
}
$addons = $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($addons) {
    Write-Host "Found your AddOns folder: $addons"
    $answer = Read-Host 'Press Enter to use it, or paste the path to a different AddOns folder'
    if ($answer) { $addons = $answer.Trim('"', ' ') }
}
while (-not $addons -or -not (Test-Path $addons)) {
    if ($addons) { Write-Host "Can't find $addons" }
    $addons = (Read-Host 'Paste the path to your World of Warcraft\_forever_\Interface\AddOns folder').Trim('"', ' ')
}

# The updater and its settings, in your user's local app data.
New-Item -ItemType Directory -Force -Path $dest | Out-Null
Copy-Item (Join-Path $kit 'noh-updater.ps1') $dest -Force
$config['addons'] = $addons
$lines = @('# NOH tester updater settings. The key is yours alone: please do not share it.')
foreach ($name in $config.Keys) { $lines += "$name=$($config[$name])" }
Set-Content -Path (Join-Path $dest 'config.txt') -Value $lines -Encoding ASCII
Get-ChildItem $dest | Unblock-File

# Every hour, starting now, and at the next chance after the computer was off or asleep. Run
# through a headless console so no window flashes up over the game.
$powershell = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
$conhost = Join-Path $env:WINDIR 'System32\conhost.exe'
$script = Join-Path $dest 'noh-updater.ps1'
$action = New-ScheduledTaskAction -Execute $conhost `
    -Argument "--headless `"$powershell`" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$script`" -Quiet"
$hourly = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(5) -RepetitionInterval (New-TimeSpan -Hours 1)
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit (New-TimeSpan -Minutes 10) -MultipleInstances IgnoreNew
$principal = New-ScheduledTaskPrincipal -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) `
    -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $hourly -Settings $settings `
    -Principal $principal -Description 'Keeps the Nameplates on Hover tester build up to date.' -Force | Out-Null
Write-Host 'Installed. It checks for a new build every hour.'
Write-Host ''
Write-Host 'Checking now...'
& $powershell -NoProfile -ExecutionPolicy Bypass -File $script
Write-Host ''
Write-Host 'Done. If World of Warcraft is running, type /reload to load the new build.'
