#!/usr/bin/env bash
# Builds nightlight from WSL, stages the exe on the Windows filesystem (a
# Startup shortcut pointing into \\wsl.localhost\... is unreliable since the
# WSL VM may not be up yet at login), then calls into install.ps1 via
# powershell.exe to create the Startup shortcut.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if ! command -v powershell.exe >/dev/null 2>&1; then
    echo "powershell.exe not found on PATH - this script must be run from WSL." >&2
    exit 1
fi

echo "Building nightlight..."
(cd "$repo_root" && zig build -Doptimize=ReleaseFast)

exe_src="$repo_root/zig-out/bin/nightlight.exe"
if [ ! -f "$exe_src" ]; then
    echo "Build did not produce $exe_src" >&2
    exit 1
fi

local_appdata_win="$(powershell.exe -NoProfile -Command '[Console]::Write($env:LOCALAPPDATA)')"
local_appdata_win="${local_appdata_win%$'\r'}"
install_dir_wsl="$(wslpath -u "$local_appdata_win")/nightlight"

mkdir -p "$install_dir_wsl"
cp "$exe_src" "$install_dir_wsl/nightlight.exe"

exe_dest_win="$(wslpath -w "$install_dir_wsl/nightlight.exe")"
ps1_win="$(wslpath -w "$repo_root/install.ps1")"

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$ps1_win" -ExePath "$exe_dest_win"
