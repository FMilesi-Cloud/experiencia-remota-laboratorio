@echo off
rem Apaga el laboratorio remoto en esta PC.
chcp 65001 >nul
title Laboratorio remoto - detener
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0inicio-rapido\detener.ps1"
echo.
pause
