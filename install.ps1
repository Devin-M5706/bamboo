# bamboo installer for Windows (PowerShell 5.1+).
#
#   irm https://raw.githubusercontent.com/Devin-M5706/bamboo/main/install.ps1 | iex
#
# Installs:
#   - Node LTS via winget, only if Node 22+ is not already installed
#   - bamboo into %LOCALAPPDATA%\bamboo (no admin needed for this part)
#   - that folder on your *user* PATH, only if it is not already there
# Your data lives in %USERPROFILE%\.bamboo and is never touched beyond seeding missing
# templates. Re-run to update.
#
# Environment:
#   BAMBOO_REF        branch or tag to install (default: main)
#   BAMBOO_TARBALL    install this tarball/path instead (CI uses a local `npm pack`)
#   BAMBOO_PREFIX     install folder (default: %LOCALAPPDATA%\bamboo)
#   BAMBOO_SKIP_NODE  set to 1 to stop with instructions instead of installing Node
#   BAMBOO_NO_MODIFY_PATH  set to 1 to leave your user PATH alone

# Everything is inside a function, so a download cut off halfway defines nothing and
# runs nothing. `iex` runs in your session: errors are thrown, never `exit`, so a
# failure cannot close your PowerShell window.
function Install-Bamboo {
  $ErrorActionPreference = 'Stop'
  $NodeMajor = 22

  function Say($msg) { Write-Host "  $msg" }

  function Get-NodeMajor {
    if (-not (Get-Command node -ErrorAction SilentlyContinue)) { return 0 }
    try { return [int](& node -p "process.versions.node.split('.')[0]") } catch { return 0 }
  }

  function Update-SessionPath {
    $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $user = [Environment]::GetEnvironmentVariable('Path', 'User')
    $env:Path = (@($machine, $user) | Where-Object { $_ }) -join ';'
  }

  function Test-OnPath($dir, $pathValue) {
    $want = $dir.TrimEnd('\').ToLowerInvariant()
    foreach ($p in ($pathValue -split ';')) {
      if ($p -and $p.TrimEnd('\').ToLowerInvariant() -eq $want) { return $true }
    }
    return $false
  }

  Write-Host ''
  Write-Host '  bamboo installer'
  Write-Host ''

  # ---- Node ----------------------------------------------------------------
  $have = Get-NodeMajor
  if ($have -ge $NodeMajor) {
    Say "node $(& node -v) found"
  } else {
    if ($env:BAMBOO_SKIP_NODE -eq '1') {
      throw "bamboo needs Node $NodeMajor+. Install it from https://nodejs.org and re-run."
    }
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
      throw "bamboo needs Node $NodeMajor+ and winget is not available to install it. Install Node LTS from https://nodejs.org, open a new PowerShell, and re-run."
    }
    Say 'installing Node LTS with winget (Windows may ask for permission)'
    & winget install --id OpenJS.NodeJS.LTS --exact --silent --accept-package-agreements --accept-source-agreements | Out-Null
    Update-SessionPath
    if ((Get-NodeMajor) -lt $NodeMajor) {
      throw "Node was installed but is not usable in this session yet. Open a new PowerShell and re-run the installer."
    }
    Say "node $(& node -v) installed"
  }

  # ---- bamboo --------------------------------------------------------------
  $ref = if ($env:BAMBOO_REF) { $env:BAMBOO_REF } else { 'main' }
  $src = if ($env:BAMBOO_TARBALL) { $env:BAMBOO_TARBALL } else { "https://codeload.github.com/Devin-M5706/bamboo/tar.gz/$ref" }
  $prefix = if ($env:BAMBOO_PREFIX) { $env:BAMBOO_PREFIX } else { Join-Path $env:LOCALAPPDATA 'bamboo' }

  Say "installing bamboo ($ref) into $prefix"
  New-Item -ItemType Directory -Force -Path $prefix | Out-Null
  & npm install --global --prefix "$prefix" --no-fund --no-audit --loglevel=error "$src" | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'npm install failed' }
  $shim = Join-Path $prefix 'bamboo.cmd'
  if (-not (Test-Path $shim)) { throw "expected $shim after install" }

  # ---- PATH ----------------------------------------------------------------
  $restart = $false
  $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
  if (-not (Test-OnPath $prefix $userPath) -and -not (Test-OnPath $prefix $env:Path)) {
    if ($env:BAMBOO_NO_MODIFY_PATH -eq '1') {
      Say "add $prefix to your PATH to run bamboo from any terminal"
    } else {
      $newPath = (@($userPath, $prefix) | Where-Object { $_ }) -join ';'
      [Environment]::SetEnvironmentVariable('Path', $newPath, 'User')
      Say "added $prefix to your user PATH"
      $restart = $true
    }
  }
  if (-not (Test-OnPath $prefix $env:Path)) { $env:Path = "$prefix;$env:Path" }

  & $shim install
  if ($LASTEXITCODE -ne 0) { throw 'bamboo install failed' }

  if ($restart) {
    Say 'this window already works; other terminals need restarting. then run: bamboo'
    Write-Host ''
  }
}

Install-Bamboo
