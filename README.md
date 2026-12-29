# ZATCA TLS Compatibility Tool

**Maintenance release 1.0.5:** [Download the standalone bilingual EXE](https://github.com/alsnaani/zatca-legacy-tls-bridge/releases/tag/v1.0.5) (x64, .NET Framework 4.5.1, Windows Desktop Experience). No dependency download or ZIP extraction is needed for the EXE. The portable ZIP/Setup.cmd remains available. The EXE is unsigned; verify its SHA-256.

**Updating:** a new EXE does not automatically replace an existing active installation. To apply engine fixes, plan a maintenance window, snapshot, pause synchronization, remove the old managed relay, install the new one, and verify invoice delivery. See [security guidance for antivirus alerts](SECURITY.md#antivirus-and-executable-authenticity).

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Release: 1.0.5](https://img.shields.io/badge/release-1.0.5-green.svg)](https://github.com/alsnaani/zatca-legacy-tls-bridge/releases/tag/v1.0.5)
[![Platform](https://img.shields.io/badge/target-Windows%20Server%202012%20R2-0078D4.svg)](docs/VALIDATION.md)

**A local TLS compatibility bridge for legacy ERP integrations with Saudi Arabia's ZATCA Fatoora invoice APIs — without changing application source code.**

[العربية](README.ar.md) · [Installation](#quick-start) · [Troubleshooting](docs/TROUBLESHOOTING.md) · [Security](SECURITY.md) · [Validation](docs/VALIDATION.md) · [Release guide](docs/RELEASING.md)

> [!WARNING]
> **Independent community software.** The maintainer reports successful operation on three Windows Server 2012 R2 installations. This is a stable project release, not official ZATCA software or a native Schannel update. It does not make an end-of-support operating system secure. Migrate to a supported OS when possible; see [validation](docs/VALIDATION.md) for the scope of testing.

## Why this exists

Some legacy .NET ERP applications could no longer negotiate HTTPS with the Fatoora API, even when TCP port 443 was reachable and TLS 1.2 was enabled. A typical error was:

```text
The request was aborted: Could not create SSL/TLS secure channel.
Schannel event 36887: fatal alert 40 (handshake failure)
```

In the maintainer's troubleshooting, updating the GlobalSign certificate chain was insufficient. A current curl build using a separate TLS library could connect using `ECDHE-RSA-AES128-GCM-SHA256` while the Windows TLS stack could not. Microsoft documents that the corresponding ECDHE-RSA-GCM suites were introduced with Windows 10 and Windows Server 2016 ([Microsoft Learn](https://learn.microsoft.com/en-us/windows-server/security/tls/tls-schannel-ssp-changes-in-windows-10-and-windows-server)). A TLS error alone does not establish that all failures have this cause.

## How it works

```mermaid
flowchart LR
    A["Legacy ERP<br/>Windows Schannel"] -->|"TLS 1.2"| B["Local Nginx<br/>127.0.0.1:443"]
    B -->|"Verified modern TLS<br/>OpenSSL - real DNS"| C["ZATCA Fatoora<br/>gw-fatoora.zatca.gov.sa"]
```

- Resolves only the Fatoora gateway hostname to a loopback listener on the local server.
- Negotiates a compatible TLS 1.2 cipher locally and uses modern TLS to the real gateway; both hostname and upstream certificate chain are verified.
- Generates a separate, hostname-scoped self-signed TLS **leaf** certificate, with its private key restricted to Administrators and SYSTEM.
- Supports the production invoice reporting and clearance routes only. Does not change invoices, sign XML, issue CSIDs or obtain OTPs.
- Sets up a startup task and an intended automatic renewal cycle for the local certificate (90-day validity; renewal attempted with 21 days remaining).
- Refuses to overwrite an existing port-443 listener or unrelated hosts entry.
- When configured IPv4 DNS is missing or unusable, tries existing IPv4 default gateways as relay-only DNS resolvers after verifying public A answers. Does not change Windows IP, DNS, routes or adapter settings; Nginx continues to resolve the actual hostname dynamically.

## Quick start

**Target:** Windows Server 2012 R2 x64, Windows PowerShell 4.0 or later, local administrator access, outbound HTTPS and working DNS. Use an isolated test VM/snapshot first. Pause invoice synchronization during initial setup and removal.

1. Download the [source ZIP](https://github.com/alsnaani/zatca-legacy-tls-bridge/archive/refs/heads/main.zip) and extract every file into a folder accessible only to the administrator.
2. Double-click **Setup.cmd**. It prepares the pinned Nginx and OpenSSL packages from their official HTTPS download locations if needed, then requests administrator elevation.
3. Review the local certificate trust and hosts-file change, then enter `Y` to consent. If OpenSSL is absent, setup verifies the official MSI and stages its signed CLI from an administrative image in the protected relay directory (no global PATH or FIPS installation).
4. Wait for the result. A successful setup probe reports `PASS` and the expected **HTTP 405** to a diagnostic GET request.
5. Check one real invoice using your ERP's normal workflow, then verify the startup task and behavior after a scheduled server reboot. A GET 405 does **not** prove successful invoice reporting or clearance.

### Offline preparation (recommended for legacy servers)

If the server cannot download from GitHub/nginx.org, double-click **Prepare.cmd** on a supported Windows computer, then transfer the **entire prepared folder** to the isolated server and run **Setup.cmd** there. Preparation does not install software or need administrator rights. Never run privileged setup from a shared writable folder.

To use previously downloaded vendor packages, see [dependency preparation and integrity checks](docs/DEPENDENCIES.md). The source repository intentionally contains no third-party executable installers.

### Maintenance

Run **Setup.cmd** again on a managed installation.

| Option | Action |
| --- | --- |
| 1 | Verify the local TLS connection and display startup-task status |
| 2 | Rediscover DNS and attempt to repair/restart the managed relay |
| 3 | Request immediate local TLS certificate renewal |
| 4 | Remove the managed task, local certificate and hosts entry |
| 0 | Exit |

Installed path: `%ProgramFiles%\ZATCA-TLS-Relay-Auto`  
Startup task: `ZATCA-TLS-Relay-Auto`  
Logs: `logs\manager.log` and `logs\nginx-error.log` beneath the installed path.

## Scope and limitations

| Component | Behavior |
| --- | --- |
| Reporting | `/e-invoicing/core/invoices/reporting/single` |
| Clearance | `/e-invoicing/core/invoices/clearance/single` (requires separate real-world validation) |
| Listener | IPv4 loopback only; not intended for other machines |
| Upstream | Specifically `gw-fatoora.zatca.gov.sa`, with SNI and verification enabled |
| Other API paths | Rejected; onboarding and CSID endpoints on this hostname will not work through this bridge |
| Certificate renewal | Local transport certificate only; **not** ZATCA CSID renewal |
| HTTP request limit | 10 MiB |
| Retry policy | No Nginx upstream retry; use ERP reconciliation before resubmitting |
| OS | Workaround only; Windows Server 2012 R2 remains obsolete |

> [!IMPORTANT]
> The local bridge terminates TLS and can see invoice contents and authentication headers in its process memory before re-encrypting them. Do not deploy on an untrusted or shared server. A trusted leaf certificate is added to the machine's root store; protect its key and remove it when the workaround is no longer needed. Upstream chain verification is intentionally restricted to GlobalSign Root R46; a future CA change may interrupt service. It must not be bypassed.

## Repository layout

```text
Setup.cmd                Launch setup / maintenance
Prepare.cmd              Prepare official dependencies on a modern PC
Prepare-Payload.ps1       Download and validate pinned dependencies
Relay.ps1                 Install, supervise, test, renew and remove
payload/                  Public pinned GlobalSign R46 root only (in Git)
docs/                     Dependencies, troubleshooting, validation
tests/                    Offline parser/configuration checks
.github/                  CI and contribution templates
```

## Technical support

Email: **[alsnaani@gmail.com](mailto:alsnaani@gmail.com)** (Ahmed Al-Sanaani). Use **Copy details** in the application, review and redact the report, then paste it into your email. The tool does not send logs automatically. Do not send customer invoice contents, keys, credentials, CSID secrets or tax identifiers.

## Contributing

Issues and pull requests are welcome, especially **sanitized testing reports on Windows Server 2012 R2**, TLS compatibility findings and installer reliability improvements. Review [CONTRIBUTING.md](CONTRIBUTING.md) and [SECURITY.md](SECURITY.md) first. Do not post invoice data, taxpayer numbers, secrets, CSIDs or private keys.

## License and credits

Original project code and documentation: [MIT](LICENSE), copyright Ahmed Mohammed Ali Al-sanaani. Nginx, the official OpenSSL MSI and the public CA certificate have their own licensing and provenance; see [third-party notices](THIRD_PARTY_NOTICES.md).

Built as an independent community workaround for engineers supporting legacy Saudi e-invoicing installations. No affiliation, endorsement or certification from ZATCA, Microsoft, Nginx or OpenSSL is implied.

### Compatibility with unavailable network enumeration modules

On Server 2012 R2, v1.0.4 can fail when NetTCPIP cannot autoload. v1.0.5 reads existing adapter DNS and gateway addresses through WMI and .NET instead, with independent fallbacks. It still verifies each candidate with a direct DNS query, using the existing configured IPv4 DNS before a verified gateway. No network configuration is changed.
