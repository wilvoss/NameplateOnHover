# Nameplates on Hover - tester kit installer (Windows). Run it with "Install on Windows.cmd".
# It copies the add-on in this kit into your AddOns folder, replacing any older version, then
# deletes the kit's own files. It downloads nothing and leaves nothing running.
param([string]$AddOns)   # skips the question about where the game is

$ErrorActionPreference = 'Stop'
$kit = Split-Path -Parent $MyInvocation.MyCommand.Path
$name = 'NameplatesOnHover'
$kitFiles = 'Install on Windows.cmd', 'install-windows.ps1', 'install-mac.sh', 'NOH README.txt'

function Get-Version([string]$folder) {
    $toc = Join-Path $folder "$name.toc"
    if (Test-Path -LiteralPath $toc) {
        foreach ($line in Get-Content -LiteralPath $toc) {
            if ($line -match '^## Version:\s*(\S+)') { return $matches[1] }
        }
    }
}

# The AddOns folder for a path someone gave: AddOns itself, _forever_, or the game's folder.
function Resolve-AddOns([string]$path) {
    $path = $path.Trim().Trim('"').TrimEnd('\')
    if (-not $path -or -not (Test-Path -LiteralPath $path -PathType Container)) { return }
    if ((Split-Path $path -Leaf) -eq 'AddOns') { return $path }
    if ((Split-Path $path -Leaf) -eq '_forever_') { return Join-Path $path 'Interface\AddOns' }
    if (Test-Path -LiteralPath (Join-Path $path '_forever_')) { return Join-Path $path '_forever_\Interface\AddOns' }
}

try {
    $source = Join-Path $kit $name
    $channel = Join-Path $source 'Channel.lua'
    if (-not (Test-Path -LiteralPath $channel) -or -not (Select-String -LiteralPath $channel -Pattern '^ns\.CHANNEL = "tester"' -Quiet)) {
        throw 'The add-on is missing from this kit. Unzip the whole kit and try again.'
    }
    $version = Get-Version $source
    Write-Host ''
    Write-Host "Nameplates on Hover $version - tester kit"
    Write-Host ''

    # Where the game is: the usual places, else ask.
    $target = $null
    if ($AddOns) {
        $target = Resolve-AddOns $AddOns
        if (-not $target) { throw "Can't find $AddOns" }
    } else {
        $places = @()
        foreach ($drive in 'C:', 'D:', 'E:') {
            foreach ($base in '\World of Warcraft', '\Program Files (x86)\World of Warcraft', '\Program Files\World of Warcraft', '\Games\World of Warcraft') {
                $places += "$drive$base\_forever_"
            }
        }
        foreach ($place in $places) { $target = Resolve-AddOns $place; if ($target) { break } }
        if ($target) {
            Write-Host "It will be installed here: $target"
            $answer = Read-Host 'Press Enter to continue, or paste the path to a different World of Warcraft folder'
            if ($answer) { $target = Resolve-AddOns $answer }
        }
        while (-not $target) {
            $target = Resolve-AddOns (Read-Host 'Paste the path to your World of Warcraft folder (the one with _forever_ in it)')
            if (-not $target) { Write-Host "There's no _forever_ folder there." }
        }
    }
    New-Item -ItemType Directory -Force -Path $target | Out-Null

    $installed = Join-Path $target $name
    if ([IO.Path]::GetFullPath($source) -eq [IO.Path]::GetFullPath($installed)) {
        throw 'This kit was unzipped straight into your AddOns folder. Unzip it somewhere else and try again.'
    }

    # Copy next to the add-on, then swap by renaming, putting the old version back if that fails.
    $before = Get-Version $installed
    $staged = "$installed.noh-new"
    $aside = "$installed.noh-old"
    foreach ($dir in $staged, $aside) { if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force } }
    Copy-Item -LiteralPath $source -Destination $staged -Recurse
    if (Test-Path -LiteralPath $installed) { Rename-Item -LiteralPath $installed (Split-Path $aside -Leaf) }
    try {
        Rename-Item -LiteralPath $staged $name
    } catch {
        if (Test-Path -LiteralPath $aside) { Rename-Item -LiteralPath $aside $name }
        throw
    }
    if (Test-Path -LiteralPath $aside) { Remove-Item -LiteralPath $aside -Recurse -Force }
    if ($before) { Write-Host "Installed $version (replaced $before)." } else { Write-Host "Installed $version." }
} catch {
    Write-Host ''
    Write-Host "Not installed: $($_.Exception.Message)"
    Write-Host 'The kit is still here, so you can try again.'
    exit 1
}

# Delete the kit: only the files it came with, then its folder if nothing else is in there.
try {
    Remove-Item -LiteralPath $source -Recurse -Force
    foreach ($file in $kitFiles) {
        $path = Join-Path $kit $file
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
    }
    if (-not (Get-ChildItem -LiteralPath $kit -Force)) { Remove-Item -LiteralPath $kit -Force }
    Write-Host 'This kit has deleted itself. Nothing is left running.'
} catch {
    Write-Host "Couldn't delete all of the kit. You can delete this folder yourself: $kit"
}
Write-Host ''
Write-Host "If World of Warcraft is running, quit it completely and start it again. Typing /reload isn't enough."
exit 0
