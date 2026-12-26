# Gets this PC ready, then walks through putting Flipee on an iPhone.
# Works with the PowerShell built into Windows 10 and 11.
# -Quiet skips the pauses and is only used for automatic testing.
# -Feed is where newer versions come from.
param([switch]$Quiet, [string]$Feed = 'https://github.com/AlteredCloud/Flipee/releases/latest/download')
$ErrorActionPreference = 'Stop'

$myFolder = Join-Path $env:LOCALAPPDATA 'Flipee'
$app = Join-Path $myFolder 'Flipee.ipa'
$version = Join-Path $myFolder 'version.json'

function Say($text) { Write-Host "  $text" }
function Step($n, $text) { Write-Host ''; Write-Host "  $n of 4  $text" -ForegroundColor Yellow }
function Wait-Enter($text) {
    Write-Host ''
    if ($Quiet) { Say "(skipped) $text" } else { Read-Host "  $text" | Out-Null }
}

function Find-Iloader {
    foreach ($base in $env:LOCALAPPDATA, $env:ProgramFiles) {
        if (-not $base) { continue }
        $exe = Join-Path (Join-Path $base 'iloader') 'iloader.exe'
        if (Test-Path $exe) { return $exe }
    }
}

# True when Windows can already talk to iPhones.
# iTunes can install without the part that talks to iPhones, so iTunes.exe alone proves nothing.
function Test-AppleDriver {
    if (Get-Service -Name 'Apple Mobile Device Service' -ErrorAction SilentlyContinue) { return $true }
    try { return [bool](Get-AppxPackage | Where-Object { $_.Name -in 'AppleInc.AppleDevices', 'AppleInc.iTunes' }) } catch { return $false }
}

# Microsoft's own installer checks every download against a known fingerprint.
function Install-Program($id, $extra) {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { return }
    $options = @('install', '--id', $id, '--exact', '--source', 'winget', '--accept-source-agreements', '--accept-package-agreements') + $extra
    & winget @options | Out-Host
}

function Get-Build($file) {
    try { return [int](Get-Content $file -Raw | ConvertFrom-Json).build } catch { return 0 }
}

# Swaps in the newest version, but only once it has fully arrived and matches its fingerprint.
# If anything goes wrong, the copy already on this PC is used.
function Get-Update {
    Say 'Checking for a newer Flipee.'
    $ProgressPreference = 'SilentlyContinue'
    $newApp = "$app.new"
    $newVersion = "$version.new"
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest "$Feed/version.json" -OutFile $newVersion -UseBasicParsing -TimeoutSec 20
        $build = Get-Build $newVersion
        if ($build -le (Get-Build $version)) { Say 'You have the newest one.'; return }
        Invoke-WebRequest "$Feed/Flipee.ipa" -OutFile $newApp -UseBasicParsing -TimeoutSec 180
        $expected = (Get-Content $newVersion -Raw | ConvertFrom-Json).sha256
        if ((Get-FileHash $newApp -Algorithm SHA256).Hash -ne $expected) { throw 'The download was damaged.' }
        Move-Item $newApp $app -Force
        Move-Item $newVersion $version -Force
        Say "Got a new one, version $build."
    } catch {
        Say 'No update found. Using the copy on this PC.'
        # Kept for fixing problems later.
        "$(Get-Date -Format s) $($_.Exception.Message)" | Set-Content (Join-Path $myFolder 'last update problem.txt')
        if ($Quiet) { Say "Reason: $($_.Exception.Message)" }
    }
    finally { Remove-Item $newApp, $newVersion -Force -ErrorAction SilentlyContinue }
}

# Keeps a copy on this PC so the weekly refresh is one click.
function Save-Copy {
    New-Item -ItemType Directory -Force $myFolder | Out-Null
    if ($PSScriptRoot -ne $myFolder) {
        Copy-Item (Join-Path $PSScriptRoot 'install.ps1') $myFolder -Force
        $mine = Join-Path $PSScriptRoot 'version.json'
        if (-not (Test-Path $app) -or (Get-Build $mine) -ge (Get-Build $version)) {
            Copy-Item (Join-Path $PSScriptRoot 'Flipee.ipa') $app -Force
            if (Test-Path $mine) { Copy-Item $mine $version -Force }
        }
    }
    $shell = New-Object -ComObject WScript.Shell
    $link = $shell.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) 'Refresh Flipee.lnk'))
    $link.TargetPath = 'powershell.exe'
    $link.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path $myFolder 'install.ps1') + '"'
    $link.Save()
}

function Start-Install {
    Write-Host ''
    Write-Host '  Flipee for iPhone' -ForegroundColor Cyan
    if (-not (Test-Path (Join-Path $PSScriptRoot 'Flipee.ipa'))) { throw 'The app file is missing. Extract the whole zip and try again.' }
    Save-Copy
    Get-Update

    Step 1 'Getting this PC ready'
    if (Test-AppleDriver) { Say 'iPhone support is already here.' }
    else {
        Say 'Installing iTunes so Windows can see your iPhone. Say yes if Windows asks.'
        Install-Program 'Apple.iTunes' @()
        if (-not (Test-AppleDriver)) {
            Say 'Adding the Apple part that talks to iPhones. Say yes if Windows asks.'
            Install-Program 'Apple.AppleMobileDeviceSupport' @()
        }
        if (-not (Test-AppleDriver)) {
            Say 'That did not finish. Opening the iTunes download page. Install it, then come back.'
            if (-not $Quiet) { Start-Process 'https://apple.co/ms' }
            Wait-Enter 'Press Enter when iTunes is installed'
        }
    }
    if (-not (Find-Iloader)) {
        Say 'Installing iloader, the free tool that puts the app on your phone.'
        Install-Program 'nabdev.iloader' @('--scope', 'user', '--skip-dependencies')
        if (-not (Find-Iloader)) {
            Say 'That did not finish. Opening its download page. Get the file ending in windows-x64.exe and run it.'
            if (-not $Quiet) { Start-Process 'https://github.com/nab138/iloader/releases/latest' }
            Wait-Enter 'Press Enter when iloader is installed'
        }
    }
    $iloader = Find-Iloader
    if (-not $iloader) { throw 'iloader is not installed yet. Install it, then run this again.' }

    Step 2 'Plug in your iPhone'
    Say 'Use a cable. Unlock the phone and tap Trust if it asks.'
    Wait-Enter 'When it is plugged in, click this window and press Enter'

    Step 3 'Sign in'
    Say 'iloader is opening. Pick your iPhone, then sign in with an Apple ID.'
    Say 'Apple needs that to allow the app. A spare Apple ID works too.'
    Start-Process $iloader
    Wait-Enter 'Come back here and press Enter when you are signed in'

    Step 4 'Put the app on your phone'
    Set-Clipboard -Value $app
    Say 'In iloader, click Import IPA. A file window opens.'
    Say 'Press Ctrl+V, then Enter. Wait until it says it is done.'
    Wait-Enter 'Press Enter when it is done'

    Write-Host ''
    Write-Host '  First time only, on your iPhone' -ForegroundColor Yellow
    Say 'a. Settings, General, VPN & Device Management. Tap your Apple ID, then Trust.'
    Say 'b. Settings, Privacy & Security, Developer Mode. Turn it on and let it restart.'
    Say 'c. Open Flipee.'
    Write-Host ''
    Say 'Apple makes free installs run out after 7 days. When the app warns you,'
    Say 'plug in and open "Refresh Flipee" on your desktop. Do not delete the'
    Say 'app first, so your saved checks stay.'
    Wait-Enter 'Press Enter to close'
}

if ($env:FLIPEE_LOAD_ONLY) { return }
try { Start-Install } catch {
    Write-Host ''
    Write-Host "  $($_.Exception.Message)" -ForegroundColor Red
    Wait-Enter 'Press Enter to close'
    if ($Quiet) { exit 1 }
}
