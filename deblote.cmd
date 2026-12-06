@echo off
rem Deblote — double-click to install and clean. No typing, no cmd knowledge needed.
rem
rem Why this file exists: most people open cmd.exe and paste
rem   irm https://.../install.ps1 | iex
rem which fails with "irm is not recognized" — irm is PowerShell-only.
rem This .cmd just starts PowerShell correctly for them.
rem
rem What happens: installer downloads, asks once for Administrator (UAC),
rem installs Python if missing, downloads deblote to %USERPROFILE%\deblote,
rem then runs the Quick clean (temp/cache only, restore point first).
title Deblote installer
powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/Santhosh595/deblote/main/install.ps1 | iex"
pause
