## First public beta — Windows Server 2012 R2 x64 compatibility trial

**Experimental compatibility workaround; not an official ZATCA or Microsoft product.** This does not update Windows Schannel, weaken certificate validation, or renew a ZATCA CSID. The relay terminates TLS locally and verifies a new TLS connection to the official service. Use only on a server you administer, with authorization to process the invoices. Prefer a supported Windows version.

### Download and run
1. Download the prepared Windows x64 ZIP and optionally verify its SHA-256 using the accompanying `SHA256SUMS.txt`.
2. Extract **all** files to a local folder (not a network share). On a test server or after a backup/snapshot, double-click `Setup.cmd` and approve elevation.
3. Choose install/repair from the manager and review the local trust/hostname changes before confirming. The package contains pinned Nginx and signed OpenSSL MSI dependencies; no dependency download is required on the legacy server.
4. Use the manager to diagnose connectivity, renew the local certificate, or uninstall. Verify one authorized invoice in your ERP and reconcile the response before processing the queue.

If a former hand-configured relay is listening on port 443, the installer must not replace it automatically. Resolve that conflict during a maintenance window, preserving the previous configuration.

### Validation
- [Source checks passed](https://github.com/alsnaani/zatca-legacy-tls-bridge/actions/runs/50023975197).
- [Isolated Nginx TLS smoke test passed](https://github.com/alsnaani/zatca-legacy-tls-bridge/actions/runs/50023975145): expected HTTP 405 from the real Reporting GET endpoint; unsupported paths rejected.
- [Windows Server 2022 clean-VM lifecycle passed](https://github.com/alsnaani/zatca-legacy-tls-bridge/actions/runs/50023975053): verified signed MSI, installation, diagnostic GET, SYSTEM task, renewal, task stop/start and uninstall.
- **Server 2012 R2 end-to-end testing, actual Windows reboot, automatic expiry-based renewal and real invoice POST remain pending.** HTTP 405 is connectivity evidence, not proof of invoice acceptance. Clearance requires separate testing.
- See [validation checklist](https://github.com/alsnaani/zatca-legacy-tls-bridge/blob/main/docs/VALIDATION.md) and [security guidance](https://github.com/alsnaani/zatca-legacy-tls-bridge/blob/main/SECURITY.md).

### Third-party dependencies
Nginx for Windows 1.31.11 ([distribution](https://nginx.org/download/nginx-1.31.11.zip), [source](https://nginx.org/download/nginx-1.31.11.tar.gz)), OpenSSL Windows MSI 4.1.1 ([publisher release](https://github.com/openssl/installer/releases/tag/publish/4.1.1-2), [installer source](https://github.com/openssl/installer), [OpenSSL source](https://github.com/openssl/openssl)), GlobalSign Root R46. Vendor packages are unmodified; licenses are included. Project source is MIT. Generated keys, local certificates, invoices and credentials are not distributed.

### بالعربية
إصدار تجريبي أول لتجربة الربط على Windows Server 2012 R2 ‏64-bit. حمّل ملف ZIP الجاهز وفك الضغط بالكامل ثم شغّل `Setup.cmd` ووافق على صلاحيات المسؤول وتغييرات الثقة المحلية بعد مراجعتها. يدعم المدير التشخيص وتجديد شهادة الربط المحلية والإزالة وإعداد التشغيل مع بدء النظام. نجحت الاختبارات على Server 2022، ولم يُختبر بعد المثبت الآلي أو إعادة التشغيل الفعلية على Server 2012 R2. لا يمثل هذا تجديدًا لشهادة CSID الصادرة من الهيئة. خذ نسخة احتياطية قبل التجربة ولا تُعطّل التحقق من الشهادات.
