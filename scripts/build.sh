#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist
if [[ "$(uname)" == Darwin ]]; then
  command -v mcs >/dev/null || brew install mono
  mcs -target:winexe -platform:x64 -optimize+ -r:System.Windows.Forms -resource:VlanDesk.ps1,VlanDesk.Script -out:dist/VlanDesk.exe Launcher.cs
else
  powershell.exe -NoProfile -File ./Build.ps1 -OutputPath dist/VlanDesk.exe
fi
test -s dist/VlanDesk.exe
