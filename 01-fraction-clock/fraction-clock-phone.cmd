@echo off
rem fraction-clock-phone.cmd - double-click launcher for the phone page.
rem runs fraction-clock.cmd -Serve: this laptop serves a page your phone opens on the same Wi-Fi.
rem press q in the window to stop serving. ASCII only.
call "%~dp0fraction-clock.cmd" -Serve %*
exit /b %errorlevel%
