param([switch]$ValidateOnly)
$ErrorActionPreference = 'Stop'

function Expand-Vlans([string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { throw 'Enter VLAN IDs, for example 10,20,30-35.' }
    $ids = [System.Collections.Generic.SortedSet[int]]::new()
    foreach ($part in ($Text -split ',')) {
        if ($part.Trim() -notmatch '^(\d{1,4})(?:\s*-\s*(\d{1,4}))?$') { throw "Invalid VLAN entry: $part" }
        $first = [int]$Matches[1]; $last = $first
        if ($Matches[2]) { $last = [int]$Matches[2] }
        if ($first -lt 1 -or $last -gt 4094 -or $first -gt $last) { throw 'VLANs must be between 1 and 4094; ranges must ascend.' }
        foreach ($id in $first..$last) { [void]$ids.Add($id) }
    }
    if ($ids.Count -gt 128) { throw 'Create at most 128 VLAN adapters per operation.' }
    return @($ids)
}
function Parse-IPv4([string]$Text) {
    if ($Text -notmatch '^\d{1,3}(\.\d{1,3}){3}$') { throw "Invalid IPv4 address: $Text" }
    $bytes=@($Text.Split('.') | ForEach-Object { [int]$_ })
    if (@($bytes | Where-Object { $_ -gt 255 }).Count) { throw "Invalid IPv4 address: $Text" }
    return ($bytes -join '.')
}
function Get-Prefix([string]$Mask) {
    if ($Mask -match '^/?(\d{1,2})$') {
        $n=[int]$Matches[1]
        if ($n -ge 1 -and $n -le 32) { return $n }
        throw 'Prefix must be 1 through 32.'
    }
    $bits=((Parse-IPv4 $Mask).Split('.') | ForEach-Object { [Convert]::ToString([int]$_,2).PadLeft(8,'0') }) -join ''
    if ($bits -notmatch '^1+0*$') { throw 'Subnet mask must have contiguous bits, for example 255.255.255.0.' }
    return $bits.TrimEnd('0').Length
}
function Validate-Static($Address,$Subnet,$Gateway,$Dns) {
    $ip=Parse-IPv4 $Address; $prefix=Get-Prefix $Subnet
    $gw=''; if ($Gateway.Trim()) { $gw=Parse-IPv4 $Gateway.Trim() }
    $servers=@(); if ($Dns.Trim()) { $servers=@($Dns -split '[,;\s]+' | Where-Object { $_ } | ForEach-Object { Parse-IPv4 $_ }) }
    foreach ($value in @($ip)+@($gw)+$servers) {
        if (-not $value) { continue }
        $b=$value.Split('.')
        if ([int]$b[0] -eq 0 -or [int]$b[0] -eq 127 -or [int]$b[0] -ge 224) { throw "Use a unicast IPv4 address: $value" }
    }
    if ($prefix -le 30) {
        $hostBits=32-$prefix; $hostValue=[uint64]0
        foreach ($octet in $ip.Split('.')) { $hostValue=($hostValue*256)+[int]$octet }
        $hostPart=$hostValue % [uint64][Math]::Pow(2,$hostBits)
        if ($hostPart -eq 0 -or $hostPart -eq ([Math]::Pow(2,$hostBits)-1)) { throw 'IP address cannot be the subnet network or broadcast address.' }
    }
    if ($gw) {
        $a=$ip.Split('.'); $g=$gw.Split('.'); $remaining=$prefix
        for ($i=0; $i -lt 4; $i++) {
            $count=[Math]::Min(8,[Math]::Max(0,$remaining)); $mask=256-[Math]::Pow(2,8-$count)
            if (([int]$a[$i] -band [int]$mask) -ne ([int]$g[$i] -band [int]$mask)) { throw 'Gateway must be in the IP subnet.' }
            $remaining-=8
        }
        if ($gw -eq $ip) { throw 'Gateway must differ from this adapter IP.' }
    }
    return [pscustomobject]@{ IP=$ip; Prefix=$prefix; Gateway=$gw; Dns=$servers }
}
function Resolve-HostNic($Target) {
    $current=@(Get-VMNetworkAdapter -ManagementOS | Where-Object Id -eq $Target.Id)
    if ($current.Count -ne 1 -or $current[0].Name -notmatch '^VlanDesk-[0-9a-f]{8}-\d+$') { throw 'Select a current VlanDesk adapter and refresh if needed.' }
    $mac=$current[0].MacAddress -replace '[:-]',''
    $found=@(Get-NetAdapter -IncludeHidden | Where-Object { ($_.MacAddress -replace '[:-]','') -eq $mac -and $_.InterfaceDescription -like '*Hyper-V*' })
    if ($found.Count -ne 1) { throw 'Cannot uniquely identify the Windows interface for this adapter. Refresh and try again.' }
    return $found[0]
}
function Clear-IPv4($Index) {
    Set-NetIPInterface -InterfaceIndex $Index -AddressFamily IPv4 -Dhcp Disabled
    Get-NetRoute -InterfaceIndex $Index -AddressFamily IPv4 | Where-Object DestinationPrefix -eq '0.0.0.0/0' | Remove-NetRoute -Confirm:$false
    Get-NetIPAddress -InterfaceIndex $Index -AddressFamily IPv4 | Where-Object PrefixOrigin -eq Manual | Remove-NetIPAddress -Confirm:$false
}
function Get-InterfaceRegistryPath($InterfaceGuid) {
    $guid=[guid]([string]$InterfaceGuid)
    return ('HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\'+$guid.ToString('B'))
}
function Edit-IP($Target) {
    $nic=Resolve-HostNic $Target; $idx=$nic.ifIndex
    $oldIf=Get-NetIPInterface -InterfaceIndex $idx -AddressFamily IPv4
    $oldAddresses=@(Get-NetIPAddress -InterfaceIndex $idx -AddressFamily IPv4 | Where-Object PrefixOrigin -eq Manual)
    $oldRoutes=@(Get-NetRoute -InterfaceIndex $idx -AddressFamily IPv4 | Where-Object { $_.DestinationPrefix -eq '0.0.0.0/0' -and $_.Protocol -ne 'Dhcp' })
    $dnsObject=Get-DnsClientServerAddress -InterfaceIndex $idx -AddressFamily IPv4
    $reg=Get-ItemProperty -LiteralPath (Get-InterfaceRegistryPath $nic.InterfaceGuid)
    $oldStaticDns=[string]$reg.NameServer
    $dialog=New-Object Windows.Forms.Form; $dialog.Text="IPv4 settings | $($Target.Name)"; $dialog.ClientSize=New-Object Drawing.Size(590,440)
    $dialog.StartPosition='CenterParent'; $dialog.FormBorderStyle='FixedDialog'; $dialog.MaximizeBox=$false; $dialog.MinimizeBox=$false; $dialog.Font=$form.Font
    $auto=New-Object Windows.Forms.CheckBox; $auto.Text='Obtain IP and DNS automatically (DHCP)'; $auto.SetBounds(22,20,540,30); $auto.Checked=($oldIf.Dhcp -eq 'Enabled'); $dialog.Controls.Add($auto)
    $boxes=@()
    $labels=@('IPv4 address','Subnet mask or prefix','Gateway (optional)','DNS servers (comma-separated; blank = automatic)')
    for ($i=0; $i -lt 4; $i++) {
        $label=New-Object Windows.Forms.Label; $label.Text=$labels[$i]; $label.SetBounds(22,(64+$i*64),545,24); $dialog.Controls.Add($label)
        $box=New-Object Windows.Forms.TextBox; $box.SetBounds(22,(88+$i*64),545,28); $dialog.Controls.Add($box); $boxes+= $box
    }
    if ($oldAddresses.Count) { $boxes[0].Text=$oldAddresses[0].IPAddress; $boxes[1].Text=[string]$oldAddresses[0].PrefixLength } else { $boxes[1].Text='24' }
    if ($oldRoutes.Count) { $boxes[2].Text=$oldRoutes[0].NextHop }
    if ($oldStaticDns) { $boxes[3].Text=$dnsObject.ServerAddresses -join ', ' }
    foreach ($box in $boxes) { $box.Enabled=-not $auto.Checked }
    $auto.Add_CheckedChanged({ foreach ($box in $boxes) { $box.Enabled=-not $auto.Checked } })
    $note=New-Object Windows.Forms.Label; $note.Text='Replaces IPv4 addresses and default gateways on this adapter. IPv6 is unchanged.'; $note.SetBounds(22,345,545,38); $dialog.Controls.Add($note)
    $save=New-Object Windows.Forms.Button; $save.Text='Review and apply'; $save.SetBounds(260,392,170,32); $dialog.Controls.Add($save)
    $cancel=New-Object Windows.Forms.Button; $cancel.Text='Cancel'; $cancel.SetBounds(443,392,124,32); $cancel.DialogResult='Cancel'; $dialog.Controls.Add($cancel); $dialog.CancelButton=$cancel
    $save.Add_Click({
        try {
            $config=$null
            if (-not $auto.Checked) { $config=Validate-Static $boxes[0].Text.Trim() $boxes[1].Text.Trim() $boxes[2].Text.Trim() $boxes[3].Text.Trim() }
            $details='DHCP for IP and DNS'
            if ($config) { $details="IP: $($config.IP)/$($config.Prefix)`nGateway: $($config.Gateway)`nDNS: $($config.Dns -join ', ')" }
            if (-not (Confirm "Apply IPv4 settings to '$($Target.Name)' ($($nic.Name))?`n`n$details`n`nConnectivity on this VLAN will briefly stop. Leave gateway blank on VLANs that should not supply a default route.")) { return }
            # Verify the same Hyper-V adapter still resolves to the same OS interface.
            $check=Resolve-HostNic $Target
            if ($check.InterfaceGuid -ne $nic.InterfaceGuid) { throw 'Interface changed. Close this dialog and refresh.' }
            $save.Enabled=$false; $dialog.UseWaitCursor=$true
            try {
                Clear-IPv4 $idx
                if ($auto.Checked) {
                    Set-NetIPInterface -InterfaceIndex $idx -AddressFamily IPv4 -Dhcp Enabled
                } else {
                    $args=@{ InterfaceIndex=$idx; AddressFamily='IPv4'; IPAddress=$config.IP; PrefixLength=$config.Prefix }
                    if ($config.Gateway) { $args.DefaultGateway=$config.Gateway }
                    New-NetIPAddress @args | Out-Null
                }
                if ($config -and $config.Dns.Count) { $dnsObject | Set-DnsClientServerAddress -ServerAddresses $config.Dns }
                else { $dnsObject | Set-DnsClientServerAddress -ResetServerAddresses }
                Log "IPv4 settings saved for $($Target.Name). Address availability depends on DHCP or duplicate-address detection."
                $dialog.DialogResult='OK'; $dialog.Close()
            } catch {
                $failure=$_.Exception.Message
                try {
                    Clear-IPv4 $idx
                    foreach ($addr in $oldAddresses) { New-NetIPAddress -InterfaceIndex $idx -AddressFamily IPv4 -IPAddress $addr.IPAddress -PrefixLength $addr.PrefixLength -SkipAsSource $addr.SkipAsSource | Out-Null }
                    foreach ($route in $oldRoutes) { New-NetRoute -InterfaceIndex $idx -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -NextHop $route.NextHop -RouteMetric $route.RouteMetric | Out-Null }
                    Set-NetIPInterface -InterfaceIndex $idx -AddressFamily IPv4 -Dhcp $oldIf.Dhcp
                    if ($oldStaticDns) { $dnsObject | Set-DnsClientServerAddress -ServerAddresses $dnsObject.ServerAddresses }
                    else { $dnsObject | Set-DnsClientServerAddress -ResetServerAddresses }
                    Log 'Previous IPv4 settings restored after apply failure.'
                } catch { Log "RESTORE FAILED: $($_.Exception.Message). Check this adapter in Network Connections." }
                throw "Could not apply settings: $failure. Check activity log for restore status."
            } finally { $save.Enabled=$true; $dialog.UseWaitCursor=$false }
        } catch { [Windows.Forms.MessageBox]::Show($_.Exception.Message,'IPv4 settings') | Out-Null }
    })
    [void]$dialog.ShowDialog($form); $dialog.Dispose()
}
if ($ValidateOnly) { return }
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) {
    [System.Windows.Forms.MessageBox]::Show('Open VlanDesk.exe and approve the Windows administrator prompt.','VlanDesk') | Out-Null
    exit
}
$form = New-Object Windows.Forms.Form
$form.Text = 'VlanDesk 2.4 | Windows VLAN adapters'; $form.Size = New-Object Drawing.Size(980,790)
$form.MinimumSize = $form.Size; $form.StartPosition = 'CenterScreen'
$form.Font = New-Object Drawing.Font('Segoe UI',10)
function Label($text,$x,$y,$width=890) {
    $c = New-Object Windows.Forms.Label; $c.Text=$text; $c.SetBounds($x,$y,$width,26); $form.Controls.Add($c); return $c
}
function Button($text,$x,$y,$width,$action) {
    $c=New-Object Windows.Forms.Button; $c.Text=$text; $c.SetBounds($x,$y,$width,34); $c.Add_Click($action); $form.Controls.Add($c); return $c
}
function Combo($x,$y,$width) {
    $c=New-Object Windows.Forms.ComboBox; $c.DropDownStyle='DropDownList'; $c.SetBounds($x,$y,$width,30); $form.Controls.Add($c); return $c
}
function Log([string]$message) { $log.AppendText("$(Get-Date -Format HH:mm:ss)  $message`r`n") }
function Run($action) {
    $form.UseWaitCursor=$true
    try { & $action } catch { Log $_.Exception.Message; [Windows.Forms.MessageBox]::Show($_.Exception.Message,'VlanDesk error') | Out-Null }
    finally { $form.UseWaitCursor=$false }
}
function Confirm([string]$message) { return [Windows.Forms.MessageBox]::Show($message,'Review network change','YesNo','Warning') -eq 'Yes' }
[void](Label 'VlanDesk' 24 16 480)
[void](Label 'One Ethernet uplink. One Windows adapter per tagged VLAN.' 24 54)
[void](Label '1. Physical Ethernet NIC - select your dongle, then create a switch if needed.' 24 86)
$nics=Combo 24 118 560
[void](Label '2. External Hyper-V switch - select an existing switch, or the one you just created.' 24 158)
$switches=Combo 24 190 560
$refresh=Button 'Refresh NICs + switches' 550 16 210 { Run { Refresh } }
$features=Button 'Windows features' 774 16 152 { Start-Process optionalfeatures.exe }
$create=Button 'Create switch on selected NIC' 602 116 324 {
    Run {
        if ($nics.SelectedIndex -lt 0) { throw 'Select a wired Ethernet NIC first.' }
        $nic=$script:nicObjects[$nics.SelectedIndex]
        $name='VlanDesk-'+$nic.ifIndex
        if (Get-VMSwitch -Name $name -ErrorAction SilentlyContinue) { throw 'This switch name already exists. Select it above.' }
        if (-not (Confirm "Create external switch '$name' on '$($nic.Name)'?`n`nThis briefly interrupts connectivity and creates a shared host adapter. If this NIC uses static IP settings, check them afterward. Your physical switch port must allow your tagged VLANs. Use this locally, not over a remote connection.")) { return }
        New-VMSwitch -Name $name -NetAdapterName $nic.Name -AllowManagementOS $true | Out-Null
        Log "Created $name. Check connectivity and the shared host adapter before adding VLANs."
        $script:preferredSwitch=$name
        Refresh
    }
}
[void](Label '3. Add tagged VLANs (comma-separated IDs and ranges, e.g. 10,20,100-105).' 24 210)
$entry=New-Object Windows.Forms.TextBox; $entry.SetBounds(24,242,560,30); $form.Controls.Add($entry)
$add=Button 'Review and add VLANs' 602 240 324 {
    Run {
        if ($switches.SelectedIndex -lt 0) { throw 'First select a physical NIC and click Create switch on selected NIC, then select that switch in step 2.' }
        $sw=[string]$switches.SelectedItem
        $ids=@(Expand-Vlans $entry.Text)
        $existing=@(Get-VMNetworkAdapter -ManagementOS)
        $plan=@()
        foreach ($id in $ids) {
            $name="VlanDesk-$($script:switchObjects[$switches.SelectedIndex].Id.ToString().Substring(0,8))-$id"
            if (@($existing | Where-Object Name -eq $name).Count) { throw "Adapter $name already exists. Remove that VLAN from your input." }
            $plan+= [pscustomobject]@{ Name=$name; Id=$id }
        }
        if (-not (Confirm "Add $($plan.Count) Windows adapters on '$sw'?`nVLANs: $($ids -join ', ')`n`nNew adapters use Windows default IP configuration (normally DHCP). Select an adapter and click Edit selected VLAN IP settings to set static addresses. DHCP on multiple VLANs can install competing default routes; check gateway settings.")) { return }
        $created=[System.Collections.Generic.List[object]]::new()
        try {
            foreach ($item in $plan) {
                $adapter=Add-VMNetworkAdapter -ManagementOS -SwitchName $sw -Name $item.Name -Passthru
                $created.Add($adapter)
                $adapter | Set-VMNetworkAdapterVlan -Access -VlanId $item.Id
                Log "Added $($item.Name), VLAN $($item.Id)."
            }
        } catch {
            $failure=$_.Exception.Message
            foreach ($adapter in $created) {
                try { $adapter | Remove-VMNetworkAdapter -Confirm:$false; Log "Rolled back $($adapter.Name)." }
                catch { Log "Rollback failed for $($adapter.Name): $($_.Exception.Message)" }
            }
            throw "Adding VLANs failed: $failure. See activity log for rollback results."
        }
        Refresh
    }
}
[void](Label '4. Select a VlanDesk adapter to edit its IP settings or remove it.' 24 290)
$list=New-Object Windows.Forms.ListView; $list.SetBounds(24,322,902,188)
$list.View='Details'; $list.FullRowSelect=$true; $list.MultiSelect=$false
foreach ($col in @(@('Host adapter',300),@('Switch',230),@('VLAN mode',140),@('VLAN ID',100))) { [void]$list.Columns.Add($col[0],$col[1]) }
$form.Controls.Add($list)
$remove=Button 'Remove selected adapter' 24 522 240 {
    Run {
        if ($list.SelectedItems.Count -ne 1) { throw 'Select a VlanDesk adapter.' }
        $target=$list.SelectedItems[0].Tag
        if ($target.Name -notmatch '^VlanDesk-[0-9a-f]{8}-\d+$') { throw 'Only adapters with VlanDesk names can be removed here.' }
        if (-not (Confirm "Remove '$($target.Name)'? Its IP configuration will be lost and its VLAN connectivity will stop.")) { return }
        $current=@(Get-VMNetworkAdapter -ManagementOS | Where-Object Id -eq $target.Id)
        if ($current.Count -ne 1) { throw 'Adapter changed; refresh and try again.' }
        $current[0] | Remove-VMNetworkAdapter -Confirm:$false
        Log "Removed $($target.Name)."; Refresh
    }
}
$edit=Button 'Edit selected VLAN IP settings' 282 522 330 { Run {
    if ($list.SelectedItems.Count -ne 1) { throw 'Select a VlanDesk adapter first.' }
    Edit-IP $list.SelectedItems[0].Tag
} }
[void](Button 'Windows IP settings' 630 522 296 { Start-Process control.exe -ArgumentList 'ncpa.cpl' })
[void](Label 'Activity / prerequisite checks' 24 568)
$log=New-Object Windows.Forms.TextBox; $log.SetBounds(24,598,902,72); $log.Multiline=$true; $log.ReadOnly=$true; $log.ScrollBars='Vertical'; $form.Controls.Add($log)
# Make room for explicit first-run guidance between switch selection and VLAN entry.
foreach ($control in $form.Controls) { if ($control.Top -ge 210) { $control.Top+=70 } }
$setupStatus=Label 'Loading NICs and switches...' 24 226
$setupStatus.Height=48
$script:backendReady=$false
function Update-SetupState {
    $hasSwitch=$script:backendReady -and $switches.SelectedIndex -ge 0
    $add.Enabled=$hasSwitch
    $entry.Enabled=$hasSwitch
    if ($script:discovery) { $setupStatus.Text='Reading NICs and Hyper-V configuration in the background. Please wait...' }
    elseif (-not $script:backendReady) { $setupStatus.Text='Hyper-V is unavailable. See the activity log below for prerequisites.' }
    elseif (-not $hasSwitch) { $setupStatus.Text='No external switch yet: choose your NIC in step 1 and click Create switch on selected NIC. The new switch will be selected automatically.' }
    else { $setupStatus.Text="Selected switch: $($switches.SelectedItem). Ready to add VLANs in step 3. Existing setups can use their switch directly." }
}
$switches.Add_SelectedIndexChanged({ Update-SetupState })
$script:discovery=$null
$script:discoveryTimeoutSeconds=30
# This worker only reads configuration. Its runspace never touches Windows Forms.
$script:discoveryCode={
    $ErrorActionPreference='Stop'
    $snapshot=[pscustomobject]@{ Nics=@(); Switches=@(); Adapters=@(); Messages=@(); Ready=$false }
    try { $snapshot.Nics=@(Get-NetAdapter -Physical | Where-Object { $_.MediaType -eq '802.3' }) }
    catch { $snapshot.Messages+= "Cannot list physical NICs: $($_.Exception.Message)" }
    try {
        $edition=(Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').EditionID
        if ($edition -like 'Core*') { throw 'Windows Home does not include the full Hyper-V role. Windows Hypervisor Platform alone is insufficient.' }
        Import-Module Hyper-V
        $snapshot.Switches=@(Get-VMSwitch | Where-Object SwitchType -eq External)
        $snapshot.Adapters=@(foreach ($adapter in @(Get-VMNetworkAdapter -ManagementOS)) {
            $vlan=$adapter | Get-VMNetworkAdapterVlan
            [pscustomobject]@{ Adapter=$adapter; Mode=[string]$vlan.OperationMode; VlanId=[string]$vlan.AccessVlanId }
        })
        $snapshot.Ready=$true
    } catch { $snapshot.Messages+= "Hyper-V discovery failed: $($_.Exception.Message). If Hyper-V was just installed, restart Windows and try again." }
    $snapshot
}.ToString()
function Set-DiscoveryControls($Busy) {
    $refresh.Enabled=-not $Busy
    $nics.Enabled=-not $Busy; $switches.Enabled=-not $Busy
    $create.Enabled=(-not $Busy) -and $script:backendReady -and $nics.SelectedIndex -ge 0
    $remove.Enabled=(-not $Busy) -and $script:backendReady
    $edit.Enabled=(-not $Busy) -and $script:backendReady
    Update-SetupState
}
function Complete-Discovery($Snapshot,$PreviousSwitch,$PreviousNic) {
    $switches.Items.Clear(); $nics.Items.Clear(); $list.Items.Clear()
    $script:nicObjects=@($Snapshot.Nics)
    foreach ($nic in $script:nicObjects) { [void]$nics.Items.Add("$($nic.Name) | $($nic.InterfaceDescription) | $($nic.Status)") }
    if ($nics.Items.Count) { $nics.SelectedIndex=0 }
    else { Log 'No physical wired Ethernet adapters were reported by Windows.' }
    for ($i=0; $i -lt $script:nicObjects.Count; $i++) {
        if ($script:nicObjects[$i].InterfaceGuid -eq $PreviousNic) { $nics.SelectedIndex=$i; break }
    }
    $script:switchObjects=@($Snapshot.Switches)
    foreach ($sw in $script:switchObjects) { [void]$switches.Items.Add($sw.Name) }
    if ($switches.Items.Count) { $switches.SelectedIndex=0 }
    if ($switches.Items.Contains([string]$PreviousSwitch)) { $switches.SelectedItem=$PreviousSwitch }
    foreach ($record in @($Snapshot.Adapters)) {
        $adapter=$record.Adapter
        $row=New-Object Windows.Forms.ListViewItem($adapter.Name)
        [void]$row.SubItems.Add([string]$adapter.SwitchName); [void]$row.SubItems.Add([string]$record.Mode); [void]$row.SubItems.Add([string]$record.VlanId)
        $row.Tag=$adapter; [void]$list.Items.Add($row)
    }
    foreach ($message in @($Snapshot.Messages)) { Log $message }
    $script:backendReady=[bool]$Snapshot.Ready
    if ($script:backendReady) { Log 'Refreshed physical NICs, external Hyper-V switches and host VLAN assignments. No configuration changes made.' }
}
$discoveryTimer=New-Object Windows.Forms.Timer
$discoveryTimer.Interval=100
$discoveryTimer.Add_Tick({
    $job=$script:discovery
    if (-not $job) { return }
    if ($job.Handle.IsCompleted) {
        $discoveryTimer.Stop()
        try {
            $results=@($job.PowerShell.EndInvoke($job.Handle))
            $script:discovery=$null
            if (-not $job.TimedOut) {
                if ($results.Count -ne 1) { throw 'Discovery returned an incomplete result.' }
                Complete-Discovery $results[0] $job.PreviousSwitch $job.PreviousNic
            }
        } catch {
            if (-not $job.TimedOut) { Log "Discovery failed: $($_.Exception.Message)" }
        } finally {
            $script:discovery=$null; $job.PowerShell.Dispose()
            Set-DiscoveryControls $false
        }
    } elseif (-not $job.TimedOut -and ((Get-Date)-$job.Started).TotalSeconds -ge $script:discoveryTimeoutSeconds) {
        $job.TimedOut=$true
        Log 'Discovery timed out. Hyper-V or network management is not responding. If you just enabled Hyper-V, restart Windows. No network changes were made.'
        $setupStatus.Text='Discovery timed out. Waiting for the background query to stop; the window remains usable.'
        [void]$job.PowerShell.BeginStop($null,$null)
    }
})
function Refresh {
    if ($script:discovery) { return }
    $previousSwitch=[string]$switches.SelectedItem
    if ($script:preferredSwitch) { $previousSwitch=$script:preferredSwitch; $script:preferredSwitch=$null }
    $previousNic=$null
    if ($nics.SelectedIndex -ge 0) { $previousNic=$script:nicObjects[$nics.SelectedIndex].InterfaceGuid }
    $script:backendReady=$false
    $worker=[powershell]::Create()
    try {
        [void]$worker.AddScript($script:discoveryCode)
        $script:discovery=[pscustomobject]@{ PowerShell=$worker; Handle=$worker.BeginInvoke(); Started=(Get-Date); TimedOut=$false; PreviousSwitch=$previousSwitch; PreviousNic=$previousNic }
        Set-DiscoveryControls $true
        Log 'Reading NICs and Hyper-V in the background...'
        $discoveryTimer.Start()
    } catch {
        $script:discovery=$null; $worker.Dispose(); Set-DiscoveryControls $false
        Log "Cannot start discovery: $($_.Exception.Message)"
    }
}
$form.Add_FormClosed({
    $discoveryTimer.Stop(); $discoveryTimer.Dispose()
    if ($script:discovery) { [void]$script:discovery.PowerShell.BeginStop($null,$null) }
})
$form.Add_Shown({ Refresh })
[void]$form.ShowDialog()
