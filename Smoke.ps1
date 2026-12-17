$ErrorActionPreference='Stop'
$path=Join-Path $PSScriptRoot 'VlanDesk.ps1'
$source=[IO.File]::ReadAllText($path)
$tokens=$null; $errors=$null
[System.Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors) | Out-Null
if ($errors.Count) { throw ($errors -join '; ') }
. $path -ValidateOnly
$id='c08cb7b8-93c0-408e-8e30-5e16a3ae0001'
foreach ($value in @($id,('{' + $id + '}'),[guid]$id)) {
    if ((Get-InterfaceRegistryPath $value) -ne ('HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\{'+$id+'}')) { throw 'GUID conversion failed' }
}
# Build the actual forms with no elevation requirement and no main-window loop.
# All network/registry reads used below are fixtures. No network mutations run.
$uiSource=$source.Replace('if (-not $admin) {','if ($false) {').Replace('[void]$form.ShowDialog()','')
. ([scriptblock]::Create($uiSource))
function Resolve-HostNic($Target) { [pscustomobject]@{ ifIndex=123; InterfaceGuid=$id; Name='Fixture VLAN' } }
function Get-NetIPInterface { [pscustomobject]@{ Dhcp='Disabled' } }
function Get-NetIPAddress { [pscustomobject]@{ PrefixOrigin='Manual'; IPAddress='192.168.50.2'; PrefixLength=24 } }
function Get-NetRoute { [pscustomobject]@{ DestinationPrefix='0.0.0.0/0'; Protocol='NetMgmt'; NextHop='192.168.50.1' } }
function Get-DnsClientServerAddress { [pscustomobject]@{ ServerAddresses=@('1.1.1.1') } }
function Get-ItemProperty { param($LiteralPath,$Path)
    if ($LiteralPath -and $LiteralPath -ne 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -and $LiteralPath -ne (Get-InterfaceRegistryPath $id)) { throw "Wrong registry path: $LiteralPath" }
    [pscustomobject]@{ NameServer='1.1.1.1'; EditionID='Professional' }
}
$script:editorOpened=$false
$timer=New-Object Windows.Forms.Timer; $timer.Interval=300
$timer.Add_Tick({
    foreach ($window in @([Windows.Forms.Application]::OpenForms)) {
        if ($window.Text -like 'IPv4 settings*') {
            $fields=@($window.Controls | Where-Object { $_ -is [Windows.Forms.TextBox] })
            if ($fields.Count -ne 4 -or $fields[0].Text -ne '192.168.50.2' -or $fields[2].Text -ne '192.168.50.1') { throw 'IP editor did not populate fixture values' }
            $script:editorOpened=$true; $window.Close()
        }
    }
})
$timer.Start()
try { Edit-IP ([pscustomobject]@{ Name='VlanDesk-12345678-50' }) }
finally { $timer.Stop(); $timer.Dispose() }
if (-not $script:editorOpened) { throw 'IP editor did not open' }
function Get-NetAdapter { [pscustomobject]@{ Name='USB Ethernet'; MediaType='802.3'; InterfaceGuid=$id; InterfaceDescription='ASIX fixture'; Status='Up' } }
function Import-Module { }
function Get-VMSwitch { }
function Get-VMNetworkAdapter { }
$workerMocks=@'
function Get-NetAdapter { [pscustomobject]@{ Name='USB Ethernet'; MediaType='802.3'; InterfaceGuid='c08cb7b8-93c0-408e-8e30-5e16a3ae0001'; InterfaceDescription='ASIX fixture'; Status='Up' } }
function Get-ItemProperty { [pscustomobject]@{ EditionID='Professional' } }
function Import-Module { }
function Get-VMSwitch { }
function Get-VMNetworkAdapter { }
'@
$originalDiscovery=$script:discoveryCode
$script:discoveryCode=$workerMocks+"`r`n"+$originalDiscovery
function Wait-Discovery {
    $deadline=(Get-Date).AddSeconds(8)
    while ($script:discovery -and (Get-Date) -lt $deadline) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 20 }
    if ($script:discovery) { throw 'Background discovery failed to complete/cancel' }
}
Refresh
Wait-Discovery
if ($add.Enabled -or $entry.Enabled -or $setupStatus.Text -notlike 'No external switch yet*') { throw 'First-run guidance failed' }
$script:discoveryCode=$workerMocks.Replace('function Get-VMSwitch { }',"function Get-VMSwitch { [pscustomobject]@{ Name='Fixture external'; SwitchType='External' } }")+"`r`n"+$originalDiscovery
Refresh
Wait-Discovery
if (-not $add.Enabled -or -not $entry.Enabled) { throw 'Existing-switch setup failed' }
if ($log.Text -match 'Cannot list physical NICs|No physical wired|Discovery failed|Hyper-V discovery failed') { throw "Unexpected discovery error: $($log.Text)" }
if ($nics.Items.Count -ne 1) { throw 'NIC was not listed' }
Refresh
Wait-Discovery
if ($nics.SelectedIndex -ne 0 -or $switches.SelectedItem -ne 'Fixture external') { throw 'Selections not preserved' }
$script:discoveryTimeoutSeconds=0.15
$script:discoveryCode='Start-Sleep -Seconds 10'
Refresh
if ($refresh.Enabled -or $add.Enabled -or $edit.Enabled) { throw 'Network actions must be disabled during discovery' }
Wait-Discovery
if ($log.Text -notmatch 'Discovery timed out' -or -not $refresh.Enabled) { throw 'Timeout did not report and recover controls' }
if ($nics.Top -ge $switches.Top) { throw 'NIC must precede switch' }
foreach ($label in @($form.Controls | Where-Object { $_ -is [Windows.Forms.Label] })) {
    foreach ($button in @($form.Controls | Where-Object { $_ -is [Windows.Forms.Button] })) {
        if ($label.Bounds.IntersectsWith($button.Bounds)) { throw "Label '$($label.Text)' overlaps button '$($button.Text)'" }
    }
}
$form.Dispose()
'PASS: syntax; GUID regression; IP dialog; actual background worker with mock providers; first-run/existing-switch states; NIC selection; no logged else error; timeout/cancellation; control recovery; no overlaps.'


