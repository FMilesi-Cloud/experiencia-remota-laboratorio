@echo off
rem Busca SuperDrive G2 y WPS, las publica como RemoteApp y hace que la plataforma las muestre
rem (en vez del "Escritorio de prueba"). Pide administrador.
chcp 65001 >nul
title Laboratorio remoto - publicar apps de WEG
net session >nul 2>&1
if %errorlevel% equ 0 goto correr
powershell -NoProfile -Command "try { Start-Process -FilePath '%~f0' -Verb RunAs -ErrorAction Stop; exit 0 } catch { exit 1 }"
if %errorlevel% equ 0 exit /b
echo Hace falta permiso de administrador para publicar las apps.
pause
exit /b
:correr
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0plataforma\windows\buscar-apps-weg.ps1" -Publicar
echo.
pause
