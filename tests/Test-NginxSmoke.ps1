#requires -Version 4.0
# Real HTTPS GET smoke test, no hosts change or trusted-root installation.
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:RUNNER_OS -ne 'Windows'){throw 'GitHub-hosted disposable Windows runner required'}
$repo=Split-Path -Parent $PSScriptRoot
$tokens=$null; $errors=$null
$ast=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $repo 'Relay.ps1'),[ref]$tokens,[ref]$errors)
if(@($errors).Count){throw 'Relay source has parser errors'}
foreach($fn in @('Test-IPv4Literal','Test-ResolverIPv4','Test-PublicIPv4','Get-PublicDnsAddresses','Test-ZatcaResolver','Get-ResolverWmiAdapters','Get-ResolverDotNetInterfaces','Get-ResolverCandidates','Resolver','Config')){
    $f=$ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $fn},$true)
    if(@($f).Count -ne 1){throw "Missing function: $fn"}
    . ([scriptblock]::Create($f[0].Extent.Text))
}
function Say([string]$message){Write-Host $message}
$HostName='gw-fatoora.zatca.gov.sa'
$Root=Join-Path $env:RUNNER_TEMP ('zatca-smoke-'+[Guid]::NewGuid().ToString('N'))
$gen='g-'+[Guid]::NewGuid().ToString('N')
$private=Join-Path $Root ('private\'+$gen)
foreach($d in @($Root,(Join-Path $Root 'conf'),(Join-Path $Root 'logs'),(Join-Path $Root 'temp'),(Join-Path $Root 'temp\client'),(Join-Path $Root 'temp\proxy'),(Join-Path $Root 'private'),$private)){New-Item -ItemType Directory -Path $d -Force | Out-Null}
$sslPaths=@("$env:ProgramFiles\Git\usr\bin\openssl.exe","$env:ProgramFiles\Git\mingw64\bin\openssl.exe")
$sslCommand=Get-Command openssl.exe -ErrorAction SilentlyContinue
if($sslCommand){$sslPaths+=@($sslCommand.Source)}
$ssl=@($sslPaths | Where-Object {Test-Path -LiteralPath $_} | Select-Object -First 1)
if($ssl.Count -ne 1){throw 'OpenSSL client is not available on the runner'}
$ssl=$ssl[0]
function Invoke-SSL([string[]]$a){
    $previous=$ErrorActionPreference; $ErrorActionPreference='Continue'
    try{$result=& $ssl @a 2>&1;$code=$LASTEXITCODE}finally{$ErrorActionPreference=$previous}
    if($code -ne 0){throw ('OpenSSL failed: '+($result | Out-String))}
    $result
}
function Test-LocalGet([string]$path,[int]$expectedStatus,[string]$serverName=$HostName){
    # curl constructs the HTTP request, avoiding text encoding and CRLF conversion
    # differences in the Windows openssl s_client console input stream.
    $curl=Join-Path $env:ProgramFiles 'Git\mingw64\bin\curl.exe'
    if(-not (Test-Path $curl)){$curl=Join-Path $env:SystemRoot 'System32\curl.exe'}
    if(-not (Test-Path $curl)){throw 'curl client unavailable'}
    $body=Join-Path $Root 'body.txt'
    $previous=$ErrorActionPreference; $ErrorActionPreference='Continue'
    try {
        $raw=& $curl --silent --show-error --noproxy '*' --http1.1 --tlsv1.2 --tls-max 1.2 --cacert (Join-Path $private 'local.crt') --connect-to ($HostName+':443:127.0.0.1:18443') --max-time 60 --output $body --write-out '%{http_code}' ('https://'+$HostName+$path) 2>&1
        $status=$LASTEXITCODE
    }finally{$ErrorActionPreference=$previous}
    if($status -ne 0){throw ('Verified TLS curl client failed: '+($raw | Out-String))}
    $code=[int](($raw | Out-String).Trim())
    Write-Host "Verified TLS 1.2 request to $path returned HTTP $code"
    if($code -ne $expectedStatus){throw "Expected HTTP $expectedStatus, received $code"}
    if($expectedStatus -eq 405 -and (Get-Content $body -Raw) -notmatch 'Only the POST method is supported'){throw 'Unexpected GET diagnostic response'}
}
$nginx=Join-Path $Root 'nginx.exe'
$nginxArgs='-p "'+($Root.Replace('\','/')+'/')+'" -c conf/relay.conf'
$started=$false
try {
    Copy-Item (Join-Path $repo 'payload\nginx.exe') $nginx
    Copy-Item (Join-Path $repo 'payload\globalsign-r46.pem') (Join-Path $Root 'private\globalsign-r46.pem')
    if((Get-FileHash $nginx -Algorithm SHA256).Hash -ne 'C83BCBC9B1D22F371DC6A24C0ED2B93386487F3D998419418BC9F39D441FFECE'){throw 'Nginx digest mismatch'}
    $cnf=Join-Path $Root 'conf\test-openssl.cnf'
    Set-Content -LiteralPath $cnf -Value "[req]`n[dn]" -Encoding ASCII
    Invoke-SSL @('version') | Write-Host
    Invoke-SSL @('genpkey','-algorithm','RSA','-pkeyopt','rsa_keygen_bits:3072','-out',(Join-Path $private 'local.key')) | Out-Null
    Invoke-SSL @('req','-new','-x509','-key',(Join-Path $private 'local.key'),'-sha256','-days','1','-subj','/CN=ZATCA CI Smoke Test','-config',$cnf,'-addext',('subjectAltName=DNS:'+$HostName),'-addext','basicConstraints=critical,CA:FALSE','-addext','keyUsage=critical,digitalSignature,keyEncipherment','-addext','extendedKeyUsage=serverAuth','-out',(Join-Path $private 'local.crt')) | Out-Null
    Invoke-SSL @('verify','-CAfile',(Join-Path $private 'local.crt'),'-verify_hostname',$HostName,'-purpose','sslserver',(Join-Path $private 'local.crt')) | Write-Host
    $dns=Resolver
    $cfg=(Config $gen $dns).Replace('listen 127.0.0.1:443 ssl;', 'listen 127.0.0.1:18443 ssl;')
    Set-Content -LiteralPath (Join-Path $Root 'conf\relay.conf') -Value $cfg -Encoding ASCII
    $p=Start-Process $nginx -ArgumentList ('-t '+$nginxArgs) -WorkingDirectory $Root -Wait -PassThru -NoNewWindow
    if($p.ExitCode -ne 0){throw 'Nginx config test failed'}
    if(Get-NetTCPConnection -LocalPort 18443 -State Listen -ErrorAction SilentlyContinue){throw 'Test port already in use'}
    Start-Process $nginx -ArgumentList $nginxArgs -WorkingDirectory $Root -WindowStyle Hidden | Out-Null
    $started=$true
    for($i=0;$i -lt 20;$i++){if(Get-NetTCPConnection -LocalPort 18443 -State Listen -ErrorAction SilentlyContinue){break}; Start-Sleep -Milliseconds 500}
    if(-not (Get-NetTCPConnection -LocalPort 18443 -State Listen -ErrorAction SilentlyContinue)){throw 'Nginx did not start'}
    Test-LocalGet '/not-an-invoice-route' 404
    Write-Host 'LAB PASS: exact Nginx binary, local certificate, legacy-compatible TLS cipher and path allowlist.'
    Test-LocalGet '/e-invoicing/core/invoices/reporting/single' 405
    Write-Host 'LAB PASS: verified upstream TLS to ZATCA and expected HTTP 405 for a non-mutating GET.'
}finally{
    if($started){
        Start-Process $nginx -ArgumentList ('-s quit '+$nginxArgs) -WorkingDirectory $Root -Wait -NoNewWindow
        Start-Sleep -Seconds 1
    }
    # The only certificate/key created was inside this disposable test directory.
    if(Test-Path $Root){Remove-Item $Root -Recurse -Force -ErrorAction SilentlyContinue}
}
