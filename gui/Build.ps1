#requires -Version 5.1
# Build on Windows with .NET Framework reference assemblies, not on the legacy server.
param([Parameter(Mandatory=$true)][string]$OutputDirectory)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$OutputDirectory=[IO.Path]::GetFullPath($OutputDirectory)
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
$work=Join-Path $env:RUNNER_TEMP ('zatca-gui-build-'+[Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work | Out-Null
try{
    $refs=Join-Path $work 'refs'
    # Official fixed-version Microsoft reference assemblies; compile only, no runtime dependency.
    & nuget.exe install Microsoft.NETFramework.ReferenceAssemblies.net451 -Version 1.0.3 -OutputDirectory $refs -Source 'https://api.nuget.org/v3/index.json' -NonInteractive -DirectDownload
    if($LASTEXITCODE -ne 0){throw 'Reference assembly restore failed.'}
    $ref=Join-Path $refs 'Microsoft.NETFramework.ReferenceAssemblies.net451.1.0.3\build\.NETFramework\v4.5.1'
    $stage=Join-Path $work 'stage'
    New-Item -ItemType Directory -Path $stage | Out-Null
    foreach($name in @('Relay.ps1','payload','licenses')){Copy-Item -LiteralPath (Join-Path $root $name) -Destination $stage -Recurse}
    $zip=Join-Path $work 'EmbeddedPayload.zip'
    Compress-Archive -Path "$stage\*" -DestinationPath $zip -CompressionLevel Optimal
    $exe=Join-Path $OutputDirectory 'ZATCA-TLS-Compatibility-Tool.exe'
    $csc=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    $refsArgs=@('mscorlib','System','System.Core','System.Windows.Forms','System.Drawing','System.IO.Compression') | ForEach-Object { "/reference:$(Join-Path $ref ($_.ToString()+'.dll'))" }
    $arguments=@('/noconfig','/nostdlib+','/target:winexe','/platform:x64','/optimize+','/codepage:65001',"/win32manifest:$(Join-Path $PSScriptRoot 'app.manifest')","/resource:$zip,ZatcaPayload","/out:$exe")+$refsArgs+@((Join-Path $PSScriptRoot 'Program.cs'))
    & $csc @arguments
    if($LASTEXITCODE -ne 0 -or -not (Test-Path $exe)){throw 'GUI compilation failed.'}
    $env:ZATCA_GUI_PREVIEW_DIR=$OutputDirectory
    $run=Start-Process -FilePath $exe -ArgumentList '--self-test' -Wait -PassThru
    if($run.ExitCode -ne 0){if(Test-Path (Join-Path $OutputDirectory 'layout-test-error.txt')){Get-Content (Join-Path $OutputDirectory 'layout-test-error.txt')};throw 'GUI layout test failed.'}
    $ar=Join-Path $OutputDirectory 'UI-preview-ar.png'
    $en=Join-Path $OutputDirectory 'UI-preview-en.png'
    if((-not (Test-Path $ar)) -or (-not (Test-Path $en)) -or ((Get-FileHash $ar).Hash -eq (Get-FileHash $en).Hash)){
        Remove-Item $ar,$en -Force -ErrorAction SilentlyContinue
        Write-Host 'Optional preview screenshots unavailable; removed unverified preview files.'
    }
    Write-Host 'PASS: x64 WinForms build against .NET Framework 4.5.1; 120 language, scaling, viewport and status layout cases; embedded payload and read-only status.'
}finally{Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue}
