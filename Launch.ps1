$ErrorActionPreference='Stop'
try { & (Join-Path $PSScriptRoot 'KittyCleaner.ps1') }
catch {
 $details=($_ | Format-List * -Force | Out-String)+"`r`n"+$_.ScriptStackTrace
 try { [IO.File]::WriteAllText((Join-Path $PSScriptRoot 'startup-error.txt'),$details,(New-Object Text.UTF8Encoding($true))) } catch {}
 Write-Host $details -ForegroundColor Red
 try { Add-Type -AssemblyName PresentationFramework; [void][Windows.MessageBox]::Show($details,'Kitty Cleaner startup error') } catch {}
 exit 1
}
