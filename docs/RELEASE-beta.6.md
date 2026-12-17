# ZATCA TLS Compatibility Tool — v1.0.0-beta.6

Fix for the reported failed branch installation: Windows on that machine lacked the `OwningProcess` property in the TCP connection object, although Nginx configuration and signed OpenSSL preparation succeeded. The new checker obtains the actual IPv4/IPv6 TCP listening endpoints from .NET Framework, and cross-checks numeric PID rows from the operating system netstat executable. It is independent of the localized TCP state label and refuses to treat uncertain ownership as a free port. It never force-stops another service.

The bilingual UI and verified TLS policy remain unchanged. Download the new standalone EXE on the **affected branch only**. If the previous setup rolled back cleanly and the GUI reports Ready to install, pause invoice synchronization, take a snapshot, then select Install. If it reports a conflict or unknown state, investigate before retrying. Do not reinstall a currently working branch just to adopt this fix.

**Validation:** parser cases (IPv4/IPv6, localized state, missing PID, unrelated listeners), actual ephemeral loopback socket ownership, and Windows Server 2022 full lifecycle are checked by the release workflow. The fix still needs validation on the affected Server 2012 R2 machine. Actual reboot and invoice POST remain unverified. Only the local TLS certificate is renewed, not CSID. This is an unsigned independent beta EXE; verify SHA-256 before running.

## العربية

إصلاح مشكلة غياب الخاصية OwningProcess ببعض السيرفرات القديمة. تم تغيير طريقة فحص مالك المنفذ دون تعطيل الحماية أو إلغاء التحقق من الشهادات. جرّب الإصدار في الفرع الذي فشل فقط، ولا تعد تركيب الربط في الفرع العامل. إذا ظهرت حالة تعارض، لا تحذف خدمات أو شهادات يدوياً؛ راجع آثار التراجع أولاً.
