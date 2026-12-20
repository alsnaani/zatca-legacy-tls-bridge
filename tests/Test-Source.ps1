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

# No task registration: verify the independent, XML-based scheduler fallback.
$xmlAst=$asts['Relay.ps1'].FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Watch-TaskXml'},$true)
if(@($xmlAst).Count -ne 1){throw 'Expected one task XML renderer'}
. ([scriptblock]::Create($xmlAst[0].Extent.Text))
[xml]$task=Watch-TaskXml 'C:\Program Files\A&B' 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' '-File "C:\Program Files\A&B\Relay.ps1" -Mode Watch'
$ns=New-Object Xml.XmlNamespaceManager($task.NameTable)
$ns.AddNamespace('t','http://schemas.microsoft.com/windows/2004/02/mit/task')
foreach($expect in @(
    @('//t:UserId','S-1-5-18'),@('//t:RunLevel','HighestAvailable'),@('//t:BootTrigger/t:Enabled','true'),
    @('//t:ExecutionTimeLimit','PT0S'),@('//t:MultipleInstancesPolicy','IgnoreNew'),
    @('//t:RestartOnFailure/t:Interval','PT1M'),@('//t:RestartOnFailure/t:Count','3'),
    @('//t:WorkingDirectory','C:\Program Files\A&B'),@('//t:Arguments','-File "C:\Program Files\A&B\Relay.ps1" -Mode Watch')
)){
    $node=$task.SelectSingleNode($expect[0],$ns)
    if(-not $node -or $node.InnerText -cne $expect[1]){throw "Task XML invariant failed: $($expect[0])"}
}
Write-Host 'PASS: native task XML boot trigger, SYSTEM principal, restart settings and escaped action strings.'

# Regression: legacy XML may normalize an unlimited duration or omit a default.
# Reject real nonzero timeouts, disabled triggers and unsafe concurrency, not harmless formatting.
foreach($name in @('Read-TaskXmlValue','Test-TaskDuration','Get-WatchConfiguration')){
    $definition=$asts['Relay.ps1'].FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true)
    if(@($definition).Count -ne 1){throw "Missing pure task validator: $name"}
    . ([scriptblock]::Create($definition[0].Extent.Text))
}
$sample=Watch-TaskXml 'C:\Program Files\Test' 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' '-File "C:\Program Files\Test\Relay.ps1" -Mode Watch'
foreach($zero in @('PT0S','PT0H','PT0M','P0DT0H0M0S','PT0.000S')){
    $report=Get-WatchConfiguration ($sample.Replace('<ExecutionTimeLimit>PT0S</ExecutionTimeLimit>',"<ExecutionTimeLimit>$zero</ExecutionTimeLimit>"))
    if(-not $report.Valid){throw "Semantically zero limit rejected ($zero): $($report.Issues)"}
}
$defaults=$sample.Replace('<Enabled>true</Enabled>','').Replace('<AllowStartOnDemand>true</AllowStartOnDemand>','').Replace('<MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>','')
if(-not (Get-WatchConfiguration $defaults).Valid){throw 'Documented schema defaults were not accepted'}
$bad=@(
    $sample.Replace('<ExecutionTimeLimit>PT0S</ExecutionTimeLimit>',''),
    $sample.Replace('<ExecutionTimeLimit>PT0S</ExecutionTimeLimit>','<ExecutionTimeLimit>PT72H</ExecutionTimeLimit>'),
    $sample.Replace('<ExecutionTimeLimit>PT0S</ExecutionTimeLimit>','<ExecutionTimeLimit>PT1S</ExecutionTimeLimit>'),
    $sample.Replace('<Enabled>true</Enabled>','<Enabled>false</Enabled>'),
    $sample.Replace('<AllowStartOnDemand>true</AllowStartOnDemand>','<AllowStartOnDemand>false</AllowStartOnDemand>'),
    $sample.Replace('<MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>','<MultipleInstancesPolicy>Parallel</MultipleInstancesPolicy>'),
    $sample.Replace('<BootTrigger>','<LogonTrigger>').Replace('</BootTrigger>','</LogonTrigger>'),
    $sample.Replace('<Count>3</Count>','<Count>1</Count>')
)
foreach($invalid in $bad){
    $report=Get-WatchConfiguration $invalid
    if($report.Valid){throw 'Unsafe or incorrect task configuration accepted'}
}
Write-Host 'PASS: semantic task XML validation accepts equivalent zero durations and documented defaults; rejects finite timeouts and invalid startup settings.'
