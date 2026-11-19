@echo off
rem Pone a andar el laboratorio remoto en esta PC (motor simulado). Doble clic y seguir las instrucciones.
chcp 65001 >nul
title Laboratorio remoto - iniciar
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0inicio-rapido\iniciar.ps1" %*
echo.
pause
