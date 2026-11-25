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
