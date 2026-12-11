@echo off
setlocal
rem Ignore any inherited process-only policy for the installer subprocesses.
set "PSExecutionPolicyPreference="
set "REPO_INSTALL_SCRIPT=%~dp0repo.ps1"

rem Configure persistent policy for Windows PowerShell and PowerShell 7 if present.
call :configure powershell.exe
if errorlevel 1 goto failed
where pwsh.exe >nul 2>&1
if not errorlevel 1 (
    call :configure pwsh.exe
    if errorlevel 1 goto failed
)

rem The policy now allows local scripts. Unblock only the supplied installer.
powershell.exe -NoProfile -NonInteractive -Command "$ErrorActionPreference = 'Stop'; Unblock-File -LiteralPath $env:REPO_INSTALL_SCRIPT; & $env:REPO_INSTALL_SCRIPT -Install"
if errorlevel 1 goto failed
exit /b 0

:configure
%~1 -NoProfile -NonInteractive -Command "$ErrorActionPreference = 'Stop'; $group = Get-ExecutionPolicy -Scope MachinePolicy; if ($group -eq 'Undefined') { $group = Get-ExecutionPolicy -Scope UserPolicy }; if ($group -in @('Restricted','AllSigned')) { throw 'Organization policy blocks unsigned local scripts. Contact IT.' }; if ($group -eq 'Undefined') { Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned -Force }; if ((Get-ExecutionPolicy) -notin @('RemoteSigned','Unrestricted','Bypass')) { throw 'Effective execution policy does not allow local scripts.' }"
exit /b %ERRORLEVEL%

:failed
set "result=%ERRORLEVEL%"
if "%result%"=="0" set "result=1"
echo Installation failed. Run install.bat from an existing terminal to see the error.
exit /b %result%
