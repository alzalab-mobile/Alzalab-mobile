@echo off
cd /d "%~dp0"

echo ==== Reading version from pubspec.yaml ====
for /f "tokens=2 delims= " %%a in ('findstr /b "version:" pubspec.yaml') do set "FULLVER=%%a"
for /f "tokens=1,2 delims=+" %%a in ("%FULLVER%") do (
  set "VER=%%a"
  set "BLD=%%b"
)
echo Version: %VER%   Build: %BLD%
echo.

echo ==== Building release APK (takes a few minutes) ====
call flutter build apk --release --split-per-abi
if errorlevel 1 goto failed

if not exist releases mkdir releases
copy /y "build\app\outputs\flutter-apk\app-arm64-v8a-release.apk" "releases\alzalab-%VER%.apk" >nul
copy /y "build\app\outputs\flutter-apk\app-armeabi-v7a-release.apk" "releases\alzalab-%VER%-v7a.apk" >nul

set "SQLFILE=releases\sql-%VER%.txt"
> "%SQLFILE%" echo insert into public.app_releases (build, version, apk_url, notes, force_update)
>> "%SQLFILE%" echo values (%BLD%, '%VER%',
>> "%SQLFILE%" echo   'https://eoxucwoohwwkiqvtgqqq.supabase.co/storage/v1/object/public/apk/alzalab-%VER%.apk',
>> "%SQLFILE%" echo   'WRITE WHAT IS NEW HERE',
>> "%SQLFILE%" echo   false);

echo.
echo ==== DONE ====
echo File to upload to Supabase Storage (bucket apk): releases\alzalab-%VER%.apk
echo SQL to run in SQL Editor is saved in: %SQLFILE%
echo   (edit the notes text first)
echo.
start "" "releases"
pause
exit /b 0

:failed
echo.
echo ==== BUILD FAILED - see the red errors above ====
pause
exit /b 1
