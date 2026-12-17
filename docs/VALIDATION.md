# Validation and release readiness

Status: **1.0.0-beta.1 — source preview, not production-certified.**

| Check | Current evidence |
| --- | --- |
| Legacy Schannel TLS failure / modern curl success | Reported by maintainer in original troubleshooting |
| Manually configured Nginx relay | Maintainer reported actual invoice synchronization resumed |
| Uploaded vendor file integrity | Hashes checked; OpenSSL package digest matched official publisher metadata |
| Local test certificate and exact public R46 fingerprint | Verified in the build environment with OpenSSL |
| Hosted Windows Server 2022 lifecycle | [Passed](https://github.com/alsnaani/zatca-legacy-tls-bridge/actions/runs/50023975053): signed MSI preparation from a clean lab, verified GET 405, SYSTEM task, renewal, task stop/start, uninstall |
| Official OpenSSL silent installation | Failed with 1603 / 1722 at vendor fipsinstall action; signed MSI administrative extraction succeeded; the corrected local CLI staging path also passed the full lifecycle run |
| Automated scripts on Server 2012 R2 | Not yet run end-to-end |
| Reboot, automatic expiry-based renewal, rollback and repair | Pending; manual renewal, task restart and uninstall passed on Server 2022 |
| Clearance endpoint and accounting reconciliation | Pending independent testing |
| CI parser/config checks | [Passed](https://github.com/alsnaani/zatca-legacy-tls-bridge/actions/runs/50023975197) (17 December 2026) |
| Independent Nginx TLS smoke test | [Passed](https://github.com/alsnaani/zatca-legacy-tls-bridge/actions/runs/50023975145): verified local TLS, disallowed path 404, real ZATCA GET 405; no system trust/hosts changes |

## Required lab checklist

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

The project CI checks Windows PowerShell parsing and configuration invariants without running privileged setup or touching ZATCA. A passing CI job is not evidence that an actual legacy server is compatible.
