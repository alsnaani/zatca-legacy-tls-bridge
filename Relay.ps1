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
# Source version: 1.0.5 (Windows Server 2012 R2 target; field validation required)
$script:Phase='Initialization'
$script:LabTaskSettingsFallbackVerified=$false
$script:CreatedWatchTask=$false

function Assert-Admin {
    $id=[Security.Principal.WindowsIdentity]::GetCurrent()
    $p=New-Object Security.Principal.WindowsPrincipal($id)
    if(-not $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Run Setup.cmd and accept UAC.'}
    if(-not [Environment]::Is64BitProcess){throw 'Use 64-bit Windows PowerShell.'}
}
function Say([string]$m){Write-Host $m -ForegroundColor Cyan}
function Phase([string]$name){$script:Phase=$name; Say ("PHASE: "+$name)}
function Error-Detail([System.Management.Automation.ErrorRecord]$record,[string]$phase=$script:Phase){
    $line=if($record.InvocationInfo){$record.InvocationInfo.ScriptLineNumber}else{0}
    $hr='0x{0:X8}' -f $record.Exception.HResult
    return ("Phase: {0}; line: {1}; HRESULT: {2}; error ID: {3}; message: {4}" -f $phase,$line,$hr,$record.FullyQualifiedErrorId,$record.Exception.Message)
}
function Report-OS {
    try{$os=Get-WmiObject Win32_OperatingSystem -ErrorAction Stop; Say ("Windows: "+$os.Caption+"; Version "+$os.Version+"; Build "+$os.BuildNumber); Say ("PowerShell: "+$PSVersionTable.PSVersion)}
    catch{Write-Warning 'Windows build could not be queried.'}
}
function Log([string]$m){
    if(Test-Path -LiteralPath (Join-Path $Root 'logs\manager.log') -PathType Leaf){
        try { Assert-ProtectedTree; $f=Join-Path $Root 'logs\manager.log'; if((Test-Path $f) -and (Get-Item $f).Length -gt 262144){Clear-Content -LiteralPath $f}; Add-Content -LiteralPath $f -Value ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss')+' '+$m) -Encoding UTF8 } catch {}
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
function Get-SafeTree([string]$path){
    # Do not traverse reparse points, even while doing a read-only check.
    SafePath $path
    $item=Get-Item -LiteralPath $path -Force
    $item
    if($item.PSIsContainer){
        foreach($child in @(Get-ChildItem -LiteralPath $path -Force)){
            Get-SafeTree $child.FullName
        }
    }
}
function Set-ManagedOwner([string]$path){
    SafePath $path
    $acl=Get-Acl -LiteralPath $path
    if($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -in @($AdminSid,$SystemSid)){return}
    try {
        $acl.SetOwner((New-Object Security.Principal.SecurityIdentifier($AdminSid)))
        Set-Acl -LiteralPath $path -AclObject $acl
    }catch{
        Write-Warning ('Set-Acl owner change failed; trying native icacls: '+(Error-Detail $_))
        # Change only the owner, never grant wider file permissions.
        $out=& "$env:SystemRoot\System32\icacls.exe" $path /setowner ('*'+$AdminSid) 2>&1
        if($LASTEXITCODE -ne 0){throw ("icacls owner change failed: "+($out | Out-String))}
    }
    if((Get-Acl -LiteralPath $path).GetOwner([Security.Principal.SecurityIdentifier]).Value -notin @($AdminSid,$SystemSid)){
        throw "Owner verification failed: $path"
    }
}
function Normalize-Owners {
    foreach($i in @(Get-SafeTree $Root)){
        if($i.FullName -ieq (Join-Path $Root 'manager.lock')){continue}
        Set-ManagedOwner $i.FullName
    }
}
function Assert-ProtectedTree([switch]$AllowCurrentAdmin){
    $trusted=@($AdminSid,$SystemSid)
    if($AllowCurrentAdmin){$trusted+=([Security.Principal.WindowsIdentity]::GetCurrent().User.Value)}
    foreach($i in @(Get-SafeTree $Root)){
        # The open runtime lock cannot always be inspected while SYSTEM holds it.
        if(-not $AllowCurrentAdmin -and $i.FullName -ieq (Join-Path $Root 'manager.lock')){continue}
        $acl=Get-Acl -LiteralPath $i.FullName
        $owner=$acl.GetOwner([Security.Principal.SecurityIdentifier]).Value
        if($owner -notin $trusted){throw "Unexpected owner: $($i.FullName)"}
        foreach($r in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])){
            if($r.AccessControlType -eq 'Allow' -and ($r.FileSystemRights -band 0x500D0156) -and $r.IdentityReference.Value -notin $trusted -and -not ($r.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly)){throw "Unsafe write permission: $($i.FullName)"}
        }
    }
}
function Assert-Managed {
    SafePath $Root
    if(-not (Test-Path -LiteralPath $StateFile -PathType Leaf)){throw 'Existing directory is not a recognized managed installation.'}
    Assert-ProtectedTree
    $state=Get-Content -LiteralPath $StateFile -Raw | ConvertFrom-Json
    if($state.Product -ne 'ZATCA-Relay-Auto-v1'){throw 'Unknown state file.'}
    if($state.Complete -isnot [bool] -or $state.Generation -notmatch '^g-[a-f0-9]{32}$' -or $state.Thumbprint -notmatch '^[a-fA-F0-9]{40}$'){throw 'Invalid managed state. Manual review required.'}
    $expiry=[datetime]::MinValue
    if(-not [datetime]::TryParse([string]$state.Expires,[ref]$expiry)){throw 'Invalid certificate expiry in managed state.'}
    return $state
}
# State updates must leave either the previous complete JSON or the new JSON.
# The same-volume temporary file inherits the protected installation ACL.
function Write-AtomicText([string]$path,[string]$value){
    $tmp=Join-Path (Split-Path -Parent $path) ('.write-'+[Guid]::NewGuid().ToString('N')+'.tmp')
    $backup=$tmp+'.previous'
    try{
        $stream=[IO.File]::Open($tmp,'CreateNew','Write','None')
        try{
            $bytes=$Utf8.GetBytes($value)
            $stream.Write($bytes,0,$bytes.Length)
            $stream.Flush($true)
        }finally{$stream.Dispose()}
        Set-ManagedOwner $tmp
        if(Test-Path -LiteralPath $path){
            SafePath $path
            [IO.File]::Replace($tmp,$path,$backup)
        }else{[IO.File]::Move($tmp,$path)}
    }finally{
        foreach($file in @($tmp,$backup)){
            if(Test-Path -LiteralPath $file){try{Remove-Item -LiteralPath $file -Force}catch{Write-Warning ('Temporary state-write file retained: '+$file)}}
        }
    }
}
function Save-State($state){Write-AtomicText $StateFile ($state | ConvertTo-Json -Depth 4)}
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
# Accept canonical IPv4 literals only. Never interpolate unchecked DNS data.
function Test-IPv4Literal([string]$value){
    if($value -notmatch '^(0|[1-9][0-9]{0,2})(\.(0|[1-9][0-9]{0,2})){3}$'){return $false}
    [Net.IPAddress]$ip=$null
    if(-not [Net.IPAddress]::TryParse($value,[ref]$ip)){return $false}
    return ($ip.AddressFamily -eq [Net.Sockets.AddressFamily]::InterNetwork -and $ip.IPAddressToString -ceq $value)
}
function Test-ResolverIPv4([string]$value){
    if(-not (Test-IPv4Literal $value)){return $false}
    $b=([Net.IPAddress]::Parse($value)).GetAddressBytes()
    return ($b[0] -gt 0 -and $b[0] -ne 127 -and $b[0] -lt 224)
}
function Test-PublicIPv4([string]$value){
    if(-not (Test-ResolverIPv4 $value)){return $false}
    $b=([Net.IPAddress]::Parse($value)).GetAddressBytes()
    # Reject local, shared, documentation, benchmarking and reserved ranges.
    if($b[0] -eq 10 -or
       ($b[0] -eq 100 -and $b[1] -ge 64 -and $b[1] -le 127) -or
       ($b[0] -eq 169 -and $b[1] -eq 254) -or
       ($b[0] -eq 172 -and $b[1] -ge 16 -and $b[1] -le 31) -or
       ($b[0] -eq 192 -and ($b[1] -eq 168 -or ($b[1] -eq 0 -and $b[2] -in @(0,2)) -or ($b[1] -eq 88 -and $b[2] -eq 99))) -or
       ($b[0] -eq 198 -and ($b[1] -in @(18,19) -or ($b[1] -eq 51 -and $b[2] -eq 100))) -or
       ($b[0] -eq 203 -and $b[1] -eq 0 -and $b[2] -eq 113)){return $false}
    return $true
}
function Get-PublicDnsAddresses([object[]]$records){
    $addresses=@()
    foreach($r in $records){
        # Server 2012 R2 may expose QueryType/IP4Address instead of Type/IPAddress.
        $type=$r.PSObject.Properties['Type']
        if(-not $type -or -not $type.Value){$type=$r.PSObject.Properties['QueryType']}
        if(-not $type -or [string]$type.Value -notin @('A','1')){continue}
        $section=$r.PSObject.Properties['Section']
        if($section -and [string]$section.Value -notin @('Answer','1')){continue}
        $addr=$r.PSObject.Properties['IPAddress']
        if(-not $addr -or -not $addr.Value){$addr=$r.PSObject.Properties['IP4Address']}
        if(-not $addr -or -not (Test-PublicIPv4 ([string]$addr.Value))){
            throw 'DNS answer contains a non-public or invalid IPv4 address.'
        }
        $addresses+=([string]$addr.Value)
    }
    if($addresses.Count -eq 0){throw 'DNS answer contains no public IPv4 A records.'}
    return @($addresses | Select-Object -Unique)
}
function Test-ZatcaResolver([string]$server){
    if(-not (Test-ResolverIPv4 $server)){return $false}
    try {
        $records=@(Resolve-DnsName -Name $HostName -Server $server -Type A -DnsOnly -NoHostsFile -ErrorAction Stop)
        $addresses=@(Get-PublicDnsAddresses $records)
        return ($addresses.Count -gt 0)
    }catch{Write-Warning ('DNS candidate '+$server+' rejected: '+$_.Exception.Message);return $false}
}
# Both providers are read-only and available on the target .NET/Windows
# generation. Do not autoload NetTCPIP or DnsClient just to enumerate adapters.
function Get-ResolverWmiAdapters {
    Get-WmiObject -Class Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=True' -ErrorAction Stop
}
function Get-ResolverDotNetInterfaces {
    [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()
}
function Get-ResolverCandidates {
    $dns=@(); $gateways=@()
    try {
        foreach($adapter in @(Get-ResolverWmiAdapters)){
            $servers=$adapter.PSObject.Properties['DNSServerSearchOrder']
            $hops=$adapter.PSObject.Properties['DefaultIPGateway']
            if($servers){$dns+=@($servers.Value)}
            if($hops){$gateways+=@($hops.Value)}
        }
        Say 'DNS discovery: WMI adapter configuration read.'
    }catch{Write-Warning ('DNS discovery: WMI unavailable; trying .NET network interfaces. '+$_.Exception.Message)}
    # Independently enumerate live adapters via .NET even if WMI is empty
    # or fails; duplicates are removed before any DNS query.
    try {
        foreach($adapter in @(Get-ResolverDotNetInterfaces)){
            if($adapter.OperationalStatus -ne [System.Net.NetworkInformation.OperationalStatus]::Up -or
               $adapter.NetworkInterfaceType -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback){continue}
            try {
                $properties=$adapter.GetIPProperties()
                foreach($address in $properties.DnsAddresses){$dns+=@($address.ToString())}
                foreach($hop in $properties.GatewayAddresses){$gateways+=@($hop.Address.ToString())}
            }catch{Write-Warning ('DNS discovery: one .NET adapter could not be read. '+$_.Exception.Message)}
        }
        Say 'DNS discovery: .NET network interfaces read.'
    }catch{Write-Warning ('DNS discovery: .NET network enumeration unavailable. '+$_.Exception.Message)}
    return [PSCustomObject]@{
        Dns=@($dns | Where-Object {Test-ResolverIPv4 ([string]$_)} | ForEach-Object {[string]$_} | Select-Object -Unique)
        Gateways=@($gateways | Where-Object {Test-ResolverIPv4 ([string]$_)} | ForEach-Object {[string]$_} | Select-Object -Unique)
    }
}
function Resolver {
    $candidates=Get-ResolverCandidates
    $checked=@{}
    foreach($d in $candidates.Dns){
        $checked[$d]=$true
        if(Test-ZatcaResolver $d){
            Say ("DNS: using verified configured IPv4 resolver "+$d+" (relay only).")
            return $d
        }
    }
    # Some routers advertise DNS only by IPv6 (often fe80::1). Try
    # existing IPv4 default gateways only, verifying public A answers.
    foreach($gateway in $candidates.Gateways){
        if($checked.ContainsKey($gateway)){continue}
        $checked[$gateway]=$true
        if(Test-ZatcaResolver $gateway){
            Say ("DNS: verified IPv4 default gateway "+$gateway+" as relay-only resolver; Windows network settings unchanged.")
            return $gateway
        }
    }
    throw 'No configured IPv4 DNS or existing IPv4 default gateway returned public ZATCA A records. Check router DNS availability. Windows IP and DNS settings were not changed.'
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
    $trustAttempted=$false
    try{
        $key=Join-Path $dir 'local.key'; $crt=Join-Path $dir 'local.crt'; $der=Join-Path $dir 'local.cer'
        $cnf=Join-Path $Root 'conf\openssl.cnf'
        [IO.File]::WriteAllText($cnf,"[req]`n[dn]`n",$Utf8)
        SSL-Run @('genpkey','-algorithm','RSA','-pkeyopt','rsa_keygen_bits:3072','-out',$key) | Out-Null
        SSL-Run @('req','-new','-x509','-key',$key,'-sha256','-days','90','-subj','/CN=ZATCA Local TLS Relay Auto','-config',$cnf,'-addext',('subjectAltName=DNS:'+$HostName),'-addext','basicConstraints=critical,CA:FALSE','-addext','keyUsage=critical,digitalSignature,keyEncipherment','-addext','extendedKeyUsage=serverAuth','-out',$crt) | Out-Null
        SSL-Run @('x509','-in',$crt,'-outform','DER','-out',$der) | Out-Null
        $cert=New-Object Security.Cryptography.X509Certificates.X509Certificate2($der)
        $store=New-Object Security.Cryptography.X509Certificates.X509Store('Root','LocalMachine')
        try{$store.Open('ReadWrite');$trustAttempted=$true;$store.Add($cert)}finally{$store.Close()}
        $result=[PSCustomObject]@{Generation=$gen;Thumbprint=$cert.Thumbprint;Expires=$cert.NotAfter.ToString('o')}
        $cert.Reset()
        return $result
    }catch{
        $failure=$_
        try{Remove-Generation $gen -AllowIncomplete:(-not $trustAttempted)}catch{Write-Warning ('Certificate creation cleanup incomplete; recovery files retained: '+$_.Exception.Message)}
        throw $failure
    }
}
function Remove-Cert([string]$thumb){
    if($thumb -notmatch '^[0-9A-Fa-f]{40}$'){throw 'Invalid managed certificate thumbprint.'}
    $store=New-Object Security.Cryptography.X509Certificates.X509Store('Root','LocalMachine')
    try{
        $store.Open('ReadWrite')
        $found=$store.Certificates.Find('FindByThumbprint',$thumb,$false)
        foreach($c in $found){
            if($c.Subject -ne 'CN=ZATCA Local TLS Relay Auto'){throw 'Certificate does not match the managed relay identity.'}
            $store.Remove($c)
        }
        if($store.Certificates.Find('FindByThumbprint',$thumb,$false).Count -ne 0){throw 'Managed certificate remains trusted; preserving its recovery files.'}
    }finally{$store.Close()}
}
function Remove-Generation([string]$gen,[switch]$AllowIncomplete){
    if($gen -notmatch '^g-[a-f0-9]{32}$'){throw 'Invalid certificate generation.'}
    $dir=Join-Path (Join-Path $Root 'private') $gen
    if(-not (Test-Path -LiteralPath $dir)){throw 'Missing certificate generation; manual review required.'}
    Get-SafeTree $dir | Out-Null
    $der=Join-Path $dir 'local.cer'
    if(Test-Path -LiteralPath $der){
        $cert=New-Object Security.Cryptography.X509Certificates.X509Certificate2($der)
        try{
            if($cert.Subject -ne 'CN=ZATCA Local TLS Relay Auto'){throw 'Unexpected certificate in generated directory.'}
            Remove-Cert $cert.Thumbprint
        }finally{$cert.Reset()}
    }elseif(-not $AllowIncomplete){throw 'Missing generated certificate file; cannot verify trust removal. Recovery files retained.'}
    # Only the creation code can prove that no trust-store add was attempted.
    Remove-Item -LiteralPath $dir -Recurse -Force
}
function Config([string]$gen,[string]$dns){
    if($gen -notmatch '^g-[a-f0-9]{32}$' -or -not (Test-ResolverIPv4 $dns)){throw 'Invalid config parameters'}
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
function Task-Folder {
    $svc=New-Object -ComObject 'Schedule.Service'
    $svc.Connect()
    return $svc.GetFolder('\')
}
function Get-RelayTask {
    $folder=Task-Folder
    $tasks=$folder.GetTasks(1)
    for($i=1;$i -le $tasks.Count;$i++){
        $task=$tasks.Item($i)
        if($task.Name -ieq $TaskName){return $task}
    }
}
function Watch-Executable {return (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe')}
function Watch-Arguments {return ('-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "'+(Join-Path $Root 'Relay.ps1')+'" -Mode Watch')}
function Assert-TaskIdentity($task){
    if(-not $task){throw 'Managed startup task not found.'}
    $def=$task.Definition
    $user=[string]$def.Principal.UserId
    if($user -notin @($SystemSid,'SYSTEM','NT AUTHORITY\SYSTEM')){
        try{$sid=(New-Object Security.Principal.NTAccount($user)).Translate([Security.Principal.SecurityIdentifier]).Value}catch{$sid=''}
        if($sid -ne $SystemSid){throw 'Existing task is not running as Local SYSTEM. It was not changed.'}
    }
    if($def.Actions.Count -ne 1){throw 'Unexpected startup task actions. Existing task was not changed.'}
    $a=$def.Actions.Item(1)
    if([int]$a.Type -ne 0 -or ([string]$a.Path).Trim('"') -ine (Watch-Executable) -or [string]$a.Arguments -cne (Watch-Arguments) -or ([string]$a.WorkingDirectory).TrimEnd('\') -ine $Root.TrimEnd('\')){
        throw 'Existing startup task does not match the managed action. It was not changed.'
    }
}
function Get-OwnedTask {
    $task=Get-RelayTask
    Assert-TaskIdentity $task
    return $task
}
function Task-Running {
    $task=Get-OwnedTask
    return ([int]$task.State -eq 4)
}
function Start-WatchTask {
    $task=Get-OwnedTask
    if([int]$task.State -ne 4){$task.Run($null) | Out-Null}
}
function Remove-WatchTask {
    $task=Get-OwnedTask
    if([int]$task.State -notin @(1,3)){throw 'Supervisor state is not safely stopped/disabled; refusing to remove its task.'}
    $folder=Task-Folder
    $folder.DeleteTask($TaskName,0)
}
function Verify-Current {
    $lock=Lock
    try{
        $st=Assert-Managed
        Test-WithRetry $st.Thumbprint
        Assert-WatchConfiguration (Get-OwnedTask)
        Show-WatchTask
    }finally{$lock.Dispose()}
}
function Show-WatchTask {
    $task=Get-OwnedTask
    $status=switch([int]$task.State){0{'Unknown'} 1{'Disabled'} 2{'Queued'} 3{'Ready'} 4{'Running'} default{'Unknown'}}
    Say ("Startup task: "+$task.Name+"; State: "+$status)
}
function Watch-TaskXml([string]$root,[string]$exe,[string]$arguments) {
    $r=[Security.SecurityElement]::Escape($root)
    $e=[Security.SecurityElement]::Escape($exe)
    $a=[Security.SecurityElement]::Escape($arguments)
    # Task Scheduler 2.0 schema; explicit local service account via /RU SYSTEM.
    return @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Description>Local-only ZATCA TLS relay; renews local leaf and monitors nginx.</Description></RegistrationInfo>
  <Triggers><BootTrigger><Enabled>true</Enabled></BootTrigger></Triggers>
  <Principals><Principal id="System"><UserId>S-1-5-18</UserId><RunLevel>HighestAvailable</RunLevel></Principal></Principals>
  <Settings><MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy><DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries><StopIfGoingOnBatteries>false</StopIfGoingOnBatteries><StartWhenAvailable>true</StartWhenAvailable><AllowStartOnDemand>true</AllowStartOnDemand><Enabled>true</Enabled><ExecutionTimeLimit>PT0S</ExecutionTimeLimit><RestartOnFailure><Interval>PT1M</Interval><Count>3</Count></RestartOnFailure></Settings>
  <Actions Context="System"><Exec><Command>$e</Command><Arguments>$a</Arguments><WorkingDirectory>$r</WorkingDirectory></Exec></Actions>
</Task>
"@
}
function Read-TaskXmlValue($doc,$ns,[string]$xpath,[string]$default=''){
    $nodes=$doc.SelectNodes($xpath,$ns)
    if($nodes.Count -gt 1){throw "Duplicate task setting: $xpath"}
    if($nodes.Count -eq 0){return $default}
    return $nodes.Item(0).InnerText.Trim()
}
function Test-TaskDuration([string]$value,[TimeSpan]$expected){
    if([string]::IsNullOrWhiteSpace($value)){return $false}
    try{return ([Xml.XmlConvert]::ToTimeSpan($value) -eq $expected)}
    catch{return $false}
}
function Get-WatchConfiguration([string]$taskXml){
    $doc=New-Object Xml.XmlDocument
    $doc.XmlResolver=$null
    $doc.LoadXml($taskXml)
    $ns=New-Object Xml.XmlNamespaceManager($doc.NameTable)
    $ns.AddNamespace('t','http://schemas.microsoft.com/windows/2004/02/mit/task')
    if(-not $doc.SelectSingleNode('/t:Task/t:Settings',$ns)){throw 'Registered task XML lacks Settings.'}
    $triggerCount=$doc.SelectNodes('/t:Task/t:Triggers/*',$ns).Count
    $bootCount=$doc.SelectNodes('/t:Task/t:Triggers/t:BootTrigger',$ns).Count
    # Defaults are the documented Task Scheduler XML defaults, not guesses about COM properties.
    # An omitted ExecutionTimeLimit means 72 hours, never unlimited.
    $bootEnabled=Read-TaskXmlValue $doc $ns '/t:Task/t:Triggers/t:BootTrigger/t:Enabled' 'true'
    $enabled=Read-TaskXmlValue $doc $ns '/t:Task/t:Settings/t:Enabled' 'true'
    $demand=Read-TaskXmlValue $doc $ns '/t:Task/t:Settings/t:AllowStartOnDemand' 'true'
    $limit=Read-TaskXmlValue $doc $ns '/t:Task/t:Settings/t:ExecutionTimeLimit' 'PT72H'
    $instances=Read-TaskXmlValue $doc $ns '/t:Task/t:Settings/t:MultipleInstancesPolicy' 'IgnoreNew'
    $restart=Read-TaskXmlValue $doc $ns '/t:Task/t:Settings/t:RestartOnFailure/t:Count'
    $interval=Read-TaskXmlValue $doc $ns '/t:Task/t:Settings/t:RestartOnFailure/t:Interval'
    $issues=@()
    if($triggerCount -ne 1 -or $bootCount -ne 1){$issues+='Expected exactly one boot trigger'}
    if($bootEnabled -notin @('true','1')){$issues+='Boot trigger disabled'}
    if($enabled -notin @('true','1')){$issues+='Task disabled'}
    if($demand -notin @('true','1')){$issues+='Demand start disabled'}
    if(-not (Test-TaskDuration $limit ([TimeSpan]::Zero))){$issues+='Execution time limit is not unlimited'}
    if($instances -ne 'IgnoreNew'){$issues+='Multiple-instance policy is not IgnoreNew'}
    if($restart -ne '3' -or -not (Test-TaskDuration $interval ([TimeSpan]::FromMinutes(1)))){$issues+='Restart policy differs from three one-minute attempts'}
    return [PSCustomObject]@{
        Valid=($issues.Count -eq 0)
        Issues=($issues -join '; ')
        Summary=("Triggers={0}; BootTriggers={1}; BootEnabled={2}; Enabled={3}; AllowStartOnDemand={4}; ExecutionTimeLimit={5}; MultipleInstances={6}; RestartCount={7}; RestartInterval={8}" -f $triggerCount,$bootCount,$bootEnabled,$enabled,$demand,$limit,$instances,$restart,$interval)
    }
}
function Assert-WatchConfiguration($task){
    Assert-TaskIdentity $task
    $result=Get-WatchConfiguration ([string]$task.Xml)
    Say ("Startup task settings: "+$result.Summary)
    if(-not $result.Valid){throw ("Registered task settings rejected: "+$result.Issues)}
}
function Register-NativeWatch {
    if(Get-RelayTask){throw 'Existing task detected before native registration. Refusing to overwrite.'}
    Say 'Trying legacy-compatible native schtasks.exe with a Task Scheduler 2.0 XML definition.'
    $xmlPath=Join-Path $Root ('watch-task-'+[Guid]::NewGuid().ToString('N')+'.xml')
    try {
        [IO.File]::WriteAllText($xmlPath,(Watch-TaskXml $Root (Watch-Executable) (Watch-Arguments)),[Text.Encoding]::Unicode)
        # No /F: do not overwrite existing task. Close stdin so an unexpected prompt cannot hang.
        $psi=New-Object Diagnostics.ProcessStartInfo
        $psi.FileName=Join-Path $env:SystemRoot 'System32\schtasks.exe'
        $psi.Arguments='/Create /TN "\'+$TaskName+'" /XML "'+$xmlPath+'" /RU SYSTEM'
        $psi.UseShellExecute=$false; $psi.CreateNoWindow=$true
        $psi.RedirectStandardInput=$true; $psi.RedirectStandardOutput=$true; $psi.RedirectStandardError=$true
        $proc=[Diagnostics.Process]::Start($psi)
        try{
            $proc.StandardInput.Close()
            $outTask=$proc.StandardOutput.ReadToEndAsync(); $errTask=$proc.StandardError.ReadToEndAsync()
            if(-not $proc.WaitForExit(60000)){try{$proc.Kill()}catch{}; throw 'Native task registration timed out.'}
            if($outTask.Result){Say $outTask.Result.Trim()}
            if($errTask.Result){Write-Warning $errTask.Result.Trim()}
            if($proc.ExitCode -ne 0){throw "Native schtasks registration failed (exit $($proc.ExitCode))."}
            $script:CreatedWatchTask=$true
        }finally{$proc.Dispose()}
    }finally{if(Test-Path -LiteralPath $xmlPath){Remove-Item -LiteralPath $xmlPath -Force}}
    Say 'Startup task registered through native schtasks.exe.'
    Assert-WatchConfiguration (Get-OwnedTask)
}
function Register-Watch {
    if(Get-RelayTask){throw 'Scheduled task name already exists.'}
    $created=$false
    try{
        $a=New-ScheduledTaskAction -Execute (Watch-Executable) -Argument (Watch-Arguments) -WorkingDirectory $Root
        $t=New-ScheduledTaskTrigger -AtStartup
        $limit=[TimeSpan]::Zero
        if($Mode -eq 'Lab' -and $env:ZATCA_LAB_SCHTASKS -eq '1'){
            # Disposable hosted lab only: reproduce a task that was created successfully
            # but has a nonzero execution limit, to exercise post-registration fallback.
            $limit=[TimeSpan]::FromHours(1)
            Say 'LAB: deliberately registering an invalid finite timeout before native fallback.'
        }
        $s=New-ScheduledTaskSettingsSet -ExecutionTimeLimit $limit -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
        Register-ScheduledTask -TaskName $TaskName -Action $a -Trigger $t -Settings $s -User 'SYSTEM' -RunLevel Highest -Description 'Local-only ZATCA TLS relay; renews local leaf and monitors nginx.' | Out-Null
        $created=$true
        $script:CreatedWatchTask=$true
        Say 'Startup task registered through ScheduledTasks.'
        Assert-WatchConfiguration (Get-OwnedTask)
        return
    }catch{
        Write-Warning ('ScheduledTasks registration or validation failed: '+(Error-Detail $_))
        $existing=Get-RelayTask
        if($existing){
            # Only the task successfully created by this invocation may be removed.
            # Never replace a task whose origin, identity or stopped status is uncertain.
            if(-not $created){throw 'Task appeared after the registration error. Refusing to overwrite; review rollback details.'}
            Assert-TaskIdentity $existing
            if([int]$existing.State -notin @(1,3)){throw 'New task is not safely stopped/disabled. Refusing to replace it.'}
            Remove-WatchTask
            if(Get-RelayTask){throw 'Task still exists after cleanup; native registration refused.'}
            $script:CreatedWatchTask=$false
            Say 'Removed only the newly created invalid task; trying native registration.'
            if($Mode -eq 'Lab' -and $env:ZATCA_LAB_SCHTASKS -eq '1'){$script:LabTaskSettingsFallbackVerified=$true}
        }
    }
    $script:CreatedWatchTask=$false
    Register-NativeWatch
}
function Assert-NoTaskReference($folder){
    $tasks=$folder.GetTasks(1)
    for($i=1;$i -le $tasks.Count;$i++){
        $task=$tasks.Item($i)
        if(([string]$task.Xml).IndexOf($Root,[StringComparison]::OrdinalIgnoreCase) -ge 0 -or $task.Name -ieq $TaskName){throw 'A scheduled task still references this installation. No files were moved.'}
    }
    $children=$folder.GetFolders(0)
    for($i=1;$i -le $children.Count;$i++){Assert-NoTaskReference ($children.Item($i))}
}
function Assert-Recoverable {
    # Only early, protected setup leftovers: never reconstruct or delete unknown credentials.
    if(Test-Path -LiteralPath $StateFile){throw 'An installation state file exists. Existing managed or damaged installation was NOT replaced.'}
    Assert-ProtectedTree -AllowCurrentAdmin
    if(-not (Test-Path -LiteralPath (Join-Path $Root 'Relay.ps1') -PathType Leaf) -or -not (Test-Path -LiteralPath (Join-Path $Root 'private') -PathType Container)){
        throw 'Unrecognized directory contents. Manual review required.'
    }
    if(@(Get-ChildItem -LiteralPath (Join-Path $Root 'private') -Force | Where-Object {$_.Name -match '^g-|^local\.(cer|crt|key)$|^hosts\.original$'}).Count -gt 0){throw 'Certificate or hosts backup artifacts present. Manual review required.'}
    if(@(Port-Listeners).Count -gt 0 -or @(Host-Lines).Count -gt 0){throw 'Port or hostname conflict. No files were moved.'}
    Assert-NoTaskReference (Task-Folder)
    foreach($pr in @(Get-WmiObject Win32_Process -ErrorAction Stop)){
        if($pr.ProcessId -eq $PID){continue}
        if(($pr.ExecutablePath -and $pr.ExecutablePath.StartsWith($Root+'\',[StringComparison]::OrdinalIgnoreCase)) -or ($pr.CommandLine -and ($pr.CommandLine.IndexOf($Root,[StringComparison]::OrdinalIgnoreCase) -ge 0 -or $pr.CommandLine -match '(?i)Relay\.ps1.*-Mode\s+(Install|Menu)'))){
            throw 'An installation or related process is still active. Close it before recovering.'
        }
    }
    if(Get-ChildItem Cert:\LocalMachine\Root | Where-Object {$_.Subject -eq 'CN=ZATCA Local TLS Relay Auto'}){throw 'An existing local relay certificate is trusted. Manual review required.'}
}
function Backup-Incomplete {
    Assert-Recoverable
    $backup=$Root+'.incomplete-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[Guid]::NewGuid().ToString('N').Substring(0,8)
    # Same-volume move preserves the protected ACL. No files from it are executed.
    [IO.Directory]::Move($Root,$backup)
    Say ("Incomplete installation preserved at: "+$backup)
    return $backup
}
function Repair-Core {
    $st=State
    if(-not $st.Complete){throw 'Installation not complete. Review or uninstall.'}
    Check-CA
    $newDns=Resolver
    $oldConfig=[IO.File]::ReadAllText($Conf)
    if($newDns -ne $st.Dns){
        try{
            Write-AtomicText $Conf (Config $st.Generation $newDns)
            Nginx-Command '-t -c conf/relay.conf'; Reload-Relay
            Test-WithRetry $st.Thumbprint $false
            $st.Dns=$newDns; Save-State $st
        }catch{Write-AtomicText $Conf $oldConfig;Reload-Relay;throw}
    }else{Start-Relay}
    Add-Host;Test-WithRetry $st.Thumbprint
}
function Submit-Maintenance([ValidateSet('Renew','Repair','Stop')][string]$action){
    $task=Get-OwnedTask
    $req=Join-Path $Root 'request.json'
    $receipt=Join-Path $Root 'receipt.json'
    $id=[Guid]::NewGuid().ToString('N')
    $lock=Lock
    try{
        Assert-Managed | Out-Null
        if(Test-Path $req){throw 'A previous maintenance request is still pending.'}
        $data=[PSCustomObject]@{Id=$id;Action=$action}
        [IO.File]::WriteAllText($req,($data | ConvertTo-Json),$Utf8)
        Set-ManagedOwner $req
    }finally{$lock.Dispose()}
    if([int]$task.State -ne 4){Start-WatchTask}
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
        Write-AtomicText $Conf (Config $new.Generation $dns)
        Nginx-Command '-t -c conf/relay.conf'
        Reload-Relay
        Test-WithRetry $new.Thumbprint
        $oldGen=$st.Generation
        $st.Generation=$new.Generation; $st.Thumbprint=$new.Thumbprint; $st.Expires=$new.Expires; $st.Dns=$dns
        Save-State $st
    } catch {
        $failure=$_
        try{
            Write-AtomicText $Conf $oldConfig
            Reload-Relay
            # Re-read committed state; never discard the new trust if restoration is uncertain.
            $committed=State
            Test-WithRetry $committed.Thumbprint
            if($new -and $committed.Generation -ne $new.Generation){Remove-Generation $new.Generation}
        }catch{
            Log ('Renewal rollback requires manual review; generated recovery files retained: '+$_.Exception.Message)
            Write-Warning 'Renewal rollback could not be verified; certificate recovery files were preserved.'
        }
        throw $failure
    }
    try{Remove-Generation $oldGen}catch{
        Log ('Old certificate cleanup needs attention; generation retained if trust could not be removed: '+$_.Exception.Message)
        Write-Warning 'Old certificate cleanup needs attention; review local manager.log.'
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
    $mutex=New-Object Threading.Mutex($false,'Global\ZATCA-TLS-Relay-Auto-Install-v1')
    $held=$false
    try{
        try{$held=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$held=$true}
        if(-not $held){throw 'Another installation is running. Please wait.'}
        Install-Core
    }finally{if($held){$mutex.ReleaseMutex()};$mutex.Dispose()}
}
function Install-Core {
    Phase 'Preflight'
    Report-OS
    $recover=(Test-Path -LiteralPath $Root)
    if($recover){Assert-Recoverable}
    if(Get-RelayTask){throw 'Task name already exists.'}
    if(@(Port-Listeners).Count -gt 0){throw 'Port 443 already in use. Existing relay / IIS / other service was NOT stopped.'}
    if(@(Host-Lines).Count -gt 0){throw 'Existing ZATCA hosts entry detected. Existing manual setup was NOT modified.'}
    $dns=Resolver
    $src=Join-Path $PSScriptRoot 'payload'
    Hash (Join-Path $src 'nginx.exe') 'C83BCBC9B1D22F371DC6A24C0ED2B93386487F3D998419418BC9F39D441FFECE'
    Hash (Join-Path $src 'globalsign-r46.pem') 'DCC1A6246E13880CA5B73EF547E082DD0401E4D8837B6D211BE82F7BE791AC65'
    Hash (Join-Path $src 'OpenSSL-x64-hybridCRT-4.1.1.msi') 'A28D0E3E607BC5BEF0138644E2EA8DB0D5ACD1D7BC0A408341EDE2323B9DAB04'
    if($recover){Phase 'Preserve incomplete installation'; Backup-Incomplete | Out-Null}
    $new=$null;$made=$false;$registrationAttempted=$false;$hostAdded=$false
    $script:CreatedWatchTask=$false
    try{
        Phase 'Create protected installation directory'
        Protect-Root; $made=$true
        Copy-Item -LiteralPath (Join-Path $src 'nginx.exe') -Destination $Nginx
        Hash $Nginx 'C83BCBC9B1D22F371DC6A24C0ED2B93386487F3D998419418BC9F39D441FFECE'
        Copy-Item -LiteralPath (Join-Path $src 'globalsign-r46.pem') -Destination (Join-Path $Root 'private\globalsign-r46.pem')
        Copy-Item -LiteralPath $PSCommandPath -Destination (Join-Path $Root 'Relay.ps1')
        Copy-Item -Path (Join-Path $PSScriptRoot 'licenses\*') -Destination (Join-Path $Root 'licenses')
        Phase 'Prepare OpenSSL and upstream CA'
        Install-OpenSSL (Join-Path $src 'OpenSSL-x64-hybridCRT-4.1.1.msi')
        Check-CA
        Copy-Item -LiteralPath $HostsFile -Destination (Join-Path $Root 'private\hosts.original')
        Phase 'Generate and trust host-limited TLS certificate'
        $new=Make-Cert
        $st=[PSCustomObject]@{Product='ZATCA-Relay-Auto-v1';Complete=$false;Generation=$new.Generation;Thumbprint=$new.Thumbprint;Expires=$new.Expires;Dns=$dns}
        Save-State $st
        [IO.File]::WriteAllText((Join-Path $Root 'manager.lock'),'',$Utf8)
        [IO.File]::WriteAllText((Join-Path $Root 'logs\manager.log'),'',$Utf8)
        [IO.File]::WriteAllText($Conf,(Config $new.Generation $dns),$Utf8)
        Phase 'Start nginx and verify upstream HTTPS'
        Nginx-Command '-t -c conf/relay.conf'
        Start-Relay
        Test-WithRetry $new.Thumbprint $false
        Phase 'Apply hostname mapping and verify HTTPS'
        Add-Host;$hostAdded=$true
        Test-WithRetry $new.Thumbprint
        $st.Complete=$true; Save-State $st
        # Hand off running relay to SYSTEM supervisor without duplicating listener.
        # Existing invoice application should not be synchronizing during initial setup.
        Phase 'Stop temporary nginx before supervisor handoff'
        Stop-Relay
        Phase 'Normalize file owners'
        Normalize-Owners
        Phase 'Verify protected installation'
        Assert-Managed | Out-Null
        Phase 'Register startup task'
        $registrationAttempted=$true
        Register-Watch
        Phase 'Start SYSTEM supervisor'
        Start-WatchTask
        for($i=0;$i -lt 30;$i++){if((Running) -and (Task-Running)){break};Start-Sleep -Seconds 1}
        if(-not (Running)){throw 'Automatic startup task failed to start the relay.'}
        Test-WithRetry $new.Thumbprint
        if(-not (Task-Running)){throw 'Automatic supervisor is not running.'}
        Log 'Installation successful.'
        Say 'SUCCESS: Local relay installed, tested, and running under the startup task.'
        Say ('Certificate expires: '+$new.Expires+'; automatic renewal starts 21 days before expiry.')
    }catch{
        $failure=$_
        $failedPhase=$script:Phase
        Write-Warning ('Setup failed; attempting rollback: '+(Error-Detail $failure $failedPhase))
        $safeCleanup=$true
        if($registrationAttempted){
            try{
                $task=Get-RelayTask
                if($task){
                    if(-not $script:CreatedWatchTask){throw 'Task creation was not confirmed. Refusing to modify a task of uncertain origin.'}
                    Assert-TaskIdentity $task
                    if([int]$task.State -eq 4){
                        Submit-Maintenance 'Stop'
                        $deadline=(Get-Date).AddSeconds(30)
                        while((Task-Running) -and (Get-Date) -lt $deadline){Start-Sleep -Seconds 1}
                    }
                    Remove-WatchTask
                }
            }catch{$safeCleanup=$false;Write-Warning ('Automatic task cleanup needs attention; preserving installation: '+(Error-Detail $_ 'Rollback task'))}
        }
        if($safeCleanup -and $made){
            try{Stop-Relay; if(@(Owned-Nginx).Count -gt 0){throw 'Managed nginx still active.'}}
            catch{$safeCleanup=$false;Write-Warning ('Relay cleanup needs attention: '+(Error-Detail $_ 'Rollback relay'))}
        }
        if($safeCleanup -and $made){
            try{
                if($hostAdded -or @(Host-Lines | Where-Object {Managed-HostLine $_}).Count -gt 0){Remove-Host}
                foreach($d in @(Get-ChildItem -LiteralPath (Join-Path $Root 'private') -Directory | Where-Object {$_.Name -match '^g-[a-f0-9]{32}$'})){
                    Remove-Generation $d.Name
                }
                if(Get-RelayTask){throw 'Startup task still exists; retaining directory.'}
                Get-SafeTree $Root | Out-Null
                Remove-Item -LiteralPath $Root -Recurse -Force
                Say 'Rollback completed; managed files removed.'
            }catch{Write-Warning ('Rollback retained remaining files for review: '+(Error-Detail $_ 'Rollback files'))}
        }
        $script:Phase=$failedPhase
        throw $failure
    }
}
function Uninstall([switch]$Confirmed) {
    $st=Assert-Managed
    if(-not $Confirmed -and (Read-Host 'Type REMOVE to restore direct ZATCA routing and remove the local relay') -cne 'REMOVE'){return}
    if(Get-RelayTask){
        $task=Get-OwnedTask
        if([int]$task.State -eq 4){
            Submit-Maintenance 'Stop'
            $deadline=(Get-Date).AddSeconds(30)
            while((Task-Running) -and (Get-Date) -lt $deadline){Start-Sleep -Seconds 1}
        }
        if(Task-Running){throw 'Supervisor did not stop; installation was not removed.'}
    }
    $lock=Lock
    try{
        Stop-Relay
        Remove-Host
        foreach($d in @(Get-ChildItem (Join-Path $Root 'private') -Directory | Where-Object {$_.Name -match '^g-[a-f0-9]{32}$'})){
            Remove-Generation $d.Name
        }
        if(Get-RelayTask){Remove-WatchTask}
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
    $installed=$false; $before=$null; $after=$null; $backup=$null
    try {
        if($env:ZATCA_LAB_SCHTASKS -eq '1'){
            Protect-Root
            Set-Content -LiteralPath (Join-Path $Root 'Relay.ps1') -Value '# Synthetic interrupted installation' -Encoding ASCII
            Set-Content -LiteralPath (Join-Path $Root 'test-marker.txt') -Value 'synthetic-only' -Encoding ASCII
            # A generated certificate directory must make automatic recovery refuse.
            $fakeCert=Join-Path $Root 'private\g-test'
            New-Item -ItemType Directory -Path $fakeCert | Out-Null
            $rejected=$false
            try{Assert-Recoverable}catch{$rejected=$true}
            if(-not $rejected){throw 'Lab: certificate artifact did not block recovery.'}
            Remove-Item -LiteralPath $fakeCert
            Assert-Recoverable
            Say 'LAB PASS: safe incomplete setup recognized and certificate artifacts rejected.'
        }
        Install
        $installed=$true
        if($env:ZATCA_LAB_SCHTASKS -eq '1'){
            $matches=@(Get-ChildItem -LiteralPath (Split-Path -Parent $Root) -Directory -Filter 'ZATCA-TLS-Relay-Auto.incomplete-*' | Where-Object {Test-Path -LiteralPath (Join-Path $_.FullName 'test-marker.txt')})
            if($matches.Count -ne 1){throw 'Lab: expected exactly one synthetic protected backup.'}
            $backup=$matches[0].FullName
            if((Get-Content -LiteralPath (Join-Path $backup 'test-marker.txt') -Raw).Trim() -ne 'synthetic-only'){throw 'Lab: backup data changed.'}
            if(-not $script:LabTaskSettingsFallbackVerified){throw 'Lab: post-registration validation fallback was not exercised.'}
            Say 'LAB PASS: incomplete directory preserved; invalid registered task safely replaced using native scheduler fallback.'
        }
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
        while((Task-Running) -and (Get-Date) -lt $deadline){Start-Sleep -Seconds 1}
        if((Task-Running)){throw 'Lab: supervisor did not stop'}
        Start-WatchTask
        for($i=0;$i -lt 30;$i++){if((Running) -and (Task-Running)){break};Start-Sleep -Seconds 1}
        if(-not (Running)){throw 'Lab: relay did not restart from task'}
        Test-WithRetry $after.Thumbprint
        Say 'LAB PASS: task-driven stop/start (not an OS reboot).'
    }finally{
        if($installed){
            Uninstall -Confirmed
            if((Test-Path $Root) -or (Get-RelayTask) -or @(Host-Lines).Count -gt 0){throw 'Lab: managed artifacts remain after removal'}
            $thumbs=@(@($before,$after) | Where-Object {$_} | ForEach-Object {$_.Thumbprint})
            if(Get-ChildItem Cert:\LocalMachine\Root | Where-Object {$_.Thumbprint -in $thumbs}){throw 'Lab: managed local certificate remains after removal'}
            Say 'LAB PASS: uninstallation and scoped cleanup.'
        }
        if($backup){Get-SafeTree $backup | Out-Null; Remove-Item -LiteralPath $backup -Recurse -Force}
    }
}
try{
    Assert-Admin
    if($Mode -eq 'Watch'){Watch;exit 0}
    if($Mode -eq 'Lab'){Invoke-DisposableLab;exit 0}
    # Non-interactive GUI entry points; every state-changing action requires explicit consent.
    if($Mode -eq 'Status'){
        if(-not (Test-Path $Root)){
            if(@(Port-Listeners).Count -gt 0 -or @(Host-Lines).Count -gt 0 -or (Get-RelayTask)){
                Write-Output 'STATE|Conflict|'
            }else{Write-Output 'STATE|Absent|'}
        }elseif(-not (Test-Path -LiteralPath $StateFile)){
            try{
                Assert-Recoverable
                Say 'Safe early installation leftovers detected. Confirm Install to preserve them and retry.'
                Write-Output 'STATE|Recoverable|'
            }catch{
                Write-Warning ('Incomplete installation requires manual review: '+(Error-Detail $_ 'Recovery preflight'))
                Write-Output 'STATE|Conflict|'
            }
        }else{
            $st=Assert-Managed
            $task=Get-RelayTask
            $status='Attention'
            if($st.Complete -and $task -and (Task-Running) -and (Running) -and ([datetime]$st.Expires -gt (Get-Date))){
                $mapping=@(Host-Lines)
                $trusted=Test-Path -LiteralPath ('Cert:\LocalMachine\Root\'+$st.Thumbprint)
                if($mapping.Count -eq 1 -and (Managed-HostLine $mapping[0]) -and $trusted -and (Get-WatchConfiguration ([string]$task.Xml)).Valid){$status='Running'}
            }
            Write-Output ('STATE|'+$status+'|'+$st.Expires)
        }
        exit 0
    }
    if($Mode -ne 'Menu'){
        if($Mode -in @('Install','Repair','Renew','Remove') -and -not $ConfirmChanges){throw 'Explicit confirmation required for modifications.'}
        if($Mode -eq 'Install'){Install;exit 0}
        Phase $Mode
        $st=Assert-Managed
        switch($Mode){
            'Verify' {Verify-Current}
            'Repair' {Submit-Maintenance 'Repair'}
            'Renew' {Submit-Maintenance 'Renew'}
            'Remove' {Uninstall -Confirmed}
        }
        exit 0
    }

    Write-Host "`nZATCA LOCAL TLS RELAY - Windows Server`n" -ForegroundColor Cyan
    if(-not (Test-Path $Root) -or -not (Test-Path -LiteralPath $StateFile)){
        if(Test-Path $Root){Assert-Recoverable; Write-Host 'Safe incomplete setup will be backed up before reinstalling.'}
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
            '1' {Verify-Current}
            '2' {Submit-Maintenance 'Repair'}
            '3' {Submit-Maintenance 'Renew'}
            '4' {Uninstall}
            default {exit 0}
        }
    }
    if($Mode -eq 'Menu'){[void](Read-Host 'Press Enter to close')}
    exit 0
}catch{
    Write-Host ('ERROR: '+(Error-Detail $_)) -ForegroundColor Red
    if($Mode -eq 'Watch'){Log ('Fatal: '+$_.Exception.Message)}elseif($Mode -eq 'Menu'){[void](Read-Host 'Press Enter to close')}
    exit 1
}
