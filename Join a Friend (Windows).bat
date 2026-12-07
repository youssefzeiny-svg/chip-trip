@echo off
rem Double-click to join a Chip Trip game hosted on another computer on the same Wi-Fi.
rem The host double-clicks "Chip Trip - Play" on their Mac and tells you their address.
cd /d "%~dp0"
set "GODOT="
for %%d in ("%USERPROFILE%\Downloads" "%USERPROFILE%\Desktop" "%ProgramFiles%" "%LOCALAPPDATA%") do (
  if not defined GODOT for /r %%d %%f in (Godot_v4*.exe) do if not defined GODOT set "GODOT=%%f"
)
if not defined GODOT (
  echo Could not find Godot. Unzip Godot into your Downloads or Desktop folder and try again.
  pause
  exit /b 1
)
if not exist ".godot\imported" (
  echo First time only: preparing the game. This takes a minute or two ...
  "%GODOT%" --headless --path "%CD%" --editor --quit >nul 2>&1
)
echo.
set /p ADDR=Type the host's address (for example 192.168.1.160) and press Enter: 
if "%ADDR%"=="" (
  echo No address typed.
  pause
  exit /b 1
)
echo Opening Chip Trip, connecting to %ADDR% ...
start "" "%GODOT%" --path "%CD%" -- --online --address=%ADDR%
