@echo off
rem CareSync - instala/configura o ambiente de desenvolvimento no Windows.
rem Pode ser executado com duplo clique ou pelo terminal, quantas vezes quiser.
rem A logica fica em scripts\windows\setup.ps1 (PowerShell, ja incluso no Windows).
setlocal
title CareSync - Setup
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\windows\setup.ps1" %*
set "CARESYNC_RC=%ERRORLEVEL%"
rem Com duplo clique, mantem a janela aberta para leitura do resultado.
echo %CMDCMDLINE% | findstr /i /c:"%~nx0" >nul && pause
exit /b %CARESYNC_RC%
