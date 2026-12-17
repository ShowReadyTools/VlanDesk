# Contributing to VlanDesk

Fork the repository, create a branch and open a pull request against main. Describe the problem, your change and how you tested it. Run the build and smoke test in the README. Keep compiled binaries out of pull requests.

For UI changes, include a screenshot with private details removed. For network changes, include a mocked regression test and state which scenarios you tested on hardware. Use an isolated test network and check that unrelated adapters retain their settings.

For bugs, include the VlanDesk version, Windows edition, NIC model, steps to reproduce and the redacted activity log. Remove customer names, network details and credentials. Avoid posting sensitive security reports publicly.

Follow the [organization rules](https://github.com/ShowReadyTools/.github/blob/main/CONTRIBUTING.md). Changes require passing CI and maintainer approval. Only GitHub Actions builds release downloads. See the [security policy](https://github.com/ShowReadyTools/.github/blob/main/SECURITY.md) for private reporting.
