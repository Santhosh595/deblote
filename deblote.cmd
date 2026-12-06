@echo off
rem Deblote launcher — double-click this file, or run it from cmd.exe.
rem It fixes the "irm is not a command" problem: cmd has no irm, so we
rem call PowerShell explicitly. The elevated installer then does the rest.
rem Optional flags pass through to install.ps1 (currently none).
powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/Santhosh595/deblote/main/install.ps1 | iex"
pause
