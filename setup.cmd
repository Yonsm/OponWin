@echo off
:: ============================================================
::  OponWin setup.cmd - Universal Windows 10/11 post-install
::    WinO (Optane/UWF)   : common + CompactOS + UWF (2-phase)
::    WinW (VMware VM)    : common + VMware Tools (if bundled)
::    WinS (Standard PC)  : common only
::  Run as Administrator. Args: /y = accept all defaults, /wino = force WinO
:: ============================================================
chcp 65001 >nul
setlocal EnableExtensions EnableDelayedExpansion
set "AUTO="
set "MODE="
for %%a in (%*) do (
  if /i "%%~a"=="/y" set "AUTO=/y"
  if /i "%%~a"=="/wino" set "MODE=WinO"
)
net session >nul 2>&1 || (echo Run as Administrator ^(right-click^) & pause & exit /b 1)

set "SD=%~dp0"
if "%SD:~-1%"=="\" set "SD=%SD:~0,-1%"
if not defined MODE set "MODE=%COMPUTERNAME%"

set "WIN_USER=__USER__"
set "WIN_FULLNAME=__FULLNAME__"
set "WIN_ORG=__ORG__"
set "WIN_PASS=__PASS__"
set "AUTO_LOGON=__AUTO_LOGON__"
set "WIN_KEY=__KEY__"
set "WIN_KMS_HOST=__KMS_HOST__"
if "%WIN_USER%"=="__USER__" set "WIN_USER=admin"
if "%WIN_FULLNAME%"=="__FULLNAME__" set "WIN_FULLNAME=Yonsm"
if "%WIN_ORG%"=="__ORG__" set "WIN_ORG=Yonsm.NET"
if "%WIN_PASS%"=="__PASS__" set "WIN_PASS=12345678"
if "%AUTO_LOGON%"=="__AUTO_LOGON__" set "AUTO_LOGON=1"
if "%WIN_KEY%"=="__KEY__" set "WIN_KEY="
if "%WIN_KMS_HOST%"=="__KMS_HOST__" set "WIN_KMS_HOST="
if exist "%SD%\config.env" (
  for /f "usebackq eol=# tokens=1,* delims==" %%a in ("%SD%\config.env") do (
    set "k=%%a" & set "v=%%~b"
    if /i "!k!"=="WIN_USER" if defined v set "WIN_USER=!v!"
    if /i "!k!"=="WIN_FULLNAME" if defined v set "WIN_FULLNAME=!v!"
    if /i "!k!"=="WIN_ORG" if defined v set "WIN_ORG=!v!"
    if /i "!k!"=="WIN_PASS" if defined v set "WIN_PASS=!v!"
    if /i "!k!"=="AUTO_LOGON" if defined v set "AUTO_LOGON=!v!"
    if /i "!k!"=="WIN_KEY" if defined v set "WIN_KEY=!v!"
    if /i "!k!"=="WIN_KMS_HOST" if defined v set "WIN_KMS_HOST=!v!"
  )
)

for /f "tokens=3" %%b in ('reg query "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion" /v CurrentBuild 2^>nul') do set "BUILD=%%b"
set "IS_WIN11=0"
if defined BUILD if %BUILD% GEQ 22000 set "IS_WIN11=1"
set "NEED_ZH=0"
if "%IS_WIN11%"=="1" (
  for /f "delims=" %%l in ('powershell -NoProfile -Command "(Get-UICulture).Name" 2^>nul') do if /i not "%%l"=="zh-CN" set "NEED_ZH=1"
)

set "SKIP_ASK=0"
if /i "%AUTO%"=="/y" set "SKIP_ASK=1"
echo Machine: %COMPUTERNAME% (Mode: %MODE%, Build: %BUILD%, Win11: %IS_WIN11%)
if "%SKIP_ASK%"=="0" echo Press Enter for default, y/n to choose, or a to accept all remaining defaults.

call :ask OPT_AUTOLOGON "1) AutoLogon + Silent UAC + Disable LockScreen" "Zero login or UAC elevation prompts" "Lower local privilege barrier on shared machines" Y
call :ask OPT_PWR "2) High Performance Power + Disable Hibernate" "Saves RAM-sized hiberfil.sys and prevents sleep interrupts" "Higher power usage on laptops, no hibernate state" Y
call :ask OPT_NOPAGE "3) Disable Pagefile (pagefile.sys)" "Saves disk space and SSD writes" "Low-RAM (under 8GB) systems may OOM under heavy load" Y
call :ask OPT_UI "4) Desktop + Shell UI (blue desktop, icons, setup.reg views, taskbar pins, no animations/Copilot)" "Snappy classic layout with ready-to-use taskbar" "Overwrites personal wallpaper, Explorer views and visual effects" Y
call :ask OPT_SHUANGPIN "5) Microsoft Pinyin Double Pinyin (Shuangpin)" "Faster Chinese typing if you use Shuangpin layout" "Breaks normal Full Pinyin (Quanpin) input until disabled" N
call :ask OPT_RDP "6) Enable Remote Desktop (RDP)" "Direct GUI remote control over LAN/VM" "Opens TCP 3389 listener" Y
call :ask OPT_SSH "7) Enable OpenSSH Server (+ authorized_keys)" "Passwordless terminal and SCP access" "Opens TCP 22 listener" Y
call :ask OPT_TELNET "8) Enable Telnet Client" "Handy for quick port and legacy device debugging" "Installs legacy unencrypted client feature" Y
call :ask OPT_NOFW "9) Disable Windows Firewall (All Profiles)" "Zero inbound blocking for LAN/VM dev and testing" "No host firewall if directly exposed to untrusted/public networks" Y
call :ask OPT_NODEF "10) Disable Windows Defender" "Zero AV CPU/disk spikes and no false positives" "No built-in real-time antivirus protection" Y
call :ask OPT_NOWU "11) Disable Windows Update" "No background downloads or unexpected forced reboots" "No automatic security patches" Y
call :ask OPT_SPACE "12) Reclaim Disk Space (disable ReservedStorage/Restore/WinRE + clean WinSxS)" "Saves ~8-10GB disk space" "No System Restore points or WinRE recovery environment" Y
call :ask OPT_COMPACT "12b) Enable CompactOS System Compression" "Saves ~1.5-2GB extra disk space (useful on 16GB drives)" "Adds setup time and slight CPU decompression overhead" N
call :ask OPT_TELEMETRY "13) Disable Telemetry, Cloud/BG Policies, Extra Services and Unused FODs" "Lower RAM usage and fewer background wakeups" "Removes QuickAssist, HelloFace, MathRecognizer, StepsRecorder" Y
call :ask OPT_SEARCH "13b) Enable Windows Search Index (WSearch, Start Menu search)" "Instant Start Menu search for apps, settings and commands" "Background indexing uses extra RAM and disk writes" N
call :ask OPT_ONEDRIVE "14) Uninstall and Disable OneDrive" "Removes OneDrive sync agent and Explorer clutter" "Built-in OneDrive sync unavailable" Y
call :ask OPT_APPX "15) Remove Consumer AppX Bloat (main benefit on Home/Pro; minimal on LTSC)" "Cleaner Start menu, saves ~1-2GB on Home/Pro" "Removes preinstalled consumer apps (keeps Terminal/Notepad/Store)" Y
set "OPT_ZH=N"
set "OPT_ZH_FEAT=N"
if "%NEED_ZH%"=="1" call :ask OPT_ZH "16) Install zh-CN Language Pack and switch UI/system locale to Chinese" "Full Chinese UI and Microsoft Pinyin IME" "Requires internet (~1-3 min download) and reboot" Y
if /i "%OPT_ZH%"=="Y" call :ask OPT_ZH_FEAT "16b) Also install extra zh-CN Features (Handwriting, Speech, TTS, OCR)" "Enables Chinese handwriting, voice recognition, TTS and OCR" "Adds ~500MB-1GB download and much longer install time" N

echo.
echo Plan: AutoLogon=%OPT_AUTOLOGON% Pwr=%OPT_PWR% NoPage=%OPT_NOPAGE% UI=%OPT_UI% Shuangpin=%OPT_SHUANGPIN% RDP=%OPT_RDP% SSH=%OPT_SSH% Telnet=%OPT_TELNET% NoFW=%OPT_NOFW%
echo       NoDef=%OPT_NODEF% NoWU=%OPT_NOWU% Space=%OPT_SPACE% Compact=%OPT_COMPACT% Telemetry=%OPT_TELEMETRY% Search=%OPT_SEARCH% NoOneDrive=%OPT_ONEDRIVE% NoAppX=%OPT_APPX% zh-CN=%OPT_ZH% zh-Feat=%OPT_ZH_FEAT%

echo.
echo [1/12] Base system (Owner/Org + PS RemoteSigned + LongPaths + TZ + C:\TEMP)
reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion" /v RegisteredOwner /t REG_SZ /d "%WIN_FULLNAME%" /f >nul
reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion" /v RegisteredOrganization /t REG_SZ /d "%WIN_ORG%" /f >nul
reg add "HKLM\SYSTEM\CurrentControlSet\Control\FileSystem" /v LongPathsEnabled /t REG_DWORD /d 1 /f >nul
reg add "HKLM\SOFTWARE\Microsoft\PowerShell\1\ShellIds\Microsoft.PowerShell" /v ExecutionPolicy /t REG_SZ /d "RemoteSigned" /f >nul
tzutil /s "China Standard Time" >nul 2>&1
label C: WIN >nul 2>&1
for %%k in ("HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Environment" "HKCU\Environment") do (
  for %%v in (TEMP TMP) do reg add %%k /v %%v /t REG_EXPAND_SZ /d "C:\TEMP" /f >nul
)
if not exist C:\TEMP mkdir C:\TEMP

echo [2/12] AutoLogon + silent UAC + NoLockScreen (%OPT_AUTOLOGON%)
if /i not "%OPT_AUTOLOGON%"=="Y" goto step3
set "WL=HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon"
if "%AUTO_LOGON%"=="1" (
  reg add "%WL%" /v AutoAdminLogon /t REG_SZ /d "1" /f >nul
  reg add "%WL%" /v DefaultUserName /t REG_SZ /d "%WIN_USER%" /f >nul
  reg add "%WL%" /v DefaultPassword /t REG_SZ /d "%WIN_PASS%" /f >nul
  reg add "%WL%" /v DefaultDomainName /t REG_SZ /d "." /f >nul
) else (
  reg add "%WL%" /v AutoAdminLogon /t REG_SZ /d "0" /f >nul
  reg delete "%WL%" /v DefaultPassword /f >nul 2>&1
)
reg add "%WL%" /v DisableCAD /t REG_DWORD /d 1 /f >nul
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\Personalization" /v NoLockScreen /t REG_DWORD /d 1 /f >nul
reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" /v ConsentPromptBehaviorAdmin /t REG_DWORD /d 0 /f >nul
reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" /v PromptOnSecureDesktop /t REG_DWORD /d 0 /f >nul

:step3
echo [3/12] Power (%OPT_PWR%) + Pagefile off (%OPT_NOPAGE%)
if /i not "%OPT_PWR%"=="Y" goto step3_page
powercfg -h off >nul 2>&1
powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c >nul 2>&1
powercfg /x -monitor-timeout-ac 10 >nul 2>&1
powercfg /x -monitor-timeout-dc 10 >nul 2>&1
powercfg /x -standby-timeout-ac 0 >nul 2>&1
powercfg /x -standby-timeout-dc 0 >nul 2>&1
:step3_page
if /i not "%OPT_NOPAGE%"=="Y" goto done_m1
reg add "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management" /v PagingFiles /t REG_MULTI_SZ /d "" /f >nul
reg add "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management" /v ExistingPageFiles /t REG_MULTI_SZ /d "" /f >nul
del /f /q C:\pagefile.sys D:\pagefile.sys >nul 2>&1


:done_m1
echo.
echo Done. Reboot now.
if /i not "%AUTO%"=="/y" pause
exit /b 0

:ask
set "%~1=%~5"
if "%SKIP_ASK%"=="1" exit /b 0
echo.
echo %~2
echo    + Pro: %~3
echo    - Con: %~4
set "ANS="
if /i "%~5"=="Y" (set /p "ANS=   Apply? [Y/n/a]: ") else (set /p "ANS=   Apply? [y/N/a]: ")
if defined ANS (
  set "ANS=!ANS: =!"
  if /i "!ANS:~0,1!"=="y" set "%~1=Y"
  if /i "!ANS:~0,1!"=="n" set "%~1=N"
  if /i "!ANS:~0,1!"=="a" set "SKIP_ASK=1"
)
exit /b 0
