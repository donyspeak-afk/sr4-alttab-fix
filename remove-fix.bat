@echo off
setlocal
set "GAMEDIR=%~1"
if "%GAMEDIR%"=="" set "GAMEDIR=%~dp0"
if not exist "%GAMEDIR%\sr_hv.exe" (
  echo [ERROR] sr_hv.exe not found in "%GAMEDIR%".
  echo Put this .bat into the game folder next to sr_hv.exe, or drag-and-drop the game folder onto it.
  pause
  exit /b 1
)
if not exist "%GAMEDIR%\dinput8.dll" (
  echo dinput8.dll is not present in "%GAMEDIR%" - SR4 Alt+Tab + Online Fix is not installed.
  pause
  exit /b 0
)
del /f /q "%GAMEDIR%\dinput8.dll" "%GAMEDIR%\sr4_display_fix.log" "%GAMEDIR%\sr4_display_fix.log.bak" "%GAMEDIR%\sr4_fix.log" "%GAMEDIR%\sr4fix.ini" 2>nul
echo SR4 Alt+Tab + Online Fix removed from "%GAMEDIR%" (dinput8.dll, logs, optional sr4fix.ini).
pause
