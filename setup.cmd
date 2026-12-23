@echo off
:: ============================================================
::  OponWin setup.cmd - Universal Windows 10/11 post-install
::  Auto-detects VM and UI language.
::  Run as Administrator. Args: /y = accept defaults, /zh|/en = force UI language
:: ============================================================
chcp | findstr /c:"65001" >nul || (chcp 65001 >nul & cmd /c ""%~f0" %*" & exit /b)
setlocal EnableExtensions EnableDelayedExpansion
set "AUTO="
set "LANG_OVR="
for %%a in (%*) do (
  if /i "%%~a"=="/y" set "AUTO=/y"
  if /i "%%~a"=="/zh" set "LANG_OVR=zh"
  if /i "%%~a"=="/en" set "LANG_OVR=en"
)
net session >nul 2>&1 || (powershell -NoProfile -Command "Start-Process cmd -Verb RunAs -ArgumentList '/c chcp 65001>nul & call \"%~f0\" %*'" & exit /b)

set "SD=%~dp0"
if "%SD:~-1%"=="\" set "SD=%SD:~0,-1%"

set "_ALL_ENV_VARS=WIN_USER WIN_NAME WIN_CORP WIN_PASS WIN_TIMEZONE WIN_LABEL WIN_TEMP OPT_AUTOLOGON OPT_PWR OPT_NOPAGE"
for %%v in (%_ALL_ENV_VARS%) do if defined %%v set "_ENV_%%v=!%%v!"
set "WIN_USER=admin"
set "WIN_NAME="
set "WIN_CORP="
set "WIN_PASS=12345678"
set "WIN_TIMEZONE=China Standard Time"
set "WIN_LABEL=WIN"
set "WIN_TEMP=C:\TEMP"
call :load_env "%SD%\setup.env"
for %%v in (%_ALL_ENV_VARS%) do if defined _ENV_%%v set "%%v=!_ENV_%%v!"

set "BUILD="
for /f "tokens=3" %%b in ('reg query "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion" /v CurrentBuild 2^>nul') do set "BUILD=%%b"
set "EDITION="
for /f "tokens=3" %%e in ('reg query "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion" /v EditionID 2^>nul') do set "EDITION=%%e"
set "IS_WIN11=0"
if defined BUILD if %BUILD% GEQ 22000 set "IS_WIN11=1"

set "UI_CULTURE="
set "IS_VM=0"
for /f "tokens=1-2 delims=|" %%a in ('powershell -NoProfile -Command "$c=Get-CimInstance Win32_ComputerSystem -EA SilentlyContinue; $v=if(($c.Manufacturer+' '+$c.Model) -match 'VMware|QEMU|Thufur|Virtual|KVM|Bochs|Parallels|Xen|Hyper-V'){1}else{0}; $ui=(Get-WinUILanguageOverride).Name; if(-not $ui){$ui=@((Get-ItemProperty 'HKCU:\Control Panel\Desktop' -Name PreferredUILanguages -EA 0).PreferredUILanguages)[0]}; if(-not $ui){$ui=(Get-Culture).Name}; $ui+'|'+$v" 2^>nul') do (
  set "UI_CULTURE=%%a"
  set "IS_VM=%%b"
)

set "IS_ZH=0"
if /i "%UI_CULTURE:~0,2%"=="zh" set "IS_ZH=1"
if /i "%LANG_OVR%"=="zh" set "IS_ZH=1"
if /i "%LANG_OVR%"=="en" set "IS_ZH=0"

set "SKIP_ASK=0"
if /i "%AUTO%"=="/y" set "SKIP_ASK=1"
if "%IS_ZH%"=="1" (
  echo 当前机器: %COMPUTERNAME% ^(虚拟机: %IS_VM%, 版本: %BUILD%, SKU: %EDITION%^) ^|^| 语言: %UI_CULTURE%
  if "%SKIP_ASK%"=="0" echo 按回车使用默认值，输入 y/n 选择，或输入 a 接受全部剩余默认项。
) else (
  echo Machine: %COMPUTERNAME% ^(VM: %IS_VM%, Build: %BUILD%, Edition: %EDITION%^) ^|^| UI: %UI_CULTURE%
  if "%SKIP_ASK%"=="0" echo Press Enter for default, y/n to choose, or a to accept all remaining defaults.
)

call :ask OPT_AUTOLOGON Y "1) 自动登录 + 静默 UAC + 禁用锁屏" "开机直达桌面，免 UAC 提权弹窗" "公用电脑本地提权门槛降低" "1) AutoLogon + Silent UAC + Disable LockScreen" "Zero login or UAC elevation prompts" "Lower local privilege barrier on shared machines"
call :ask OPT_PWR Y "2) 高性能电源计划 + 禁用休眠" "释放与内存等大的 hiberfil.sys 并防止自动休眠断连" "笔记本功耗偏高且无法休眠" "2) High Performance Power + Disable Hibernate" "Saves RAM-sized hiberfil.sys and prevents sleep interrupts" "Higher power usage on laptops, no hibernate state"
call :ask OPT_NOPAGE Y "3) 禁用虚拟内存页面文件 (pagefile.sys)" "节省磁盘空间并减少 SSD 写入" "8GB 以下小内存高负载时可能内存不足" "3) Disable Pagefile (pagefile.sys)" "Saves disk space and SSD writes" "Low-RAM (under 8GB) systems may OOM under heavy load"

echo.
echo Plan: AutoLogon=%OPT_AUTOLOGON% Pwr=%OPT_PWR% NoPage=%OPT_NOPAGE%

echo.
echo [1/3] Base system
if defined WIN_NAME reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion" /v RegisteredOwner /t REG_SZ /d "%WIN_NAME%" /f >nul
if defined WIN_CORP reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion" /v RegisteredOrganization /t REG_SZ /d "%WIN_CORP%" /f >nul
reg add "HKLM\SYSTEM\CurrentControlSet\Control\FileSystem" /v LongPathsEnabled /t REG_DWORD /d 1 /f >nul
reg add "HKLM\SOFTWARE\Microsoft\PowerShell\1\ShellIds\Microsoft.PowerShell" /v ExecutionPolicy /t REG_SZ /d "RemoteSigned" /f >nul
if defined WIN_TIMEZONE tzutil /s "%WIN_TIMEZONE%" >nul 2>&1
if defined WIN_LABEL label C: %WIN_LABEL% >nul 2>&1
if defined WIN_TEMP (
  for %%k in ("HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Environment" "HKCU\Environment") do (
    for %%v in (TEMP TMP) do reg add %%k /v %%v /t REG_EXPAND_SZ /d "%WIN_TEMP%" /f >nul
  )
  if not exist "%WIN_TEMP%" mkdir "%WIN_TEMP%"
)

echo [2/3] AutoLogon + silent UAC + NoLockScreen (%OPT_AUTOLOGON%)
if /i not "%OPT_AUTOLOGON%"=="Y" goto step3
set "WL=HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon"
net user "%WIN_USER%" >nul 2>&1 && (
  reg add "%WL%" /v AutoAdminLogon /t REG_SZ /d "1" /f >nul
  reg add "%WL%" /v DefaultUserName /t REG_SZ /d "%WIN_USER%" /f >nul
  reg add "%WL%" /v DefaultPassword /t REG_SZ /d "%WIN_PASS%" /f >nul
  reg add "%WL%" /v DefaultDomainName /t REG_SZ /d "%COMPUTERNAME%" /f >nul
  reg delete "%WL%" /v AutoLogonCount /f >nul 2>&1
  reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\PasswordLess\Device" /v DevicePasswordLessBuildVersion /t REG_DWORD /d 0 /f >nul 2>&1
) || echo   [WARN] Local user "%WIN_USER%" not found; skipping AutoLogon.
reg add "%WL%" /v DisableCAD /t REG_DWORD /d 1 /f >nul
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\Personalization" /v NoLockScreen /t REG_DWORD /d 1 /f >nul
reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" /v ConsentPromptBehaviorAdmin /t REG_DWORD /d 0 /f >nul
reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" /v PromptOnSecureDesktop /t REG_DWORD /d 0 /f >nul

:step3
echo [3/3] Power (%OPT_PWR%) + Pagefile off (%OPT_NOPAGE%)
if /i not "%OPT_PWR%"=="Y" goto step3_page
powercfg -h off >nul 2>&1
powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c >nul 2>&1
set "MON_TIMEOUT=10"
if "%IS_VM%"=="1" set "MON_TIMEOUT=0"
powercfg /x -monitor-timeout-ac %MON_TIMEOUT% >nul 2>&1
powercfg /x -monitor-timeout-dc %MON_TIMEOUT% >nul 2>&1
powercfg /x -standby-timeout-ac 0 >nul 2>&1
powercfg /x -standby-timeout-dc 0 >nul 2>&1
:step3_page
if /i not "%OPT_NOPAGE%"=="Y" goto done
reg add "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management" /v PagingFiles /t REG_MULTI_SZ /d "" /f >nul
reg add "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management" /v ExistingPageFiles /t REG_MULTI_SZ /d "" /f >nul
del /f /q C:\pagefile.sys D:\pagefile.sys >nul 2>&1

:done
echo.
if /i "%AUTO%"=="/y" (
  if "%IS_ZH%"=="1" (echo 完成。请手动重启以应用全部更改。) else (echo Done. Please reboot manually to apply all changes.)
  exit /b 0
)
set "GO_REBOOT="
if "%IS_ZH%"=="1" (set /p "GO_REBOOT=完成。现在重启以应用全部更改吗？[y/N]: ") else (set /p "GO_REBOOT=Done. Reboot now to apply all changes? [y/N]: ")
if defined GO_REBOOT set "GO_REBOOT=!GO_REBOOT: =!"
if /i "!GO_REBOOT:~0,1!"=="y" shutdown /r /t 3
exit /b 0

:load_env
if not exist "%~1" exit /b 0
for /f "usebackq eol=# tokens=1,* delims==" %%a in ("%~1") do (
  set "k=%%a" & set "v=%%~b"
  set "k=!k: =!"
  for %%n in (WIN_USER) do if /i "!k!"=="%%n" if defined v set "%%n=!v!"
  for %%n in (WIN_PASS WIN_NAME WIN_CORP WIN_TIMEZONE WIN_LABEL WIN_TEMP) do if /i "!k!"=="%%n" set "%%n=!v!"
  if /i "!k:~0,4!"=="OPT_" if defined v (
    set "v=!v: =!"
    if "!v!"=="1" set "v=Y"
    if "!v!"=="0" set "v=N"
    set "!k!=!v!"
  )
)
exit /b 0

:ask
if defined %~1 (
  set "%~1=!%~1: =!"
  if /i "!%~1!"=="1" set "%~1=Y"
  if /i "!%~1!"=="0" set "%~1=N"
  exit /b 0
)
set "%~1=%~2"
if "%SKIP_ASK%"=="1" exit /b 0
echo.
if "%IS_ZH%"=="1" (
  echo %~3
  echo    + 优点: %~4
  echo    - 风险: %~5
  set "ANS="
  if /i "%~2"=="Y" (set /p "ANS=   是否应用? [Y/n/a]: ") else (set /p "ANS=   是否应用? [y/N/a]: ")
) else (
  echo %~6
  echo    + Pro: %~7
  echo    - Con: %~8
  set "ANS="
  if /i "%~2"=="Y" (set /p "ANS=   Apply? [Y/n/a]: ") else (set /p "ANS=   Apply? [y/N/a]: ")
)
:ask_read
if defined ANS (
  set "ANS=!ANS: =!"
  if /i "!ANS:~0,1!"=="y" set "%~1=Y"
  if /i "!ANS:~0,1!"=="n" set "%~1=N"
  if /i "!ANS:~0,1!"=="a" set "SKIP_ASK=1"
)
exit /b 0
