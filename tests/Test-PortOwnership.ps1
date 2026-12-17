#requires -Version 4.0
# No administrative modifications. Tests parser, fail-closed behavior and
# ownership of ephemeral loopback sockets using the same functions as setup.
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
$repoRoot=Split-Path -Parent $PSScriptRoot
$tokens=$null; $errors=$null
$ast=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $repoRoot 'Relay.ps1'),[ref]$tokens,[ref]$errors)
if(@($errors).Count -gt 0){throw 'Relay source parse error.'}
foreach($name in @('Convert-ListenerRows','Port-Listeners','Running')){
    $fn=@($ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true))
    if($fn.Count -ne 1){throw "Expected exactly one $name function."}
    . ([scriptblock]::Create($fn[0].Extent.Text))
}
$v4=New-Object Net.IPEndPoint([Net.IPAddress]::Loopback,443)
$v6=New-Object Net.IPEndPoint([Net.IPAddress]::IPv6Any,443)
$lines=@(
    ' TCP 127.0.0.1:443 0.0.0.0:0 LISTENING 456',
    ' TCP [::]:443 [::]:0 EN ECOUTE 789',
    ' TCP 127.0.0.1:443 127.0.0.1:5555 ESTABLISHED 999',
    ' TCP 0.0.0.0:444 0.0.0.0:0 LISTENING 999',
    ' UDP 0.0.0.0:443 *:* 999'
)
$rows=@(Convert-ListenerRows $lines @($v4,$v6) 443)
if($rows.Count -ne 2 -or @($rows | Where-Object {$_.LocalAddress -eq '127.0.0.1' -and $_.OwningProcess -eq 456}).Count -ne 1 -or @($rows | Where-Object {$_.LocalAddress -eq '::' -and $_.OwningProcess -eq 789}).Count -ne 1){throw 'Parser did not recover IPv4/IPv6 PID without OwningProcess CIM fields.'}
$rejected=$false
try{Convert-ListenerRows @('TCP 127.0.0.1:443 0.0.0.0:0 LISTENING') @($v4) 443 | Out-Null}catch{$rejected=$true}
if(-not $rejected){throw 'Missing PID was not rejected.'}
# Validate ownership policy independently: existing other service is never accepted.
$script:FakeRows=@([PSCustomObject]@{LocalAddress='127.0.0.1';LocalPort=443;OwningProcess=456})
function Owned-Nginx { [PSCustomObject]@{ProcessId=456} }
$realPortListeners=${function:Port-Listeners}
function Port-Listeners {$script:FakeRows}
if(-not (Running)){throw 'Managed listener was not recognized.'}
$script:FakeRows+= [PSCustomObject]@{LocalAddress='::';LocalPort=443;OwningProcess=789}
if(Running){throw 'Unmanaged listener was mistakenly accepted.'}
$script:FakeRows=@([PSCustomObject]@{LocalAddress='127.0.0.1';LocalPort=443;OwningProcess=789})
if(Running){throw 'Unrelated loopback process was mistakenly accepted.'}
Set-Item Function:\Port-Listeners -Value $realPortListeners
Write-Host 'PASS: localized IPv4/IPv6 PID parsing, missing PID fails closed, and unmanaged listeners rejected.'
# Exercise the real legacy-compatible lookup with sockets we own. No port 443
# binding, no firewall changes and no API traffic are needed for these tests.
$addresses=@([Net.IPAddress]::Loopback)
if([Net.Sockets.Socket]::OSSupportsIPv6){$addresses+= [Net.IPAddress]::IPv6Loopback}
foreach($address in $addresses){
    $listener=New-Object Net.Sockets.TcpListener($address,0)
    try{
        $listener.Start()
        $port=$listener.LocalEndpoint.Port
        $actual=@(Port-Listeners $port)
        if(@($actual | Where-Object {$_.LocalAddress -eq $address.IPAddressToString -and $_.OwningProcess -eq $PID}).Count -lt 1){throw "Unable to verify actual local TCP listener owner: $address"}
        Write-Host "PASS: real loopback TCP listener owner verified ($address)."
    }finally{$listener.Stop()}
}
