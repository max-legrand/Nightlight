<#
.SYNOPSIS
    Builds nightlight (if needed) and adds a shortcut to it in the current
    user's Startup folder, so it launches in the background at login.
.PARAMETER ExePath
    Path to an already-built nightlight.exe. When given, the build step is
    skipped (used by install.sh, which builds from WSL and stages the exe
    itself before calling this script to create the shortcut).
#>
param(
    [string]$ExePath
)

$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path

if (-not $ExePath) {
    $ExePath = Join-Path $repoRoot "zig-out\bin\nightlight.exe"

    if (-not (Test-Path $ExePath)) {
        Write-Host "Building nightlight..."
        Push-Location $repoRoot
        try {
            zig build -Doptimize=ReleaseFast
        } finally {
            Pop-Location
        }
    }
}

if (-not (Test-Path $ExePath)) {
    throw "Could not find nightlight.exe at $ExePath"
}
$ExePath = (Resolve-Path $ExePath).Path

$startupDir = [Environment]::GetFolderPath("Startup")
$shortcutPath = Join-Path $startupDir "nightlight.lnk"

$shell = New-Object -ComObject WScript.Shell
$shortcut = $shell.CreateShortcut($shortcutPath)
$shortcut.TargetPath = $ExePath
$shortcut.WorkingDirectory = Split-Path -Parent $ExePath
$shortcut.Description = "Nightlight hotkey adjuster (Ctrl+Alt+Z / Ctrl+Alt+C)"
$shortcut.Save()

Write-Host "Startup shortcut created: $shortcutPath -> $ExePath"
Write-Host "It will run automatically at next login. To remove it, delete that file."
