@echo off
rem Copies the sample receipts into the gallery of a running emulator or phone.
setlocal
set "ADB=%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe"
if not exist "%ADB%" if defined ANDROID_HOME set "ADB=%ANDROID_HOME%\platform-tools\adb.exe"
if not exist "%ADB%" set "ADB=adb"
"%ADB%" get-state >nul 2>&1
if errorlevel 1 (
  echo Khong thay may ao, hoac dang co nhieu thiet bi. Hay mo dung MOT may ao trong Android Studio roi chay lai.
  pause
  exit /b 1
)
for /d %%D in ("%~dp0OCR_*") do (
  echo Dang chep %%~nxD ...
  "%ADB%" push "%%~fD" /sdcard/Pictures/ >nul || goto :failed
)
"%ADB%" shell content call --uri content://media --method scan_volume --arg external_primary >nul
echo Xong. Trong app: Them khoan chi - Quet hoa don - Chon anh tu thu vien - Collections - From this device.
pause
exit /b 0
:failed
echo Chep anh that bai. Kiem tra may ao con dung luong va thu lai.
pause
exit /b 1
