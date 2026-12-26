# Dependency preparation and integrity

The project uses the exact versions from the maintainer's reported successful manual setup. Dependencies are not fetched at runtime by the SYSTEM supervisor. Downloaded archives are not committed to Git. Preparation pins their SHA256 and rejects changes; no signature/verification bypass is provided.

| Item | Exact source | SHA256 |
| --- | --- | --- |
| Nginx Windows ZIP | [nginx-1.31.11.zip](https://nginx.org/download/nginx-1.31.11.zip) | `1913c83d49159b2624106da6337095d34d835056ce585b91dd3aa76178f16538` |
| Nginx EXE inside ZIP | `nginx-1.31.11/nginx.exe` | `c83bcbc9b1d22f371dc6a24c0ed2b93386487f3d998419418bc9f39d441ffece` |
| OpenSSL Windows installer | [OpenSSL-x64-hybridCRT-4.1.1.msi](https://github.com/openssl/installer/releases/download/publish/4.1.1-2/OpenSSL-x64-hybridCRT-4.1.1.msi) | `a28d0e3e607bc5bef0138644e2ea8db0d5acd1d7bc0a408341ede2323b9dab04` |
| GlobalSign Root R46, DER fingerprint | [GlobalSign root certificate repository](https://support.globalsign.com/ca-certificates/root-certificates/globalsign-root-certificates) | `4fa3126d8d3a11d1c4855a4f807cbad6cf919d3a5a88b03bea2c6372d93c40c9` |
| Bundled public R46 PEM bytes | `payload/globalsign-r46.pem` | `dcc1a6246e13880ca5b73ef547e082dd0401e4d8837b6d211be82f7be791ac65` |

The OpenSSL installer digest matches the publisher's [release metadata](https://github.com/openssl/installer/releases/tag/publish/4.1.1-2) (verified 17 December 2026). The Nginx archive and executable digests are recorded from the maintainer-supplied archive, not a separately authenticated vendor hash. Before production use, independently validate the vendor's [PGP signature](https://nginx.org/download/nginx-1.31.11.zip.asc) and [signing keys](https://nginx.org/en/pgp_keys.html); matching a recorded digest alone does not establish publisher authenticity. The public R46 certificate is from the Mozilla trust bundle and its fingerprint matches the previously examined authority chain. It is not a private certificate or key.

## Automatic / offline preparation

Run `Prepare.cmd` from the extracted source directory on a supported Windows computer. Alternatively, download the two exact packages independently, verify their signatures and hashes, then run in PowerShell (no administrator rights required):

```powershell
.\Prepare-Payload.ps1 -NginxZip "C:\Downloads\nginx-1.31.11.zip" -OpenSSLInstaller "C:\Downloads\OpenSSL-x64-hybridCRT-4.1.1.msi"
```

The script extracts fixed entries only, including the original Nginx library license notices. It checks hashes before and after preparation. Transfer the entire prepared directory to the server through an authorized secure channel. Keep the extraction directory restricted to administrators before starting privileged setup.

If OpenSSL is already installed in the expected vendor path, setup verifies and copies its signed executable and libraries. Otherwise it verifies the official MSI, creates an administrative image inside the protected relay directory, copies the signed CLI and DLLs, then removes the temporary package/image. It does not install OpenSSL globally, modify PATH, install a FIPS provider, or claim FIPS validation. The MSI and binaries must have a valid Authenticode signature and expected publisher identity. If the legacy OS cannot validate the publisher, setup stops; do not import arbitrary roots to force a signature to pass. The original EXE-based bundle was superseded by this MSI extraction approach after the vendor's unattended installer failed at its fipsinstall custom action in the lab.

New vendor versions, roots or hashes require code review, compatibility checks and a new release. No automatic upgrade to unpinned executables is implemented.


## Dependency review — 26 December 2026

- [Nginx downloads](https://nginx.org/en/download.html) and [security advisories](https://nginx.org/en/security_advisories.html) list 1.31.11 as the current mainline release. The v1.0.3 release workflow gates publication on an independent verification of the pinned archive and detached signature against public keys obtained from the [official key list](https://nginx.org/en/pgp_keys.html). This supplements, not replaces, the SHA256 checks.
- [OpenSSL's 22 December 2026 advisory](https://openssl-library.org/news/vulnerabilities-4.1/) lists three low-severity issues with fixes identified for 4.1.2 (and corresponding fixes for some other branches). The official [Windows installer releases](https://github.com/openssl/installer/releases) still list publish/4.1.1-2 as the latest packaged MSI at review time. Do not equate the separate local OpenSSL CLI with the OpenSSL version compiled into Nginx. The CLI handles small, locally generated certificates; the relay uses HTTPS, not DTLS, and verifies the upstream certificate. This does not constitute a complete vulnerability assessment of embedded OpenSSL or a claim that the libraries are fully patched. Revisit both vendor packages when verified updates become available.
- No third-party repackaged binary or self-signed code-signing certificate has been substituted.
