# Contributing to VlanDesk

Fork the repository, create a branch and open a pull request against main. Describe the problem, your change and how you tested it. Run the build and smoke test in the README. Keep compiled binaries out of pull requests.

For UI changes, include a screenshot with private details removed. For network changes, include a mocked regression test and state which scenarios you tested on hardware. Use an isolated test network and check that unrelated adapters retain their settings.

For bugs, include the VlanDesk version, Windows edition, NIC model, steps to reproduce and the redacted activity log. Remove customer names, network details and credentials. Avoid posting sensitive security reports publicly.

Follow the [organization rules](https://github.com/ShowReadyTools/.github/blob/main/CONTRIBUTING.md). Changes require passing CI and maintainer approval. Only GitHub Actions builds release downloads. See the [security policy](https://github.com/ShowReadyTools/.github/blob/main/SECURITY.md) for private reporting.

## Development and releases

VlanDesk.ps1 contains the WinForms interface, background discovery and network operations. Launcher.cs starts Windows PowerShell with the embedded script. Build.ps1 compiles the x64 launcher with app.manifest for elevation. Rebuild after editing the script.

Run the README commands in Windows PowerShell 5.1. Smoke.ps1 replaces the network providers with fixtures. Extend those fixtures for discovery failures and UI changes. Before testing writes on a spare wired setup, record the initial addresses and routes. Verify add, refresh, static IP, DHCP, removal and recovery. Confirm unrelated adapters are unchanged.

The organization requires scripts/test.sh and scripts/build.sh on macOS. These run parser checks and cross-compile the launcher with Mono. That artifact lacks the Windows elevation manifest and is discarded. Only Windows runs the WinForms checks and builds release files. Neither CI job validates tagged traffic.

After merge and passing CI, maintainers tag the reviewed main commit with a version such as v2.4.0. The Release workflow builds from source on Windows and publishes a ZIP plus SHA256SUMS.txt. Verify the ZIP digest and contents before announcing it.
