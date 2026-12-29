# Troubleshooting

## Before changing the server

Take a VM snapshot and pause invoice synchronization. Check the existing listener and hosts mapping. Do not overwrite another bridge, IIS, or any unrelated service.

```powershell
Test-NetConnection gw-fatoora.zatca.gov.sa -Port 443
Get-NetTCPConnection -LocalPort 443 -State Listen -ErrorAction SilentlyContinue
Get-CimInstance Win32_OperatingSystem | Select-Object Caption, Version
```

`TcpTestSucceeded: True` means TCP is reachable; ICMP ping may fail even when HTTPS is reachable. TCP success does not prove TLS or API availability.

An ordinary direct GET to the Fatoora reporting endpoint may return HTTP 405 (expected; the API accepts POST). A Schannel handshake error is different: HTTP was not reached. Diagnose certificates, date/time, DNS, policy and the negotiated suites before deciding this relay is necessary. A successful GET cannot prove successful POST authorization, invoice validation, or compliance.

## Setup reports that port 443 is in use

The tool will not stop an existing server or rewrite a non-managed hosts entry. Schedule a maintenance window, inventory the previous setup and its startup task, and migrate or remove it using the original documented procedure. Do not kill unknown processes. This release has no automatic migration from the manually configured relay.

## Missing OwningProcess during setup
If beta.5 rolls back with “The property 'OwningProcess' cannot be found on this object”, use v1.0.0 or later on the affected server. The new ownership checker does not require the NetTCPIP CIM OwningProcess field. For a read-only check, run `netstat -ano` and inspect which process owns a listener on TCP 443. Do not stop a process or delete certificates merely because it appears in the list. If the GUI shows a conflict or incomplete managed state after rollback, inspect the existing configuration before retrying. Do not reinstall a working branch just to apply this fix.

## Download or Authenticode error

Use offline preparation on a modern supported Windows PC, inspect the official vendor signature/hash and transfer the full folder. If the target cannot validate the official OpenSSL signature, resolve the certificate trust or do not install. Never disable certificate validation.

## Diagnostic response is not 405

A 502/504 may indicate DNS, upstream reachability or TLS verification failure. A 403/429 or unexpected HTML response may originate from the upstream gateway; this tool does not bypass gateway policies. Inspect sanitized logs and check the official service or integration provider. Do not retry invoices blindly.

## Startup or renewal

Run Setup.cmd and choose 1 to inspect status. Option 2 sends a repair request to the managed SYSTEM supervisor, and option 3 requests local certificate renewal. Verify the task and logs if the request times out.

```powershell
Get-ScheduledTask -TaskName 'ZATCA-TLS-Relay-Auto'
Get-Content "$env:ProgramFiles\ZATCA-TLS-Relay-Auto\logs\manager.log" -Tail 30
```

If certificate rotation or rollback fails, take the relay out of service during a maintenance window and inspect state with the maintainer. Never share keys, credentials, invoice content, device IDs or unredacted logs publicly.

## Remove

Use Setup.cmd → option 4 and type REMOVE. Removal attempts to gracefully drain the managed relay, removes only its own hosts entry and generated certificates, and unregisters its own task. The original OpenSSL installation is intentionally left intact. Direct TLS may still fail on the original unsupported OS. If cleanup is incomplete, inspect records and restore from your snapshot instead of deleting all root certificates or services.

## Contact support

If a setup or maintenance operation fails, use **Copy details** (نسخ الخطأ) and review the copied report. Remove any customer or secret information, then send it manually to **[alsnaani@gmail.com](mailto:alsnaani@gmail.com)**. Clicking the support email opens a draft without diagnostic data. No automatic log upload is performed.

## Interrupted setup and Element not found (v1.0.1)

Close older setup windows, pause invoice synchronization, and launch the new EXE. If the incomplete directory can be verified as inactive and protected, **Recover / install** is offered. Confirm to preserve it under a unique `ZATCA-TLS-Relay-Auto.incomplete-...` sibling folder and prepare a fresh installation. If certificate artifacts, other tasks, processes, hostname mappings or a listening port are found, recovery is refused; do not delete the directory or any certificates manually.

If the ScheduledTasks registration provider fails, v1.0.1 attempts a native XML-based registration only when no task already exists. A damaged or disabled Windows Task Scheduler service may still require administrator repair. Copy the full diagnostic details (phase, line, HRESULT and error ID) to support after removing sensitive information. The test only sends diagnostic GET requests.

### Registered task settings rejected (v1.0.2)

On a Server 2012 R2 / PowerShell 4 field test, v1.0.1 successfully created the task but then failed its registered-settings check. v1.0.2 validates the task XML using the documented settings and duration semantics, records each diagnostic setting and attempts native re-registration only for a newly created, verified, stopped task. If the task is not proven to be safe to replace, the operation stops. The precise divergent setting on the affected server was not captured in v1.0.1.


## DNS preflight on an IPv6-advertised DNS network (1.0.4)

If v1.0.3 reports `No existing network DNS resolver returned a public ZATCA address`, use v1.0.5. Some routers advertise DNS solely via IPv6, although the existing IPv4 default gateway also answers DNS. The tool now tries configured IPv4 DNS first and then verifies existing IPv4 default gateways by querying only the ZATCA hostname. It never writes adapter, IP, DNS or route settings and does not redirect DNS to any hardcoded third-party resolver. If neither configured IPv4 DNS nor a default gateway returns public A records, preflight still stops safely. This is not a general IPv6-only network implementation (a reachable IPv4 gateway that answers DNS or configured IPv4 DNS is required).

## CouldNotAutoloadMatchingModule / Get-NetRoute (1.0.5)

Use v1.0.5 if v1.0.4 reports that NetTCPIP could not be loaded. The discovery code no longer invokes Get-NetRoute or Get-DnsClientServerAddress and instead reads adapter configuration with WMI and .NET. For read-only diagnosis, run `Get-WmiObject Win32_NetworkAdapterConfiguration -Filter "IPEnabled=True" | Select-Object Description,DNSServerSearchOrder,DefaultIPGateway`. If both enumeration providers fail or no candidate answers the validated direct DNS query, preflight stops with diagnostic warnings. Do not change the server IP or reinstall network modules just to work around this error.
