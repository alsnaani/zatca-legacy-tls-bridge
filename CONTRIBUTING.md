# Contributing

Thank you for helping engineers maintain safe legacy ERP integrations.

1. Check existing issues and discuss substantial changes.
2. Fork the repository and create a focused branch.
3. Use Windows PowerShell 4.0-compatible syntax in runtime scripts. Preserve CRLF for batch files and the exact R46 PEM bytes.
4. Run the offline tests in Windows PowerShell:
   ```powershell
   .\tests\Test-Source.ps1
   ```
5. For installer or TLS changes, follow the [lab validation checklist](docs/VALIDATION.md). Do not test real invoice submissions without authorization.
6. Submit a pull request describing behavior, risks, tested platforms and remaining limitations.

Do not commit vendor executables, installers, real invoices, client identifiers, keys, private certificates, passwords, CSID credentials, or logs. Keep verification and loopback scope intact. A change that disables upstream verification or opens the listener to other hosts is out of scope.

Contributions to original code and documentation are under the repository's MIT license. Third-party dependencies retain their own licenses.
