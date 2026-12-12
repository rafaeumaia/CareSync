# Inicia o CareSync para desenvolvimento. Chamado pelo start.bat.
#
# 1. confere o banco (DATABASE_URL do backend\.env) e as migrations;
# 2. inicia a API Django numa janela própria ("CareSync - API"), ou reaproveita
#    uma que já esteja rodando em http://127.0.0.1:8000;
# 3. escolhe um emulador/aparelho Android (pode abrir um emulador existente);
# 4. roda o app com "flutter run" (r = hot reload, R = hot restart, q = sair).
# Não altera configurações nem versões; a configuração inicial é do setup.bat.

. (Join-Path $PSScriptRoot 'common.ps1')

$ApiPort = 8000
$HealthUrl = "http://127.0.0.1:$ApiPort/api/v1/health/"

Write-Host ''
Write-Host 'CareSync - iniciar (API + app)' -ForegroundColor Cyan

# Pré-condições ------------------------------------------------------------------
if (-not (Test-Path $VenvPython) -or -not (Test-Path (Join-Path $Backend '.env'))) {
    Write-Err 'O ambiente ainda não foi configurado. Execute setup.bat primeiro.'
    exit 1
}
$fl = Find-Flutter
if (-not $fl) {
    Write-Err 'Flutter não encontrado. Execute setup.bat primeiro.'
    exit 1
}
$FlutterExe = $fl.Exe
if (-not $fl.OnPath) { $env:Path = "$(Split-Path $FlutterExe -Parent);$env:Path" }

# Banco de dados -----------------------------------------------------------------
Write-Section 'Banco de dados'
$code = Invoke-Helper @('db')
if ($code -eq 2) {
    $stopped = @(Get-Service -Name 'postgresql*' -ErrorAction SilentlyContinue | Where-Object { $_.Status -ne 'Running' })
    foreach ($svc in $stopped) {
        if (Confirm-Action "O serviço $($svc.Name) está parado. Iniciar? (pode exigir administrador)") {
            try { Start-Service -Name $svc.Name -ErrorAction Stop; Write-Ok "Serviço $($svc.Name) iniciado" }
            catch { Write-Err "Não foi possível iniciar $($svc.Name) (abra services.msc como administrador)." }
        }
    }
    if ($stopped.Count -gt 0) { $code = Invoke-Helper @('db') }
}
if ($code -ne 0) {
    Write-Err 'O banco de dados não está acessível. Rode setup.bat para configurá-lo.'
    exit 1
}

$mig = Invoke-Capture $VenvPython @($ManagePy, 'migrate', '--check') $Backend
if ($mig.Code -eq 0) {
    Write-Ok 'Migrations em dia'
} else {
    Write-Warn 'Há migrations pendentes (por exemplo, depois de atualizar o código).'
    if (Confirm-Action 'Aplicar as migrations agora?') {
        if ((Invoke-Visible $VenvPython @($ManagePy, 'migrate', '--noinput') $Backend) -eq 0) {
            Write-Ok 'Migrations aplicadas'
        } else {
            Write-Err 'Falha ao aplicar as migrations.'
            exit 1
        }
    }
}

# API ------------------------------------------------------------------------------
Write-Section 'API (Django)'
if ((Invoke-Helper @('health', '--url', $HealthUrl, '--timeout', '2') -Capture).Code -eq 0) {
    Write-Ok "API já está rodando em http://127.0.0.1:$ApiPort (reaproveitada)"
} else {
    $busy = $false
    try {
        $tcp = New-Object System.Net.Sockets.TcpClient
        $tcp.Connect('127.0.0.1', $ApiPort)
        $busy = $tcp.Connected
        $tcp.Close()
    } catch { }
    if ($busy) {
        Write-Err "A porta $ApiPort está ocupada por outro programa que não é a API do CareSync."
        exit 1
    }
    Write-Info 'Abrindo a API numa janela própria ("CareSync - API")...'
    $cmdLine = "/k title CareSync - API && `"$VenvPython`" `"$ManagePy`" runserver $ApiPort"
    Start-Process -FilePath 'cmd.exe' -ArgumentList $cmdLine -WorkingDirectory $Backend | Out-Null
    if ((Invoke-Helper @('health', '--url', $HealthUrl, '--timeout', '60') -Capture).Code -eq 0) {
        Write-Ok "API rodando em http://127.0.0.1:$ApiPort (admin: http://localhost:$ApiPort/admin/)"
    } else {
        Write-Err 'A API não respondeu em 60 s. Veja os erros na janela "CareSync - API".'
        exit 1
    }
}

# Emulador / aparelho ---------------------------------------------------------------
Write-Section 'Emulador / aparelho Android'
$sdk = Find-AndroidSdk
$adb = $null
if ($sdk -and (Test-Path (Join-Path $sdk 'platform-tools\adb.exe'))) { $adb = Join-Path $sdk 'platform-tools\adb.exe' }

$devices = @(Get-AndroidDevices $FlutterExe)
if ($devices.Count -eq 0) {
    $avds = @()
    if ($sdk) { $avds = @(Get-Avds $sdk) }
    if ($avds.Count -eq 0) {
        Write-Err 'Nenhum emulador em execução e nenhum emulador (AVD) criado.'
        Write-Info 'Crie um no Android Studio (Device Manager) ou conecte um celular com depuração USB.'
        exit 1
    }
    $avd = $avds[0]
    if ($avds.Count -gt 1) {
        Write-Info 'Emuladores disponíveis:'
        for ($i = 0; $i -lt $avds.Count; $i++) { Write-Info "  $($i + 1). $($avds[$i])" }
        $choice = Read-Host "Qual abrir? [1-$($avds.Count), Enter = 1]"
        $n = 0
        if ([int]::TryParse("$choice", [ref]$n) -and $n -ge 1 -and $n -le $avds.Count) { $avd = $avds[$n - 1] }
    }
    if (-not (Confirm-Action "Nenhum Android em execução. Abrir o emulador '$avd'?")) {
        Write-Info 'Abra um emulador e rode o start.bat de novo.'
        exit 1
    }
    # Processo independente (janela de log minimizada), sem ligar a saída do
    # emulador a este script: ele continua aberto depois que o script termina.
    Start-Process -FilePath (Join-Path $sdk 'emulator\emulator.exe') -ArgumentList @('-avd', $avd) -WindowStyle Minimized | Out-Null
    Write-Info 'Aguardando o emulador iniciar (pode levar alguns minutos na primeira vez)...'
    $deadline = (Get-Date).AddMinutes(4)
    while ($devices.Count -eq 0 -and (Get-Date) -lt $deadline) {
        Start-Sleep -Seconds 3
        $devices = @(Get-AndroidDevices $FlutterExe)
    }
    if ($devices.Count -eq 0) {
        Write-Err 'O emulador não ficou disponível a tempo.'
        Write-Info 'Se ele não abre, verifique a virtualização (VT-x/AMD-V) na BIOS e a "Plataforma do'
        Write-Info 'Hipervisor do Windows"; depois rode o start.bat de novo.'
        exit 1
    }
}

$device = $devices[0]
if ($devices.Count -gt 1) {
    Write-Info 'Aparelhos disponíveis:'
    for ($i = 0; $i -lt $devices.Count; $i++) { Write-Info "  $($i + 1). $($devices[$i].name) ($($devices[$i].id))" }
    $choice = Read-Host "Em qual rodar? [1-$($devices.Count), Enter = 1]"
    $n = 0
    if ([int]::TryParse("$choice", [ref]$n) -and $n -ge 1 -and $n -le $devices.Count) { $device = $devices[$n - 1] }
}

if ($adb) {
    # Espera o Android terminar de iniciar (emulador recém-aberto).
    $deadline = (Get-Date).AddMinutes(3)
    while ((Get-Date) -lt $deadline) {
        $boot = Invoke-Capture $adb @('-s', $device.id, 'shell', 'getprop', 'sys.boot_completed')
        if ($boot.Output -match '^1') { break }
        Start-Sleep -Seconds 3
    }
}
Write-Ok "Android: $($device.name) ($($device.id))"

$runArgs = @('run', '-d', $device.id)
if ($device.emulator -eq $false) {
    # Celular físico: 10.0.2.2 só existe no emulador. Com "adb reverse", a porta
    # 8000 do celular aponta para a do computador; o app recebe a URL pelo
    # --dart-define já previsto em mobile/lib/core/api/api_config.dart.
    if ($adb -and (Invoke-Capture $adb @('-s', $device.id, 'reverse', "tcp:$ApiPort", "tcp:$ApiPort")).Code -eq 0) {
        $runArgs += "--dart-define=API_BASE_URL=http://127.0.0.1:$ApiPort/api/v1/"
        Write-Ok "Aparelho físico: porta $ApiPort redirecionada para o computador (adb reverse)"
    } else {
        Write-Warn 'Aparelho físico sem "adb reverse": o app pode não alcançar a API.'
    }
}

# App ------------------------------------------------------------------------------
Write-Section 'App (Flutter)'
if (-not (Test-Path (Join-Path $Mobile '.dart_tool\package_config.json'))) {
    Write-Info 'Dependências do app ausentes; executando flutter pub get --enforce-lockfile...'
    if ((Invoke-Visible $FlutterExe @('pub', 'get', '--enforce-lockfile') $Mobile) -ne 0) {
        Write-Err 'Falha no "flutter pub get". Rode setup.bat.'
        exit 1
    }
}
Write-Info 'Compilando e instalando o app (a primeira compilação demora alguns minutos).'
Write-Info 'Teclas: r = hot reload, R = hot restart, q = encerrar o app.'
Write-Host ''
$code = Invoke-Visible $FlutterExe $runArgs $Mobile
Write-Host ''
Write-Info 'O app foi encerrado. A API continua na janela "CareSync - API" (feche-a para parar).'
exit $code
