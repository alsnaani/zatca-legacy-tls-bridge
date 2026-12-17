#requires -Version 4.0
# Offline only: parse source, evaluate the pure configuration renderer, test public PEM digest.
$ErrorActionPreference='Stop'
$repoRoot=Split-Path -Parent $PSScriptRoot
$asts=@{}
foreach($name in @('Relay.ps1','Prepare-Payload.ps1','tests\Test-Source.ps1','tests\Test-PortOwnership.ps1','gui\Build.ps1')){
    $tokens=$null; $errors=$null
    $path=Join-Path $repoRoot $name
    $ast=[System.Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$errors)
    if(@($errors).Count -gt 0){throw ("Parser errors in $name : "+($errors | Out-String))}
    $asts[$name]=$ast
    Write-Host "PASS: parsed $name"
}
$functionAst=$asts['Relay.ps1'].FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Config'},$true)
if(@($functionAst).Count -ne 1){throw 'Expected one Config renderer'}
# Only this isolated, pure renderer is evaluated, not the installer or watcher.
. ([scriptblock]::Create($functionAst[0].Extent.Text))
$Root='C:\Program Files\ZATCA-TLS-Relay-Auto'
$cfg=Config 'g-00112233445566778899aabbccddeeff' '192.0.2.53'
foreach($required in @(
    'listen 127.0.0.1:443 ssl;',
    'access_log off;',
    'proxy_ssl_verify on;',
    'proxy_ssl_server_name on;',
    'proxy_ssl_name gw-fatoora.zatca.gov.sa;',
    'proxy_next_upstream off;',
    'proxy_buffering off;',
    'proxy_request_buffering off;',
    'proxy_pass https://$zatca_target;',
    'location ~ ^/e-invoicing/core/invoices/(reporting|clearance)/single$',
    'location / { return 404; }',
    'resolver 192.0.2.53 ipv6=off',
    'C:/Program Files/ZATCA-TLS-Relay-Auto/private/g-00112233445566778899aabbccddeeff/local.key'
)){
    if(-not $cfg.Contains($required)){throw "Missing invariant: $required"}
}
if($cfg -match 'proxy_ssl_verify\s+off|listen\s+(0\.0\.0\.0|\[::\]|443\s)|__DNS__|__P__|__GEN__'){throw 'Unsafe or unresolved config'}
$rejected=$false
try{Config 'bad-generation' '192.0.2.53' | Out-Null}catch{$rejected=$true}
if(-not $rejected){throw 'Invalid generation should be rejected'}
$hash=(Get-FileHash -LiteralPath (Join-Path $repoRoot 'payload\globalsign-r46.pem') -Algorithm SHA256).Hash
if($hash -ne 'DCC1A6246E13880CA5B73EF547E082DD0401E4D8837B6D211BE82F7BE791AC65'){throw 'Public CA bundle hash mismatch'}
Write-Host 'PASS: loopback, trust, allowlist, retry and pinned CA checks. No system changes or API requests.' -ForegroundColor Green
