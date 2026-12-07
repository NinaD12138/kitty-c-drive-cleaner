. (Join-Path $PSScriptRoot 'Inventory.ps1')

function New-HistoryMigrationPlan {
    param(
        [ValidateSet('Codex','ClaudeCode')][string]$Provider = 'Codex',
        [string]$ProfilePath = $env:USERPROFILE,
        [string]$DestinationParent
    )

    $profile = [IO.Path]::GetFullPath($ProfilePath).TrimEnd('\')
    if ($Provider -eq 'Codex') {
        $label = 'Codex'
        $sourceParent = $profile
        $leaf = '.codex'
        $receiptName = '.kittycleaner-codex-migration.json'
        if (!$DestinationParent) { $DestinationParent = 'D:\CodexData' }
    } else {
        $label = 'Claude Code'
        $sourceParent = Get-ClaudeCodeConfigDirectory $profile
        $leaf = 'projects'
        $receiptName = '.kittycleaner-claude-code-migration.json'
        if (!$DestinationParent) { $DestinationParent = 'D:\ClaudeData' }
    }

    if ($sourceParent -notmatch '^[A-Za-z]:\\') { throw "$label 使用了无法识别的配置路径 $sourceParent" }
    $sourceParent = [IO.Path]::GetFullPath($sourceParent).TrimEnd('\')
    if ($Provider -eq 'ClaudeCode' -and $sourceParent -notlike 'C:\*') {
        throw "Claude Code 当前的历史目录位于 $(Join-Path $sourceParent $leaf)。"
    }
    $parent = [IO.Path]::GetFullPath($DestinationParent).TrimEnd('\')
    if ($profile -notlike 'C:\*' -or $parent -notlike 'D:\*' -or
        !(Test-PlainPath $profile) -or !(Test-PlainPath 'D:\')) {
        throw '需要在 C 盘使用本地 Windows 个人目录，并连接 D 盘。'
    }
    if ((Test-Path -LiteralPath $sourceParent) -and !(Test-PlainPath $sourceParent)) {
        throw "无法安全使用原目录 $sourceParent"
    }
    $drive = [IO.DriveInfo]::new('D:\')
    if (!$drive.IsReady -or $drive.DriveType -ne [IO.DriveType]::Fixed -or $drive.DriveFormat -ne 'NTFS') {
        throw 'D 盘必须是已就绪的 NTFS 固定磁盘。'
    }
    if ((Test-Path -LiteralPath $parent) -and !(Test-PlainPath $parent)) {
        throw "无法安全使用目标目录 $parent"
    }
    if (!(Test-PlainPath (Split-Path -LiteralPath $parent))) {
        throw "目标目录的上级目录不可用 $parent"
    }

    [pscustomobject]@{
        Provider = $Provider
        Label = $label
        Source = Join-Path $sourceParent $leaf
        Target = Join-Path $parent $leaf
        Backup = Join-Path $sourceParent ($leaf + '.kittycleaner-backup')
        Receipt = Join-Path $parent $receiptName
    }
}

function Get-ClaudeCodeConfigDirectory([string]$profile) {
    $configured = @(
        $env:CLAUDE_CONFIG_DIR
        [Environment]::GetEnvironmentVariable('CLAUDE_CONFIG_DIR', 'User')
        [Environment]::GetEnvironmentVariable('CLAUDE_CONFIG_DIR', 'Machine')
    ) | Where-Object { $_ } | Select-Object -First 1
    if ($configured) { return $configured }
    return (Join-Path $profile '.claude')
}

function Test-HistoryMigrationJunction($plan) {
    $link = Get-Item -LiteralPath $plan.Source -Force -ErrorAction SilentlyContinue
    $link -and $link.LinkType -eq 'Junction' -and
        ([string]($link.Target | Select-Object -First 1)).TrimEnd('\') -eq $plan.Target
}

function Assert-HistoryMigrationDirectory($plan, [string]$folder) {
    if ($plan.Provider -eq 'ClaudeCode') {
        if (!(Test-PlainPath $folder)) { throw "无法读取 Claude Code 历史目录 $folder" }
        foreach ($projectDirectory in Get-ChildItem -LiteralPath $folder -Directory -Force -ErrorAction Stop) {
            if (!($projectDirectory.Attributes -band [IO.FileAttributes]::ReparsePoint) -and
                (Get-ChildItem -LiteralPath $projectDirectory.FullName -Filter '*.jsonl' -File -Force -ErrorAction Stop |
                    Where-Object { $_.Name -match '^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}\.jsonl$' } |
                    Select-Object -First 1)) { return }
        }
        throw "此目录中未找到 Claude Code 会话记录 $folder"
    }
    if (!(Test-PlainPath $folder) -or
        (!(Test-Path -LiteralPath (Join-Path $folder 'sessions') -PathType Container) -and
         !(Test-Path -LiteralPath (Join-Path $folder 'archived_sessions') -PathType Container)) -or
        (!(Test-Path -LiteralPath (Join-Path $folder 'session_index.jsonl') -PathType Leaf) -and
         !(Get-ChildItem -LiteralPath $folder -Filter 'state_*.sqlite' -File -Force))) {
        throw "无法确认这是 Codex 历史目录 $folder"
    }
}

function Get-CodexHistoryConfiguredHomes {
    @([Environment]::GetEnvironmentVariable('CODEX_HOME', 'User'), $env:CODEX_HOME)
}

function Get-HistoryMigrationState($plan) {
    if ($plan.Provider -eq 'Codex') {
        foreach ($configuredHome in Get-CodexHistoryConfiguredHomes) {
            if ($configuredHome -and $configuredHome.TrimEnd('\') -notin @($plan.Source, $plan.Target)) {
                throw "Codex 使用了其他数据目录 $configuredHome"
            }
        }
    }

    $source = Get-Item -LiteralPath $plan.Source -Force -ErrorAction SilentlyContinue
    $target = Get-Item -LiteralPath $plan.Target -Force -ErrorAction SilentlyContinue
    $backup = Get-Item -LiteralPath $plan.Backup -Force -ErrorAction SilentlyContinue
    $hasReceipt = Test-Path -LiteralPath $plan.Receipt -PathType Leaf
    if ($backup) {
        if (!$hasReceipt -or !(Test-PlainPath $plan.Receipt) -or !(Test-PlainPath $plan.Backup)) {
            throw "发现需要保留的目录 $($plan.Backup)"
        }
        $receipt = Get-Content -LiteralPath $plan.Receipt -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if ($receipt.Source -ne $plan.Source -or $receipt.Target -ne $plan.Target -or $receipt.Backup -ne $plan.Backup) {
            throw '迁移记录与当前路径不匹配。'
        }
    }

    if (Test-HistoryMigrationJunction $plan) {
        Assert-HistoryMigrationDirectory $plan $plan.Target
        if ($backup) { return 'PendingRelease' }
        return 'Migrated'
    }
    if ($source -and !(Test-PlainPath $plan.Source)) {
        throw "旧路径指向其他位置或无法访问 $($plan.Source)"
    }
    if ($backup) {
        if ($source -or !$target) { throw "迁移副本需要人工核对 $($plan.Backup)" }
        Assert-HistoryMigrationDirectory $plan $plan.Target
        return 'Interrupted'
    }
    if ($source) {
        Assert-HistoryMigrationDirectory $plan $plan.Source
        return 'Local'
    }
    if ($target) {
        Assert-HistoryMigrationDirectory $plan $plan.Target
        if ($plan.Provider -eq 'Codex' -and (Get-CodexHistoryConfiguredHomes) -contains $plan.Target) {
            return 'LinkMissing'
        }
        throw "D 盘已有 $($plan.Label) 数据，需要先核对目录 $($plan.Target)"
    }
    return 'Absent'
}

function Get-HistoryMigrationInventory([string]$root) {
    if (!(Test-PlainPath $root)) { throw "无法读取目录 $root" }
    # Keep the extended-length prefix on enumerated paths through hashing.
    $root = '\\?\' + $root.TrimEnd('\')
    $entries = @{}
    $pending = [Collections.Generic.Stack[string]]::new()
    $pending.Push($root)
    while ($pending.Count) {
        foreach ($item in Get-ChildItem -LiteralPath $pending.Pop() -Force -ErrorAction Stop) {
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                throw "数据目录含有链接或云占位 $($item.FullName)"
            }
            $entries[$item.FullName.Substring($root.Length + 1)] = $item
            if ($item.PSIsContainer) { $pending.Push($item.FullName) }
        }
    }
    return $entries
}

function Assert-HistoryMigrationCopy([string]$source, [string]$target) {
    $original = Get-HistoryMigrationInventory $source
    $copy = Get-HistoryMigrationInventory $target
    if ($original.Count -ne $copy.Count) { throw '两个目录的文件清单不一致，已保留两边数据。' }
    foreach ($name in $original.Keys) {
        $item = $original[$name]
        $duplicate = $copy[$name]
        if (!$duplicate -or $item.PSIsContainer -ne $duplicate.PSIsContainer -or
            (!$item.PSIsContainer -and ($item.Length -ne $duplicate.Length -or
                (Get-FileHash -LiteralPath $item.FullName -ErrorAction Stop).Hash -ne
                (Get-FileHash -LiteralPath $duplicate.FullName -ErrorAction Stop).Hash))) {
            throw "副本校验未通过，已保留两边数据。文件 $name"
        }
    }
}

function Assert-HistoryMigrationAppClosed($plan) {
    if ($plan.Provider -eq 'Codex') {
        $running = Get-Process -Name 'codex','codex-*' -ErrorAction SilentlyContinue
    } else {
        $running = Get-Process -Name 'claude','claude-*','claude_*' -ErrorAction SilentlyContinue
        if (!$running) {
            $running = Get-CimInstance Win32_Process -Filter "Name='node.exe' OR Name='bun.exe'" -ErrorAction Stop |
                Where-Object { $_.CommandLine -match '(?i)[\\/]@anthropic-ai[\\/]claude-code[\\/]' } |
                Select-Object -First 1
        }
    }
    if ($running) { throw "请退出 $($plan.Label) 及正在运行的相关命令，再继续迁移。" }
}

function Set-HistoryMigrationJunction($plan) {
    [void](New-Item -ItemType Junction -Path $plan.Source -Target $plan.Target -ErrorAction Stop)
    if (!(Test-HistoryMigrationJunction $plan) -or ![IO.Directory]::Exists($plan.Source)) { throw '无法验证旧路径的目录链接。' }
    Assert-HistoryMigrationDirectory $plan $plan.Target
}

function Get-HistoryMigrationTranscriptKeys($plan, [string]$dataDirectory) {
    if ($plan.Provider -eq 'ClaudeCode') {
        foreach ($entry in (Get-HistoryMigrationInventory $dataDirectory).GetEnumerator()) {
            if (!$entry.Value.PSIsContainer -and $entry.Value.Extension -eq '.jsonl') {
                $entry.Key
            }
        }
        return
    }
    foreach ($folder in 'sessions', 'archived_sessions') {
        $path = Join-Path $dataDirectory $folder
        if (Test-Path -LiteralPath $path -PathType Container) {
            foreach ($name in (Get-HistoryMigrationInventory $path).Keys) {
                if ($name -match '(?i)-([a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12})\.jsonl(?:\.zst)?$') {
                    $Matches[1]
                }
            }
        }
    }
}

function Invoke-HistoryMigrationAction {
    param($Plan, [ValidateSet('Migrate','Release')][string]$Action)

    $ErrorActionPreference = 'Stop'
    $mutex = [Threading.Mutex]::new($false, ('Local\KittyCleaner' + $Plan.Provider + 'History'))
    $entered = $false
    try {
        try { $entered = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $entered = $true }
        if (!$entered) { throw "另一个 KittyCleaner 窗口正在处理 $($Plan.Label) 历史。" }
        $state = Get-HistoryMigrationState $Plan
        if ($Action -eq 'Release') {
            if ($state -ne 'PendingRelease') { throw '没有待释放的 C 盘副本。' }
            $knownTranscripts = @{}
            foreach ($key in Get-HistoryMigrationTranscriptKeys $Plan $Plan.Target) { $knownTranscripts[$key] = $true }
            foreach ($key in Get-HistoryMigrationTranscriptKeys $Plan $Plan.Backup) {
                if (!$knownTranscripts.ContainsKey($key)) { throw "D 盘副本缺少聊天 $key，已保留 C 盘备份。" }
            }
            $backup = Get-Item -LiteralPath $Plan.Backup -Force
            if ($backup.FullName -ne $Plan.Backup -or $backup.Name -ne ([IO.Path]::GetFileName($Plan.Source) + '.kittycleaner-backup') -or
                !(Test-HistoryMigrationJunction $Plan)) { throw 'C 盘备份路径发生变化。' }
            $items = Get-HistoryMigrationInventory $backup.FullName
            $bytes = [long](($items.Values | Where-Object { !$_.PSIsContainer } | Measure-Object Length -Sum).Sum)
            Remove-Item -LiteralPath ('\\?\' + $backup.FullName) -Recurse -Force
            Remove-Item -LiteralPath $Plan.Receipt -Force
            return [pscustomobject]@{ State = 'Migrated'; ReleasedBytes = $bytes }
        }

        if ($state -eq 'LinkMissing') {
            Set-HistoryMigrationJunction $Plan
            return [pscustomobject]@{ State = 'Migrated' }
        }
        if ($state -notin @('Local','Interrupted')) { throw "没有待迁移的 $($Plan.Label) 历史。" }
        Assert-HistoryMigrationAppClosed $Plan
        if ($state -eq 'Interrupted') {
            Assert-HistoryMigrationCopy $Plan.Backup $Plan.Target
            Set-HistoryMigrationJunction $Plan
            return [pscustomobject]@{ State = 'PendingRelease' }
        }

        $directory = Split-Path -LiteralPath $Plan.Target
        if (Test-Path -LiteralPath $Plan.Target) {
            Assert-HistoryMigrationDirectory $plan $Plan.Target
            Assert-HistoryMigrationCopy $Plan.Source $Plan.Target
        } else {
            $inventory = Get-HistoryMigrationInventory $Plan.Source
            $bytes = [long](($inventory.Values | Where-Object { !$_.PSIsContainer } | Measure-Object Length -Sum).Sum)
            if ([IO.DriveInfo]::new('D:\').AvailableFreeSpace -lt ($bytes + 64MB)) { throw 'D 盘剩余空间不足。' }
            $staging = Join-Path $directory ([IO.Path]::GetFileName($Plan.Source) + '.kittycleaner-copy-' + [guid]::NewGuid().ToString('N'))
            [void][IO.Directory]::CreateDirectory($staging)
            try {
                $acl = Get-Acl -LiteralPath $Plan.Source
                $acl.SetAccessRuleProtection($true, $true)
                Set-Acl -LiteralPath $staging -AclObject $acl
                $robocopy = Join-Path $env:WINDIR 'System32\robocopy.exe'
                & $robocopy $Plan.Source $staging /E /COPY:DATS /DCOPY:DAT /XJ /R:0 /W:0 /NFL /NDL /NJH /NJS /NP | Out-Null
                if ($LASTEXITCODE -ge 8) { throw "复制失败，Robocopy 退出码 $LASTEXITCODE。" }
                Assert-HistoryMigrationCopy $Plan.Source $staging
                [IO.Directory]::Move($staging, $Plan.Target)
            } catch {
                throw "复制没有完成。C 盘原件仍可用。D 盘临时目录 $staging。$($_.Exception.Message)"
            }
        }

        Assert-HistoryMigrationAppClosed $Plan
        if (Test-Path -LiteralPath $Plan.Receipt) {
            if (!(Test-PlainPath $Plan.Receipt)) { throw '迁移记录的路径不可用。' }
            $receipt = Get-Content -LiteralPath $Plan.Receipt -Raw | ConvertFrom-Json
            if ($receipt.Source -ne $Plan.Source -or $receipt.Target -ne $Plan.Target -or $receipt.Backup -ne $Plan.Backup) {
                throw '现有迁移记录与当前路径不匹配。'
            }
        }
        $json = $Plan | Select-Object Source,Target,Backup | ConvertTo-Json -Compress
        [IO.File]::WriteAllText($Plan.Receipt, $json, [Text.UTF8Encoding]::new($true))
        [IO.Directory]::Move($Plan.Source, $Plan.Backup)
        try {
            Assert-HistoryMigrationAppClosed $Plan
            Assert-HistoryMigrationCopy $Plan.Backup $Plan.Target
            Set-HistoryMigrationJunction $Plan
        } catch {
            if (!(Get-Item -LiteralPath $Plan.Source -Force -ErrorAction SilentlyContinue)) {
                [IO.Directory]::Move($Plan.Backup, $Plan.Source)
            }
            throw
        }
        return [pscustomobject]@{ State = 'PendingRelease' }
    } finally {
        if ($entered) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}
