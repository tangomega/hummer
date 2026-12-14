@echo off
rem since-breakfast-service.cmd - double-click launcher for 02-since-breakfast\since-breakfast-service.ps1.
rem opens its own console window titled "since breakfast service" (100x34), runs since-breakfast-service.ps1,
rem waits for a key, and passes the exit code through. ASCII only.
setlocal

set "VER="
if exist "%~dp0VERSION" set /p VER=<"%~dp0VERSION"

rem a console started with "cmd /c" (double-click, or our own relaunch) is
rem already its own window. from an open terminal, start a new window.
rem quotes are stripped first: a double-click gives cmd.exe /c ""path" ", and
rem quotes left inside the if test below are a syntax error that closes the window.
set "_cl=%cmdcmdline:"=%"
set "_x=%_cl:/c=%"
if "%_x%"=="%_cl%" goto relaunch

if defined VER (title since breakfast service %VER%) else (title since breakfast service)
mode con: cols=100 lines=34 >nul 2>&1

set "PSEXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "C:\Program Files\PowerShell\7\pwsh.exe" set "PSEXE=C:\Program Files\PowerShell\7\pwsh.exe"

"%PSEXE%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0since-breakfast-service.ps1" %*
set "RC=%errorlevel%"

echo.
echo press any key to close
pause >nul
exit /b %RC%

:relaunch
if defined VER (start "since breakfast service %VER%" /wait cmd /d /c ""%~f0" %*") else (start "since breakfast service" /wait cmd /d /c ""%~f0" %*")
exit /b %errorlevel%
