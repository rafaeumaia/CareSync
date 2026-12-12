# Instalador/configurador do CareSync para Windows. Chamado pelo setup.bat.
#
# - Verifica os pré-requisitos e mostra [OK] / [AVISO] / [ERRO].
# - Pode instalar o que faltar pelo WinGet, sempre na versão usada pelo projeto
#   e só depois de perguntar. Nunca atualiza, substitui ou remove o que já existe.
# - Prepara o backend (venv, dependências, .env, banco, migrations) e o app
#   Flutter (flutter pub get, sem mudar versões).
# Pode ser executado de novo quantas vezes quiser: o que já está pronto é mantido.

. (Join-Path $PSScriptRoot 'common.ps1')

$HasWinget = $false
$Python = $null
$FlutterExe = $null
$AndroidSdk = $null
$BackendReady = $false

function Write-WingetMissing {
    Write-Info 'O WinGet (Gerenciador de Pacotes do Windows) não está disponível; instale manualmente.'
}

Write-Host ''
Write-Host 'CareSync - configuração do ambiente de desenvolvimento (Windows)' -ForegroundColor Cyan
Write-Host "Pasta do projeto: $Root"

# 1. Windows e WinGet ----------------------------------------------------------
Write-Section 'Sistema'
$os = [Environment]::OSVersion
if ($os.Platform -ne 'Win32NT') {
    Write-Err 'Este script é só para Windows.'
    exit 1
}
$caption = (Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue).Caption
if (-not $caption) { $caption = "Windows $($os.Version)" }
if ([Environment]::Is64BitOperatingSystem) {
    Write-Ok "$caption (64 bits)"
} else {
    Write-Err "$caption de 32 bits: o Flutter e o emulador Android exigem Windows 64 bits."
}

$HasWinget = Test-Winget
if ($HasWinget) {
    $wv = Invoke-Capture 'winget.exe' @('--version')
    Write-Ok "WinGet $($wv.Output)"
} else {
    Write-Warn 'WinGet não encontrado: o que faltar terá de ser instalado manualmente.'
    Write-Info 'Ele vem com o "Instalador de Aplicativo" da Microsoft Store (Windows 10/11).'
}

$drive = Get-PSDrive -Name ($Root.Substring(0, 1)) -ErrorAction SilentlyContinue
if ($drive -and $drive.Free -lt 10GB) {
    Write-Warn ("Pouco espaço livre em {0}: ({1:N1} GB). Flutter + Android SDK + emulador ocupam ~10 GB." -f $drive.Name, ($drive.Free / 1GB))
}

# 2. Git -------------------------------------------------------------------------
Write-Section 'Git'
$git = Get-Command git.exe -ErrorAction SilentlyContinue
if ($git) {
    Write-Ok ((Invoke-Capture 'git.exe' @('--version')).Output)
} else {
    Write-Warn 'Git não encontrado. O Flutter precisa do Git para funcionar.'
    if ($HasWinget -and (Confirm-Action 'Instalar o Git pelo WinGet (versão estável atual; a versão do Git não afeta o CareSync)?')) {
        if (Install-WingetPackage 'Git.Git') {
            if (Get-Command git.exe -ErrorAction SilentlyContinue) { Write-Ok 'Git instalado.' }
            else { Write-Warn 'Git instalado, mas só aparece num terminal novo. Feche e rode o setup.bat de novo.' }
        } else {
            Write-Err 'Falha ao instalar o Git.'
        }
    } else {
        Write-Info 'Instale o Git: https://git-scm.com/download/win'
    }
}

# 3. Python ----------------------------------------------------------------------
Write-Section 'Python'
$Python = Find-Python
$needInstall = $false
if (-not $Python) {
    Write-Err 'Python não encontrado.'
    $needInstall = $true
} elseif ($Python.Version -eq $Req.PythonExact) {
    Write-Ok "Python $($Python.Version) ($($Python.Exe))"
} elseif ($Python.Version -like "$($Req.PythonSeries).*") {
    Write-Ok "Python $($Python.Version) ($($Python.Exe))"
    Write-Info "O projeto usa $($Req.PythonExact); outra versão $($Req.PythonSeries).x é compatível."
} elseif ($Python.V -ge (ConvertTo-Version $Req.PythonMin)) {
    Write-Warn "Python $($Python.Version) encontrado; o CareSync usa Python $($Req.PythonExact) (série $($Req.PythonSeries))."
    $needInstall = $true
} else {
    Write-Err "Python $($Python.Version) é antigo demais (mínimo $($Req.PythonMin); o projeto usa $($Req.PythonExact))."
    $needInstall = $true
}

if ($needInstall) {
    if ($HasWinget) {
        Write-Info "Pode-se instalar o Python $($Req.PythonExact) pelo WinGet, ao lado de outras versões (nada é removido)."
        if (Confirm-Action "Instalar o Python $($Req.PythonExact)?") {
            if (Install-WingetPackage $Req.PythonWingetId $Req.PythonExact) {
                $Python = Find-Python
                if ($Python) { Write-Ok "Python $($Python.Version) ($($Python.Exe))" }
            } else {
                Write-Err "Falha ao instalar o Python $($Req.PythonExact) pelo WinGet."
            }
        }
    } else {
        Write-WingetMissing
    }
    if (-not $Python -or (ConvertTo-Version $Python.Version) -lt (ConvertTo-Version $Req.PythonMin)) {
        Write-Info "Instale o Python $($Req.PythonExact) (64 bits): https://www.python.org/downloads/release/python-3147/"
        Write-Info 'Depois rode o setup.bat de novo.'
        $Python = $null
    } elseif ($Python.Version -notlike "$($Req.PythonSeries).*") {
        Write-Warn "Continuando com Python $($Python.Version) (não testado com o CareSync)."
    }
}

# 4. PostgreSQL ------------------------------------------------------------------
Write-Section 'PostgreSQL'
$psql = Find-Psql
if (-not $psql) {
    Write-Err 'PostgreSQL (psql) não encontrado.'
    if ($HasWinget) {
        Write-Info "O CareSync usa PostgreSQL $($Req.PostgresExact). O instalador oficial vai abrir em modo"
        Write-Info 'interativo: defina e GUARDE a senha do superusuário "postgres" e mantenha a porta 5432.'
        if (Confirm-Action "Instalar o PostgreSQL $($Req.PostgresExact) ($($Req.PostgresWingetVersion)) pelo WinGet?") {
            if (Install-WingetPackage $Req.PostgresWingetId $Req.PostgresWingetVersion -Interactive) {
                $psql = Find-Psql
            } else {
                Write-Err 'A instalação do PostgreSQL não foi concluída.'
            }
        }
    } else {
        Write-WingetMissing
    }
    if (-not $psql) {
        Write-Info "Instale o PostgreSQL $($Req.PostgresMajor): https://www.postgresql.org/download/windows/"
        Write-Info 'Alternativa com Docker: "docker compose up -d db" dentro de backend\ (mesmas credenciais do .env.example).'
    }
}
if ($psql) {
    $pv = Invoke-Capture $psql.Exe @('--version')
    $pgVersion = ConvertTo-Version $pv.Output
    $where = ''
    if (-not $psql.OnPath) { $where = " (fora do PATH: $($psql.Exe))" }
    if ($pgVersion -and $pgVersion.Major -eq $Req.PostgresMajor) {
        Write-Ok "psql $($pgVersion.Major).$($pgVersion.Minor)$where"
    } else {
        Write-Warn "$($pv.Output)$where; o CareSync usa PostgreSQL $($Req.PostgresExact). Mantido como está."
    }
}

$services = @(Get-Service -Name 'postgresql*' -ErrorAction SilentlyContinue)
if ($services.Count -eq 0) {
    if ($psql) { Write-Warn 'Nenhum serviço "postgresql*" do Windows encontrado (ok se o banco roda em Docker ou em outro lugar).' }
} else {
    foreach ($svc in $services) {
        if ($svc.Status -eq 'Running') {
            Write-Ok "Serviço $($svc.Name) em execução"
        } else {
            Write-Warn "Serviço $($svc.Name) está parado ($($svc.Status))."
            if (Confirm-Action "Iniciar o serviço $($svc.Name)? (pode exigir administrador)") {
                try {
                    Start-Service -Name $svc.Name -ErrorAction Stop
                    Write-Ok "Serviço $($svc.Name) iniciado"
                } catch {
                    Write-Err "Não foi possível iniciar $($svc.Name). Abra services.msc como administrador e inicie-o."
                }
            }
        }
    }
}

# 5. Flutter ---------------------------------------------------------------------
function Install-FlutterSdk {
    $target = Join-Path $Req.FlutterInstallParent 'flutter'
    if (Test-Path $target) {
        Write-Err "A pasta $target já existe, mas não tem um Flutter utilizável. Nada foi alterado."
        return $null
    }
    $zip = Join-Path $env:TEMP "flutter_windows_$($Req.Flutter)-stable.zip"
    $hashOk = $false
    if (Test-Path $zip) {
        $hashOk = ((Get-FileHash $zip -Algorithm SHA256).Hash -ieq $Req.FlutterZipSha256)
        if (-not $hashOk) { Remove-Item $zip -Force }
    }
    if (-not $hashOk) {
        Write-Info "Baixando $($Req.FlutterZipUrl)"
        if (Get-Command curl.exe -ErrorAction SilentlyContinue) {
            $code = Invoke-Visible 'curl.exe' @('-L', '--fail', '--retry', '3', '-o', $zip, $Req.FlutterZipUrl)
        } else {
            try { Invoke-WebRequest -Uri $Req.FlutterZipUrl -OutFile $zip -UseBasicParsing; $code = 0 } catch { $code = 1 }
        }
        if ($code -ne 0 -or -not (Test-Path $zip)) {
            Write-Err 'Falha no download do Flutter.'
            return $null
        }
        if ((Get-FileHash $zip -Algorithm SHA256).Hash -ine $Req.FlutterZipSha256) {
            Remove-Item $zip -Force
            Write-Err 'O arquivo baixado não confere com o SHA-256 oficial; foi descartado.'
            return $null
        }
    }
    Write-Ok 'Arquivo do Flutter conferido (SHA-256 oficial).'
    Write-Info "Extraindo para $target (alguns minutos)..."
    New-Item -ItemType Directory -Force $Req.FlutterInstallParent | Out-Null
    if (Get-Command tar.exe -ErrorAction SilentlyContinue) {
        $code = Invoke-Visible 'tar.exe' @('-xf', $zip, '-C', $Req.FlutterInstallParent)
    } else {
        try { Expand-Archive -Path $zip -DestinationPath $Req.FlutterInstallParent; $code = 0 } catch { $code = 1 }
    }
    $exe = Join-Path $target 'bin\flutter.bat'
    if ($code -ne 0 -or -not (Test-Path $exe)) {
        Write-Err "Falha ao extrair o Flutter em $target."
        return $null
    }
    Remove-Item $zip -Force -ErrorAction SilentlyContinue
    Write-Ok "Flutter $($Req.Flutter) instalado em $target"
    return $exe
}

Write-Section 'Flutter'
$fl = Find-Flutter
if ($fl) {
    $FlutterExe = $fl.Exe
} else {
    Write-Err 'Flutter não encontrado.'
    Write-Info "O CareSync usa Flutter $($Req.Flutter) (Dart $($Req.Dart)). Não há pacote oficial do Flutter no"
    Write-Info 'WinGet; o script pode baixar o arquivo OFICIAL dessa versão exata (~1,5 GB), conferir'
    Write-Info "o SHA-256 e extrair em $(Join-Path $Req.FlutterInstallParent 'flutter')."
    if (-not (Get-Command git.exe -ErrorAction SilentlyContinue)) {
        Write-Info 'Instale o Git antes (o Flutter depende dele) e rode o setup.bat de novo.'
    } elseif (Confirm-Action "Baixar e instalar o Flutter $($Req.Flutter)?") {
        $FlutterExe = Install-FlutterSdk
    }
    if (-not $FlutterExe) {
        Write-Info "Instalação manual: baixe o Flutter $($Req.Flutter) em"
        Write-Info 'https://docs.flutter.dev/install/archive (Windows, stable), extraia em C:\src\flutter'
        Write-Info 'e adicione C:\src\flutter\bin ao PATH. Não use "flutter upgrade" (mudaria a versão).'
    }
    $fl = $null
    if ($FlutterExe) { $fl = [pscustomobject]@{ Exe = $FlutterExe; OnPath = $false } }
}

if ($fl -and -not $fl.OnPath) {
    $binDir = Split-Path $fl.Exe -Parent
    $env:Path = "$binDir;$env:Path"
    Write-Warn "Flutter em $binDir não está no PATH."
    if (Confirm-Action 'Adicionar essa pasta ao PATH do seu usuário (não altera o PATH do sistema)?') {
        Add-UserPath $binDir
        Write-Ok 'PATH do usuário atualizado (vale para terminais abertos a partir de agora).'
    }
}

if ($FlutterExe) {
    Write-Info 'Lendo a versão do Flutter (na primeira vez ele prepara o Dart SDK; pode demorar)...'
    $fv = Get-FlutterVersion $FlutterExe
    if (-not $fv) {
        Write-Err 'Não foi possível ler a versão do Flutter ("flutter --version" falhou).'
        $FlutterExe = $null
    } elseif ($fv.Flutter -eq $Req.Flutter) {
        Write-Ok "Flutter $($fv.Flutter) / Dart $($fv.Dart)"
    } elseif ((ConvertTo-Version $fv.Dart) -ge (ConvertTo-Version $Req.DartMin)) {
        Write-Warn "Flutter $($fv.Flutter) / Dart $($fv.Dart); o CareSync usa Flutter $($Req.Flutter) / Dart $($Req.Dart)."
        Write-Info 'Continuando sem atualizar nada. Para reproduzir o ambiente exato, use o Flutter'
        Write-Info "$($Req.Flutter) (https://docs.flutter.dev/install/archive). Não execute 'flutter upgrade'."
    } else {
        Write-Err "Flutter $($fv.Flutter) / Dart $($fv.Dart) é antigo demais: o app exige Dart >= $($Req.DartMin) (Flutter $($Req.Flutter))."
        Write-Info "Instale o Flutter $($Req.Flutter) (https://docs.flutter.dev/install/archive). O script não faz upgrade."
        $FlutterExe = $null
    }
}

# 6. Android ---------------------------------------------------------------------
Write-Section 'Android'
$studio = Find-AndroidStudio
$AndroidSdk = Find-AndroidSdk
if ($studio) {
    Write-Ok "Android Studio ($studio)"
} else {
    Write-Warn 'Android Studio não encontrado.'
    Write-Info 'Ele instala o Android SDK e cria o emulador (AVD) na primeira execução.'
    if ($HasWinget -and (Confirm-Action 'Instalar o Android Studio pelo WinGet (instalador interativo)?')) {
        if (Install-WingetPackage 'Google.AndroidStudio' -Interactive) {
            $studio = Find-AndroidStudio
            if ($studio) { Write-Ok "Android Studio instalado ($studio)" }
        } else {
            Write-Err 'A instalação do Android Studio não foi concluída.'
        }
    } elseif (-not $HasWinget) {
        Write-Info 'Baixe em https://developer.android.com/studio'
    }
}

if ($AndroidSdk) {
    Write-Ok "Android SDK ($AndroidSdk)"
} else {
    Write-Err 'Android SDK não encontrado.'
    Write-Info 'Abra o Android Studio e conclua o assistente inicial ("Standard"): ele baixa o SDK,'
    Write-Info 'o emulador e as ferramentas. Depois rode o setup.bat de novo.'
}

$java = Find-Java $studio
if ($java) {
    Write-Ok "Java: $($java.Version) ($($java.Exe))"
} else {
    Write-Warn 'Java (JDK) não encontrado. O Flutter usa o JDK que vem com o Android Studio (pasta jbr).'
}

if ($AndroidSdk) {
    $adb = Join-Path $AndroidSdk 'platform-tools\adb.exe'
    if (Test-Path $adb) {
        $av = Invoke-Capture $adb @('version')
        Write-Ok (($av.Output -split "`n")[0])
    } else {
        Write-Err 'adb não encontrado (Android SDK Platform-Tools).'
        Write-Info 'Android Studio > Settings > Languages & Frameworks > Android SDK > SDK Tools > "Android SDK Platform-Tools".'
    }
    if (-not (Test-Path (Join-Path $AndroidSdk 'cmdline-tools'))) {
        Write-Warn 'Android SDK Command-line Tools ausentes (necessárias para aceitar as licenças).'
        Write-Info 'Android Studio > Settings > Languages & Frameworks > Android SDK > SDK Tools > "Android SDK Command-line Tools".'
    }
    $avds = @(Get-Avds $AndroidSdk)
    if ($avds.Count -gt 0) {
        Write-Ok "Emuladores (AVD): $($avds -join ', ')"
    } else {
        Write-Warn 'Nenhum emulador Android (AVD) criado.'
        Write-Info 'Crie um no Android Studio: More Actions / Device Manager > "+" > um Pixel com imagem'
        Write-Info 'Android recente x86_64. Se o emulador não abrir, ative a virtualização (VT-x/AMD-V) na'
        Write-Info 'BIOS e a "Plataforma do Hipervisor do Windows"; o script não altera essas configurações.'
    }
}

# 7. Backend ---------------------------------------------------------------------
Write-Section 'Backend (Django)'
if (-not $Python) {
    Write-Err 'Backend não configurado: falta o Python.'
} else {
    $venvOk = $true
    if (Test-Path $VenvPython) {
        $vp = Get-PythonInfo $VenvPython
        if ($vp) {
            Write-Ok "Ambiente virtual backend\.venv já existe (Python $($vp.Version))"
            if ($vp.Version -notlike "$($Req.PythonSeries).*") {
                Write-Warn "O backend\.venv usa Python $($vp.Version) (projeto: $($Req.PythonExact)). Mantido; para recriar, apague a pasta e rode o setup."
            }
        } else {
            Write-Err 'backend\.venv existe, mas está quebrado (o Python dele não roda). Apague a pasta backend\.venv e rode o setup de novo.'
            $venvOk = $false
        }
    } else {
        Write-Info "Criando backend\.venv com Python $($Python.Version)..."
        $code = Invoke-Visible $Python.Exe @('-m', 'venv', $Venv)
        if ($code -eq 0 -and (Test-Path $VenvPython)) {
            Write-Ok 'Ambiente virtual backend\.venv criado'
        } else {
            Write-Err 'Falha ao criar backend\.venv.'
            $venvOk = $false
        }
    }

    if ($venvOk) {
        # O pip que acompanha o Python do projeto é suficiente; não é atualizado.
        Write-Info 'Instalando dependências (backend\requirements.txt)...'
        $code = Invoke-Visible $VenvPython @('-m', 'pip', 'install', '--disable-pip-version-check', '-q', '-r', 'requirements.txt') $Backend
        if ($code -eq 0) {
            $dj = Invoke-Capture $VenvPython @('-c', 'import django, rest_framework as r; print(django.get_version(), r.VERSION)')
            $parts = $dj.Output -split ' '
            Write-Ok "Dependências instaladas (Django $($parts[0]), DRF $($parts[1]))"
        } else {
            Write-Err 'Falha ao instalar as dependências do backend (veja as mensagens acima).'
            $venvOk = $false
        }
    }

    if ($venvOk) {
        $code = Invoke-Helper @('env')
        if ($code -ne 0) { $Script:Errors.Add('Configuração do backend\.env') ; $venvOk = $false }
    }

    if ($venvOk) {
        Write-Info 'Verificando o banco configurado em DATABASE_URL (backend\.env)...'
        $code = Invoke-Helper @('db', '--create')
        if ($code -eq 0) {
            Write-Info 'Aplicando migrations...'
            $code = Invoke-Visible $VenvPython @($ManagePy, 'migrate', '--noinput') $Backend
            if ($code -eq 0) {
                Write-Ok 'Banco de dados atualizado (migrations aplicadas)'
                $BackendReady = $true
            } else {
                Write-Err 'Falha ao aplicar as migrations.'
            }
        } else {
            $Script:Errors.Add('Banco de dados do backend não está acessível (veja as mensagens acima).')
        }
    }

    if ($BackendReady) {
        # Textos legais: o cadastro no app exige Termos de uso vigentes. Em
        # desenvolvimento, publica versões provisórias só para o que faltar
        # (o comando recusa rodar fora de DEBUG e nunca altera textos vigentes).
        $code = Invoke-Visible $VenvPython @($ManagePy, 'seed_dev_legal') $Backend
        if ($code -eq 0) {
            Write-Ok 'Termos de Uso e Política de Privacidade preparados'
        } else {
            Write-Err 'Falha ao preparar os Termos de Uso e a Política de Privacidade (veja acima).'
        }

        $st = Invoke-Helper @('status') -Capture
        if ($st.Output -match 'SUPERUSER=1') {
            Write-Ok 'Já existe um administrador (superusuário) do Django'
        } else {
            Write-Info 'Opcional: um administrador dá acesso ao painel http://localhost:8000/admin/'
            Write-Info '(não é necessário para usar o app).'
            if (Confirm-Action 'Criar um administrador do Django agora?') {
                Invoke-Visible $VenvPython @($ManagePy, 'createsuperuser') $Backend | Out-Null
            }
        }
    }
}

# 8. App Flutter -----------------------------------------------------------------
Write-Section 'App (Flutter)'
if (-not $FlutterExe) {
    Write-Err 'App não configurado: falta o Flutter.'
} else {
    # --enforce-lockfile: usa exatamente as versões do pubspec.lock e falha em
    # vez de alterá-lo (nada de pub upgrade).
    Write-Info 'flutter pub get --enforce-lockfile (mobile\)...'
    $code = Invoke-Visible $FlutterExe @('pub', 'get', '--enforce-lockfile') $Mobile
    if ($code -eq 0) {
        Write-Ok 'Dependências do app instaladas (versões do pubspec.lock)'
    } else {
        Write-Err 'Falha no "flutter pub get" (veja as mensagens acima).'
    }

    Write-Section 'Flutter Doctor'
    $doctor = Invoke-Capture $FlutterExe @('doctor')
    Write-Host $doctor.Output
    Write-Info 'Para o CareSync importam Flutter e "Android toolchain"; os itens de Visual Studio,'
    Write-Info 'Chrome ou Xcode (apps desktop/web/iOS) podem ser ignorados.'
    if ($doctor.Output -match 'Android licenses not accepted|Android license status unknown') {
        Write-Warn 'Há licenças do Android SDK não aceitas (o build pode falhar ao baixar componentes).'
        if (Confirm-Action 'Revisar e aceitar as licenças agora (responda "y" a cada uma)?') {
            Invoke-Visible $FlutterExe @('doctor', '--android-licenses') | Out-Null
        }
    }

    Write-Section 'Aparelhos'
    $devices = @(Get-AndroidDevices $FlutterExe)
    if ($devices.Count -gt 0) {
        foreach ($d in $devices) { Write-Ok "Android disponível: $($d.name) ($($d.id))" }
    } else {
        Write-Info 'Nenhum emulador/aparelho Android em execução agora (o start.bat pode abrir um emulador).'
    }
    if ($AndroidSdk -and (Test-Path (Join-Path $AndroidSdk 'platform-tools\adb.exe'))) {
        $ad = Invoke-Capture (Join-Path $AndroidSdk 'platform-tools\adb.exe') @('devices')
        Write-Info ($ad.Output -replace "`n", "`n       ")
    }
}

$next = @()
if ($Script:Errors.Count -gt 0) {
    $next += 'Corrija os itens [ERRO] acima e rode o setup.bat de novo (o que já está pronto é mantido).'
} else {
    $next += 'Abra um emulador Android (Android Studio > Device Manager) ou deixe o start.bat abri-lo.'
    $next += 'Execute start.bat para iniciar a API e o app.'
}
Write-Summary $next
if ($Script:Errors.Count -gt 0) { exit 1 }
exit 0
