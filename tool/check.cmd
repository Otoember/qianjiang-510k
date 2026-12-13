@echo off
setlocal
cd /d "%~dp0.."
set "FLUTTER_SUPPRESS_ANALYTICS=true"
if exist ".tools\flutter\bin\flutter.bat" (
  set "PATH=%CD%\.tools\flutter\bin;%PATH%"
  set "PUB_CACHE=%CD%\.tools\pub-cache"
)
call flutter --no-version-check pub get %*
if errorlevel 1 exit /b 1
call dart format --output=none --set-exit-if-changed lib test
if errorlevel 1 exit /b 1
call flutter --no-version-check analyze --no-pub
if errorlevel 1 exit /b 1
call flutter --no-version-check test --no-pub --reporter expanded
if errorlevel 1 exit /b 1
endlocal
