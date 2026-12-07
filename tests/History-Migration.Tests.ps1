param(
    [string]$ScratchRoot = [IO.Path]::GetTempPath(),
    [string]$TargetRoot = 'D:\'
)

$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'src\migration\History-Migration.ps1')
if (!(Test-Path -LiteralPath $TargetRoot -PathType Container) -or
    [IO.Path]::GetPathRoot($ScratchRoot) -ne 'C:\' -or [IO.Path]::GetPathRoot($TargetRoot) -ne 'D:\') {
    'SKIP: this integration test needs temporary directories on C: and D:.'
    return
}

function Assert-Condition($condition, [string]$message) {
    if (!$condition) { throw $message }
}

# Fixtures have no active client and no product configuration outside their temporary paths.
function Assert-HistoryMigrationAppClosed($plan) {}
function Get-CodexHistoryConfiguredHomes {}

function Remove-TestFixture([string]$folder, [string]$parent, [string]$expectedName) {
    if (!(Test-Path -LiteralPath $folder -PathType Container)) { return }
    $item = Get-Item -LiteralPath $folder -Force
    if ($item.FullName -ne $folder -or $item.Parent.FullName.TrimEnd('\') -ne $parent.TrimEnd('\') -or
        $item.Name -ne $expectedName -or $item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "Unexpected fixture cleanup path $folder"
    }
    $null = Get-HistoryMigrationInventory $item.FullName
    Remove-Item -LiteralPath ('\\?\' + $item.FullName) -Force -Recurse
}

$initialClaudeDirectory = $env:CLAUDE_CONFIG_DIR
$ScratchRoot = [IO.Path]::GetFullPath($ScratchRoot)
$TargetRoot = [IO.Path]::GetFullPath($TargetRoot)
foreach ($provider in 'Codex','ClaudeCode') {
    $fixtureName = 'kitty-history-test-' + [guid]::NewGuid().ToString('N')
    $profile = Join-Path $ScratchRoot $fixtureName
    $destination = Join-Path $TargetRoot $fixtureName
    $plan = $null
    [void][IO.Directory]::CreateDirectory($profile)
    try {
        $firstId = '01234567-89ab-cdef-0123-456789abcdef'
        $secondId = '12345678-9abc-def0-1234-56789abcdef0'
        if ($provider -eq 'ClaudeCode') {
            $env:CLAUDE_CONFIG_DIR = Join-Path $profile 'custom-claude'
            [void][IO.Directory]::CreateDirectory($env:CLAUDE_CONFIG_DIR)
            $unrelated = Join-Path $env:CLAUDE_CONFIG_DIR 'settings.json'
            [IO.File]::WriteAllText($unrelated, '{"theme":"dark"}')
            $first = "project-folder\$firstId.jsonl"
            $second = "another-project\$secondId.jsonl"
        } else {
            $first = "sessions\2026\12\07\rollout-2026-12-07T10-10-10-$firstId.jsonl"
            $second = "sessions\2026\12\07\rollout-2026-12-07T10-10-10-$secondId.jsonl"
        }

        $plan = New-HistoryMigrationPlan -Provider $provider -ProfilePath $profile -DestinationParent $destination
        Assert-Condition ((Get-HistoryMigrationState $plan) -eq 'Absent') "$provider did not detect the absent source"
        if ($provider -eq 'ClaudeCode') {
            Assert-Condition ($plan.Source -eq (Join-Path $env:CLAUDE_CONFIG_DIR 'projects')) 'Claude ignored its configured directory'
        }
        foreach ($relative in @($first,$second)) {
            $file = Join-Path $plan.Source $relative
            [void][IO.Directory]::CreateDirectory((Split-Path -LiteralPath $file))
            [IO.File]::WriteAllText($file, 'original history')
        }
        if ($provider -eq 'Codex') {
            [IO.File]::WriteAllText((Join-Path $plan.Source 'state_5.sqlite'), 'mock index')
        } else {
            $longRelativePath = 'project-folder\' + ('a' * 145) + '\' + ('b' * 125) + '\tool-results\附件 with spaces.txt'
            $longSource = '\\?\' + (Join-Path $plan.Source $longRelativePath)
            $longTarget = '\\?\' + (Join-Path $plan.Target $longRelativePath)
            Assert-Condition ($longSource.Length -gt 320 -and $longTarget.Length -gt 320) 'Fixture must exceed the standard Windows path limit on both drives'
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($longSource))
            [IO.File]::WriteAllText($longSource, 'long-path attachment')
            [IO.File]::SetAttributes($longSource, [IO.FileAttributes]::ReadOnly)
        }

        Assert-Condition ((Get-HistoryMigrationState $plan) -eq 'Local') "$provider did not detect local history"
        $result = Invoke-HistoryMigrationAction $plan Migrate
        Assert-Condition ($result.State -eq 'PendingRelease') "$provider migration was not pending verification"
        $oldEntry = Join-Path $plan.Source $first
        $newEntry = Join-Path $plan.Target $first
        $backupEntry = Join-Path $plan.Backup $first
        Assert-Condition (Test-HistoryMigrationJunction $plan) "$provider old path is not linked"
        Assert-Condition ((Get-Content -LiteralPath $oldEntry) -eq 'original history') "$provider transcript inaccessible via the old path"
        Assert-Condition ((Get-Content -LiteralPath $backupEntry) -eq 'original history') "$provider original backup was lost"

        [IO.Directory]::Delete($plan.Source,$false)
        Assert-Condition ((Get-HistoryMigrationState $plan) -eq 'Interrupted') "$provider did not detect an interrupted junction switch"
        $result = Invoke-HistoryMigrationAction $plan Migrate
        Assert-Condition ($result.State -eq 'PendingRelease') "$provider could not recover an interrupted switch"

        [IO.File]::Move($newEntry, "$newEntry.hold")
        $blocked = $false
        try { $null = Invoke-HistoryMigrationAction $plan Release } catch { $blocked = $true }
        Assert-Condition ($blocked -and [IO.File]::Exists($backupEntry)) "$provider lost its backup when a chat was missing"
        if ($provider -eq 'Codex') {
            $newEntry += '.zst'
            $oldEntry += '.zst'
        }
        [IO.File]::Move((Join-Path $plan.Target "$first.hold"), $newEntry)

        $result = Invoke-HistoryMigrationAction $plan Release
        Assert-Condition ($result.State -eq 'Migrated') "$provider release failed"
        Assert-Condition (!(Test-Path -LiteralPath $plan.Backup)) "$provider backup remained after release"
        Assert-Condition ((Get-Content -LiteralPath $oldEntry) -eq 'original history') "$provider link stopped serving the chat after release"
        if ($provider -eq 'ClaudeCode') {
            Assert-Condition ([IO.File]::ReadAllText($unrelated) -eq '{"theme":"dark"}') 'Claude settings were modified'
            Assert-Condition ([IO.File]::ReadAllText($longSource) -eq 'long-path attachment') 'Long attachment inaccessible via the old path'
            Assert-Condition ([IO.File]::ReadAllText($longTarget) -eq 'long-path attachment') 'Long attachment did not survive release'
        }
        "PASS: $provider copied history, recovered the old path, and verified the backup release."
    } finally {
        if ($plan -and (Test-HistoryMigrationJunction $plan)) { [IO.Directory]::Delete($plan.Source,$false) }
        $env:CLAUDE_CONFIG_DIR = $initialClaudeDirectory
        Remove-TestFixture $profile $ScratchRoot $fixtureName
        Remove-TestFixture $destination $TargetRoot $fixtureName
    }
}