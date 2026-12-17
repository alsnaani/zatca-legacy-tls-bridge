#requires -Version 4.0
# Downloads and verifies the exact public vendor archives. No install or elevation.
param([string]$NginxZip,[string]$OpenSSLInstaller)
Set-StrictMode -Version 2
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$base=$PSScriptRoot
$downloads=Join-Path $base 'downloads'
$payload=Join-Path $base 'payload'
$licenses=Join-Path $base 'licenses'
$nginxHash='1913C83D49159B2624106DA6337095D34D835056CE585B91DD3AA76178F16538'
$opensslHash='A28D0E3E607BC5BEF0138644E2EA8DB0D5ACD1D7BC0A408341EDE2323B9DAB04'
$nginxExeHash='C83BCBC9B1D22F371DC6A24C0ED2B93386487F3D998419418BC9F39D441FFECE'
function Ensure-Directory([string]$path){
    if(-not (Test-Path -LiteralPath $path)){New-Item -ItemType Directory -Path $path | Out-Null}
    $item=Get-Item -LiteralPath $path -Force
    if(-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw "Unsafe directory: $path"}
}
function Check-Hash([string]$file,[string]$expected){
    $item=Get-Item -LiteralPath $file -Force
    if($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw "Unsafe file: $file"}
    if((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $expected){throw "SHA256 mismatch: $file. Do not execute this file."}
}
function Get-PinnedDownload([string]$url,[string]$file,[string]$expected){
    if(Test-Path -LiteralPath $file){Check-Hash $file $expected;return}
    $tmp=Join-Path $downloads ([Guid]::NewGuid().ToString('N')+'.part')
    try{
        Write-Host "Downloading $url"
        Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 300 -MaximumRedirection 6 -OutFile $tmp
        Check-Hash $tmp $expected
        Move-Item -LiteralPath $tmp -Destination $file
    }finally{if(Test-Path -LiteralPath $tmp){Remove-Item -LiteralPath $tmp -Force}}
}
function Copy-Safe([string]$source,[string]$dest){
    if(Test-Path -LiteralPath $dest){
        $item=Get-Item -LiteralPath $dest -Force
        if($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw "Unsafe destination: $dest"}
    }
    Copy-Item -LiteralPath $source -Destination $dest -Force
}
$oldProtocol=[Net.ServicePointManager]::SecurityProtocol
try{
    foreach($d in @($downloads,$payload,$licenses)){Ensure-Directory $d}
    [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
    if(-not $NginxZip){
        $NginxZip=Join-Path $downloads 'nginx-1.31.11.zip'
        Get-PinnedDownload 'https://nginx.org/download/nginx-1.31.11.zip' $NginxZip $nginxHash
    }
    if(-not $OpenSSLInstaller){
        $OpenSSLInstaller=Join-Path $downloads 'OpenSSL-x64-hybridCRT-4.1.1.msi'
        Get-PinnedDownload 'https://github.com/openssl/installer/releases/download/publish/4.1.1-2/OpenSSL-x64-hybridCRT-4.1.1.msi' $OpenSSLInstaller $opensslHash
    }
    Check-Hash $NginxZip $nginxHash
    Check-Hash $OpenSSLInstaller $opensslHash
    # Fixed entries only: never extract arbitrary paths from the ZIP.
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive=[IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $NginxZip).Path)
    try{
        $entries=@{'nginx-1.31.11/nginx.exe'=(Join-Path $payload 'nginx.exe')}
        foreach($name in @('LICENSE','OpenSSL.LICENSE','PCRE.LICENCE','zlib.LICENSE')){
            $entries['nginx-1.31.11/docs/'+$name]=Join-Path $licenses $name
        }
        foreach($name in $entries.Keys){
            $entry=$archive.GetEntry($name)
            if(-not $entry){throw "Missing expected ZIP entry: $name"}
            $dest=$entries[$name]
            if(Test-Path -LiteralPath $dest){
                $item=Get-Item -LiteralPath $dest -Force
                if($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw "Unsafe destination: $dest"}
            }
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,$dest,$true)
        }
    }finally{$archive.Dispose()}
    Check-Hash (Join-Path $payload 'nginx.exe') $nginxExeHash
    Copy-Safe $OpenSSLInstaller (Join-Path $payload 'OpenSSL-x64-hybridCRT-4.1.1.msi')
    Check-Hash (Join-Path $payload 'OpenSSL-x64-hybridCRT-4.1.1.msi') $opensslHash
    Check-Hash (Join-Path $payload 'globalsign-r46.pem') 'DCC1A6246E13880CA5B73EF547E082DD0401E4D8837B6D211BE82F7BE791AC65'
    Write-Host 'PASS: dependency payload prepared and SHA256-verified. No software was installed.' -ForegroundColor Green
    exit 0
}catch{
    Write-Host ('ERROR: '+$_.Exception.Message) -ForegroundColor Red
    Write-Host 'If TLS download fails on Server 2012 R2, prepare on a supported Windows computer and transfer the entire folder.'
    exit 1
}finally{[Net.ServicePointManager]::SecurityProtocol=$oldProtocol}
