@echo off
rem Actualiza el laboratorio remoto a la ultima version publicada en GitHub (rama main).
rem No toca la configuracion (.env), los usuarios ni los archivos de los alumnos.
chcp 65001 >nul
title Laboratorio remoto - actualizar
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0inicio-rapido\actualizar.ps1" %*
echo.
pause
