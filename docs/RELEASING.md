# Publishing releases

The source is available publicly under MIT. An official, signed, tested binary distribution is **not** yet available.

## Initial beta release

1. Review the [validation checklist](VALIDATION.md) and record results and gaps.
2. Confirm source CI is green on the commit to release.
3. On GitHub, open **Releases → Draft a new release**.
4. Choose a new tag such as `v1.0.0-beta.1` against the reviewed commit.
5. Title: `ZATCA Legacy TLS Bridge v1.0.0-beta.1`.
6. Copy the relevant [changelog](../CHANGELOG.md) entry to the description, include the known limitations, and mark it as a **pre-release**.
7. GitHub provides source ZIP and tar.gz archives automatically. Do not attach unpublished private data or a prebuilt executable bundle unless its provenance, redistribution terms and lab validation have been independently verified.

## Future portable installer bundle

Prepare on a trusted, supported Windows workstation with verified vendor archives; include `Setup.cmd`, `Relay.ps1`, preparation scripts, documentation, the pinned public root, and all required vendor license notices. Record the SHA256 for the resulting archive and publish it alongside the asset. Do not include an installation's generated private directory, local certificates, keys, logs, state files, or credentials. Verify the archive on a clean machine before release.

Do not mark an installer stable until the full target-server lab checklist passes. Future dependency changes require review rather than silently accepting a new binary or certificate.
