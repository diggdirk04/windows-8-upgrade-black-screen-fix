@echo off
rem LsaFix.cmd - run in Windows 7 before upgrading to Windows 8.
rem Put LsaFix.cmd and LsaFix.ps1 in C:\LsaFix, right-click LsaFix.cmd, Run as administrator.
setlocal
set DIR=C:\LsaFix
set PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe

net session >nul 2>&1
if errorlevel 1 (
    echo Right-click LsaFix.cmd and choose "Run as administrator".
    goto :end
)
if not exist "%DIR%\LsaFix.ps1" (
    echo Copy LsaFix.ps1 into %DIR% first.
    goto :end
)

call :runtask Check
if errorlevel 1 goto :end
findstr /c:"RESULT: NEEDS FIX" "%DIR%\log.txt" >nul
if errorlevel 1 goto :end

echo.
echo Take a VirtualBox snapshot before applying the fix.
choice /c YN /m "Apply the fix now"
if errorlevel 2 goto :end
call :runtask Apply
goto :end

:runtask
del "%DIR%\log.txt" "%DIR%\done.txt" >nul 2>&1
schtasks /create /tn LsaFix /sc once /st 23:59 /ru SYSTEM /tr "%PS% -NoProfile -ExecutionPolicy Bypass -File %DIR%\LsaFix.ps1 -Mode %1" /f >nul
if errorlevel 1 (
    echo Could not create the scheduled task.
    exit /b 1
)
schtasks /run /tn LsaFix >nul
set /a n=0
:wait
if exist "%DIR%\done.txt" goto :ran
set /a n+=1
if %n% geq 90 (
    echo Timed out waiting for the task to finish.
    schtasks /delete /tn LsaFix /f >nul
    exit /b 1
)
ping -n 2 127.0.0.1 >nul
goto :wait
:ran
schtasks /delete /tn LsaFix /f >nul
echo.
echo ---- %1 ----
type "%DIR%\log.txt"
findstr /b /c:"ERROR" "%DIR%\log.txt" >nul
if not errorlevel 1 exit /b 1
exit /b 0

:end
echo.
pause
