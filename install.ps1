#Requires -Version 5.1
# Deblote one-line installer for Windows. Run this FIRST.
# It checks for Python, installs it if missing (winget, then the official
# python.org installer), downloads this repo (git clone, or the GitHub zip
# if git is absent), then runs the Quick clean. No downloads from anywhere
# except winget / python.org / github.com.
#
# Paste into cmd.exe, PowerShell, or the Win+R Run box — all three work:
#   powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/Santhosh595/deblote/main/install.ps1 | iex"
# Do NOT paste bare `irm ... | iex` into cmd.exe: irm is PowerShell-only and
# cmd reports "not recognized as an internal or external command".
# Or double-click deblote.cmd (same line, in a file). Locally:  .\install.ps1
#
# Security note: this script ONLY:
#   1. checks/installs Python 3.12 (winget, else python.org official installer)
#   2. downloads THIS repo (Santhosh595/deblote) into %USERPROFILE%\deblote
#   3. runs deblote.py --quick --clean (temp/cache only; user folders untouched)
# No telemetry, no other URLs, no registry edits, no disabling of security.
# Read install.ps1 in the repo before running if you want to verify.
#
# What the first run does, in order:
#   - Forces TLS 1.2 (old Windows defaults to TLS 1.0 and the download fails)
#   - If NOT Administrator: downloads itself to %TEMP%\deblote-install.ps1 and
#     re-launches elevated (click Yes on the UAC prompt). The old version
#     relied on $PSCommandPath, which is EMPTY when piped via `irm | iex`,
#     so elevation silently did nothing and the installer just exited.
#   - Installs Python only if really missing. A fresh Windows 10/11 ships a
#     fake `python.exe` stub in WindowsApps that opens the Microsoft Store —
#     that stub is detected and replaced with a real Python.
#   - Downloads the repo: `git clone` if git exists, otherwise the GitHub
#     zipball (no git install needed at all).
#   - Runs the Quick clean automatically (restore point first, temp/cache
#     only). If Python still cannot run, falls back to clean.ps1.
# Full (bloatware/services) mode ALWAYS asks you to type YES — by design.

$ErrorActionPreference = "Continue"

# Old Windows + PowerShell 5.1 defaults to TLS 1.0; GitHub/python.org refuse
# it, so every download would fail. Force TLS 1.2 for this process.
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}

$RepoUrl    = "https://github.com/Santhosh595/deblote.git"
$ZipUrl     = "https://github.com/Santhosh595/deblote/archive/refs/heads/main.zip"
$RawBase    = "https://raw.githubusercontent.com/Santhosh595/deblote/main"
$PyInstallerUrl = "https://www.python.org/ftp/python/3.12.16/python-3.12.16-amd64.exe"
$Dest       = Join-Path $env:USERPROFILE "deblote"

Write-Host "=== Deblote installer ===" -ForegroundColor Cyan

function Test-IsAdmin {
    $id = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
    return $id.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Refresh-Path {
    # After winget installs, this process still has the OLD %PATH%.
    $env:Path = [System.Environment]::GetEnvironmentVariable("Path","Machine") + ";" +
                [System.Environment]::GetEnvironmentVariable("Path","User")
}

function Get-RealPython {
    # Returns the python.exe path only if it is a REAL python. Fresh Windows
    # ships a stub at %LOCALAPPDATA%\Microsoft\WindowsApps\python.exe that
    # just opens the Store — Get-Command finds it, but it cannot run code.
    # The winget install lands in %LOCALAPPDATA%\Programs\Python\Python312\.
    $cands = @()
    $cmd = Get-Command python -ErrorAction SilentlyContinue
    if ($cmd) { $cands += $cmd.Source }
    $py312 = Join-Path $env:LOCALAPPDATA "Programs\Python\Python312\python.exe"
    $py311 = Join-Path $env:LOCALAPPDATA "Programs\Python\Python311\python.exe"
    $cands += $py312, $py311
    foreach ($p in $cands) {
        if ($p -and (Test-Path $p)) {
            # The stub fails this check: real python prints a version number.
            try {
                $v = & $p --version 2>&1
                if ($LASTEXITCODE -eq 0 -and "$v" -match "Python 3\.(9|1[0-9])") { return $p }
            } catch {}
        }
    }
    # `py` launcher (ships with real Python installs) is another way in.
    $launcher = Get-Command py -ErrorAction SilentlyContinue
    if ($launcher) {
        try {
            $v = & $launcher.Source -3 --version 2>&1
            if ($LASTEXITCODE -eq 0 -and "$v" -match "Python 3\.") { return $launcher.Source }
        } catch {}
    }
    return $null
}

# ---- 0. Self-elevate (works even when piped via irm|iex) ---------------------
if (-not (Test-IsAdmin)) {
    Write-Host "Not Administrator — downloading installer and re-launching elevated (click Yes on the UAC prompt)..." -ForegroundColor Yellow
    $self = Join-Path $env:TEMP "deblote-install.ps1"
    try {
        if ($PSCommandPath -and (Test-Path $PSCommandPath)) {
            Copy-Item $PSCommandPath $self -Force
        } else {
            # Piped via irm|iex: $PSCommandPath is empty. Download the file first.
            Invoke-WebRequest -Uri "$RawBase/install.ps1" -OutFile $self -UseBasicParsing
        }
        Start-Process powershell -Verb RunAs -ArgumentList @("-NoProfile","-ExecutionPolicy","Bypass","-File", "`"$self`"")
        Write-Host "Elevated installer opened in a new window — this window can be closed." -ForegroundColor Green
    } catch {
        Write-Host "Elevation failed ($($_.Exception.Message))." -ForegroundColor Red
        Write-Host "Right-click PowerShell -> Run as Administrator, then re-run the one-liner." -ForegroundColor Yellow
    }
    return
}
Write-Host "✓ Running as Administrator"

# ---- 1. Python 3.11+ (real one, not the WindowsApps stub) --------------------
$python = Get-RealPython
if (-not $python) {
    Write-Host "Python not found (or only the Microsoft Store stub) — installing Python 3.12..." -ForegroundColor Yellow
    $winget = Get-Command winget -ErrorAction SilentlyContinue
    if ($winget) {
        Write-Host "  via winget..."
        winget install --id Python.Python.3.12 -e --source winget --silent `
            --accept-package-agreements --accept-source-agreements
        Refresh-Path
        $python = Get-RealPython
    }
    if (-not $python) {
        # Fallback: official installer straight from python.org. /quiet with
        # PrependPath=1 puts python on PATH for everyone; Include_launcher=1
        # gives us `py` too. This is the same file python.org links today.
        Write-Host "  winget unavailable/failed — downloading the official Python installer from python.org..."
        $pyExe = Join-Path $env:TEMP "python-3.12.16-amd64.exe"
        try {
            Invoke-WebRequest -Uri $PyInstallerUrl -OutFile $pyExe -UseBasicParsing
            Start-Process $pyExe -Wait -ArgumentList "/quiet InstallAllUsers=1 PrependPath=1 Include_launcher=1 Include_test=0"
            Refresh-Path
            $python = Get-RealPython
        } catch {
            Write-Host "⚠ Python download failed: $($_.Exception.Message)" -ForegroundColor Red
        }
    }
    if (-not $python) {
        Write-Host "⚠ Could not install Python automatically. Install it from https://www.python.org/downloads/ (tick 'Add python.exe to PATH'), then re-run this one-liner." -ForegroundColor Red
        return
    }
}
Write-Host "✓ Python found: $python"
# Prefer `py -3` when the launcher exists (robust after install); else python.exe.
$pyLauncher = Get-Command py -ErrorAction SilentlyContinue
if ($pyLauncher -and $python -notmatch "WindowsApps") { $pyPrefix = @($pyLauncher.Source, "-3") }
else { $pyPrefix = @($python) }

# ---- 2. Get the repo: git clone, else the GitHub zip (no git needed) --------
if ((Test-Path (Join-Path $Dest ".git")) -and (Get-Command git -ErrorAction SilentlyContinue)) {
    Write-Host "Repo exists — pulling latest..."
    git -C $Dest pull --ff-only
} elseif (Test-Path (Join-Path $Dest "deblote.py")) {
    Write-Host "✓ Deblote already downloaded: $Dest"
} else {
    $git = Get-Command git -ErrorAction SilentlyContinue
    if ($git) {
        Write-Host "Cloning $RepoUrl ..."
        git clone $RepoUrl $Dest
    } else {
        Write-Host "Git not found — downloading zipball instead (no git needed)..."
        $zip = Join-Path $env:TEMP "deblote-main.zip"
        $tmp = Join-Path $env:TEMP "deblote-unzip"
        Invoke-WebRequest -Uri $ZipUrl -OutFile $zip -UseBasicParsing
        if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
        Expand-Archive -Path $zip -DestinationPath $tmp -Force
        $inner = Join-Path $tmp "deblote-main"
        if (Test-Path $Dest) { Remove-Item $Dest -Recurse -Force }
        Move-Item $inner $Dest
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
    if (-not (Test-Path (Join-Path $Dest "deblote.py"))) {
        Write-Host "⚠ Download failed (network?). Check connection and re-run." -ForegroundColor Red
        return
    }
}

# ---- 3. Run the Quick clean automatically (temp/cache only, safe) -----------
Write-Host "`n--- Deblote Quick clean (restore point first; user folders never touched) ---" -ForegroundColor Cyan
$deblotePy = Join-Path $Dest "deblote.py"
$ran = $false
try {
    & $pyPrefix[0] @($pyPrefix[1..($pyPrefix.Count-1)] + @($deblotePy, "--quick", "--clean")) *>&1 | ForEach-Object { Write-Host $_ }
    if ($LASTEXITCODE -eq 0) { $ran = $true }
} catch { Write-Host "⚠ Python run failed: $($_.Exception.Message)" -ForegroundColor Yellow }

if (-not $ran) {
    # No usable Python: clean.ps1 is a pure-PowerShell version of Quick mode.
    Write-Host "⚠ Falling back to the PowerShell cleaner (clean.ps1)..." -ForegroundColor Yellow
    & (Join-Path $Dest "clean.ps1") -Clean
}

Write-Host "`nDone. What happens next is your choice:" -ForegroundColor Green
Write-Host "  cd $Dest"
Write-Host "  python deblote.py --quick --clean        # quick cleanup again (temp/cache)"
Write-Host "  python deblote.py --full --clean         # FULL cleanup (asks YES; removes bloatware, disables bloat services, hibernate off)"
Write-Host "  .\restore.ps1                            # undo a Full clean"
Write-Host "  python deblote.py --full --clean --yes         # same as above, but skips the typed-YES prompt (you asked, we trust you)
Write-Host "  Logs: $Dest\deblote-log.json  (every action + undo commands)""
