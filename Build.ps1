param([string]$OutputPath)
$ErrorActionPreference='Stop'
$compiler=Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
$exe=Join-Path $PSScriptRoot 'VlanDesk.exe'
if ($OutputPath) { $exe=$OutputPath }
$manifest=Join-Path $PSScriptRoot 'app.manifest'
$script=Join-Path $PSScriptRoot 'VlanDesk.ps1'
$source=Join-Path $PSScriptRoot 'Launcher.cs'
& $compiler /nologo /target:winexe /platform:x64 /optimize+ "/out:$exe" "/win32manifest:$manifest" /reference:System.Windows.Forms.dll "/resource:$script,VlanDesk.Script" $source
if ($LASTEXITCODE -ne 0) { throw 'Build failed.' }
