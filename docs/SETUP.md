# Setting up a show laptop

## Prepare the uplink

Use Windows 11 Pro or Enterprise x64. In Turn Windows features on or off, select Hyper-V Platform and Hyper-V Management Tools, including the PowerShell module. Restart. On Windows Home the separate Windows Hypervisor Platform option cannot supply the switch management commands.

Connect a wired Ethernet adapter. USB Ethernet can work if the driver passes tags. Have the network operator allow the tagged VLANs and multiple source MAC addresses on the switch port. Avoid forcing one VLAN ID on the physical adapter. Record the original IP settings and native network before changing a live rig.

## Example with two isolated networks

Suppose playback uses VLAN 20 and lighting uses VLAN 30. Substitute addresses assigned by your network operator.

1. Open VlanDesk as administrator at the laptop. Select the physical NIC. If an external switch already uses it, select that switch in step 2. Otherwise create one. Expect a short interruption. Verify the shared host connection before continuing.
2. Check the switch name carefully. Changing the NIC dropdown alone does not move an existing switch. Enter 20,30 and review the proposed adapters.
3. Select the row ending in -20 and open Edit selected VLAN IP settings. Clear DHCP and enter 192.168.20.50 and /24. Leave gateway and DNS blank for this isolated example. Apply. Repeat for -30 with 192.168.30.50 and /24.
4. Bind each application to the corresponding address. Test a known peer on each network separately, then test both together. Hyper-V shows Access for each virtual port because it adds and removes tags on the physical uplink.

For DHCP networks leave automatic addressing enabled. A static subnet can also be entered as 255.255.255.0. Use comma-separated IPv4 DNS servers if needed. Avoid competing default gateways. Applying replaces the selected adapter's manual IPv4 addresses and default gateways.

## Troubleshooting and recovery

- Empty NIC list or discovery timeout? Check Device Manager and the cable, restart after enabling Hyper-V, then refresh. Refresh reads configuration only.
- No DHCP lease or a 169.254 address? Check the allowed VLAN list, DHCP service and adapter driver. Test with an assigned static address on that VLAN if available.
- Wrong network selected? Check application binding, subnet overlap and default routes in Windows IP settings.
- To undo setup, record any static settings and remove only the VlanDesk rows you created. Closing the app leaves adapters in place. Remove an unused external switch separately in Hyper-V Manager after checking VM and host dependencies. Restore the original NIC settings if necessary.
