# Validation and release readiness

Status: **1.0.5 — stable independent project release, not ZATCA/production-certified.** The maintainer reported successful operation on three Windows Server 2012 R2 installations on 17 December 2026. On 19–20 December two additional servers reported an incomplete setup and an Element not found error after a successful HTTPS diagnostic. One OS screenshot confirmed build 9600. On 20 December, the affected server confirmed Windows Server 2012 R2 build 9600 with PowerShell 4.0: task registration succeeded but the registered-settings check rejected the definition; exact divergent field was not logged in v1.0.1. The v1.0.2 fixes require follow-up field tests.

| Check | Current evidence |
| --- | --- |
| Legacy Schannel TLS failure / modern curl success | Reported by maintainer in original troubleshooting |
| Manually configured Nginx relay | Maintainer reported actual invoice synchronization resumed |
| Uploaded vendor file integrity | Hashes checked; OpenSSL package digest matched official publisher metadata |
| Local test certificate and exact public R46 fingerprint | Verified in the build environment with OpenSSL |
| Hosted Windows Server 2022 lifecycle | [Passed](https://github.com/alsnaani/zatca-legacy-tls-bridge/actions/runs/50037909495): signed MSI preparation from a clean lab, verified GET 405, SYSTEM task, renewal, task stop/start, uninstall |
| Official OpenSSL silent installation | Failed with 1603 / 1722 at vendor fipsinstall action; signed MSI administrative extraction succeeded; the corrected local CLI staging path also passed the full lifecycle run |
| Automated scripts on Server 2012 R2 | Maintainer-reported successful operation on three installations; OS build details not collected |
| Reboot, automatic expiry-based renewal, rollback and repair | Pending; manual renewal, task restart and uninstall passed on Server 2022 |
| Clearance endpoint and accounting reconciliation | Pending independent testing |
| CI parser/config checks | [Passed](https://github.com/alsnaani/zatca-legacy-tls-bridge/actions/runs/50023975197) (17 December 2026) |
| Independent Nginx TLS smoke test | [Passed](https://github.com/alsnaani/zatca-legacy-tls-bridge/actions/runs/50023975145): verified local TLS, disallowed path 404, real ZATCA GET 405; no system trust/hosts changes |

## Additional validation checklist

- [ ] Snapshot a clean Windows Server 2012 R2 x64 VM with the intended PowerShell version.
- [ ] Verify file hashes, Authenticode publisher, Nginx vendor signing information.
- [ ] Test setup with and without preinstalled official OpenSSL.
- [ ] Confirm only loopback 443 is listening, only the intended hostname mapping exists, and generated key files and scheduled executable paths are inaccessible to non-admin users.
- [ ] Test startup task under SYSTEM, reboot and admin logoff.
- [ ] Confirm TLS hostname and chain verification; check that a wrong CA fails closed.
- [ ] Check expected 405 diagnostic response; confirm no POST is sent by setup.
- [ ] In an authorized environment, submit a single test invoice through the ERP; reconcile response and identifiers. Test clearance separately.
- [ ] Test manual renewal, automatic renewal threshold, rollback on failure, and old certificate cleanup.
- [ ] Test occupied port, existing hosts mapping, DNS failure, missing files, bad hashes, expired certificate, and partial install.
- [ ] Test uninstall, including preservation of unrelated hosts lines, certificates and services.
- [ ] Confirm no invoice data, auth headers, secrets, or private keys appear in logs or Git.
- [ ] Document results with OS build, exact dependencies, and sanitized excerpts.

Source CI checks parsing and configuration without API requests. The separate hosted integration and release workflows test privileged lifecycle operations using only an authorized diagnostic GET, not a real invoice. Field results on the three systems are reported by the maintainer.


## v1.0.3 checks

Release publication is gated by independent Nginx PGP and SHA256 verification, PowerShell parsing, isolated atomic-write and mocked renewal fault tests, GUI build/layout tests, and both normal and scheduler-fallback Windows lifecycle tests. Check the [Actions records](https://github.com/alsnaani/zatca-legacy-tls-bridge/actions) for the exact release commit. Field results on the new version and independent antivirus analysis remain pending.


## v1.0.4 DNS field report and checks

The maintainer's Server 2012 R2 PowerShell 4.0 diagnostic on 29 December 2026 showed an empty IPv4 DNS server list, IPv6 link-local DNS, a working public A answer from Windows DNS, and a working public A answer when explicitly querying the existing IPv4 default gateway. This explains the v1.0.3 preflight failure. The new fallback uses the verified existing gateway solely as the relay's resolver; it does not change Windows network settings. Offline tests simulate the legacy DNS record shape and gateway fallback, address changes, configured resolver priority and rejected unsafe results. The hosted release also exercises the existing normal lifecycle and scheduler recovery. Retest the new EXE on the reported 2012 R2 system; the hosted lab is not that server.

## v1.0.5 legacy module availability

A follow-up report on 29 December 2026 showed v1.0.4 failing before installation because PowerShell 4.0 could not autoload NetTCPIP (Get-NetRoute). The replacement discovery uses read-only WMI Win32_NetworkAdapterConfiguration and .NET NetworkInterface APIs; neither modern enumeration cmdlet is required. Regression tests force both modern cmdlets to throw and simulate WMI/.NET failures independently, duplicate gateway addresses, disconnected adapters and invalid DNS answers. The direct Resolve-DnsName validation remains required; no DNS settings are written. Hosted tests do not establish success on the reported physical Server 2012 R2 system.
