@echo off
rem Double-click to run Phase A unattended.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0run-phase-a.ps1"
pause
