@echo off
chcp 65001 >nul
title 360zip 连续看图 - 状态
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install.ps1" -Status
echo.
pause