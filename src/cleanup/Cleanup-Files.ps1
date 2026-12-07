function Assert-CachePath([string]$Path, [string]$Root) {
    $full = [IO.Path]::GetFullPath($Path).TrimEnd('\')
    $scope = [IO.Path]::GetFullPath($Root).TrimEnd('\')
    if (-not $full.Equals($scope, [StringComparison]::OrdinalIgnoreCase) -and -not $full.StartsWith($scope + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw '路径超出当前缓存范围。'
    }
    $item = Get-Item -LiteralPath $full -Force -ErrorAction Stop
    $parent = if ($item.PSIsContainer) {
        $item
    } else {
        $item.Directory
    }
    while ($parent) {
        if ($parent.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw '链接目录不参与清理。'
        }
        $parent = $parent.Parent
    }
    if ($item.Attributes -band ([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::System)) {
        throw '链接或系统属性项目不参与清理。'
    }
    return $item
}
function Remove-CacheContents {
    param([Parameter(Mandatory)][string]$Root, [string[]]$Patterns = @('*'), [switch]$DryRun, [switch]$RemoveRoot, [scriptblock]$Heartbeat = {
        })
    $result = [pscustomobject]@{
        DeletedFiles     = 0
        DeletedBytes     = [long]0
        CandidateFiles   = 0
        CandidateBytes   = [long]0
        Skipped          = 0
        EmptyDirectories = 0
        Details          = (New-Object 'System.Collections.Generic.List[object]')
    }
    $scope = [IO.Path]::GetFullPath($Root).TrimEnd('\')
    try {
        $rootItem = Get-Item -LiteralPath $scope -Force -ErrorAction Stop
    } catch [System.Management.Automation.ItemNotFoundException] {
        return $result
    } catch {
        $result.Skipped++
        $result.Details.Add([pscustomobject]@{
                Path = $scope; Reason = $_.Exception.Message
            })
        return $result
    }
    if (-not $rootItem.PSIsContainer) {
        throw '缓存根路径必须是目录。'
    }
    $null = Assert-CachePath $scope $scope
    $queue = New-Object 'System.Collections.Generic.Queue[string]'
    $queue.Enqueue($scope)
    $directories = New-Object 'System.Collections.Generic.List[string]'
    while ($queue.Count) {
        $directory = $queue.Dequeue()
        & $Heartbeat
        try {
            $null = Assert-CachePath $directory $scope
            $items = @(Get-ChildItem -LiteralPath $directory -Force -ErrorAction Stop)
        } catch {
            $result.Skipped++
            if ($result.Details.Count -lt 20) {
                $result.Details.Add([pscustomobject]@{
                        Path = $directory; Reason = $_.Exception.Message
                    })
            }
            continue
        }
        foreach ($item in $items) {
            & $Heartbeat
            try {
                $fresh = Assert-CachePath $item.FullName $scope
                if ($fresh.PSIsContainer) {
                    $directories.Add($fresh.FullName)
                    $queue.Enqueue($fresh.FullName)
                    continue
                }
                $matches = $false
                foreach ($pattern in $Patterns) {
                    if ($fresh.Name -like $pattern) {
                        $matches = $true
                        break
                    }
                }
                if (-not $matches) {
                    continue
                }
                $result.CandidateFiles++
                $result.CandidateBytes += $fresh.Length
                if (-not $DryRun) {
                    $bytes = $fresh.Length
                    Remove-Item -LiteralPath $fresh.FullName -Force -ErrorAction Stop
                    $result.DeletedFiles++
                    $result.DeletedBytes += $bytes
                }
            } catch {
                $result.Skipped++
                if ($result.Details.Count -lt 20) {
                    $result.Details.Add([pscustomobject]@{
                            Path = $item.FullName; Reason = $_.Exception.Message
                        })
                }
            }
        }
    }
    if (-not $DryRun) {
        for ($index = $directories.Count - 1; $index -ge 0; $index--) {
            try {
                $folder = Assert-CachePath $directories[$index] $scope
                if (@(Get-ChildItem -LiteralPath $folder.FullName -Force -ErrorAction Stop).Count -eq 0) {
                    [IO.Directory]::Delete($folder.FullName, $false)
                    $result.EmptyDirectories++
                }
            } catch {
                $result.Skipped++
                if ($result.Details.Count -lt 20) {
                    $result.Details.Add([pscustomobject]@{
                            Path = $directories[$index]; Reason = $_.Exception.Message
                        })
                }
            }
        }
    }
    if ($RemoveRoot -and -not $DryRun -and $result.Skipped -eq 0 -and $Patterns.Count -eq 1 -and $Patterns[0] -eq '*') {
        try {
            $null = Assert-CachePath $scope $scope
            if (@(Get-ChildItem -LiteralPath $scope -Force -ErrorAction Stop).Count -eq 0) {
                # Nonrecursive deletion cannot remove a newly created child file.
                [IO.Directory]::Delete($scope, $false)
                $result.EmptyDirectories++
            }
        } catch {
            $result.Skipped++
            if ($result.Details.Count -lt 20) {$result.Details.Add([pscustomobject]@{Path=$scope;Reason=$_.Exception.Message})}
        }
    }
    return $result
}
