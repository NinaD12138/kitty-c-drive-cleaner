function Get-AppPaths {
    $root = Split-Path $PSScriptRoot -Parent
    [pscustomobject]@{
        Root = $root
        Source = $PSScriptRoot
        Assets = Join-Path $root 'assets'
        Data = Join-Path $root 'data'
    }
}
function Initialize-AppData($Paths) {
    [void][IO.Directory]::CreateDirectory($Paths.Data)
    # Import settings copied from the flat layout, without overwriting newer settings.
    foreach ($name in @('preferences.json', 'reminders.json', 'reminder-state.json', 'last-migration.json')) {
        $legacy = Join-Path $Paths.Root $name
        $destination = Join-Path $Paths.Data $name
        if ([IO.File]::Exists($legacy) -and -not [IO.File]::Exists($destination)) {
            [IO.File]::Copy($legacy, $destination, $false)
        }
    }
}

function Get-CDriveSnapshot {
    $drive = New-Object IO.DriveInfo('C:\')
    if (-not $drive.IsReady) {
        throw '无法读取 C 盘容量。' 
    }
    [pscustomobject]@{
        TotalBytes = [long]$drive.TotalSize
        FreeBytes  = [long]$drive.TotalFreeSpace
        Time       = (Get-Date).ToString('o')
    }
}
function Format-Space([double]$bytes) {
    $g = $bytes / 1GB
    if ($bytes -eq 0) {
        return '0.00 G' 
    }
    if ([Math]::Abs($g) -lt 0.000001) {
        if ($g -lt 0) {
            return '-<0.000001 G' 
        }
        return '<0.000001 G' 
    }
    if ([Math]::Abs($g) -lt 0.01) {
        return ($g.ToString('0.######', [Globalization.CultureInfo]::InvariantCulture) + ' G') 
    }
    return ($g.ToString('0.00', [Globalization.CultureInfo]::InvariantCulture) + ' G')
}
function Format-CleanupSummary($data) {
    $delta = [long]$data.After.FreeBytes - [long]$data.Before.FreeBytes
    $change = if ($delta -ge 0) {
        '本次净释放：' + (Format-Space $delta) 
    } else {
        '本次可用空间减少：' + (Format-Space (-$delta)) 
    }
    $mode = if ($data.DryRun) {
        "演练结果（未执行清理）`n" 
    } else {
        '' 
    }
    $phase = if ($data.Mode -eq 'Deep') {
        '深度清理结果' 
    } else {
        '基础清理结果' 
    }
    $result = if ($data.ResultStatus -eq 'Unconfirmed') {
        '状态：系统任务未确认完成'
    } elseif ([int]$data.Issues -gt 0 -and $data.Mode -eq 'Deep') {
        '状态：未成功（' + $data.Issues + ' 项未完成）'
    } elseif ([int]$data.Issues -gt 0) {
        '状态：部分步骤未完成'
    } else {
        '状态：流程已结束'
    }
    $why = if ($data.ErrorMessages) {
        "`n原因：" + (@($data.ErrorMessages) -join "`n")
    } else {
        ''
    }
    $fileStats = ''
    if ($data.FileCleanup -and $data.Mode -eq 'Basic') {
        $f = $data.FileCleanup
        $fileStats = "`n文件缓存清理：删除 $($f.DeletedFiles) 个文件（逻辑大小 $(Format-Space $f.DeletedBytes)），清除 $($f.EmptyDirectories) 个空目录，跳过 $($f.Skipped) 项。`n以上不含存储感知；逻辑大小不等于实际释放空间。"
    }
    return $mode + $phase + "`n" + $result + $why + $fileStats + "`nC 盘总容量：$(Format-Space $data.After.TotalBytes)`n清理前可用：$(Format-Space $data.Before.FreeBytes)`n清理后可用：$(Format-Space $data.After.FreeBytes)`n清理后已用：$(Format-Space ([long]$data.After.TotalBytes-[long]$data.After.FreeBytes))`n$change`n统计时间：$(([datetime]$data.After.Time).ToString('yyyy-MM-dd HH:mm:ss'))`n净释放是前后可用空间差，包含其他程序同期读写的影响。"
}

function Write-JsonAtomic([string]$path, $value) {
    $path = [IO.Path]::GetFullPath($path)
    $temp = $path + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
    $backup = $temp + '.previous'
    try {
        [IO.File]::WriteAllText($temp, ($value | ConvertTo-Json -Depth 8), (New-Object Text.UTF8Encoding($true)))
        for ($attempt = 0; $attempt -lt 6; $attempt++) {
            try {
                if ([IO.File]::Exists($path)) {
                    [IO.File]::Replace($temp, $path, $backup) 
                } else {
                    [IO.File]::Move($temp, $path) 
                }
                return 
            } catch {
                if ($attempt -eq 5) {
                    throw 
                }
                Start-Sleep -Milliseconds 30 
            }
        }
    } finally {
        if ([IO.File]::Exists($temp)) {
            [IO.File]::Delete($temp) 
        }
        if ([IO.File]::Exists($backup)) {
            [IO.File]::Delete($backup) 
        } 
    }
}
