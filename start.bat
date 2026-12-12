@echo off
rem CareSync - inicia a API (Django) e o app (Flutter) no emulador Android.
rem Rode setup.bat antes, uma vez. A logica fica em scripts\windows\start.ps1.
setlocal
title CareSync
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\windows\start.ps1" %*
set "CARESYNC_RC=%ERRORLEVEL%"
rem Com duplo clique, mantem a janela aberta para leitura do resultado.
echo %CMDCMDLINE% | findstr /i /c:"%~nx0" >nul && pause
exit /b %CARESYNC_RC%
