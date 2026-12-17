# Publishing releases

The source is publicly available under MIT. Stable v1.0.0 is a community release and is unsigned. It is not official ZATCA software or a certification of all legacy systems. Current packages are built/tested by the GitHub Actions release workflow.

## Historical initial beta process

1. Review the [validation checklist](VALIDATION.md) and record results and gaps.
2. Confirm source CI is green on the commit to release.
3. On GitHub, open **Releases → Draft a new release**.
4. Choose a new tag such as `v1.0.0-beta.1` against the reviewed commit.
5. Title: `ZATCA Legacy TLS Bridge v1.0.0-beta.1`.
6. Copy the relevant [changelog](../CHANGELOG.md) entry to the description, include the known limitations, and mark it as a **pre-release**.
7. GitHub provides source ZIP and tar.gz archives automatically. Do not attach unpublished private data or a prebuilt executable bundle unless its provenance, redistribution terms and lab validation have been independently verified.

## Portable installer bundle

Prepare on a trusted, supported Windows workstation with verified vendor archives; include `Setup.cmd`, `Relay.ps1`, preparation scripts, documentation, the pinned public root, and all required vendor license notices. Record the SHA256 for the resulting archive and publish it alongside the asset. Do not include an installation's generated private directory, local certificates, keys, logs, state files, or credentials. Verify the archive on a clean machine before release.

Do not mark an installer stable until the full target-server lab checklist passes. Future dependency changes require review rather than silently accepting a new binary or certificate.

## Stable releases

Use the pinned release workflow, build and test the GUI on the hosted Windows runner, check dependency hashes and signature, test the full lifecycle for runtime changes, generate SHA256SUMS.txt and publish a new immutable version. Keep field-test scope and remaining limitations explicit.
