param([switch]$SelfTest)
& (Join-Path $PSScriptRoot 'History-Migration-Ui.ps1') -Provider Codex -SelfTest:$SelfTest
