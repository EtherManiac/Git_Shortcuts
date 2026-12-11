# Parse arguments directly so commit messages may contain multiple unquoted words.
# Do not declare script parameters: tokens such as -fix belong to the message.
$Action = $null
$Value = $null
$Install = $false
if ($args.Count -gt 0) {
    $Action = [string]$args[0]
    if ($Action -eq '-Install') {
        if ($args.Count -ne 1) { throw 'Use -Install on its own.' }
        $Install = $true
        $Action = $null
    } elseif ($Action -eq 'commit') {
        if ($args.Count -gt 1) {
            $Value = $args[1..($args.Count - 1)] -join ' '
        }
    } elseif ($Action -eq 'init') {
        if ($args.Count -gt 2) { throw 'Usage: repo init [remote-url]' }
        if ($args.Count -eq 2) { $Value = [string]$args[1] }
    } elseif ($Action -eq 'python') {
        if ($args.Count -ne 1) { throw 'Usage: repo python' }
    } else {
        throw 'Unknown command. Use repo init [remote-url], repo commit message, or repo python.'
    }
}

$ErrorActionPreference = 'Stop'

if ($Install) {
    if ($Action -or $Value) { throw 'Use -Install on its own.' }
    $folder = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'RepoCli'
    $target = Join-Path $folder 'repo.ps1'
    New-Item -ItemType Directory -Path $folder -Force | Out-Null
    if ($PSCommandPath -ne $target) {
        Copy-Item -LiteralPath $PSCommandPath -Destination $target -Force
    }
    Unblock-File -LiteralPath $target
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    if (($userPath -split ';') -notcontains $folder) {
        $newPath = if ([string]::IsNullOrWhiteSpace($userPath)) { $folder } else { $userPath.TrimEnd(';') + ';' + $folder }
        [Environment]::SetEnvironmentVariable('Path', $newPath, 'User')
    }
    if (($env:Path -split ';') -notcontains $folder) { $env:Path += ';' + $folder }
    Write-Host 'Installed repo. Use repo init [remote-url], repo commit message, or repo python.'
    Write-Host 'If repo is not found, restart VS Code.'
    return
}

if (-not $Action) {
    Write-Host 'Usage: repo init [remote-url]'
    Write-Host '       repo commit message'
    Write-Host '       repo python'
    return
}

# Python environments are independent of Git and must activate in this session.
if ($Action -eq 'python') {
    if ($Value) { throw 'Usage: repo python' }
    $venvPath = Join-Path (Get-Location).Path 'venv'
    $activatePath = Join-Path $venvPath 'Scripts\Activate.ps1'
    $venvPython = Join-Path $venvPath 'Scripts\python.exe'
    $venvConfig = Join-Path $venvPath 'pyvenv.cfg'

    if (-not (Test-Path -LiteralPath $venvPath)) {
        $python = Get-Command python -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        $launcher = Get-Command py -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        Write-Host 'Creating Python virtual environment...'
        if ($launcher) {
            & $launcher.Source -3 -m venv $venvPath
        } elseif ($python) {
            & $python.Source -m venv $venvPath
        } else {
            throw 'Python is not installed or not available on PATH.'
        }
        if ($LASTEXITCODE -ne 0) { throw "Python failed to create venv (exit $LASTEXITCODE)." }
    }

    if (-not (Test-Path -LiteralPath $activatePath -PathType Leaf) -or
        -not (Test-Path -LiteralPath $venvPython -PathType Leaf) -or
        -not (Test-Path -LiteralPath $venvConfig -PathType Leaf)) {
        throw 'The venv folder exists but is not a complete Windows Python virtual environment. It has not been overwritten.'
    }

    # The standard activation script updates process environment variables and
    # defines global prompt/deactivate functions in the current PowerShell host.
    & $activatePath
    return
}

if (-not (Get-Command git -CommandType Application -ErrorAction SilentlyContinue)) {
    throw 'Git is not installed or not available on PATH.'
}

function Invoke-RepoGit {
    & git @args
    if ($LASTEXITCODE -ne 0) {
        throw "Git failed (exit $LASTEXITCODE): git $($args -join ' ')"
    }
}

switch ($Action) {
    'init' {
        # Avoid initializing or modifying an existing repository, including a parent repo.
        $ErrorActionPreference = 'Continue'
        try {
            & git rev-parse --git-dir 2>$null | Out-Null
            $alreadyRepo = ($LASTEXITCODE -eq 0)
        } finally {
            $ErrorActionPreference = 'Stop'
        }
        if ($alreadyRepo) { throw 'This directory is already inside a Git repository.' }
        Invoke-RepoGit init -b main
        if ($Value) {
            Invoke-RepoGit remote add origin $Value
            Invoke-RepoGit fetch origin

            # Adopt the existing remote history BEFORE staging local files.
            # In an unborn branch, this also checks out the remote .gitignore.
            $remoteBranches = @(Invoke-RepoGit for-each-ref '--format=%(refname)' refs/remotes/origin/)
            if ($remoteBranches -contains 'refs/remotes/origin/main') {
                Invoke-RepoGit merge --ff-only --no-overwrite-ignore refs/remotes/origin/main
            } elseif ($remoteBranches.Count -gt 0) {
                throw 'Remote has existing branches but no main branch. No local files were staged. Inspect the remote branches before continuing.'
            }
        }
        Invoke-RepoGit add .
        Invoke-RepoGit commit --allow-empty -m 'Initial commit'
        if ($Value) { Invoke-RepoGit push -u origin main }
    }
    'commit' {
        if ([string]::IsNullOrWhiteSpace($Value)) { throw 'Usage: repo commit message' }
        $remotes = Invoke-RepoGit remote
        Invoke-RepoGit add .
        Invoke-RepoGit commit -m $Value
        if ($remotes) {
            Invoke-RepoGit push
        } else {
            Write-Host 'No remote configured; committed locally.'
        }
    }
}
