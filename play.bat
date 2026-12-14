@echo off
rem Forks and Twelves launcher. No argument: main menu. Optional argument: a map to jump into, e.g.  play.bat map_m02
rem Options alone go to the menu too: play.bat --trailer  (no control hints on screen, for recording videos)
rem Needs: gamedata\levels (python tools\unpack.py + tools\export_level.py) and Godot 4.8.
setlocal
set "GODOT=%GODOT_EXE%"
if "%GODOT%"=="" set "GODOT=C:\dev\godot\Godot_v4.8-stable_win64.exe"
if not exist "%GODOT%" (
  echo Godot 4.8 not found. Set GODOT_EXE to your Godot executable.
  pause
  exit /b 1
)
set "MAP=%~1"
if "%MAP%"=="" (
  start "" "%GODOT%" --path "%~dp0engine"
) else if "%MAP:~0,1%"=="-" (
  rem Options only (e.g. play.bat --trailer): main menu with those options.
  start "" "%GODOT%" --path "%~dp0engine" -- %*
) else (
  start "" "%GODOT%" --path "%~dp0engine" -- --map=%MAP% %2 %3 %4
)
