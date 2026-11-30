@echo off
setlocal
chcp 65001 >nul
title Spotify Signature v1.3.0 - установка
echo.
echo   ==============================================
echo    Spotify Signature v1.3.0 - установка
echo   ==============================================
echo   Расширение будет добавлено в Spicetify,
echo   выполнится spicetify apply (до пары минут).
echo   Дождитесь сообщения "Готово!" в конце.
echo.
rem v1.3.0 FIX: -Interactive уже приходит в %* — дописывать второй раз
rem нельзя (PowerShell падал с "parameter 'Interactive' is specified
rem more than once" ДО запуска скрипта, установка не выполнялась).
rem -Force по-прежнему не дублируется: если пользователь передал его
rem сам, дефолтный FORCEARG очищается.
set "FORCEARG=-Force"
echo %* | find /i "-Force" >nul && set "FORCEARG="
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install.ps1" %FORCEARG% %*
echo.
pause
endlocal
