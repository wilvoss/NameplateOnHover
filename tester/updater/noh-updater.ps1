# Nameplates on Hover - tester updater (Windows).
# The "NOH Updater" scheduled task runs this every hour. It is safe to run by hand.
# It asks the NOH update server for the newest tester build and, if it is newer than the one in
# your AddOns folder, swaps it in. The game picks it up on your next /reload or login.
param([switch]$Quiet)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # the progress bar makes downloads very slow in PowerShell 5.1
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$logPath = Join-Path $here 'updater.log'
$agent = 'NOH-Updater/1 (Windows)'

function Write-Log([string]$text) {
    $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $text
    Add-Content -Path $logPath -Value $line -Encoding UTF8
    if (-not $Quiet) { Write-Host $line }
}

function Read-Config {
    $config = @{}
    foreach ($line in Get-Content (Join-Path $here 'config.txt')) {
        if ($line -match '^\s*([A-Za-z]+)\s*=\s*(.*?)\s*$') { $config[$matches[1]] = $matches[2] }
    }
    foreach ($name in 'url', 'key', 'addons') {
        if (-not $config[$name]) { throw "config.txt has no $name" }
    }
    $config
}

# The build in the AddOns folder, from its Channel.lua (0 if it isn't a tester build).
function Get-InstalledBuild([string]$addonDir) {
    $file = Join-Path $addonDir 'Channel.lua'
    if (Test-Path $file) {
        $match = Select-String -Path $file -Pattern '^ns\.BUILD = (\d+)' | Select-Object -First 1
        if ($match) { return [long]$match.Matches[0].Groups[1].Value }
    }
    return [long]0
}

function ConvertTo-LuaString([string]$text) {
    '"' + $text.Replace('\', '\\').Replace('"', '\"').Replace("`r", ' ').Replace("`n", ' ') + '"'
}

# What the Testers box on the settings page shows (read by the game on login or /reload).
function Write-Status([string]$addonDir, [string]$result, [long]$installed, [long]$latest) {
    if (-not (Test-Path (Join-Path $addonDir 'NameplatesOnHover.toc'))) { return }
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $latestText = if ($latest -gt 0) { "$latest" } else { 'nil' }
    $lua = "local _, ns = ...`n" +
        "-- Written by the NOH tester updater. The game reads it on login or /reload.`n" +
        "ns.UPDATER = { checked = $now, installed = $installed, latest = $latestText, result = $(ConvertTo-LuaString $result) }`n"
    [IO.File]::WriteAllText((Join-Path $addonDir 'UpdaterStatus.lua'), $lua, (New-Object Text.UTF8Encoding $false))
}

# Keep the log short.
if (Test-Path $logPath) {
    $old = @(Get-Content $logPath)
    if ($old.Count -gt 500) { $old[-400..-1] | Set-Content $logPath -Encoding UTF8 }
}

$addonDir = $null
$installed = [long]0
$latest = [long]0
try {
    $config = Read-Config
    $addonDir = Join-Path $config.addons 'NameplatesOnHover'
    $installed = Get-InstalledBuild $addonDir
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $headers = @{ 'X-NOH-Key' = $config.key }

    $manifest = Invoke-RestMethod -Uri "$($config.url)/latest.json" -Headers $headers -UserAgent $agent `
        -UseBasicParsing -TimeoutSec 30
    $latest = [long]$manifest.build
    $present = Test-Path (Join-Path $addonDir 'NameplatesOnHover.toc')
    if ($latest -le $installed -and $present) {
        Write-Status $addonDir 'Up to date' $installed $latest
        Write-Log "Up to date (build $installed)"
        exit 0
    }
    if (-not (Test-Path $config.addons)) { throw "AddOns folder not found: $($config.addons)" }

    $work = Join-Path ([IO.Path]::GetTempPath()) ('noh-update-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $work | Out-Null
    try {
        $zip = Join-Path $work 'build.zip'
        Invoke-WebRequest -Uri "$($config.url)/$($manifest.file)" -Headers $headers -UserAgent $agent `
            -OutFile $zip -UseBasicParsing -TimeoutSec 120
        $hash = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
        if ($hash -ne ([string]$manifest.sha256).ToLower()) { throw 'the download was damaged (checksum mismatch)' }
        $unpacked = Join-Path $work 'unpacked'
        Expand-Archive -Path $zip -DestinationPath $unpacked
        $newDir = Join-Path $unpacked 'NameplatesOnHover'
        if (-not (Test-Path (Join-Path $newDir 'NameplatesOnHover.toc'))) { throw 'the download has no NameplatesOnHover folder' }

        # Copy next to the add-on first (the temp folder may be on another drive), then swap by
        # renaming, putting the old version back if the swap fails.
        $staged = "$addonDir.noh-new"
        $aside = "$addonDir.noh-old"
        foreach ($dir in $staged, $aside) { if (Test-Path $dir) { Remove-Item $dir -Recurse -Force } }
        Copy-Item $newDir $staged -Recurse
        if (Test-Path $addonDir) { Rename-Item $addonDir (Split-Path $aside -Leaf) }
        try {
            Rename-Item $staged 'NameplatesOnHover'
        } catch {
            if (Test-Path $aside) { Rename-Item $aside 'NameplatesOnHover' }
            throw
        }
        if (Test-Path $aside) { Remove-Item $aside -Recurse -Force }
    } finally {
        Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
    }
    $installed = $latest
    Write-Status $addonDir "Updated to v$($manifest.version)" $installed $latest
    Write-Log "Updated to v$($manifest.version) (build $latest). Type /reload in game to load it."
    exit 0
} catch {
    $message = $_.Exception.Message
    $response = $_.Exception.Response
    if ($response -and [int]$response.StatusCode -eq 401) { $message = 'your tester key was not accepted' }
    Write-Log "Check failed: $message"
    if ($addonDir) { try { Write-Status $addonDir "Check failed: $message" $installed $latest } catch { } }
    exit 1
}
