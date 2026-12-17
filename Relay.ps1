#requires -Version 4.0
param([ValidateSet('Menu','Watch','Lab','Status','Install','Verify','Repair','Renew','Remove')][string]$Mode='Menu',[switch]$ConfirmChanges)
Set-StrictMode -Version 2
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$HostName='gw-fatoora.zatca.gov.sa'
$TaskName='ZATCA-TLS-Relay-Auto'
$Marker='# ZATCA-TLS-Relay-Auto'
$Root=Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'ZATCA-TLS-Relay-Auto'
$StateFile=Join-Path $Root 'state.json'
$Nginx=Join-Path $Root 'nginx.exe'
$SSL=Join-Path $Root 'openssl-bin\openssl.exe'
$HostsFile=Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
$Prefix=($Root.Replace('\','/') + '/')
$Conf=Join-Path $Root 'conf\relay.conf'
$Utf8=New-Object System.Text.UTF8Encoding($false)
$Latin=[Text.Encoding]::GetEncoding(28591)
$Pin='4FA3126D8D3A11D1C4855A4F807CBAD6CF919D3A5A88B03BEA2C6372D93C40C9'
$AdminSid='S-1-5-32-544'; $SystemSid='S-1-5-18'
# Source version: 1.0.0-beta.6 (Windows Server 2012 R2 target; lab validation required)

function Assert-Admin {
    $id=[Security.Principal.WindowsIdentity]::GetCurrent()
    $p=New-Object Security.Principal.WindowsPrincipal($id)
    if(-not $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Run Setup.cmd and accept UAC.'}
    if(-not [Environment]::Is64BitProcess){throw 'Use 64-bit Windows PowerShell.'}
}
function Say([string]$m){Write-Host $m -ForegroundColor Cyan}
function Log([string]$m){
    if(Test-Path (Join-Path $Root 'logs')){
        try { $f=Join-Path $Root 'logs\manager.log'; if((Test-Path $f) -and (Get-Item $f).Length -gt 262144){Clear-Content -LiteralPath $f}; Add-Content -LiteralPath $f -Value ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss')+' '+$m) -Encoding UTF8 } catch {}
    }
}
function Hash([string]$path,[string]$expected){
    if(-not (Test-Path -LiteralPath $path -PathType Leaf)){throw "File missing: $path"}
    if((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $expected){throw "SHA256 mismatch: $path"}
}
function SafePath([string]$path){
    $item=Get-Item -LiteralPath $path -Force
    if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Reparse point not permitted: $path"}
}
function Protect-Root {
    if(Test-Path $Root){throw "Installation directory already exists. Refusing to overwrite: $Root"}
    New-Item -ItemType Directory -Path $Root | Out-Null
    $acl=New-Object Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true,$false)
    $admin=New-Object Security.Principal.SecurityIdentifier($AdminSid)
    $system=New-Object Security.Principal.SecurityIdentifier($SystemSid)
    $acl.SetOwner($admin)
    foreach($sid in @($admin,$system)){
        $rule=New-Object Security.AccessControl.FileSystemAccessRule($sid,'FullControl','ContainerInherit,ObjectInherit','None','Allow')
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $Root -AclObject $acl
    foreach($d in @('conf','logs','temp','temp\client','temp\proxy','private','licenses')){New-Item -ItemType Directory -Path (Join-Path $Root $d) | Out-Null}
}
function Normalize-Owners {
    # Use the Administrators group rather than the installing user's SID. This
    # also lets SYSTEM enforce the same owner allowlist after a restart.
    $all=@(Get-Item $Root -Force)+@(Get-ChildItem $Root -Force -Recurse)
    foreach($i in $all){
        if($i.FullName -ieq (Join-Path $Root 'manager.lock')){continue}
        SafePath $i.FullName
        $acl=Get-Acl -LiteralPath $i.FullName
        $owner=$acl.GetOwner([Security.Principal.SecurityIdentifier]).Value
        if($owner -notin @($AdminSid,$SystemSid)){
            $acl.SetOwner((New-Object Security.Principal.SecurityIdentifier($AdminSid)))
            Set-Acl -LiteralPath $i.FullName -AclObject $acl
        }
    }
}
function Assert-Managed {
    SafePath $Root
    if(-not (Test-Path $StateFile)){throw 'Existing directory is not a recognized managed installation.'}
    # Check all managed objects: SYSTEM task must never use user-writable code or key files.
    $all=@(Get-Item $Root -Force)+@(Get-ChildItem $Root -Force -Recurse)
    foreach($i in $all){
        if($i.FullName -ieq (Join-Path $Root 'manager.lock')){continue}
        if(-not (Test-Path -LiteralPath $i.FullName)){continue}
        SafePath $i.FullName
        $acl=Get-Acl -LiteralPath $i.FullName
        $owner=$acl.GetOwner([Security.Principal.SecurityIdentifier]).Value
        if($owner -notin @($AdminSid,$SystemSid)){throw "Unexpected owner: $($i.FullName)"}
        foreach($r in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])){
            if($r.AccessControlType -eq 'Allow' -and ($r.FileSystemRights -band 0x500D0156) -and $r.IdentityReference.Value -notin @($AdminSid,$SystemSid) -and -not ($r.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly)){throw "Unsafe write permission: $($i.FullName)"}
        }
    }
    $state=Get-Content -LiteralPath $StateFile -Raw | ConvertFrom-Json
    if($state.Product -ne 'ZATCA-Relay-Auto-v1'){throw 'Unknown state file.'}
    return $state
}
function Save-State($state){[IO.File]::WriteAllText($StateFile,($state | ConvertTo-Json -Depth 4),$Utf8)}
function State {Get-Content -LiteralPath $StateFile -Raw | ConvertFrom-Json}
function Lock {
    SafePath (Join-Path $Root 'manager.lock')
    $deadline=(Get-Date).AddSeconds(90)
    do{
        try{return [IO.File]::Open((Join-Path $Root 'manager.lock'),'Open','ReadWrite','None')}catch [IO.IOException]{Start-Sleep -Seconds 2}
    }while((Get-Date) -lt $deadline)
    throw 'Another setup or maintenance operation is running.'
}
function SSL-Run([string[]]$a){
    $old=$ErrorActionPreference; $ErrorActionPreference='Continue'
    $oldConf=$env:OPENSSL_CONF; $oldModules=$env:OPENSSL_MODULES
    Push-Location $Root
    try {
        $env:OPENSSL_CONF=Join-Path $Root 'conf\openssl.cnf'
        $env:OPENSSL_MODULES=Join-Path $Root 'openssl-bin'
        $out=& $SSL @a 2>&1; $rc=$LASTEXITCODE
    } finally {
        $env:OPENSSL_CONF=$oldConf; $env:OPENSSL_MODULES=$oldModules
        Pop-Location
        $ErrorActionPreference=$old
    }
    if($rc -ne 0){throw ('OpenSSL failed: '+ ($out | Out-String))}
    return $out
}
function Resolve-OpenSSL {
    $base=Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'OpenSSL Library'
    if(Test-Path $base){
        $dirs=Get-ChildItem -LiteralPath $base -Directory | Sort-Object Name -Descending
        foreach($d in $dirs){
            $p=Join-Path $d.FullName 'bin\openssl.exe'
            if(Test-Path -LiteralPath $p){return $p}
        }
    }
    return $null
}
function Check-VendorPath([string]$p){
    SafePath $p
    $acl=Get-Acl -LiteralPath $p
    $trusted=@($AdminSid,$SystemSid,'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464',[Security.Principal.WindowsIdentity]::GetCurrent().User.Value)
    if($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin $trusted){throw "Untrusted OpenSSL file owner: $p"}
    foreach($r in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])){
        if($r.AccessControlType -eq 'Allow' -and ($r.FileSystemRights -band 0x500D0156) -and $r.IdentityReference.Value -notin $trusted -and -not ($r.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly)){throw "OpenSSL source has unsafe write access: $p"}
    }
}
function Install-OpenSSL([string]$src){
    # Use an independently verified, official administrative MSI image when
    # OpenSSL is absent; the tool only needs a local CLI for leaf generation.
    # This avoids vendor silent-install custom actions (including fipsinstall),
    # and does not claim FIPS validation or change the global PATH.
    $p=if($Mode -eq 'Lab'){$null}else{Resolve-OpenSSL}
    $stage=$null; $package=$null
    try {
        if(-not $p){
            Say 'Preparing the signed OpenSSL CLI in the protected relay directory.'
            $package=Join-Path $Root 'OpenSSL-Installer.msi'
            Copy-Item -LiteralPath $src -Destination $package
            Hash $package 'A28D0E3E607BC5BEF0138644E2EA8DB0D5ACD1D7BC0A408341EDE2323B9DAB04'
            $sig=Get-AuthenticodeSignature -FilePath $package
            if($sig.Status -ne 'Valid' -or -not $sig.SignerCertificate -or $sig.SignerCertificate.Subject -notmatch 'OpenSSL Software Services Czech'){
                throw "OpenSSL MSI signature not trusted by this computer ($($sig.Status)). It was NOT extracted. Verify the official publisher trust chain before retrying."
            }
            $stage=Join-Path $Root 'openssl-admin-image'
            New-Item -ItemType Directory -Path $stage | Out-Null
            $msiLog=Join-Path $Root 'logs\openssl-admin.log'
            $argsText='/a "'+$package+'" /qn TARGETDIR="'+$stage+'" /L*v "'+$msiLog+'"'
            $proc=Start-Process -FilePath "$env:SystemRoot\System32\msiexec.exe" -ArgumentList $argsText -Wait -PassThru
            if($proc.ExitCode -ne 0){
                if(Test-Path $msiLog){Select-String -Path $msiLog -Pattern 'Return value 3|Error [0-9]{4}' -Context 2,2 | Select-Object -Last 4 | Out-String | Write-Host}
                throw "OpenSSL MSI administrative extraction failed (exit $($proc.ExitCode)). No package custom installation was requested."
            }
            $candidates=@(Get-ChildItem -LiteralPath $stage -Filter openssl.exe -Recurse -File)
            if($candidates.Count -ne 1){throw 'Expected exactly one OpenSSL executable in official administrative image'}
            $p=$candidates[0].FullName
        }else{Say 'Using an existing signed OpenSSL vendor installation.'}
        $bin=Split-Path -Parent $p
        Check-VendorPath (Split-Path -Parent (Split-Path -Parent $bin))
        Check-VendorPath (Split-Path -Parent $bin)
        Check-VendorPath $bin
        New-Item -ItemType Directory -Path (Join-Path $Root 'openssl-bin') | Out-Null
        foreach($f in Get-ChildItem -LiteralPath $bin -Force -File){
            Check-VendorPath $f.FullName
            if($f.Extension -in @('.exe','.dll')){
                $signature=Get-AuthenticodeSignature -FilePath $f.FullName
                if($signature.Status -ne 'Valid' -or -not $signature.SignerCertificate -or $signature.SignerCertificate.Subject -notmatch 'OpenSSL Software Services Czech'){
                    throw "OpenSSL binary is not trusted: $($f.Name). Use the official signed package."
                }
                $target=Join-Path (Join-Path $Root 'openssl-bin') $f.Name
                Copy-Item -LiteralPath $f.FullName -Destination $target
                if((Get-FileHash $f.FullName -Algorithm SHA256).Hash -ne (Get-FileHash $target -Algorithm SHA256).Hash){throw 'OpenSSL protected copy integrity failure'}
            }
        }
        [IO.File]::WriteAllText((Join-Path $Root 'conf\openssl.cnf'),"[req]`n[dn]`n",$Utf8)
        $v=SSL-Run @('version')
        if(($v | Out-String) -notmatch 'OpenSSL\s+[34]\.'){throw 'OpenSSL 3.x or 4.x is required.'}
        Say (($v | Out-String).Trim())
    }finally{
        if($stage -and (Test-Path $stage)){Remove-Item -LiteralPath $stage -Recurse -Force}
        if($package -and (Test-Path $package)){Remove-Item -LiteralPath $package -Force}
    }
}
function Resolver {
    $routes=@(Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object RouteMetric)
    $ifaces=@($routes | ForEach-Object {$_.InterfaceIndex})
    $dns=@()
    foreach($idx in $ifaces){$dns+=@(Get-DnsClientServerAddress -AddressFamily IPv4 -InterfaceIndex $idx -ErrorAction SilentlyContinue | ForEach-Object {$_.ServerAddresses})}
    $dns+=@(Get-DnsClientServerAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | ForEach-Object {$_.ServerAddresses})
    foreach($d in @($dns | Where-Object {$_ -match '^\d{1,3}(\.\d{1,3}){3}$'} | Select-Object -Unique)){
        try {
            $ip=[Net.IPAddress]::Parse($d)
            if([Net.IPAddress]::IsLoopback($ip) -or $d -eq '0.0.0.0'){continue}
            $rec=@(Resolve-DnsName -Name $HostName -Server $d -Type A -DnsOnly -NoHostsFile -ErrorAction Stop | Where-Object {$_.Type -eq 'A'})
            $public=@($rec | Where-Object {$_.IPAddress -and $_.IPAddress -notmatch '^(0\.|10\.|127\.|169\.254\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.)'})
            if($rec.Count -gt 0 -and $public.Count -eq $rec.Count){return $d}
        }catch{}
    }
    throw 'No existing network DNS resolver returned a public ZATCA address. Configure working DNS first.'
}
function Read-Hosts {
    SafePath $HostsFile
    $b=[IO.File]::ReadAllBytes($HostsFile)
    if($b.Length -ge 2 -and (($b[0] -eq 255 -and $b[1] -eq 254) -or ($b[0] -eq 254 -and $b[1] -eq 255))){throw 'Unexpected UTF-16 hosts file; manual review required.'}
    return $Latin.GetString($b)
}
function Host-Lines {
    $s=Read-Hosts
    return @($s -split '\r?\n' | Where-Object { ($_ -split '#',2)[0] -match ('(?i)(?:^|\s)'+[regex]::Escape($HostName)+'(?:\s|$)') })
}
function Managed-HostLine([string]$line){return $line -match ('^\s*127\.0\.0\.1\s+'+[regex]::Escape($HostName)+'\s+# ZATCA-TLS-Relay-Auto\s*$')}
function Add-Host {
    $lines=@(Host-Lines)
    if($lines.Count -gt 0){
        if($lines.Count -eq 1 -and (Managed-HostLine $lines[0])){return}
        throw 'A non-managed ZATCA hosts entry exists. Refusing to change it.'
    }
    $s=Read-Hosts
    $suffix=if($s.EndsWith("`n") -or $s.Length -eq 0){''}else{"`r`n"}
    [IO.File]::WriteAllBytes($HostsFile,$Latin.GetBytes($s+$suffix+"127.0.0.1 $HostName $Marker`r`n"))
    & "$env:SystemRoot\System32\ipconfig.exe" /flushdns | Out-Null
}
function Remove-Host {
    $s=Read-Hosts
    $pattern='(?m)^[ \t]*127\.0\.0\.1[ \t]+'+[regex]::Escape($HostName)+'[ \t]+# ZATCA-TLS-Relay-Auto[ \t]*\r?\n?'
    $new=[regex]::Replace($s,$pattern,'')
    if($new -ne $s){[IO.File]::WriteAllBytes($HostsFile,$Latin.GetBytes($new)); & "$env:SystemRoot\System32\ipconfig.exe" /flushdns | Out-Null}
}
function Check-CA {
    $pem=Join-Path $Root 'private\globalsign-r46.pem'
    Hash $pem 'DCC1A6246E13880CA5B73EF547E082DD0401E4D8837B6D211BE82F7BE791AC65'
    $tmp=Join-Path $Root 'private\upstream-root.der'
    SSL-Run @('x509','-in',$pem,'-outform','DER','-out',$tmp) | Out-Null
    Hash $tmp $Pin
    Remove-Item -LiteralPath $tmp -Force
}
function Make-Cert {
    $gen='g-'+[Guid]::NewGuid().ToString('N')
    $dir=Join-Path (Join-Path $Root 'private') $gen
    New-Item -ItemType Directory -Path $dir | Out-Null
    $key=Join-Path $dir 'local.key'; $crt=Join-Path $dir 'local.crt'; $der=Join-Path $dir 'local.cer'
    $cnf=Join-Path $Root 'conf\openssl.cnf'
    [IO.File]::WriteAllText($cnf,"[req]`n[dn]`n",$Utf8)
    SSL-Run @('genpkey','-algorithm','RSA','-pkeyopt','rsa_keygen_bits:3072','-out',$key) | Out-Null
    SSL-Run @('req','-new','-x509','-key',$key,'-sha256','-days','90','-subj','/CN=ZATCA Local TLS Relay Auto','-config',$cnf,'-addext',('subjectAltName=DNS:'+$HostName),'-addext','basicConstraints=critical,CA:FALSE','-addext','keyUsage=critical,digitalSignature,keyEncipherment','-addext','extendedKeyUsage=serverAuth','-out',$crt) | Out-Null
    SSL-Run @('x509','-in',$crt,'-outform','DER','-out',$der) | Out-Null
    $cert=New-Object Security.Cryptography.X509Certificates.X509Certificate2($der)
    $store=New-Object Security.Cryptography.X509Certificates.X509Store('Root','LocalMachine')
    try{$store.Open('ReadWrite');$store.Add($cert)}finally{$store.Close()}
    return [PSCustomObject]@{Generation=$gen;Thumbprint=$cert.Thumbprint;Expires=$cert.NotAfter.ToString('o')}
}
function Remove-Cert([string]$thumb){
    if($thumb -notmatch '^[0-9A-Fa-f]{40}$'){return}
    $store=New-Object Security.Cryptography.X509Certificates.X509Store('Root','LocalMachine')
    try{
        $store.Open('ReadWrite')
        $found=$store.Certificates.Find('FindByThumbprint',$thumb,$false)
        foreach($c in $found){if($c.Subject -eq 'CN=ZATCA Local TLS Relay Auto'){$store.Remove($c)}}
    }finally{$store.Close()}
}
function Config([string]$gen,[string]$dns){
    if($gen -notmatch '^g-[a-f0-9]{32}$' -or $dns -notmatch '^\d{1,3}(\.\d{1,3}){3}$'){throw 'Invalid config parameters'}
    $c=@'
worker_processes 1;
pid logs/relay.pid;
error_log logs/nginx-error.log crit;
events { worker_connections 128; }
http {
    access_log off;
    server_tokens off;
    client_body_temp_path temp/client;
    proxy_temp_path temp/proxy;
    resolver __DNS__ ipv6=off valid=60s;
    resolver_timeout 10s;
    server {
        listen 127.0.0.1:443 ssl;
        server_name gw-fatoora.zatca.gov.sa;
        ssl_certificate "__P__/private/__GEN__/local.crt";
        ssl_certificate_key "__P__/private/__GEN__/local.key";
        ssl_protocols TLSv1.2;
        ssl_ciphers "ECDHE-RSA-AES128-SHA256:ECDHE-RSA-AES256-SHA384";
        ssl_session_cache off;
        client_max_body_size 10m;
        client_body_buffer_size 10m;
        if ($host != gw-fatoora.zatca.gov.sa) { return 421; }
        location ~ ^/e-invoicing/core/invoices/(reporting|clearance)/single$ {
            if ($request_method !~ ^(GET|POST)$) { return 405; }
            set $zatca_target gw-fatoora.zatca.gov.sa;
            proxy_pass https://$zatca_target;
            proxy_http_version 1.1;
            proxy_set_header Host gw-fatoora.zatca.gov.sa;
            proxy_set_header Connection "";
            proxy_request_buffering off;
            proxy_buffering off;
            proxy_max_temp_file_size 0;
            proxy_next_upstream off;
            proxy_redirect off;
            proxy_connect_timeout 15s;
            proxy_read_timeout 90s;
            proxy_send_timeout 90s;
            proxy_ssl_server_name on;
            proxy_ssl_name gw-fatoora.zatca.gov.sa;
            proxy_ssl_protocols TLSv1.2 TLSv1.3;
            proxy_ssl_verify on;
            proxy_ssl_verify_depth 3;
            proxy_ssl_trusted_certificate "__P__/private/globalsign-r46.pem";
        }
        location / { return 404; }
    }
}
'@
    return $c.Replace('__DNS__',$dns).Replace('__GEN__',$gen).Replace('__P__',$Root.Replace('\','/'))
}
function Nginx-Command([string]$argsText){
    $proc=Start-Process -FilePath $Nginx -ArgumentList $argsText -WorkingDirectory $Root -NoNewWindow -Wait -PassThru
    if($proc.ExitCode -ne 0){throw "Nginx command failed: $argsText (exit $($proc.ExitCode))"}
}
function Owned-Nginx {
    return @(Get-CimInstance Win32_Process -Filter "Name='nginx.exe'" -ErrorAction Stop | Where-Object {$_.ExecutablePath -and $_.ExecutablePath -ieq $Nginx})
}
# Server 2012 R2's NetTCPIP CIM provider can omit OwningProcess. Use the
# Framework listener snapshot and the OS-supplied numeric PID table instead.
# Never infer that a port is free from a failed or incomplete owner lookup.
function Convert-ListenerRows([string[]]$Lines,[Net.IPEndPoint[]]$Endpoints,[int]$Port) {
    $rows=@()
    foreach($line in $Lines){
        # netstat -ano numeric TCP endpoints; the connection state is localized.
        $m=[regex]::Match($line,'^\s*TCP\s+(?<local>\S+)\s+(?<remote>\S+)\s+.+?\s+(?<owner>\d+)\s*$',[Text.RegularExpressions.RegexOptions]::IgnoreCase)
        if(-not $m.Success){continue}
        if($m.Groups['remote'].Value -notmatch '^(?:0[.]0[.]0[.]0:0|\[::\]:0)$'){continue}
        $ep=[regex]::Match($m.Groups['local'].Value,'^(?:\[(?<v6>[^\]]+)\]|(?<v4>[^:]+)):(?<port>\d+)$')
        if(-not $ep.Success -or $ep.Groups['port'].Value -ne [string]$Port){continue}
        $address=if($ep.Groups['v6'].Success){$ep.Groups['v6'].Value}else{$ep.Groups['v4'].Value}
        [Net.IPAddress]$ip=$null
        [uint32]$owner=0
        if(-not [Net.IPAddress]::TryParse($address,[ref]$ip) -or -not [uint32]::TryParse($m.Groups['owner'].Value,[ref]$owner)){continue}
        $rows+= [PSCustomObject]@{LocalAddress=$ip.IPAddressToString;LocalPort=$Port;OwningProcess=$owner}
    }
    foreach($endpoint in @($Endpoints | Where-Object {$_.Port -eq $Port})){
        $owners=@($rows | Where-Object {$_.LocalAddress -eq $endpoint.Address.IPAddressToString})
        if($owners.Count -eq 0){throw "Unable to verify owner of TCP listener $endpoint. No unknown listener will be treated as free."}
        # Preserve every matching owner. If netstat includes a bound or
        # shared socket too, the conservative result is a conflict.
        $owners | Select-Object LocalAddress,LocalPort,OwningProcess -Unique
    }
}
function Port-Listeners([int]$Port=443) {
    $endpoints=@([Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners() | Where-Object {$_.Port -eq $Port})
    if($endpoints.Count -eq 0){return}
    $exe=Join-Path $env:SystemRoot 'System32\netstat.exe'
    $lines=@(& $exe -ano)
    if($LASTEXITCODE -ne 0){throw "netstat failed while checking TCP port $Port (exit $LASTEXITCODE). Refusing to assume the port is free."}
    Convert-ListenerRows $lines $endpoints $Port
}
function Running {
    $owned=@(Owned-Nginx | ForEach-Object {$_.ProcessId})
    $listeners=@(Port-Listeners)
    if($listeners.Count -eq 0){return $false}
    # All listeners on 443 must belong to our own managed loopback relay.
    return (@($listeners | Where-Object {$_.LocalAddress -eq '127.0.0.1' -and $_.OwningProcess -in $owned}).Count -eq $listeners.Count)
}
function Start-Relay {
    if(Running){return}
    if(@(Port-Listeners).Count -gt 0){throw 'Port 443 is already in use; no other service was stopped.'}
    if(@(Owned-Nginx).Count -gt 0){throw 'A managed nginx process exists but is not listening. Inspect logs.'}
    Nginx-Command '-t -c conf/relay.conf'
    Start-Process -FilePath $Nginx -ArgumentList '-c conf/relay.conf' -WorkingDirectory $Root -WindowStyle Hidden | Out-Null
    for($i=0;$i -lt 20;$i++){if(Running){return};Start-Sleep -Milliseconds 500}
    throw 'Nginx did not begin listening on localhost:443. Inspect logs.'
}
function Stop-Relay {
    if(@(Owned-Nginx).Count -eq 0){return}
    $pidPath=Join-Path $Root 'logs\relay.pid'
    if(-not (Test-Path $pidPath)){throw 'Managed PID file missing; not stopping an unknown process.'}
    $master=[int](Get-Content $pidPath -First 1)
    if($master -notin @(Owned-Nginx | ForEach-Object {$_.ProcessId})){throw 'PID file does not identify our managed process.'}
    Nginx-Command '-s quit -c conf/relay.conf'
    for($i=0;$i -lt 120;$i++){if(@(Owned-Nginx).Count -eq 0){return};Start-Sleep -Seconds 1}
    throw 'Nginx is still draining connections; close invoice synchronization and try again. No process was force-killed.'
}
function Reload-Relay {
    if(-not (Running)){Start-Relay;return}
    $master=[int](Get-Content (Join-Path $Root 'logs\relay.pid') -First 1)
    if($master -notin @(Owned-Nginx | ForEach-Object {$_.ProcessId})){throw 'Invalid nginx master PID.'}
    Nginx-Command '-s reload -c conf/relay.conf'
}
function Test-Relay([string]$thumb,[bool]$checkHosts=$true){
    if($checkHosts){
        $ips=@([Net.Dns]::GetHostAddresses($HostName) | ForEach-Object {$_.IPAddressToString})
        if($ips.Count -lt 1 -or @($ips | Where-Object {$_ -ne '127.0.0.1'}).Count -gt 0){throw 'ZATCA hostname does not resolve exclusively to the managed local relay.'}
    }
    $tcp=New-Object Net.Sockets.TcpClient
    $sslStream=$null
    try{
        $async=$tcp.BeginConnect('127.0.0.1',443,$null,$null)
        if(-not $async.AsyncWaitHandle.WaitOne(10000)){throw 'Local relay connection timed out.'}
        $tcp.EndConnect($async); $tcp.ReceiveTimeout=45000; $tcp.SendTimeout=15000
        $sslStream=New-Object Net.Security.SslStream($tcp.GetStream(),$false)
        $sslStream.ReadTimeout=45000; $sslStream.WriteTimeout=15000
        $sslStream.AuthenticateAsClient($HostName,$null,[Security.Authentication.SslProtocols]::Tls12,$false)
        # Default chain and name validation remain ON. Revocation of the locally generated
        # self-signed leaf does not use a remote revocation list.
        $peer=New-Object Security.Cryptography.X509Certificates.X509Certificate2($sslStream.RemoteCertificate)
        if($peer.Thumbprint -ne $thumb){throw 'Unexpected local TLS certificate.'}
        $req="GET /e-invoicing/core/invoices/reporting/single HTTP/1.1`r`nHost: $HostName`r`nConnection: close`r`nAccept: application/json`r`n`r`n"
        $bytes=[Text.Encoding]::ASCII.GetBytes($req); $sslStream.Write($bytes,0,$bytes.Length); $sslStream.Flush()
        $reader=New-Object IO.StreamReader($sslStream)
        $result=$reader.ReadToEnd()
        if($result -notmatch '^HTTP/1\.[01] 405\b' -or $result -notmatch 'Only the POST method is supported'){throw 'HTTPS test did not receive expected ZATCA HTTP 405. No invoice was sent.'}
        Say 'PASS: Windows TLS -> local relay -> verified ZATCA HTTPS (405 expected for GET).'
    }finally{if($sslStream){$sslStream.Dispose()};$tcp.Close()}
}
function Test-WithRetry([string]$thumb,[bool]$checkHosts=$true){
    $last=$null
    for($i=0;$i -lt 3;$i++){try{Test-Relay $thumb $checkHosts;return}catch{$last=$_; Start-Sleep -Seconds 2}}
    throw $last
}
function Register-Watch {
    if(Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue){throw 'Scheduled task name already exists.'}
    $a=New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -Argument ('-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "'+(Join-Path $Root 'Relay.ps1')+'" -Mode Watch') -WorkingDirectory $Root
    $t=New-ScheduledTaskTrigger -AtStartup
    $s=New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    Register-ScheduledTask -TaskName $TaskName -Action $a -Trigger $t -Settings $s -User 'SYSTEM' -RunLevel Highest -Description 'Local-only ZATCA TLS relay; renews local leaf and monitors nginx.' | Out-Null
}
function Repair-Core {
    $st=State
    if(-not $st.Complete){throw 'Installation not complete. Review or uninstall.'}
    Check-CA
    $newDns=Resolver
    $oldConfig=[IO.File]::ReadAllText($Conf)
    if($newDns -ne $st.Dns){
        try{
            [IO.File]::WriteAllText($Conf,(Config $st.Generation $newDns),$Utf8)
            Nginx-Command '-t -c conf/relay.conf'; Reload-Relay
            Test-WithRetry $st.Thumbprint $false
            $st.Dns=$newDns; Save-State $st
        }catch{[IO.File]::WriteAllText($Conf,$oldConfig,$Utf8);Reload-Relay;throw}
    }else{Start-Relay}
    Add-Host;Test-WithRetry $st.Thumbprint
}
function Submit-Maintenance([ValidateSet('Renew','Repair','Stop')][string]$action){
    $task=Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
    $req=Join-Path $Root 'request.json'
    $receipt=Join-Path $Root 'receipt.json'
    $id=[Guid]::NewGuid().ToString('N')
    $lock=Lock
    try{
        Assert-Managed | Out-Null
        if(Test-Path $req){throw 'A previous maintenance request is still pending.'}
        $data=[PSCustomObject]@{Id=$id;Action=$action}
        [IO.File]::WriteAllText($req,($data | ConvertTo-Json),$Utf8)
        $acl=Get-Acl -LiteralPath $req
        $acl.SetOwner((New-Object Security.Principal.SecurityIdentifier($AdminSid)))
        Set-Acl -LiteralPath $req -AclObject $acl
    }finally{$lock.Dispose()}
    if($task.State -ne 'Running'){Start-ScheduledTask -TaskName $TaskName}
    Say "Maintenance request queued ($action). Waiting for the SYSTEM supervisor..."
    $deadline=(Get-Date).AddMinutes(5)
    while((Get-Date) -lt $deadline){
        if(Test-Path $receipt){
            try{$r=Get-Content $receipt -Raw | ConvertFrom-Json}catch{$r=$null}
            if($r -and $r.Id -eq $id){
                if(-not $r.Ok){throw $r.Message}
                Say $r.Message
                return
            }
        }
        Start-Sleep -Seconds 2
    }
    throw 'Maintenance did not return a result within five minutes. Check the scheduled task and logs; it may still be pending.'
}
function Renew {
    # Caller holds the installation lock.
    $st=State
    if(-not $st.Complete){throw 'Installation is incomplete.'}
    Check-CA
    $dns=Resolver
    $oldConfig=[IO.File]::ReadAllText($Conf)
    $new=$null
    try {
        $new=Make-Cert
        Normalize-Owners
        [IO.File]::WriteAllText($Conf,(Config $new.Generation $dns),$Utf8)
        Nginx-Command '-t -c conf/relay.conf'
        Reload-Relay
        Test-WithRetry $new.Thumbprint
        $oldThumb=$st.Thumbprint; $oldGen=$st.Generation
        $st.Generation=$new.Generation; $st.Thumbprint=$new.Thumbprint; $st.Expires=$new.Expires; $st.Dns=$dns
        Save-State $st
    } catch {
        [IO.File]::WriteAllText($Conf,$oldConfig,$Utf8)
        try{Reload-Relay}catch{Log 'Renewal rollback: nginx reload needs manual review.'}
        if($new){Remove-Cert $new.Thumbprint}
        throw
    }
    try{Remove-Cert $oldThumb}catch{Log 'Old certificate cleanup needs attention.'}
    if($oldGen -match '^g-[a-f0-9]{32}$'){
        try{Remove-Item -LiteralPath (Join-Path (Join-Path $Root 'private') $oldGen) -Recurse -Force}catch{Log 'Old private directory cleanup needs attention.'}
    }
    Log ('Certificate renewed. Expires '+$st.Expires)
    Say ('New local certificate expires: '+$st.Expires)
}
function Watch {
    $lastRenew=[datetime]::MinValue
    while($true){
        $lock=$null; $stopRequested=$false
        try{
            $lock=Lock
            $st=Assert-Managed
            if(-not $st.Complete){throw 'Installation incomplete'}
            $req=Join-Path $Root 'request.json'
            if(Test-Path $req){
                $r=Get-Content $req -Raw | ConvertFrom-Json
                $ok=$false; $message=''
                try{
                    if($r.Id -notmatch '^[a-f0-9]{32}$'){throw 'Invalid maintenance request ID'}
                    switch($r.Action){
                        'Renew' {Renew; $message='Local TLS certificate renewed and verified.'}
                        'Repair' {Repair-Core; $message='Relay repaired and verified.'}
                        'Stop' {Stop-Relay; $stopRequested=$true; $message='Relay stopped gracefully.'}
                        default {throw 'Invalid maintenance request'}
                    }
                    $ok=$true
                }catch{$message=$_.Exception.Message}
                $answer=[PSCustomObject]@{Id=$r.Id;Ok=$ok;Message=$message}
                [IO.File]::WriteAllText((Join-Path $Root 'receipt.json'),($answer | ConvertTo-Json),$Utf8)
                Remove-Item -LiteralPath $req -Force
                if(-not $ok){Log ('Maintenance: '+$message)}
            }
            if(-not $stopRequested){
                Start-Relay
                if((Get-Date) -gt $lastRenew.AddHours(6)){
                    $lastRenew=Get-Date
                    $st=State
                    if((([datetime]$st.Expires)-(Get-Date)) -lt [TimeSpan]::FromDays(21)){Renew}
                }
            }
        }catch{Log ('Watch: '+$_.Exception.Message)}
        finally{if($lock){$lock.Dispose()}}
        if($stopRequested){return}
        Start-Sleep -Seconds 15
    }
}
function Install {
    if(Test-Path $Root){throw 'Managed directory already exists. Use Maintenance menu.'}
    if(Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue){throw 'Task name already exists.'}
    if(@(Port-Listeners).Count -gt 0){throw 'Port 443 already in use. Existing relay / IIS / other service was NOT stopped.'}
    if(@(Host-Lines).Count -gt 0){throw 'Existing ZATCA hosts entry detected. Existing manual setup was NOT modified.'}
    $dns=Resolver
    $src=Join-Path $PSScriptRoot 'payload'
    Hash (Join-Path $src 'nginx.exe') 'C83BCBC9B1D22F371DC6A24C0ED2B93386487F3D998419418BC9F39D441FFECE'
    Hash (Join-Path $src 'globalsign-r46.pem') 'DCC1A6246E13880CA5B73EF547E082DD0401E4D8837B6D211BE82F7BE791AC65'
    Hash (Join-Path $src 'OpenSSL-x64-hybridCRT-4.1.1.msi') 'A28D0E3E607BC5BEF0138644E2EA8DB0D5ACD1D7BC0A408341EDE2323B9DAB04'
    $new=$null;$made=$false;$registered=$false;$hostAdded=$false
    try{
        Protect-Root; $made=$true
        Copy-Item -LiteralPath (Join-Path $src 'nginx.exe') -Destination $Nginx
        Hash $Nginx 'C83BCBC9B1D22F371DC6A24C0ED2B93386487F3D998419418BC9F39D441FFECE'
        Copy-Item -LiteralPath (Join-Path $src 'globalsign-r46.pem') -Destination (Join-Path $Root 'private\globalsign-r46.pem')
        Copy-Item -LiteralPath $PSCommandPath -Destination (Join-Path $Root 'Relay.ps1')
        Copy-Item -Path (Join-Path $PSScriptRoot 'licenses\*') -Destination (Join-Path $Root 'licenses')
        Install-OpenSSL (Join-Path $src 'OpenSSL-x64-hybridCRT-4.1.1.msi')
        Check-CA
        Copy-Item -LiteralPath $HostsFile -Destination (Join-Path $Root 'private\hosts.original')
        $new=Make-Cert
        $st=[PSCustomObject]@{Product='ZATCA-Relay-Auto-v1';Complete=$false;Generation=$new.Generation;Thumbprint=$new.Thumbprint;Expires=$new.Expires;Dns=$dns}
        Save-State $st
        [IO.File]::WriteAllText((Join-Path $Root 'manager.lock'),'',$Utf8)
        [IO.File]::WriteAllText((Join-Path $Root 'logs\manager.log'),'',$Utf8)
        [IO.File]::WriteAllText($Conf,(Config $new.Generation $dns),$Utf8)
        Nginx-Command '-t -c conf/relay.conf'
        Start-Relay
        Test-WithRetry $new.Thumbprint $false
        Add-Host;$hostAdded=$true
        Test-WithRetry $new.Thumbprint
        $st.Complete=$true; Save-State $st
        # Hand off running relay to SYSTEM supervisor without duplicating listener.
        # Existing invoice application should not be synchronizing during initial setup.
        Stop-Relay
        Normalize-Owners
        Assert-Managed | Out-Null
        Register-Watch;$registered=$true
        Start-ScheduledTask -TaskName $TaskName
        for($i=0;$i -lt 30;$i++){if(Running){break};Start-Sleep -Seconds 1}
        if(-not (Running)){throw 'Automatic startup task failed to start the relay.'}
        Test-WithRetry $new.Thumbprint
        if((Get-ScheduledTask -TaskName $TaskName).State -ne 'Running'){throw 'Automatic supervisor is not running.'}
        Log 'Installation successful.'
        Say 'SUCCESS: Local relay installed, tested, and running under the startup task.'
        Say ('Certificate expires: '+$new.Expires+'; automatic renewal starts 21 days before expiry.')
    }catch{
        $failure=$_
        Write-Warning ('Setup failed; attempting rollback: '+$failure.Exception.Message)
        if($registered){
            try{
                if(Running){Submit-Maintenance 'Stop'}
                Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
                Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
            }catch{Write-Warning 'Automatic task cleanup needs attention. Review the manager log.'}
        }
        if($hostAdded -or $made){try{Remove-Host}catch{Write-Warning 'Hosts cleanup needs attention.'}}
        if($made){try{Stop-Relay}catch{Write-Warning 'Relay cleanup needs attention.'}}
        if($new -and @(Owned-Nginx).Count -eq 0){try{Remove-Cert $new.Thumbprint}catch{Write-Warning 'Local certificate cleanup needs attention.'}}
        if($made -and @(Owned-Nginx).Count -eq 0 -and -not (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue)){
            try{Remove-Item -LiteralPath $Root -Recurse -Force}catch{Write-Warning "Review remaining setup files at $Root"}
        }
        throw $failure
    }
}
function Uninstall([switch]$Confirmed) {
    $st=Assert-Managed
    if(-not $Confirmed -and (Read-Host 'Type REMOVE to restore direct ZATCA routing and remove the local relay') -cne 'REMOVE'){return}
    if(Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue){Submit-Maintenance 'Stop'}
    $lock=Lock
    try{
        Stop-Relay
        Remove-Host
        foreach($d in @(Get-ChildItem (Join-Path $Root 'private') -Directory | Where-Object {$_.Name -match '^g-[a-f0-9]{32}$'})){
            $f=Join-Path $d.FullName 'local.cer'
            if(Test-Path $f){$c=New-Object Security.Cryptography.X509Certificates.X509Certificate2($f);Remove-Cert $c.Thumbprint}
        }
        if(Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue){Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false}
    }finally{$lock.Dispose()}
    Set-Location ([Environment]::GetFolderPath('System'))
    Remove-Item -LiteralPath $Root -Recurse -Force
    Say 'Relay removed. OpenSSL vendor installation was left intact. Direct TLS may still fail on Server 2012 R2.'
}
function Invoke-DisposableLab {
    # Never run the unattended lifecycle test on a customer machine or self-hosted runner.
    if($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:RUNNER_OS -ne 'Windows' -or $env:ZATCA_DISPOSABLE_LAB -ne '1'){
        throw 'Lab mode is restricted to the explicitly opted-in disposable GitHub-hosted Windows runner.'
    }
    if(Test-Path $Root){throw 'Lab requires a clean runner; refusing to alter existing installation.'}
    Get-CimInstance Win32_OperatingSystem | Select-Object Caption,Version,BuildNumber | Format-List
    $installed=$false; $before=$null; $after=$null
    try {
        Install
        $installed=$true
        $before=State
        if(-not (Running)){throw 'Lab: relay not running after installation'}
        Say 'LAB PASS: installation, verified HTTPS GET and SYSTEM startup task.'
        Submit-Maintenance 'Renew'
        $after=State
        if($before.Thumbprint -eq $after.Thumbprint){throw 'Lab: certificate thumbprint did not change'}
        Test-WithRetry $after.Thumbprint
        $old=Get-ChildItem Cert:\LocalMachine\Root | Where-Object {$_.Thumbprint -eq $before.Thumbprint}
        if($old){throw 'Lab: replaced local certificate is still trusted'}
        Say 'LAB PASS: certificate renewal and old certificate cleanup.'
        Submit-Maintenance 'Stop'
        $deadline=(Get-Date).AddSeconds(30)
        while((Get-ScheduledTask -TaskName $TaskName).State -eq 'Running' -and (Get-Date) -lt $deadline){Start-Sleep -Seconds 1}
        if((Get-ScheduledTask -TaskName $TaskName).State -eq 'Running'){throw 'Lab: supervisor did not stop'}
        Start-ScheduledTask -TaskName $TaskName
        for($i=0;$i -lt 30;$i++){if(Running){break};Start-Sleep -Seconds 1}
        if(-not (Running)){throw 'Lab: relay did not restart from task'}
        Test-WithRetry $after.Thumbprint
        Say 'LAB PASS: task-driven stop/start (not an OS reboot).'
    }finally{
        if($installed){
            Uninstall -Confirmed
            if((Test-Path $Root) -or (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) -or @(Host-Lines).Count -gt 0){throw 'Lab: managed artifacts remain after removal'}
            $thumbs=@(@($before,$after) | Where-Object {$_} | ForEach-Object {$_.Thumbprint})
            if(Get-ChildItem Cert:\LocalMachine\Root | Where-Object {$_.Thumbprint -in $thumbs}){throw 'Lab: managed local certificate remains after removal'}
            Say 'LAB PASS: uninstallation and scoped cleanup.'
        }
    }
}
try{
    Assert-Admin
    if($Mode -eq 'Watch'){Watch;exit 0}
    if($Mode -eq 'Lab'){Invoke-DisposableLab;exit 0}
    # Non-interactive GUI entry points; every state-changing action requires explicit consent.
    if($Mode -eq 'Status'){
        if(-not (Test-Path $Root)){
            if(@(Port-Listeners).Count -gt 0 -or @(Host-Lines).Count -gt 0 -or (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue)){
                Write-Output 'STATE|Conflict|'
            }else{Write-Output 'STATE|Absent|'}
        }else{
            $st=Assert-Managed
            $task=Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
            $status='Attention'
            if($st.Complete -and $task -and $task.State -eq 'Running' -and (Running) -and ([datetime]$st.Expires -gt (Get-Date))){$status='Running'}
            Write-Output ('STATE|'+$status+'|'+$st.Expires)
        }
        exit 0
    }
    if($Mode -ne 'Menu'){
        if($Mode -in @('Install','Repair','Renew','Remove') -and -not $ConfirmChanges){throw 'Explicit confirmation required for modifications.'}
        if($Mode -eq 'Install'){Install;exit 0}
        $st=Assert-Managed
        switch($Mode){
            'Verify' {$lock=Lock;try{Test-WithRetry $st.Thumbprint;Get-ScheduledTask -TaskName $TaskName | Format-Table TaskName,State}catch{throw}finally{$lock.Dispose()}}
            'Repair' {Submit-Maintenance 'Repair'}
            'Renew' {Submit-Maintenance 'Renew'}
            'Remove' {Uninstall -Confirmed}
        }
        exit 0
    }

    Write-Host "`nZATCA LOCAL TLS RELAY - Windows Server`n" -ForegroundColor Cyan
    if(-not (Test-Path $Root)){
        Write-Host 'This installs a local HTTPS relay and trusts a new, locally generated leaf certificate for the ZATCA hostname.'
        Write-Host 'It routes ONLY reporting/single and clearance/single to the real endpoint, using verified upstream TLS.'
        Write-Host 'Other paths on that hostname will return 404. Stop invoice synchronization during setup.'
        Write-Host 'It does NOT renew your ZATCA CSID, change ERP code, or submit invoices.'
        if((Read-Host 'Enter Y to install') -notmatch '^[Yy]$'){exit 0}
        Install
    }else{
        $st=Assert-Managed
        Write-Host ('Local certificate expiration: '+$st.Expires)
        Write-Host '1. Verify connection and startup task'
        Write-Host '2. Repair / restart relay and refresh DNS'
        Write-Host '3. Renew local TLS certificate now'
        Write-Host '4. Uninstall / restore direct routing'
        Write-Host '0. Exit'
        switch(Read-Host 'Choose'){
            '1' {$lock=Lock;try{Test-WithRetry $st.Thumbprint;Get-ScheduledTask -TaskName $TaskName | Format-Table TaskName,State}catch{throw}finally{$lock.Dispose()}}
            '2' {Submit-Maintenance 'Repair'}
            '3' {Submit-Maintenance 'Renew'}
            '4' {Uninstall}
            default {exit 0}
        }
    }
    if($Mode -eq 'Menu'){[void](Read-Host 'Press Enter to close')}
    exit 0
}catch{
    Write-Host ('ERROR: '+$_.Exception.Message) -ForegroundColor Red
    if($Mode -eq 'Watch'){Log ('Fatal: '+$_.Exception.Message)}elseif($Mode -eq 'Menu'){[void](Read-Host 'Press Enter to close')}
    exit 1
}
