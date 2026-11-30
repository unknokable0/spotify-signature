@echo off
setlocal
chcp 65001 >nul
title Spotify Signature v1.3.0 - удаление
echo.
echo   ==============================================
echo    Spotify Signature v1.3.0 - удаление
echo   ==============================================
echo   Расширение будет удалено из Spicetify.
echo   Перед удалением будет показано, что именно
echo   будет удалено, и задан вопрос (Enter = удалить).
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Uninstall.ps1" %*
echo.
pause
endlocal
