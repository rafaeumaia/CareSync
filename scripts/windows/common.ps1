# Funções e versões compartilhadas por setup.ps1 e start.ps1 (CareSync, Windows).
# Não execute diretamente: use setup.bat e start.bat na raiz do projeto.

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }
$env:PYTHONUTF8 = '1'
$env:PYTHONIOENCODING = 'utf-8'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

# Caminhos (sempre relativos à pasta do projeto) ------------------------------
$Root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$Backend = Join-Path $Root 'backend'
$Mobile = Join-Path $Root 'mobile'
$Venv = Join-Path $Backend '.venv'
$VenvPython = Join-Path $Venv 'Scripts\python.exe'
$Helper = Join-Path $Backend 'scripts\dev_setup.py'
$ManagePy = Join-Path $Backend 'manage.py'

# Versões usadas pelo CareSync (ambiente de desenvolvimento de referência) ------
# Python e Django: backend/requirements/*.txt; Flutter/Dart: mobile/pubspec.lock.
$Req = @{
    PythonSeries          = '3.14'
    PythonExact           = '3.14.7'
    PythonMin             = '3.12'            # backend/pyproject.toml: requires-python
    PythonWingetId        = 'Python.Python.3.14'
    PostgresMajor         = 18
    PostgresExact         = '18.6'
    PostgresWingetId      = 'PostgreSQL.PostgreSQL.18'
    PostgresWingetVersion = '18.6-4'
    Flutter               = '3.47.2'
    Dart                  = '3.13.2'
    DartMin               = '3.13.2'          # mobile/pubspec.yaml: sdk ^3.13.2
    # Arquivo oficial do SDK (docs.flutter.dev, "Install manually"), com o
    # SHA-256 publicado em releases_windows.json.
    FlutterZipUrl         = 'https://storage.googleapis.com/flutter_infra_release/releases/stable/windows/flutter_windows_3.47.2-stable.zip'
    FlutterZipSha256      = '37934f2128a55d77a38baba12fd611157ed23a47bf7d2b7d17e9e84da118409d'
    FlutterInstallParent  = 'C:\src'          # sem espaços nem acentos no caminho
}

$Script:Errors = New-Object System.Collections.Generic.List[string]
$Script:Warnings = New-Object System.Collections.Generic.List[string]

# Saída -------------------------------------------------------------------------
function Write-Section([string]$Title) {
    Write-Host ''
    Write-Host "=== $Title ===" -ForegroundColor Cyan
}
function Write-Ok([string]$Msg) { Write-Host "[OK] $Msg" -ForegroundColor Green }
function Write-Info([string]$Msg) { Write-Host "       $Msg" }
function Write-Warn([string]$Msg) {
    Write-Host "[AVISO] $Msg" -ForegroundColor Yellow
    $Script:Warnings.Add($Msg)
}
function Write-Err([string]$Msg) {
    Write-Host "[ERRO] $Msg" -ForegroundColor Red
    $Script:Errors.Add($Msg)
}

# Pergunta S/N (padrão: não). Sem console interativo, responde "não".
function Confirm-Action([string]$Question) {
    while ($true) {
        try { $answer = Read-Host "$Question [S/N]" } catch { return $false }
        if ($null -eq $answer) { return $false }
        switch -Regex ($answer.Trim()) {
            '^(s|sim|y|yes)$' { return $true }
            '^(n|nao|não|no)?$' { return $false }
        }
    }
}

# Executa um programa e captura saída + código, sem exceções nem erros enormes.
function Invoke-Capture([string]$File, [string[]]$Arguments = @(), [string]$WorkDir = $null) {
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $pushed = $false
    try {
        if ($WorkDir) { Push-Location $WorkDir; $pushed = $true }
        $out = & $File @Arguments 2>&1 | ForEach-Object { "$_" }
        $code = $LASTEXITCODE
    } catch {
        $out = @("$_")
        $code = -1
    } finally {
        if ($pushed) { Pop-Location }
        $ErrorActionPreference = $prevEap
    }
    if ($null -eq $code) { $code = 0 }
    return [pscustomobject]@{ Code = $code; Output = (@($out) -join "`n").Trim() }
}

# Monta a linha de comando com as regras de aspas do Windows.
function ConvertTo-ArgString([string[]]$Arguments) {
    $quoted = foreach ($a in $Arguments) {
        if ($a -eq '') { '""' }
        elseif ($a -notmatch '[\s"]') { $a }
        else { '"' + (($a -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"' }
    }
    return (@($quoted) -join ' ')
}

# Executa um programa no MESMO console (saída visível e entrada do teclado,
# p.ex. senhas e perguntas interativas); devolve o código de saída.
function Invoke-Visible([string]$File, [string[]]$Arguments = @(), [string]$WorkDir = $null) {
    if (-not [System.IO.Path]::IsPathRooted($File)) {
        $cmd = Get-Command $File -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($cmd) { $File = $cmd.Source }
    }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $File
    $psi.Arguments = ConvertTo-ArgString $Arguments
    $psi.UseShellExecute = $false
    if ($WorkDir) { $psi.WorkingDirectory = $WorkDir }
    try {
        $p = [System.Diagnostics.Process]::Start($psi)
        $p.WaitForExit()
        return $p.ExitCode
    } catch {
        Write-Host "Não foi possível executar ${File}: $($_.Exception.Message)"
        return -1
    }
}

function ConvertTo-Version([string]$Text) {
    if ($Text -match '(\d+)\.(\d+)(\.(\d+))?') {
        $patch = 0
        if ($Matches[4]) { $patch = [int]$Matches[4] }
        return New-Object System.Version ([int]$Matches[1]), ([int]$Matches[2]), $patch
    }
    return $null
}

# Recarrega o PATH da máquina + usuário (ex.: logo após uma instalação).
function Update-SessionPath {
    $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $user = [Environment]::GetEnvironmentVariable('Path', 'User')
    $env:Path = (@($machine, $user) | Where-Object { $_ }) -join ';'
}

# Acrescenta uma pasta ao PATH do USUÁRIO (sem tocar no PATH do sistema),
# preservando as entradas existentes (inclusive as com %VARIAVEIS%).
function Add-UserPath([string]$Dir) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
    try {
        $raw = $key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        $entries = @($raw -split ';' | Where-Object { $_ })
        if ($entries | Where-Object { $_.TrimEnd('\') -ieq $Dir.TrimEnd('\') }) { return }
        $new = (@($entries) + $Dir) -join ';'
        $key.SetValue('Path', $new, [Microsoft.Win32.RegistryValueKind]::ExpandString)
    } finally {
        $key.Close()
    }
    # Avisa o Windows da mudança (novos terminais já enxergam o PATH novo).
    [Environment]::SetEnvironmentVariable('CARESYNC_PATH_REFRESH', '1', 'User')
    [Environment]::SetEnvironmentVariable('CARESYNC_PATH_REFRESH', $null, 'User')
}

function Test-Winget {
    return [bool](Get-Command winget.exe -ErrorAction SilentlyContinue)
}

# Instala um pacote do WinGet numa versão exata (nunca "a mais nova" por acaso).
function Install-WingetPackage([string]$Id, [string]$Version, [switch]$Interactive) {
    $wingetArgs = @('install', '--id', $Id, '--exact', '--source', 'winget',
        '--accept-package-agreements', '--accept-source-agreements')
    if ($Version) { $wingetArgs += @('--version', $Version) }
    if ($Interactive) { $wingetArgs += '--interactive' }
    Write-Info "winget $($wingetArgs -join ' ')"
    $code = Invoke-Visible 'winget.exe' $wingetArgs
    Update-SessionPath
    return ($code -eq 0)
}

# Python ------------------------------------------------------------------------
function Get-PythonInfo([string]$Exe, [string[]]$PrefixArgs = @()) {
    $r = Invoke-Capture $Exe ($PrefixArgs + @('-c', 'import sys; print(sys.executable); print(*sys.version_info[:3], sep=chr(46))'))
    if ($r.Code -ne 0) { return $null }
    $lines = @($r.Output -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if ($lines.Count -lt 2) { return $null }
    $exePath = $lines[$lines.Count - 2]
    $ver = $lines[$lines.Count - 1]
    if (-not (Test-Path $exePath)) { return $null }
    return [pscustomobject]@{ Exe = $exePath; Version = $ver; V = (ConvertTo-Version $ver) }
}

# Procura um Python: primeiro a série do projeto (3.14), depois qualquer outro.
function Find-Python {
    $found = @()
    if (Get-Command py.exe -ErrorAction SilentlyContinue) {
        $p = Get-PythonInfo 'py.exe' @("-$($Req.PythonSeries)")
        if ($p) { $found += $p }
    }
    $candidates = @(
        (Join-Path $env:LOCALAPPDATA 'Programs\Python\Python314\python.exe'),
        (Join-Path $env:ProgramFiles 'Python314\python.exe')
    )
    foreach ($cmd in @(Get-Command python.exe -All -ErrorAction SilentlyContinue)) {
        # Ignora o atalho da Microsoft Store (abre a loja em vez de rodar Python).
        if ($cmd.Source -notmatch '\\WindowsApps\\') { $candidates += $cmd.Source }
    }
    foreach ($c in $candidates) {
        if ($c -and (Test-Path $c)) {
            $p = Get-PythonInfo $c
            if ($p) { $found += $p }
        }
    }
    if ($found.Count -eq 0) { return $null }
    $series = @($found | Where-Object { $_.Version -like "$($Req.PythonSeries).*" })
    if ($series.Count -gt 0) {
        $exact = @($series | Where-Object { $_.Version -eq $Req.PythonExact })
        if ($exact.Count -gt 0) { return $exact[0] }
        return $series[0]
    }
    return ($found | Sort-Object V -Descending)[0]
}

# PostgreSQL --------------------------------------------------------------------
function Find-Psql {
    $cmd = Get-Command psql.exe -ErrorAction SilentlyContinue
    if ($cmd) { return [pscustomobject]@{ Exe = $cmd.Source; OnPath = $true } }
    $dirs = @()
    foreach ($inst in @(Get-ItemProperty 'HKLM:\SOFTWARE\PostgreSQL\Installations\*' -ErrorAction SilentlyContinue)) {
        if ($inst.'Base Directory') { $dirs += $inst.'Base Directory' }
    }
    $dirs += @(Get-ChildItem (Join-Path $env:ProgramFiles 'PostgreSQL') -Directory -ErrorAction SilentlyContinue |
            Sort-Object { ConvertTo-Version $_.Name } -Descending | ForEach-Object { $_.FullName })
    foreach ($d in $dirs) {
        $exe = Join-Path $d 'bin\psql.exe'
        if (Test-Path $exe) { return [pscustomobject]@{ Exe = $exe; OnPath = $false } }
    }
    return $null
}

# Flutter -----------------------------------------------------------------------
function Find-Flutter {
    $cmd = Get-Command flutter.bat -ErrorAction SilentlyContinue
    if ($cmd) { return [pscustomobject]@{ Exe = $cmd.Source; OnPath = $true } }
    $candidates = @(
        (Join-Path $Req.FlutterInstallParent 'flutter\bin\flutter.bat'),
        (Join-Path $env:USERPROFILE 'flutter\bin\flutter.bat'),
        (Join-Path $env:USERPROFILE 'dev\flutter\bin\flutter.bat'),
        (Join-Path $env:LOCALAPPDATA 'flutter\bin\flutter.bat')
    )
    foreach ($c in $candidates) {
        if (Test-Path $c) { return [pscustomobject]@{ Exe = $c; OnPath = $false } }
    }
    return $null
}

# Versão do Flutter/Dart via `flutter --version --machine` (JSON).
function Get-FlutterVersion([string]$FlutterExe) {
    $r = Invoke-Capture $FlutterExe @('--version', '--machine')
    $start = $r.Output.IndexOf('{')
    $end = $r.Output.LastIndexOf('}')
    if ($r.Code -ne 0 -or $start -lt 0 -or $end -le $start) { return $null }
    try {
        $json = $r.Output.Substring($start, $end - $start + 1) | ConvertFrom-Json
        return [pscustomobject]@{ Flutter = $json.frameworkVersion; Dart = $json.dartSdkVersion }
    } catch {
        return $null
    }
}

# Android -----------------------------------------------------------------------
function Find-AndroidSdk {
    foreach ($c in @($env:ANDROID_HOME, $env:ANDROID_SDK_ROOT, (Join-Path $env:LOCALAPPDATA 'Android\Sdk'))) {
        if (-not $c) { continue }
        if ((Test-Path (Join-Path $c 'platform-tools')) -or (Test-Path (Join-Path $c 'platforms'))) {
            return $c
        }
    }
    return $null
}

function Find-AndroidStudio {
    $dirs = @()
    $reg = Get-ItemProperty 'HKLM:\SOFTWARE\Android Studio' -ErrorAction SilentlyContinue
    if ($reg -and $reg.Path) { $dirs += $reg.Path }
    $dirs += @(
        (Join-Path $env:ProgramFiles 'Android\Android Studio'),
        (Join-Path $env:LOCALAPPDATA 'Programs\Android Studio')
    )
    foreach ($d in $dirs) {
        if ($d -and (Test-Path (Join-Path $d 'bin\studio64.exe'))) { return $d }
    }
    return $null
}

function Find-Java([string]$StudioDir) {
    $candidates = @()
    if ($env:JAVA_HOME) { $candidates += (Join-Path $env:JAVA_HOME 'bin\java.exe') }
    if ($StudioDir) { $candidates += (Join-Path $StudioDir 'jbr\bin\java.exe') }
    $cmd = Get-Command java.exe -ErrorAction SilentlyContinue
    if ($cmd) { $candidates += $cmd.Source }
    foreach ($c in $candidates) {
        if (Test-Path $c) {
            $r = Invoke-Capture $c @('-version')
            $first = ($r.Output -split "`n")[0]
            return [pscustomobject]@{ Exe = $c; Version = $first.Trim() }
        }
    }
    return $null
}

function Get-Avds([string]$Sdk) {
    $emu = Join-Path $Sdk 'emulator\emulator.exe'
    if (-not (Test-Path $emu)) { return @() }
    $r = Invoke-Capture $emu @('-list-avds')
    return @($r.Output -split "`n" | ForEach-Object { $_.Trim() } |
            Where-Object { $_ -and $_ -notmatch '^(INFO|WARNING|ERROR)\b' -and $_ -notmatch '\s' })
}

# Aparelhos Android conectados, segundo o Flutter.
function Get-AndroidDevices([string]$FlutterExe) {
    $r = Invoke-Capture $FlutterExe @('devices', '--machine')
    $start = $r.Output.IndexOf('[')
    $end = $r.Output.LastIndexOf(']')
    if ($start -lt 0 -or $end -le $start) { return @() }
    try {
        $all = $r.Output.Substring($start, $end - $start + 1) | ConvertFrom-Json
    } catch {
        return @()
    }
    return @($all | Where-Object { $_.targetPlatform -like 'android*' -and $_.isSupported -ne $false })
}

# Backend -----------------------------------------------------------------------
function Invoke-Helper([string[]]$Arguments, [switch]$Capture) {
    $all = @($Helper) + $Arguments
    if ($Capture) { return Invoke-Capture $VenvPython $all $Backend }
    return Invoke-Visible $VenvPython $all $Backend
}

function Write-Summary([string[]]$NextSteps) {
    Write-Section 'Resumo'
    if ($Script:Errors.Count -eq 0 -and $Script:Warnings.Count -eq 0) {
        Write-Ok 'Tudo certo.'
    }
    foreach ($e in $Script:Errors) { Write-Host "[ERRO] $e" -ForegroundColor Red }
    foreach ($w in $Script:Warnings) { Write-Host "[AVISO] $w" -ForegroundColor Yellow }
    if ($NextSteps) {
        Write-Host ''
        Write-Host 'Próximos passos:'
        $i = 1
        foreach ($s in $NextSteps) { Write-Host "  $i. $s"; $i++ }
    }
}
