# Bilingual Windows GUI — standalone offline EXE

Download **ZATCA-Legacy-TLS-Bridge.exe**, verify its SHA-256 using the accompanying SHA256SUMS.txt, then double-click and approve elevation. The EXE contains the pinned Nginx executable, signed OpenSSL MSI, pinned public CA, license notices, and the original PowerShell relay engine. No download or global OpenSSL installation is required. The executable itself is not Authenticode-signed; review the source and verify the release digest before running.

- Arabic / English switch, live local status, local certificate expiry, and About screen crediting Ahmed Mohammed Ali Al-Sanaani with a GitHub project link.
- Install, verify, refresh, repair/restart, renew local TLS certificate, uninstall.
- Explicit confirmation for local trust, hosts mapping and SYSTEM startup task changes. Existing unmanaged port/hostname conflicts are not overwritten.
- Standalone WinForms x64 executable compiled against .NET Framework 4.5.1 reference assemblies. Windows Server 2012 R2 with graphical shell is the intended target. Server Core users can use the separate portable ZIP and original Setup.cmd.
- Compatible with the existing managed beta.1 installation; the GUI does not replace the previous watcher automatically.

**Beta — independent project, not a ZATCA/Microsoft product.** Pause invoice synchronization during modifications and take a backup/snapshot. Modern hosted Windows Server 2022 smoke/lifecycle tests are not proof of actual compatibility on Server 2012 R2. Actual OS reboot, real invoice POST, and automated expiry-based renewal are not certified. GET 405 only confirms connectivity. Local certificate renewal is not CSID renewal. Other paths on the ZATCA hostname remain blocked.

## العربية

نزّل ملف EXE مباشرة، تحقق من البصمة، ثم انقر عليه نقراً مزدوجاً ووافق على صلاحية المسؤول. لا حاجة لفك الضغط أو تنزيل المكتبات. اختر اللغة من أعلى النافذة. عند التثبيت راجع تغيير ملف hosts والثقة المحلية ومهمة بدء التشغيل. يمكنك فحص الربط، إعادة تشغيله، تجديد شهادة النقل المحلية أو إزالته. إذا كان وسيط يدوي سابق يستخدم المنفذ 443 فلن تستبدله الأداة. لا تستخدمه للمزامنة الفعلية قبل اختبار السيرفر وأخذ نسخة احتياطية.

## Dependencies and licenses

Nginx for Windows 1.31.11 ([distribution](https://nginx.org/download/nginx-1.31.11.zip), [source](https://nginx.org/download/nginx-1.31.11.tar.gz)), OpenSSL Windows MSI 4.1.1 ([publisher release](https://github.com/openssl/installer/releases/tag/publish/4.1.1-2), [installer source](https://github.com/openssl/installer), [OpenSSL source](https://github.com/openssl/openssl)), GlobalSign Root R46. Original vendor licenses are embedded and also available in the portable ZIP. Original project code is MIT. See SECURITY.md and docs/VALIDATION.md.
