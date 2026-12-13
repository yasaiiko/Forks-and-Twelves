@echo off
rem Forks and Twelves launcher. Optional argument: map name (default map_m01), e.g.  play.bat map_m02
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
if "%MAP%"=="" set "MAP=map_m01"
start "" "%GODOT%" --path "%~dp0engine" -- --map=%MAP% %2 %3 %4
