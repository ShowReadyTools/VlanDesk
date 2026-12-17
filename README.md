# VlanDesk

Connect a Windows laptop to several tagged networks over one Ethernet cable. Each VLAN appears as a separate Windows adapter with its own IPv4 settings. No guest VM is needed.

For example, enter `10,20,30-32` to create five adapters. Hyper-V adds the tags on the wire. Your applications can use the Windows interfaces directly.

**Windows only.** The macOS CI runner checks cross-compilation. Only the Windows runner produces a release. See the [field guide](docs/SETUP.md) for a worked example, troubleshooting and recovery.

## Before you start

Use Windows 11 Pro or Enterprise x64 with administrator access. Enable Hyper-V, including the platform and PowerShell management tools, in Windows Features and restart. Windows Hypervisor Platform alone is insufficient. Use a wired NIC that supports tagged traffic and configure the upstream switch port to carry the requested VLANs.

## Quick start

1. Download the Windows x64 ZIP from [Releases](https://github.com/ShowReadyTools/VlanDesk/releases/latest), extract it and run VlanDesk.exe, or build it below. The executable is unsigned. Review the source before granting administrator access.
2. Select your Ethernet adapter. Reuse an existing external switch on that NIC or create one locally. Creation can briefly disconnect the laptop. Check the shared host adapter afterward.
3. Confirm the selected switch, enter your VLAN IDs and review the list. Each operation supports up to 128 distinct IDs from 1 through 4094.
4. Select a VlanDesk adapter and edit its IP settings. Choose DHCP or enter a static address, subnet mask or prefix, optional gateway and DNS servers. Applying replaces manual IPv4 addresses and default gateways on that adapter. Leave the gateway blank on isolated networks.
5. Check connectivity on each VLAN before relying on it at a show. Refresh reads NICs, switches and host VLAN assignments. It does not test connectivity.

Removing a VLAN adapter discards its IP settings. Removing the external switch is a separate operation in Hyper-V Manager. Check for other users of that switch first.

## Build and test

In Windows PowerShell 5.1 on x64 Windows, run from the repository root.

```powershell
.\Build.ps1
.\Smoke.ps1
```

The build uses the Windows .NET Framework compiler. Launcher.cs embeds VlanDesk.ps1 in VlanDesk.exe and runs it through Windows PowerShell. The smoke test uses simulated network data and briefly opens a dialog. It does not validate traffic or apply settings to real NICs.

See [Contributing](CONTRIBUTING.md) to report bugs or propose changes.


## License

[MIT](LICENSE).

