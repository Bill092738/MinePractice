@echo off
rem mp, MinePractice's command line (see docs/CLI.md), installed with MinePractice.
rem MINEPRACTICE_CLI_DIR tells mp where it is, so it can offer to put this folder on PATH.
setlocal
set "MINEPRACTICE_CLI_DIR=%~dp0"
"%~dp0..\backend\ruby\bin\ruby.exe" "%~dp0..\backend\bin\mp" %*
exit /b %ERRORLEVEL%
