if ([Console]::IsOutputRedirected -or [Console]::IsInputRedirected -or [Console]::IsErrorRedirected) {
    # If output is redirected, skip the rest of the profile to avoid issues with non-interactive shells
    function write-host {}
    function write-output {}
    function clear-host {}
    $script:redirected = $true
} else {
    Set-PSReadlineOption -PredictionSource History -BellStyle None
}

$initial_dir = (Get-Location).Path
$CACHE = "$PROFILE/../cache"
if (-not (Test-Path $CACHE)) { New-Item -ItemType Directory -Path $CACHE | Out-Null }
$CACHE = (Resolve-Path $CACHE).Path
$HomeAndClearLine = "`e[2K`e[1F"
##### Cache Completions #####
$cacheCompletionLocation = "$cache/completion-cache.ps1"
function regenCache {
    Remove-Item $cacheCompletionLocation -ErrorAction Ignore
    New-Item -Path $cacheCompletionLocation -Force
    Clear-Host

    $completions = @()

    Write-Output $HomeAndClearLine"Setting up zoxide"
    $completions += zoxide init powershell --cmd zd

    Write-Output $HomeAndClearLine"Setting up oh-my-posh"
    $completions += oh-my-posh init powershell --config $HOME/.config/kushal.omp.json

    # Extract all 'using' statements and remove duplicates
    $usingStatements = @()
    $cleanedCompletions = @()

    foreach ($completion in $completions) {
        $lines = $completion -split "`n"
        $nonUsingLines = @()

        foreach ($line in $lines) {
            if ($line.Trim() -match '^using\s+') {
                if ($usingStatements -notcontains $line.Trim()) {
                    $usingStatements += $line.Trim()
                }
            } else {
                $nonUsingLines += $line
            }
        }

        $cleanedCompletions += ($nonUsingLines -join "`n")
    }

    # Write consolidated file: using statements first, then completions
    $finalContent = @()
    $finalContent += $usingStatements
    $finalContent += ""  # Empty line separator
    $finalContent += $cleanedCompletions

    $finalContent -join "`n" | Out-File $cacheCompletionLocation -Encoding UTF8
}
if (-not (Test-Path $cacheCompletionLocation)) {
    Write-Output "Creating cache..."
    regenCache
} elseif ((Get-Item $cacheCompletionLocation).LastWriteTime -lt (Get-Date).AddDays(-1)) {
    Write-Output "Regenerating cache..."
    if ($IsWindows) {
        . $cacheCompletionLocation
        Remove-Item $cacheCompletionLocation -ErrorAction Ignore
        Start-Process pwsh -Verb RunAs -ArgumentList "-Command exit" -WindowStyle Hidden
    } else {
        regenCache
        . $cacheCompletionLocation
    }
} else {
    Write-Output "Using script cache..."
    . $cacheCompletionLocation
}

Write-Output $HomeAndClearLine"Dealing with functions and aliases..."

function Register-LazyCompletion {
    param(
        [Parameter(Mandatory = $true)]
        [string]$CommandName,

        [Parameter(Mandatory = $true)]
        [string]$Completer
    )
    return @"
    function _lazycomplete_$CommandName {
        param(`$wordToComplete, `$commandAst, `$cursorPosition)
        Register-ArgumentCompleter -Native -CommandName '$CommandName' -ScriptBlock {}
        . { $Completer | out-string | invoke-expression }
        [System.Management.Automation.CommandCompletion]::CompleteInput(`$commandAst.ToString().PadRight(`$cursorPosition, ' ').Substring(0, `$cursorPosition), `$cursorPosition, `$null).CompletionMatches
    }
    Register-ArgumentCompleter -Native -CommandName '$CommandName' -ScriptBlock (Get-Item "Function:_lazycomplete_$CommandName").ScriptBlock
"@
}

$completions = @{
    "gh" = "gh completion --shell powershell" # (doesnt work due to reasons)
    "ty" = "ty generate-shell-completion powershell"
    "uv" = "uv generate-shell-completion powershell"
    "uvx" = "uvx --generate-shell-completion powershell"
    "gix" = "gix completions --shell powershell"
    "taplo" = "taplo completions powershell"
    "tombi" = "tombi completion powershell"
    "typst" = "typst completions powershell"
    "bat" = "bat --completion ps1"
    "chezmoi" = "chezmoi completion powershell"
    "rg" = "rg --generate complete-powershell"
    "fd" = "carapace fd powershell"
    "rustup" = "rustup completions powershell"
    "wezterm" = "wezterm shell-completion --shell power-shell"
    "regolith" = "regolith completion powershell"
    "niri" = "niri completions power-shell"
    "neru" = "neru completion powershell"
    "poe" = "poe _powershell_completion"
    "git" = "carapace git powershell"
    "systemctl" = "carapace systemctl powershell"
    "journalctl" = "carapace journalctl powershell"
    "hyperfine" = "carapace hyperfine powershell"
    "kitty" = "carapace kitty powershell"
    "magick" = "carapace magick powershell"
    "python" = "carapace python powershell"
    "yay" = "carapace yay powershell"
}

$sb = [System.Text.StringBuilder]::new()
foreach ($item in $completions.GetEnumerator()) {
    [void]$sb.AppendLine((Register-LazyCompletion -CommandName $item.Key -Completer $item.Value))
}

[scriptblock]::Create($sb.ToString()).Invoke()

## zoxide cant add them for some reason /shrug
Set-Alias -Option AllScope -Name "cd" -Value "__zoxide_z"
Set-Alias -Option AllScope -Name "cdi" -Value "__zoxide_zi"
# temporary fix for zoxide
$prevloc = "$PROFILE/../prevloc"
function global:__zoxide_cd($dir, $literal) {
    if ($null -eq $dir) {
        Set-Location
        $dir = Get-Location | Select-Object -Expand Path
    } else {
        $dir = if ($literal) {
            Set-Location -LiteralPath $dir -Passthru -ErrorAction Stop
            zoxide add .
        } else {
            if ($dir -eq '-' -and ($PSVersionTable.PSVersion -lt 6.1)) {
                Write-Error "cd - is not supported below PowerShell 6.1. Please upgrade your version of PowerShell."
            }
            elseif ($dir -eq '+' -and ($PSVersionTable.PSVersion -lt 6.2)) {
                Write-Error "cd + is not supported below PowerShell 6.2. Please upgrade your version of PowerShell."
            }
            else {
                Set-Location -Path $dir -Passthru -ErrorAction Stop
                zoxide add .
            }
        }
    }
    Get-Location | Select-Object -Expand Path | Out-File $prevloc
}
function global:__zoxide_zi {
    $query = $args -join " "
    if ($IsWindows) {
        $result = __zoxide_bin query --list | Invoke-Fzf -Preview 'dir /B {}' -Query $query
    } else {
        $result = __zoxide_bin query --list | Invoke-Fzf -Preview 'ls {}' -Query $query
    }
    if ($null -ne $result) {
        __zoxide_cd $result $true
    }
}

##### Superfile Go To Last Dir #####
function spf {
    $SPF_LAST_DIR_PATH = [Environment]::GetFolderPath("LocalApplicationData") + "/superfile/lastdir"
    $spfPath = (Get-Command spf -CommandType Application | Select-Object -ExpandProperty Source)
    & $spfPath $args
    if (Test-Path $SPF_LAST_DIR_PATH) {
        $SPF_LAST_DIR = Get-Content -Path $SPF_LAST_DIR_PATH
        Invoke-Expression $SPF_LAST_DIR
        Remove-Item -Force $SPF_LAST_DIR_PATH
    }
}

##### rovr Go To Last Dir #####
function rovr {
    $cwd_file = New-TemporaryFile
    $rovrPath = Get-Command rovr -CommandType Application -TotalCount 1 | Select-Object -ExpandProperty Source
    & $rovrPath --cwd-file $cwd_file $args
    if (Test-Path $cwd_file) {
        $new_loc = Get-Content $cwd_file
        if (-not [String]::IsNullOrEmpty($new_loc) -and $new_loc -ne (Get-Location).Path) {
            Set-Location $new_loc -ErrorAction SilentlyContinue
        }
        Remove-Item $cwd_file
    }
}

##### Aliases #####
function nuke {
    param($ProcessName)
    if (-not $ProcessName.EndsWith('.exe')) { $ProcessName = "$ProcessName.exe" }
    taskkill.exe /F /IM $ProcessName
}

# i keep typing it
$ExecutionContext.InvokeCommand.CommandNotFoundAction = {
    param([string]$CommandName, [System.Management.Automation.CommandLookupEventArgs]$eArgs)
    $cleanWord = $CommandName -replace '[^a-zA-Z]', ''
    if ($cleanWord.Length -le 5 -and $cleanWord.Length -gt 3 -and ($cleanWord -match '^[clear]+$')) {
        Clear-Host
        $eArgs.StopProcessing = $true
    }
}

Set-Alias -Name "omp" -Value "oh-my-posh"

Set-Alias -Name "save" -Value "Out-File"

function Remove-Location { Remove-Item -Recurse -Force $args }
Set-Alias -Name rmloc -Value Remove-Location

function symlink {
    param(
        [Parameter(Position = 0)]
        [string]$ItemToSymlinkFrom,

        [Parameter(Position = 1)]
        [string]$ItemToSymlinkTo
    )
    New-Item -ItemType SymbolicLink -Path $ItemToSymlinkTo -Target (Resolve-Path $ItemToSymlinkFrom).Path
}

function hardlink {
    param(
        [Parameter(Position = 0)]
        [string]$ItemToSymlinkFrom,

        [Parameter(Position = 1)]
        [string]$ItemToSymlinkTo
    )
    New-Item -ItemType HardLink -Path $ItemToSymlinkTo -Target (Resolve-Path $ItemToSymlinkFrom).Path
}

function Get-FolderSize {
    Get-ChildItem -Recurse -Force $args | Measure-Object -Property Length -Sum | Select-Object -Expand Sum | Format-ByteSize
}

function touch {
    New-Item -ItemType File -Force -Path $args
}

Set-Alias -Name extract -Value Expand-Archive

function imgcat {
    wezterm imgcat --resample-filter nearest --resample-format png $args
}

if ($IsWindows) {
    Set-Alias -Name "which" -Value "where.exe"
} else {
    Set-Alias -Name "ls" -Value "Get-ChildItem"
    Set-Alias -Name "rm" -Value "Remove-Item"
    Set-Alias -Name "mv" -Value "Move-Item"
    Set-Alias -Name "cp" -Value "Copy-Item"
    Set-Alias -Name "ps" -Value "Get-Process"
    Set-Alias -Name "sort" -Value "Sort-Object"
    Set-Alias -Name "sleep" -Value "Start-Sleep"
    Set-PSReadLineKeyHandler -Chord Ctrl+LeftArrow -Function BackwardWord
    Set-PSReadLineKeyHandler -Chord Ctrl+RightArrow -Function ForwardWord
    Set-PSReadLineKeyHandler -Chord Ctrl+Delete -Function DeleteWord
    Set-PSReadLineKeyHandler -Chord Ctrl+Backspace -Function BackwardDeleteWord
}

Set-Alias -Name "cat" -Value "bat"
Set-Alias -Name "fst" -Value "Format-SpectreTable"
Set-Alias -Name "tojson" -Value "ConvertTo-Json"
Set-Alias -Name "fromjson" -Value "ConvertFrom-Json"
Set-Alias -Name "fbs" -Value "Format-ByteSize"

Remove-Alias -Name "ls" -Scope Global -ErrorAction Ignore
function ls {
    Import-Module -Name Terminal-Icons
    Set-Alias -Name "ls" -Value "Get-ChildItem" -Scope Global
    Get-ChildItem @args
}

function Register-Completion {
    $out = carapace $args powershell
    if ($null -eq $out) {
        Write-Error "Carapace has no completion for $args"
    } else {
        $out | Out-String | Invoke-Expression
    }
}

##### bat print #####
function Write-PoshHighlighted {
    Write-Output $args | bat --force-colorization --style plain --language Powershell --paging=never
}

function Watch-OMPrompt {
    param(
        [Parameter()][string]$ConfigPath = "~/.config/kushal.omp.json"
    )
    $newTab = wezterm cli spawn -- $env:EDITOR $ConfigPath
    Start-Sleep -Milliseconds 500
    # keep in mind that omp-test folder isn't added to the dotfiles
    # you need to `uv init`, `cargo init`, `go mod init`, `pnpm init`, `bun init`, `touch test.lua`
    wezterm cli split-pane --bottom --cells 3 --pane-id $newTab --cwd (Get-Item "~/Git/omp-test").FullName -- pwsh -noni -nop -nol -c @"
oh-my-posh print primary --config $ConfigPath
`$lastMod = `(Get-Item $ConfigPath`).LastWriteTime
while `(`$true`) `{
    Start-Sleep -Seconds 1
    `$newLastMod = `(Get-Item $ConfigPath`).LastWriteTime
    if `(`$lastMod -ne `$newLastMod`) `{
        Clear-Host
        oh-my-posh print primary --config `"$ConfigPath`"
        `$lastMod = `$newLastMod
    `}
    # check if editor is open in other pane
    wezterm cli get-text --pane-id $newTab `*`>`$null
    if `(`$LASTEXITCODE -ne 0`) `{
        break
    `}
    # resize always to 3
    if `(`$Host.UI.RawUI.WindowSize.Height -ne 3`) `{
        wezterm cli adjust-pane-size Down --amount 100
        wezterm cli adjust-pane-size Up --amount 2
        # force redraw
        `$lastMod = `$null
    `}
`}
"@ | Out-Null
    Start-Sleep -Milliseconds 500
    wezterm cli activate-pane --pane-id $newTab
}

##### Python Venv #####
function pyvenv() {
    param(
        [Parameter()][switch]$Poetry,
        [Parameter()][switch]$AllGroups,
        [Parameter()][switch]$AllExtras,
        [Parameter()][switch]$Upgrade,
        [Parameter()][switch]$Update,
        [Parameter()][switch]$NoSync,
        [Parameter()][switch]$Offline,
        [Parameter()][switch]$NoCreate
    )
    $yellow = $PSStyle.Foreground.Yellow
    $cyan = $PSStyle.Foreground.Cyan
    $reset = $PSStyle.Reset
    if ((Test-Path ".\pyproject.toml") -and ($null -ne (bat "./pyproject.toml" | ConvertFrom-Toml).tool.poetry)) {
        $Poetry = $true
    }
    if ($Poetry) {
        if (Get-Command -Name "deactivate" -CommandType Function -ErrorAction SilentlyContinue) {
            Write-Host "┌❯ Deactivating virtual environment"
            Write-Host "└─$yellow deactivate"
            deactivate
        }
        if ($null -eq (poetry env list)) {
            Write-Host "┌❯ Creating new virtual environment"
        } else {
            Write-Host "┌❯ Activating virtual environment"
        }
        Write-Host "└─$yellow poetry env activate | Invoke-Expression"
        poetry env activate 2>$null | Invoke-Expression
    } else {
        if ((Test-Path "venv/") -and (-not (Test-Path ".venv/"))) {
            Write-Host "┌❯ Using$cyan venv$reset"
            Write-Host "├❯ Activating virtual environment"
            Write-Host "└─ " -NoNewLine
            if (Test-Path "venv/Scripts") {
                Write-Host "./venv/Scripts/Activate.ps1" -ForegroundColor Yellow
                ./venv/Scripts/Activate.ps1
            } elseif (Test-Path "venv/bin") {
                Write-Host "./venv/bin/activate.ps1" -ForegroundColor Yellow
                ./venv/bin/activate.ps1
            }
        } elseif (-not (Test-Path .venv) -and -not $NoCreate) {
            Write-Host "┌❯ Creating new virtual environment"
            Write-Host "└─$yellow uv venv$reset"
            uv venv *>$null
        }
        if (Test-Path ".venv") {
            Write-Host "┌❯ Using$cyan .venv$reset"
            Write-Host "├❯ Activating virtual environment"
            Write-Host "└─ " -NoNewLine
            if (Test-Path ".venv/Scripts") {
                Write-Host "./.venv/Scripts/Activate.ps1" -ForegroundColor Yellow
                ./.venv/Scripts/Activate.ps1
            } elseif (Test-Path ".venv/bin") {
                Write-Host "./.venv/bin/activate.ps1" -ForegroundColor Yellow
                ./.venv/bin/activate.ps1
            }
        }
    }
    Write-Host "Virtual Environment is active!" -ForegroundColor Green -NoNewLine
    Write-Host " ($(python --version)" -ForegroundColor Cyan -NoNewline
    if ((python -c "import sys;print(getattr(sys, '_is_gil_enabled', lambda: True)())") -eq "False") {
        Write-Host "t" -ForegroundColor Red -NoNewLine
    }
    Write-Host ")" -ForegroundColor Cyan

    if ($Poetry) {
        if (-not $NoSync) {
            Write-Host "┌❯ Installing packages with 'pyproject.toml'"
            Write-Host "└─ " -NoNewLine
            $flags = ""
            if ($AllGroups) {
                $flags += "--all-groups "
            }
            if ($AllExtras) {
                $flags += "--all-extras "
            }
            $flags = $flags.Trim()
            if ($flags -eq "") {
                Write-Host "poetry install --sync" -ForegroundColor Yellow
                poetry install --sync *>$null
            } else {
                Write-Host "poetry install --sync $flags" -ForegroundColor Yellow
                poetry install --sync $flags.Split() *>$null
            }
        }
    } else {
        if (-not $NoSync) {
            if (Test-Path pyproject.toml) {
                Write-Host "┌❯ Syncing packages with 'pyproject.toml'"
                Write-Host "└─ " -NoNewLine
                $flags = ""
                if ($AllGroups) {
                    $flags += "--all-groups "
                }
                if ($AllExtras) {
                    $flags += "--all-extras "
                }
                if ($Update -or $Upgrade) {
                    $flags += "--upgrade "
                }
                if ($Offline) {
                    $flags += "--offline"
                }
                $flags = $flags.Trim()
                if ($flags -eq "") {
                    Write-Host "uv sync --active" -ForegroundColor Yellow
                    uv sync --active *>$null
                } else {
                    Write-Host "uv sync --active $flags" -ForegroundColor Yellow
                    uv sync --active $flags.Split() *>$null
                }
            } elseif (Test-Path requirements.txt) {
                Write-Host "┌❯ Syncing packages with 'requirements.txt'"
                Write-Host "└─$yellow uv pip sync requirements.txt$reset"
                uv pip sync requirements.txt *>$null
            } else {
                Write-Host "┌❯ There are no packages available to be synced"
                Write-Host "└❯ Make sure to either$cyan uv init --bare$reset or$cyan touch requirements.txt$reset!"
            }
        }
    }
    Write-Host "Virtual Environment has been synced!" -ForegroundColor Green -NoNewLine
    if ($Poetry) {
        Write-Host " ($((poetry show | ForEach-Object { if ($_ -notlike "*(!)*") {$_} } | Measure-Object -Line).lines) packages installed)" -ForegroundColor Cyan
    } else {
        $packagesJson = (uv pip list --format json)
        if ($packagesJson -eq "[]") {
            Write-Host " (0 packages installed)" -ForegroundColor Cyan
        } else {
            $packages = ($packagesJson | jq .[].name).Split("`n").Length
            Write-Host " ($packages packages installed)" -ForegroundColor Cyan
        }
    }
}

##### id like a sha256 please ######
function sha256 { Get-FileHash -Algorithm SHA256 $args | Select-Object -ExpandProperty Hash }

##### figlet #####
function figlet {
    param([Parameter(Position = 0)][string]$name)
    $figlets = uvx pyfiglet --list_fonts | Out-String -Stream
    Write-Host "Obtained " -NoNewLine
    Write-Host $figlets.count -ForegroundColor Cyan -NoNewLine
    Write-Host " figlet styles!"
    $figlets | ForEach-Object { Write-Output $_; uvx pyfiglet -f $_ $name -w $Host.UI.RawUI.WindowSize.Width }
}

#### LazyGit #####
Set-Alias -Name "lz" -Value "lazygit"

##### Give me my full history man #####
function Get-FullHistory {
    Get-Content (Get-PSReadlineOption).HistorySavePath | Where-Object {$_ -like "*$find*"}
}

##### run something foreva!! #####
function forever {
    while ($true) { Invoke-Expression "$args" }
}

##### PS Plugins #####
Write-Host $homeAndClearLine"Adding Plugins `e[s" -NoNewLine

# # https://github.com/devblackops/Terminal-Icons
# Write-Output "`e[u`e[0KTerminal-Icons"
# Import-Module -Name Terminal-Icons

# https://github.com/PowerShell/PSReadLine
Set-PSReadlineKeyHandler -Key Tab -Function MenuComplete
if ($IsWindows) {
    Remove-PSReadLineKeyHandler -Key "F2"
    Set-PSReadLineKeyHandler -Chord Ctrl+Enter -Function SwitchPredictionView
    Set-PSReadlineOption -TerminateOrphanedConsoleApps
}
Set-PSReadLineKeyHandler -Chord Ctrl+e -Function ViEditVisually
Set-PSReadLineKeyHandler -Chord Alt+l -ScriptBlock { [Microsoft.PowerShell.PSConsoleReadLine]::InvokePrompt() }
Set-PSReadLineOption -HistoryNoDuplicates -PredictionViewStyle InlineView -ShowToolTips -Colors @{
        ListPredictionSelected = "`e[7m"
        Selection = "`e[7m"
        Parameter = "`e[38;5;245m"
        Operator = "`e[38;5;245m"
    }
function PSConsoleHostReadLine {
    [System.Diagnostics.DebuggerHidden()]
    param()
    $lastRunStatus = $?
    Microsoft.PowerShell.Core\Set-StrictMode -Off
    $script = [Microsoft.PowerShell.PSConsoleReadLine]::ReadLine($host.Runspace, $ExecutionContext, $lastRunStatus)
    $Host.UI.RawUI.WindowTitle = "> $script"
    return $script
}
# fuzzy: https://github.com/kelleyma49/PSFzf
Write-Output "`e[u`e[0KPsFzf"
Set-PSReadLineKeyHandler -Chord "Shift+Tab" -ScriptBlock { Invoke-FzfTabCompletion }
Set-PSReadLineKeyHandler -Chord "Ctrl+t" -ScriptBlock { Invoke-FzfPsReadlineHandlerProvider }
Set-PSReadLineKeyHandler -Chord "Ctrl+r" -ScriptBlock { Invoke-FzfPsReadlineHandlerHistory }
Set-PSReadLineKeyHandler -Chord "Alt+c" -ScriptBlock { Invoke-FzfPsReadlineHandlerSetLocation }
Set-PSReadLineKeyHandler -Chord "Alt+a" -ScriptBlock { Invoke-FzfPsReadlineHandlerHistoryArgs }
function cde { Set-LocationFuzzyEverything @args }
# # git completions https://github.com/kzrnm/git-completion-pwsh
# Write-Output "`e[u`e[0KGit Completions"
# Import-Module -Name git-completion
# spectre.console https://github.com/ShaunLawrie/PwshSpectreConsole
Write-Output "`e[u`e[0KPwshSpectreConsole"
$OutputEncoding = [console]::InputEncoding = [console]::OutputEncoding = New-Object System.Text.UTF8Encoding

##### chezmoi #####
function chezcd {
    __zoxide_cd (chezmoi source-path)
    if ($IsWindows) {
        chezmoi status
    }
}
function chezedit { chezmoi edit --apply --watch $args }
function config {
    param(
        [Parameter(Mandatory)][string]$app
    )
    switch ($app) {
        "niri" { chezedit "~/.config/niri" }
        "rovr" { chezedit ($IsLinux ? "~/.config/rovr/" : "~/AppData/Local/rovr") }
        "helix" { chezedit ($IsLinux ? "~/.config/helix/" : "~/AppData/Roaming/helix") }
        "opencode" { chezedit "~/.config/opencode/opencode.json" }
        "dms" { chezedit "~/.config/DankMaterialShell/settings.json" }
        "pwsh" { chezedit $PROFILE }
        "wezterm" { chezedit "~/.wezterm.lua" }
        "kitty" { chezedit "~/.config/kitty/kitty.conf" }
        "ov" { chezedit "~/.config/ov/config.yaml" }
        "glazewm" { chezedit "~/.glzr/glazewm/config.yaml" }
        "borders" { chezedit "~/.config/tacky-borders/config.yaml" }
        default {
            if (Test-Path "~/.config/$app") {
                chezedit "~/.config/$app"
            } else {
                Write-Host "App not known, add it yourself"
                hx "$($PROFILE):545"
            }
        }
    }
}
function chezadd { chezmoi add $args }
function chezgit { chezmoi git $args }
function chezsync {
    param(
        [Parameter()][switch]$noAsk
    )
    # I know `chezmoi re-add` is a thing, but this
    # looks nicer + I know what was changed
    chezmoi status | ForEach-Object {
        $path = "~/$(($_.Split(" ")[-1]))"
        Write-Output "  $path"
        # refactor this to continue asking if nothing reasonable is pressed, or d is pressed
        if ($false -eq $noAsk) {
            $hasPrompted = $false
            while ($true) {
                if (-not $hasPrompted) {
                    Write-Host "  Add to chezmoi? (Y/N/D) " -NoNewLine -ForegroundColor Yellow
                    $hasPrompted = $true
                }
                $key = [System.Console]::ReadKey($true).Key
                if (($key -eq "n") -or ($key -eq "q")) {
                    Write-Host "`e[2K`e[1F- $path" -ForegroundColor Yellow
                    return
                } elseif ($key -eq "y") {
                    # cleanup
                    Write-Host "`e[2K`e[1F"
                    break
                } elseif ($key -eq "d") {
                    chezmoi diff "$path"
                    continue
                } else {
                    # Invalid input, prompt again
                    continue
                }
            }
        }
        chezmoi add "$path" *>$null
        if ($LASTEXITCODE -eq 0) { Write-Host "`e[1F+ $path" -ForegroundColor Green }
        else { Write-Host "`e[1F! $path" -ForegroundColor Red }
    }
    Write-Host "`e[2K`e[1F"
}

function pwshfine {
    # hyperfine but pwsh
    param(
        [Parameter(Mandatory)][scriptblock]$block
    )
    @(1..10) | ForEach-Object { measure-command -Expression $block } | Measure-Object -Property TotalMilliseconds -AllStats
}

##### fzf plugin (needs that one powershell plugin) #####
function fz {
    param(
        [ValidateSet(
            "edit",
            "status",
            "history", "his", "h",
            "kill", "nuke",
            "checkout", "switch", "branch",
            "stash",
            "uninstall", "install", "update",
            "cd",
            "rg", "fd"
        )]
        [string]$type,
        [Parameter(ValueFromRemainingArguments=$true)]
        [object[]]$extra
    )
    if ($type -eq "edit") {
        $file = Invoke-Fzf -Preview "bat --color always --number --theme Nord {}"
        if ($null -ne $file) {
            hx $file
        }
    } elseif ($type -eq "status") {
        Invoke-FuzzyGitStatus
    } elseif ($type -eq "stash") {
        Invoke-PSFzfGitStashes
    } elseif (($type -eq "history") -or ($type -eq "his") -or ($type -eq "h")) {
        Invoke-FuzzyHistory
    } elseif (($type -eq "kill") -or ($type -eq "nuke")) {
        Invoke-FuzzyKillProcess
    } elseif ($type -eq "install") {
        if (Get-Command scoop -ErrorAction SilentlyContinue) {
            Invoke-FuzzyScoop
        } else {
            Write-Error "Scoop is not installed on this system."
        }
    } elseif ($type -eq "uninstall") {
        # no fuzzy uninstaller, so we make our own
        if (Get-Command scoop -ErrorAction SilentlyContinue) {
            $apps = scoop list 2>$null | Select-Object -ExpandProperty Name
            Write-Host "`e[1F" -NoNewLine
            $apps = $apps | Invoke-Fzf -Header "Select an app to uninstall" -Preview "scoop info {}" -Multi
            if ($null -ne $apps) {
                scoop uninstall $apps
            }
        } else {
            Write-Error "Scoop is not installed on this system."
        }
    } elseif ($type -eq "update") {
        if (Get-Command scoop -ErrorAction SilentlyContinue) {
            scoop update *>$null
            $apps = scoop status
            $stringedapps = ($apps | Out-String).Trim().Split("`n") | ForEach-Object { $_.Trim() }
            $header = $stringedapps | Select-Object -First 1
            $appslist = $stringedapps | Select-Object -Skip 2
            Write-Host "`e[1F" -NoNewLine
            $apps = $appslist | Invoke-Fzf -Header "$header" -Multi -Cycle
            $apps = $apps | ForEach-Object { $_.Split()[0] }
            if ($null -ne $apps) {
                scoop update $apps
            }
        } else {
            Write-Error "Scoop is not installed on this system."
        }
    } elseif ($type -eq "cd") {
        function script:setter {
            if ($IsWindows) { $preview = 'gci -force {} | select -expand name' }
            else { $preview = 'ls -1a {}' }
            return (Get-ChildItem | Select-Object -ExpandProperty Name | Join-String -Separator "`n" -OutputPrefix "../`n" | Invoke-Fzf -Preview "$preview" -Header $PWD.Path -Cycle)
        }
        while ($true) {
            $fzout = setter
            if ($null -eq $fzout) {
                __zoxide_z ($PWD.Path)
                return
            } elseif (Test-Path $fzout -PathType Container) {
                Set-Location ($fzout)
            } elseif (Test-Path $fzout -PathType Leaf) {
                hx $fzout
            } else {
                __zoxide_z ($PWD.Path)
                return
            }
        }
    } elseif (($type -eq "switch") -or ($type -eq "checkout") -or ($type -eq "branch")) {
        $branch = Invoke-PsFzfGitBranches
        if ($null -ne $branch) {
            git checkout $branch
        }
    } elseif (($type -eq "rg") -or ($type -eq "fd")) {
        if ($null -eq $extra) {
            $extra = "hi"
        }
        Invoke-PsFzfRipgrep @extra
    } else {
        Write-Error "Unknown operation $type. Allowed: edit, status, history/his/h, kill/nuke, checkout/switch/branch, scoop/install, cd, rg, fd"
    }
}

##### bytes to size #####
function Format-ByteSize {
    [CmdletBinding()]
    param([Parameter(Mandatory, ValueFromPipeline = $true)][long]$Bytes)

    if ($Bytes -lt 1KB) { return "$Bytes B" }

    $units = "KB", "MB", "GB", "TB", "PB", "EB"
    $size = [double]$Bytes
    $i = -1

    do {
        $size /= 1KB
        $i++
    } while ($size -ge 1024 -and $i -lt $units.Length - 1)

    '{0:N2} {1}' -f $size, $units[$i]
}

##### something is wrong with my wifi #####
function Reset-WiFi {
    Invoke-SpectreCommandWithStatus -Spinner "Dots2" -Title "Disabling Wi-Fi" -ScriptBlock {
        cmd /c "" "netsh interface set interface `"Wi-Fi`" admin=disable"
    }
    Invoke-SpectreCommandWithStatus -Spinner "Dots2" -Title "Waiting for 5 seconds..." -ScriptBlock {
        Start-Sleep -Seconds 5
    }
    Invoke-SpectreCommandWithStatus -Spinner "Dots2" -Title "Enabling Wi-Fi" -ScriptBlock {
        cmd /c "" "netsh interface set interface `"Wi-Fi`" admin=enable"
    }
}

Write-Host $HomeAndClearLine"Importing other functions"

function Register-LazyImport {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$FunctionName,

        [Parameter(Mandatory = $true)]
        [string]$ScriptPath
    )
    foreach ($name in $FunctionName) {
        Invoke-Expression @"
function global:$name {
    . '$ScriptPath'
    $name @args
}
"@
    }
}

##### suggest and explain using ai #####
Register-LazyImport -FunctionName "suggest", "explain" -ScriptPath "$PROFILE/../suggest-and-explain.ps1"

##### ghet from gh #####
Register-LazyImport -FunctionName "ghet" -ScriptPath "$PROFILE/../ghet.ps1"

#### uv sync --upgrade but it is more interactive #####
Register-LazyImport -FunctionName "uvdate" -ScriptPath "$PROFILE/../uvdate.ps1"

#### wordle ####
function wordle {
    param (
        [Parameter()]
        [string]$exists,
        [Parameter()]
        [string]$notexists
    )
    $words = (gh api -H "Accept: application/vnd.github+json" -H "X-GitHub-Api-Version: 2026-03-10" /gists/dd0668f281e685bad51479e5acaadb93 | ConvertFrom-Json).files."valid-wordle-words.txt".content.split("`n")
    $words | ForEach-Object {
        $contains = $true
        ForEach ($char in $exists.ToCharArray()) {
            if (-not $_.Contains($char)) {
                $contains = $false
                break
            }
        }
        ForEach ($char in $notexists.ToCharArray()) {
            if ($_.Contains($char)) {
                $contains = $false
                break
            }
        }
        if ($contains) {
            $_
        }
    }
}

##### stop and start saving history #####
##### so that i can do funny stuff  #####
function Stop-History  { Set-PSReadlineOption -HistorySaveStyle SaveNothing       }
function Start-History { Set-PSReadlineOption -HistorySaveStyle SaveIncrementally }

function nf {
    uv run --no-project --with nerdfont python -c @"
import nerdfont

# need to do this else there is duplicates
# icons = {v: k for k, v in nerdfont.icons.items()}
# icons = {v: k for k, v in icons.items()}
icons = {k: v for k, v in sorted({(k, v) for k, v in nerdfont.icons.items()})}

for name, icon in icons.items():
    if name.startswith("nf-") and icons.get(name[3:]) == icon:
        continue
    hexed = hex(ord(icon))[2:].upper()
    if len(hexed) <= 4:
        hexed = f"    \\u{hexed:0>4}"
    else:
        hexed = f"\\U{hexed:0>8}"
    print(icon, hexed, name)
"@ 2>$null | fzf --ignore-case --style=minimal
}
##### Other stuff #####
Write-Host "`e[1J`e[H" -NoNewline
function fetch {
    param (
        [Parameter()]
        [Switch]$Clear,
        [Parameter()]
        [Switch]$GitFetch
    )
    if ($script:redirected) { return }
    if ($Clear) { Clear-Host }
    if ($GitFetch) {
        Write-Host
        gitfetch --graph-only --custom-box 
        Write-Host "`e[1F"
        fastfetch --logo none
    } else {
        fastfetch
    }
}
# fetch
if ((Test-Path $prevloc) -and ($initial_dir -eq $HOME)) {
    $newloc = Get-Content "$prevloc"
    if ($newloc -ne $HOME) {
        if (Test-Path $newloc) {
            Set-Location "$newloc"
            Write-Host -ForegroundColor DarkGray "`e[1AChanged directory to " -NoNewLine
            Write-Host -ForegroundColor DarkBlue (Get-Location).Path
        } else {
            Write-Host -ForegroundColor Red "`e[1AAttempted to navigate to " -NoNewLine
            Write-Host -ForegroundColor Blue $newloc -NoNewLine
            Write-Host -ForegroundColor Red " but it no longer exists now."
        }
    }
    Write-Host
}

if ($script:redirected) {
    Remove-Item -Path Function:\Write-Host -Force -ErrorAction SilentlyContinue
    Remove-Item -Path Function:\Write-Output -Force -ErrorAction SilentlyContinue
    Remove-Item -Path Function:\Clear-host -Force -ErrorAction SilentlyContinue
}
