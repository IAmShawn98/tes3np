@echo off
setlocal
cd /d "%~dp0"

rem Both PowerShell 7 and Windows PowerShell 5.1 may invoke this batch file.
rem cmd.exe otherwise forwards PS7 module paths to Windows PowerShell, which
rem can prevent its own modules from loading. setlocal confines this reset.
set "BUILD_STAGE=Initializing Windows PowerShell 5.1"
set "BUILD_POWERSHELL=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%BUILD_POWERSHELL%" (
    echo Windows PowerShell 5.1 was not found.
    goto :failed
)
set "PSModulePath="
if /i "%~1"=="/check-shell" goto :check_shell

echo ========================================
echo          Building tes3np...
echo ========================================
echo.

set "BUILD_STAGE=Compiling and validating distribution ZIP"
"%BUILD_POWERSHELL%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\build-windows.ps1"
if errorlevel 1 goto :failed
echo BUILD CHECKPOINT ^| Verified distribution ZIP ready.

set "BUILD_STAGE=Installing packaged launcher and dependencies transactionally"
"%BUILD_POWERSHELL%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\install-local-build.ps1"
if errorlevel 1 goto :failed

echo.
echo ========================================
echo             BUILD COMPLETE
echo ========================================
echo.
echo tes3np.exe and its bundled TES3MP client are ready in this folder.
echo.
if /i not "%~1"=="/noninteractive" pause
exit /b 0

:check_shell
rem Diagnostic only: exercise the exact initialized child without building.
set "TES3NP_BUILD_ENTRY=%~f0"
"%BUILD_POWERSHELL%" -NoProfile -Command "$ErrorActionPreference = 'Stop'; if ($PSVersionTable.PSVersion.Major -ne 5 -or $PSVersionTable.PSVersion.Minor -ne 1) { throw 'Windows PowerShell 5.1 required.' }; $null = Get-FileHash -LiteralPath $env:TES3NP_BUILD_ENTRY -Algorithm SHA256; Write-Host 'PASS: Windows PowerShell 5.1 build environment and file hashing.'"
if errorlevel 1 goto :failed
exit /b 0

:failed
echo.
echo ========================================
echo              BUILD FAILED
echo ========================================
echo.
echo Could not complete: %BUILD_STAGE%
echo.
echo If the ZIP integrity check above passed, the new test build remains at:
echo   %~dp0dist\tes3np-windows\tes3np.exe
echo Close running tes3np / Chat Host windows before reinstalling into
echo the source folder. Do not mistake the older root tes3np.exe for
echo the newly compiled candidate.
echo.
echo Read the error above.
echo.
if /i "%~1"=="/check-shell" exit /b 1
if /i not "%~1"=="/noninteractive" pause
exit /b 1
