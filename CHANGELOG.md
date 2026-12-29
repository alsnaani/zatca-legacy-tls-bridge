# Changelog

## 1.0.5 — 2026-12-29

- Fix preflight on Server 2012 R2 when NetTCPIP cannot autoload (field report: CouldNotAutoloadMatchingModule).
- Discover existing DNS servers and gateways through independent read-only WMI and .NET network interface providers, without Get-NetRoute or Get-DnsClientServerAddress. Preserve verified configured DNS priority and deduplicate candidates.
- Add diagnostic warnings for provider and DNS query failures, plus offline tests with unavailable providers and legacy DNS records. Keep upstream verification and network settings intact.

## 1.0.4 — 2026-12-29

- Fix DNS discovery on Windows Server 2012 R2 when the router advertises DNS only via IPv6 (reported field configuration).
- Prefer existing configured IPv4 DNS; otherwise try only the existing IPv4 default gateways and require verified public A answers for the exact ZATCA hostname. No Windows adapter, IP, DNS, gateway or route settings are changed.
- Accept both legacy QueryType/IP4Address and modern Type/IPAddress records. Reject private, loopback and other non-public A records. Keep dynamic hostname resolution, verified upstream TLS and the existing invoice proxy restrictions.
- Add isolated DNS regression tests for fallback, DNS address changes, priority, unsafe results and no hardcoded external DNS.

## 1.0.3 — 2026-12-26

- Atomically write state and maintenance configuration; test failed replacement.
- Verify certificate trust cleanup and restored TLS after failed renewal; retain recovery artifacts on uncertainty.
- Refuse rollback task modification when creation was not confirmed; validate status and connection under the maintenance lock.
- Verify the official Nginx detached PGP signature before releasing.
- Document dependency advisories, upgrade and antivirus reporting limitations.

## 1.0.2 — 2026-12-20

- Fix the legacy scheduled-task validation path: inspect registered Task Scheduler XML, interpret documented defaults, and compare timeout durations semantically rather than requiring exact strings.
- If registration succeeds but settings validation fails, verify the identity and stopped state of the task just created by this invocation, remove only that task, and retry with native schtasks.exe. No overwrite of pre-existing tasks.
- Log the actual boot trigger, enabled/demand-start flags, execution limit, concurrency and restart settings.
- Regression tests cover ISO zero-duration variations, omitted defaults, unsafe settings, and a real post-registration rejection followed by native re-registration and full relay lifecycle. Target-server retest remains required.

## 1.0.1 — 2026-12-20

- Detect early interrupted setup without a state file; after explicit consent, preserve a verified inactive protected folder under a unique sibling backup name and install afresh. Refuse existing tasks, hosts mappings, listeners, certificate artifacts and unrecognized or unsafe paths.
- Keep the original scheduler registration method and fall back to native schtasks.exe with a Task Scheduler 2.0 XML definition, if the original provider fails before creating a task. Inspect and control the exact managed task through the native COM API.
- Verify SYSTEM startup task identity and settings; preserve existing artifacts when rollback cannot prove cleanup is safe.
- Report operation phase, source line, HRESULT, error ID, and real Windows build during setup. Manifest recognizes Windows 8.1 and Windows 10.
- Add bilingual recovery state and consent; no changes to upstream TLS verification, relay allowlist or invoice data handling. Field retesting on the two affected servers is required.

## 1.0.0 — 2026-12-17

- First stable independent project release after maintainer-reported successful operation on three Windows Server 2012 R2 installations.
- Add bilingual Copy details / نسخ الخطأ action and support email alsnaani@gmail.com.
- Remove beta and hosted test-system labels from the main interface; preserve the relay engine, repaired legacy TCP port ownership and verified TLS policy.
- Diagnostics remain local until the user reviews and manually sends them.


## 1.0.0-beta.6

- Fix a reported legacy-server installation rollback caused by missing Get-NetTCPConnection OwningProcess.
- Cross-check TCP listener endpoints via .NET Framework and numeric netstat PID output, independently of localized connection-state labels. Reject incomplete owner information or any unrelated listener.
- Add IPv4/IPv6 parser, fail-closed, and real loopback ownership tests; preserve the UI and TLS policy.


## 1.0.0-beta.5

- Display “Developed by Ahmed Al-Sanaani” in the header of both Arabic and English interfaces.
- Preserve the beta.4 design, runtime, configuration, local certificate and startup task.


## 1.0.0-beta.4

- Adopt the maintainer-approved display name ZATCA TLS Compatibility Tool / أداة توافق الربط مع هيئة الزكاة.
- Preserve the validated visual layout, author credit, installed relay path, scheduled task, TLS configuration and existing repository URL.
- Publish preview images only when CI produces distinct, nonblank renderings.


## 1.0.0-beta.3

- Fix clipped text and controls with measured font-aware layout and scrollable adaptive content.
- Larger fonts, manually mirrored Arabic positions, and clearer About dialog.
- Add multilingual viewport and DPI-equivalent layout tests. Relay engine unchanged.


## 1.0.0-beta.2

- Standalone x64 WinForms manager (Arabic/English), targeting .NET Framework 4.5.1.
- Embedded pinned offline dependency payload; admin-only staging and explicit confirmation for changes.
- Added noninteractive read-only status and verified management commands; retained the CLI fallback.
- Server 2012 R2 and real invoice acceptance remain unverified.


## Unreleased — lab improvements

- GitHub-hosted Windows Server 2022 integration tested the actual relay installation, real non-mutating ZATCA HTTPS GET (405), SYSTEM supervisor, local TLS renewal, task stop/start and uninstall.
- Official unattended OpenSSL MSI installation failed during the vendor fipsinstall custom action (1603 / 1722). Signed administrative extraction worked; setup now stages the required signed CLI locally rather than a global vendor installation. The corrected workflow [passed from a clean lab](https://github.com/alsnaani/zatca-legacy-tls-bridge/actions/runs/50023975053).
- Added independent Nginx smoke workflow on an isolated loopback port.
- Actual Windows Server 2012 R2 and OS reboot remain untested.

## 1.0.0-beta.1 — 2026-12-17

Initial public source preview:

- Local Nginx TLS bridge with a restricted Fatoora gateway and exact invoice routes.
- Dependency preparation from official pinned vendor URLs, including offline preparation.
- Administrator installation and verification via a non-mutating diagnostic GET.
- Intended SYSTEM startup supervision, manual and automatic local TLS leaf renewal, repair and scoped uninstall.
- Machine certificate trust change and loopback hosts mapping with explicit consent.
- English and Arabic documentation, security policy, diagnostics and lab checklist.
- Offline PowerShell parser/configuration checks for CI.

The manual workaround was reported working; automated installation, renewal, reboot and cleanup remain unverified on Server 2012 R2. Do not treat this beta as production-ready. No third-party binary release asset is supplied.
