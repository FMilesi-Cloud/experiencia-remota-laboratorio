@echo off
rem Revisa la instalacion del laboratorio remoto y dice que falta. Solo mira: no cambia nada.
rem Pide administrador para poder revisar todo (los .env de la MiniPC son solo para administradores).
chcp 65001 >nul
title Laboratorio remoto - diagnostico
net session >nul 2>&1
if %errorlevel% equ 0 goto correr
powershell -NoProfile -Command "try { Start-Process -FilePath '%~f0' -Verb RunAs -ErrorAction Stop; exit 0 } catch { exit 1 }"
if %errorlevel% equ 0 exit /b
echo Sin permiso de administrador: algunas pruebas se van a saltear.
:correr
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0inicio-rapido\diagnostico.ps1"
echo.
pause
