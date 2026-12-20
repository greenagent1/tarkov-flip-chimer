@echo off
cd /d "%~dp0"
setlocal
title Tarkov Flip Chimer
set "shell=powershell"
where pwsh >nul 2>&1 && set "shell=pwsh"
set "mode=%~1"
if /i "%mode%"=="shortcut" (
    %shell% -NoProfile -ExecutionPolicy Bypass -NoLogo -File "Check-TarkovPrices.ps1" -CreateShortcut
    exit /b
)
if not defined mode set "mode=menu"
if /i "%mode%"=="menu" (
    %shell% -NoProfile -ExecutionPolicy Bypass -NoLogo -File "Check-TarkovPrices.ps1" -ChooseMode
) else (
    %shell% -NoProfile -ExecutionPolicy Bypass -NoLogo -File "Check-TarkovPrices.ps1" -Mode "%mode%"
)
pause
