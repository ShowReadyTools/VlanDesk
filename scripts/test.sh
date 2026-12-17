#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/check-no-binaries.sh
if [[ "$(uname)" == Darwin ]]; then
  command -v pwsh >/dev/null || brew install --cask powershell
  pwsh -NoProfile -Command '. ./VlanDesk.ps1 -ValidateOnly; if (((Expand-Vlans "10,20-22,10") -join ",") -ne "10,20,21,22") { throw "VLAN expansion failed" }; if ((Get-Prefix "255.255.255.0") -ne 24) { throw "Mask failed" }'
else
  powershell.exe -NoProfile -STA -File ./Smoke.ps1
fi
