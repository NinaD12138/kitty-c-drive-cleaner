param([switch]$SelfTest)
$ErrorActionPreference='Stop'
try {
    & (Join-Path $PSScriptRoot 'KittyCleaner.ps1') @PSBoundParameters
}
catch {
    $details=($_ | Format-List * -Force | Out-String)+"`r`n"+$_.ScriptStackTrace
    try {
        $data=Join-Path (Split-Path $PSScriptRoot -Parent) 'data'
        [void][IO.Directory]::CreateDirectory($data)
        [IO.File]::WriteAllText((Join-Path $data 'startup-error.txt'),$details,(New-Object Text.UTF8Encoding($true)))
    } catch {}
    Write-Host $details -ForegroundColor Red
    if(-not $SelfTest){
        try {Add-Type -AssemblyName PresentationFramework;[void][Windows.MessageBox]::Show($details,'KittyCleaner startup error')} catch {}
    }
    exit 1
}
