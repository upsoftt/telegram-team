function Get-TelegramWindowsReleaseFiles([System.IO.FileInfo]$Executable) {
    $info = $Executable.VersionInfo
    $version = [version]::new($info.ProductMajorPart, $info.ProductMinorPart, $info.ProductBuildPart)
    $files = [ordered]@{}
    foreach ($module in 'modules\x64\TelegramWidgetHelper.exe', 'modules\x64\d3d\d3dcompiler_47.dll') {
        $path = Join-Path $Executable.DirectoryName $module
        if ([System.IO.File]::Exists($path) -and (Get-Item -LiteralPath $path).Length -gt 0) {
            $files[$module] = $path
        } elseif ($version -ge [version]'7.4.6') {
            throw "Telegram Desktop $version is missing $module next to $($Executable.Name)."
        }
    }
    $files['TelegramTeam.exe'] = $Executable.FullName
    return $files
}

function Copy-TelegramWindowsReleaseFiles(
    [System.Collections.IDictionary]$Files,
    [string]$Destination
) {
    $Destination = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)
    $stage = Join-Path $Destination ('.tgteam-update-' + [guid]::NewGuid().ToString('N'))
    $applied = [System.Collections.Generic.Stack[string]]::new()
    $cleanup = $true
    try {
        foreach ($relative in $Files.Keys) {
            $staged = Join-Path $stage $relative
            $null = [System.IO.Directory]::CreateDirectory((Split-Path -Parent $staged))
            [System.IO.File]::Copy($Files[$relative], $staged)
        }
        foreach ($relative in $Files.Keys) {
            $target = Join-Path $Destination $relative
            $staged = Join-Path $stage $relative
            $null = [System.IO.Directory]::CreateDirectory((Split-Path -Parent $target))
            $applied.Push($relative)
            if ([System.IO.File]::Exists($target)) {
                [System.IO.File]::Replace($staged, $target, "$staged.previous")
            } else {
                [System.IO.File]::Move($staged, $target)
            }
        }
    } catch {
        $failure = $_
        try {
            while ($applied.Count -gt 0) {
                $relative = $applied.Pop()
                $target = Join-Path $Destination $relative
                $staged = Join-Path $stage $relative
                if ([System.IO.File]::Exists("$staged.previous")) {
                    if ([System.IO.File]::Exists($target)) {
                        [System.IO.File]::Replace("$staged.previous", $target, $staged)
                    } else {
                        [System.IO.File]::Move("$staged.previous", $target)
                    }
                } elseif (-not [System.IO.File]::Exists($staged)) {
                    [System.IO.File]::Delete($target)
                }
            }
        } catch {
            $cleanup = $false
            $recoveryError = [InvalidOperationException]::new(
                "Install failed and rollback was interrupted. The recovery files are at $stage. $failure $_"
            )
            $recoveryError.Data['TelegramTeamRecoveryPath'] = $stage
            throw $recoveryError
        }
        throw $failure
    } finally {
        if ($cleanup -and [System.IO.Directory]::Exists($stage)) {
            Remove-Item -LiteralPath $stage -Recurse -Force
        }
    }
}
