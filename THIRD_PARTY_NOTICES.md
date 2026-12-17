# Third-party notices

The repository's MIT license applies to original project code and documentation, not third-party products. Executables are downloaded separately from official vendor locations and are not vendored in this repository.

- **Nginx for Windows** — [nginx.org](https://nginx.org/en/docs/windows.html), 1.31.11. The original package includes Nginx, OpenSSL, PCRE and zlib license files. Preparation extracts and preserves these notices.
- **OpenSSL Library Windows installer** — [openssl/installer](https://github.com/openssl/installer), release `publish/4.1.1-2`. OpenSSL is licensed under the Apache License 2.0; the installer and bundled dependencies may have additional terms. Refer to the vendor distribution and accompanying notices.
- **GlobalSign Root R46** — publicly distributed CA certificate from the Mozilla root trust bundle; the public certificate is included for fixed upstream verification. See [GlobalSign's root repository](https://support.globalsign.com/ca-certificates/root-certificates/globalsign-root-certificates). No private keys are distributed.

If publishing a binary bundle, independently verify publisher provenance and redistribution terms and include all applicable license and copyright notices. See [dependency versions and hashes](docs/DEPENDENCIES.md).
