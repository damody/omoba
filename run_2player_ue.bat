@echo off
"%~dp0tools\lua\lua.exe" "%~dp0scripts\run_2player_ue.lua" %*
exit /b %errorlevel%
