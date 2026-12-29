@echo off
chcp 65001 >nul
setlocal EnableExtensions EnableDelayedExpansion

echo [1/5] 定位 Windows 安装源 (install.wim / install.esd)
set "SD=%~dp0"
if "%SD:~-1%"=="\" set "SD=%SD:~0,-1%"
set "SRC="
for %%p in ("%SD%" "%SD%\.." "D:\Win" "C:\" "D:\" "E:\" "F:\" "G:\" "H:\" "I:\") do (
  if not defined SRC if exist "%%~fp\sources\install.wim" set "SRC=%%~fp"
  if not defined SRC if exist "%%~fp\sources\install.esd" set "SRC=%%~fp"
)
if not defined SRC (
  echo [ERROR] 未找到 Windows 原版安装源 ^(sources\install.wim 或 install.esd^)
  pause & exit /b 1
)
if "%SRC:~-1%"=="\" set "SRC=%SRC:~0,-1%"
set "SRC_DRV=%SRC:~0,2%"
set "IMG=%SRC%\sources\install.wim"
if not exist "%IMG%" set "IMG=%SRC%\sources\install.esd"
echo 安装源: %IMG%

set "UI_LANG=zh-CN"
if exist "%SRC%\sources\lang.ini" (
  find /i "zh-CN" "%SRC%\sources\lang.ini" >nul 2>&1 || (
    find /i "zh-TW" "%SRC%\sources\lang.ini" >nul 2>&1 && set "UI_LANG=zh-TW" || set "UI_LANG=en-US"
  )
)

echo.
echo [2/5] 列出所有磁盘并推荐最可能的目标盘
(echo list disk) | diskpart >"%TEMP%\dp_list.txt"
type "%TEMP%\dp_list.txt"
echo.
set "REC_DISK="
for /f "usebackq tokens=1,2" %%a in ("%TEMP%\dp_list.txt") do (
  set "IS_D="
  if /i "%%a"=="Disk" set "IS_D=1"
  if "%%a"=="磁盘" set "IS_D=1"
  if defined IS_D if not "%%b"=="###" (
    call :scan_disk %%b "%TEMP%\dp_o.txt"
    if "!DISK_OK!"=="1" (
      if not defined DISK_RISK (
        if not defined REC_DISK set "REC_DISK=%%b"
        echo   磁盘 %%b : 安全可选  [!DISK_INFO!]
      ) else (
        echo   磁盘 %%b : 有风险 !DISK_RISK! [!DISK_INFO!]
      )
    )
  )
)

echo.
if defined REC_DISK (
  set /p TARGET=输入目标磁盘号 [直接回车选推荐磁盘 %REC_DISK%]: 
  if not defined TARGET set "TARGET=%REC_DISK%"
) else (
  set /p TARGET=未找到无风险推荐盘，请手动输入目标磁盘号: 
)
if defined TARGET set "TARGET=%TARGET: =%"
if not defined TARGET ( echo 已取消 & pause & exit /b 1 )
for /f "delims=0123456789" %%x in ("%TARGET%") do ( echo [ERROR] 磁盘号必须为数字 & pause & exit /b 1 )

call :scan_disk "%TARGET%" "%TEMP%\dp_chk.out"
if not "!DISK_OK!"=="1" ( echo [ERROR] 磁盘 %TARGET% 不存在 & pause & exit /b 1 )

echo.
echo [3/5] 目标磁盘 %TARGET% 详情（最后核对）
type "%TEMP%\dp_chk.out"

if defined DISK_RISK (
  echo.
  echo !!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
  echo [高危二次确认] 磁盘 %TARGET% 存在以下风险: !DISK_RISK!
  echo !!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
  set "RCONFIRM="
  set /p RCONFIRM=仍要继续操作该风险磁盘？请输入 YES 确认，其他任意输入取消: 
  if /i not "!RCONFIRM!"=="YES" ( echo 已取消，未修改任何磁盘 & pause & exit /b 1 )
)

for %%v in (WIN_HOST WIN_USER WIN_NAME WIN_CORP WIN_PASS OPT_COMPACT) do if defined %%v set "_ENV_%%v=!%%v!"
set "WIN_HOST=Win"
set "WIN_USER=admin"
set "WIN_NAME="
set "WIN_CORP="
set "WIN_PASS=12345678"
set "OPT_COMPACT="
call :load_env "%SD%\setup.env"
for %%v in (WIN_HOST WIN_USER WIN_NAME WIN_CORP WIN_PASS OPT_COMPACT) do if defined _ENV_%%v set "%%v=!_ENV_%%v!"

echo.
echo 映像内可用版本:
dism /Get-WimInfo /WimFile:"%IMG%"
set "IMG_IDX="
set /p IMG_IDX=输入要安装的映像索引 [直接回车选 1]: 
if not defined IMG_IDX set "IMG_IDX=1"
set "IMG_IDX=%IMG_IDX: =%"

set "HOST="
set /p HOST=输入计算机名 [直接回车选 %WIN_HOST%]: 
if not defined HOST set "HOST=%WIN_HOST%"

set "COMPACT_ARG="
if not defined OPT_COMPACT (
  set "CMP_IN="
  set /p CMP_IN=启用 CompactOS 压缩释放（适合 16G 傲腾等小盘）？[y/N]: 
  if defined CMP_IN if /i "!CMP_IN:~0,1!"=="y" set "OPT_COMPACT=Y"
)
if /i "%OPT_COMPACT%"=="Y" set "COMPACT_ARG=/Compact"
if "%OPT_COMPACT%"=="1" set "COMPACT_ARG=/Compact"

set "ARCH=amd64"
if /i "%PROCESSOR_ARCHITECTURE%"=="ARM64" set "ARCH=arm64"

echo.
echo ====================================================================
echo 即将清空 磁盘 %TARGET% 并分区 (EFI 64MB + MSR 16MB + C:), Index=%IMG_IDX% %COMPACT_ARG%
echo 主机名=%HOST% (%ARCH% / %UI_LANG%), 账号=%WIN_USER% / 密码=%WIN_PASS%
echo ====================================================================
set "CONFIRM="
set /p CONFIRM=请手动输入 WIPE 确认清空磁盘 %TARGET%，其他任意输入取消: 
if /i not "%CONFIRM%"=="WIPE" ( echo 已取消，未修改任何磁盘 & pause & exit /b 1 )

set "EFI_DRV="
for %%d in (S T U V R Q) do if not defined EFI_DRV if not exist "%%d:\" set "EFI_DRV=%%d"
set "WIN_DRV="
for %%d in (W Y Z P O N) do if not defined WIN_DRV if not exist "%%d:\" if /i not "%%d"=="%EFI_DRV%" set "WIN_DRV=%%d"
if not defined EFI_DRV ( echo [ERROR] 无可用临时盘符 & pause & exit /b 1 )
if not defined WIN_DRV ( echo [ERROR] 无可用临时盘符 & pause & exit /b 1 )

echo.
echo [4/5] 清空并分区磁盘 %TARGET% (EFI 64MB [%EFI_DRV%:] + MSR 16MB + NTFS [%WIN_DRV%:])
(
  echo select disk %TARGET%
  echo clean
  echo convert gpt
  echo create partition efi size=64
  echo format quick fs=fat32 label=EFI
  echo assign letter=%EFI_DRV%
  echo create partition msr size=16
  echo create partition primary
  echo format quick fs=ntfs label=WIN
  echo assign letter=%WIN_DRV%
) >"%TEMP%\dp_fmt.txt"
diskpart /s "%TEMP%\dp_fmt.txt"
if errorlevel 1 ( echo [ERROR] 分区失败 & pause & exit /b 1 )

echo.
echo [5/5] 释放 Windows 映像并写入 UEFI 引导与无人值守应答
dism /Apply-Image /ImageFile:"%IMG%" /Index:%IMG_IDX% /ApplyDir:%WIN_DRV%:\ %COMPACT_ARG%
if errorlevel 1 ( echo [ERROR] DISM 释放映像失败 & pause & exit /b 1 )

bcdboot %WIN_DRV%:\Windows /s %EFI_DRV%: /f UEFI
if errorlevel 1 ( echo [ERROR] bcdboot 写入 UEFI 引导失败 & pause & exit /b 1 )

for %%v in (WIN_USER WIN_NAME WIN_CORP WIN_PASS HOST) do call :xml_esc %%v
if not exist "%WIN_DRV%:\Windows\Panther" mkdir "%WIN_DRV%:\Windows\Panther"
set "PANTHER_XML=%WIN_DRV%:\Windows\Panther\unattend.xml"
>"%PANTHER_XML%" echo ^<?xml version="1.0" encoding="utf-8"?^>
>>"%PANTHER_XML%" echo ^<unattend xmlns="urn:schemas-microsoft-com:unattend" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State"^>
>>"%PANTHER_XML%" echo   ^<settings pass="specialize"^>
>>"%PANTHER_XML%" echo     ^<component name="Microsoft-Windows-Shell-Setup" processorArchitecture="%ARCH%" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS"^>
>>"%PANTHER_XML%" echo       ^<ComputerName^>%HOST%^</ComputerName^>
>>"%PANTHER_XML%" echo     ^</component^>
>>"%PANTHER_XML%" echo     ^<component name="Microsoft-Windows-Deployment" processorArchitecture="%ARCH%" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS"^>
>>"%PANTHER_XML%" echo       ^<RunSynchronous^>
>>"%PANTHER_XML%" echo         ^<RunSynchronousCommand wcm:action="add"^>^<Order^>1^</Order^>^<Path^>reg add "HKLM\SYSTEM\CurrentControlSet\Control\Power" /v HibernateEnabled /t REG_DWORD /d 0 /f^</Path^>^</RunSynchronousCommand^>
>>"%PANTHER_XML%" echo         ^<RunSynchronousCommand wcm:action="add"^>^<Order^>2^</Order^>^<Path^>reg add "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management" /v PagingFiles /t REG_MULTI_SZ /d "" /f^</Path^>^</RunSynchronousCommand^>
>>"%PANTHER_XML%" echo         ^<RunSynchronousCommand wcm:action="add"^>^<Order^>3^</Order^>^<Path^>reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\OOBE" /v BypassNRO /t REG_DWORD /d 1 /f^</Path^>^</RunSynchronousCommand^>
>>"%PANTHER_XML%" echo         ^<RunSynchronousCommand wcm:action="add"^>^<Order^>4^</Order^>^<Path^>reg add "HKLM\SOFTWARE\Microsoft\Windows Defender\Features" /v TamperProtection /t REG_DWORD /d 4 /f^</Path^>^</RunSynchronousCommand^>
>>"%PANTHER_XML%" echo         ^<RunSynchronousCommand wcm:action="add"^>^<Order^>5^</Order^>^<Path^>reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows Defender" /v DisableAntiSpyware /t REG_DWORD /d 1 /f ^&amp;^&amp; reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection" /v DisableRealtimeMonitoring /t REG_DWORD /d 1 /f^</Path^>^</RunSynchronousCommand^>
>>"%PANTHER_XML%" echo       ^</RunSynchronous^>
>>"%PANTHER_XML%" echo     ^</component^>
>>"%PANTHER_XML%" echo   ^</settings^>
>>"%PANTHER_XML%" echo   ^<settings pass="oobeSystem"^>
>>"%PANTHER_XML%" echo     ^<component name="Microsoft-Windows-International-Core" processorArchitecture="%ARCH%" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS"^>
>>"%PANTHER_XML%" echo       ^<InputLocale^>%UI_LANG%^</InputLocale^>
>>"%PANTHER_XML%" echo       ^<SystemLocale^>%UI_LANG%^</SystemLocale^>
>>"%PANTHER_XML%" echo       ^<UILanguage^>%UI_LANG%^</UILanguage^>
>>"%PANTHER_XML%" echo       ^<UserLocale^>%UI_LANG%^</UserLocale^>
>>"%PANTHER_XML%" echo     ^</component^>
>>"%PANTHER_XML%" echo     ^<component name="Microsoft-Windows-Shell-Setup" processorArchitecture="%ARCH%" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS"^>
>>"%PANTHER_XML%" echo       ^<OOBE^>
>>"%PANTHER_XML%" echo         ^<HideEULAPage^>true^</HideEULAPage^>
>>"%PANTHER_XML%" echo         ^<HideOnlineAccountScreens^>true^</HideOnlineAccountScreens^>
>>"%PANTHER_XML%" echo         ^<HideWirelessSetupInOOBE^>true^</HideWirelessSetupInOOBE^>
>>"%PANTHER_XML%" echo         ^<ProtectYourPC^>3^</ProtectYourPC^>
>>"%PANTHER_XML%" echo       ^</OOBE^>
>>"%PANTHER_XML%" echo       ^<UserAccounts^>
>>"%PANTHER_XML%" echo         ^<LocalAccounts^>
>>"%PANTHER_XML%" echo           ^<LocalAccount wcm:action="add"^>
>>"%PANTHER_XML%" echo             ^<Name^>%WIN_USER%^</Name^>
>>"%PANTHER_XML%" echo             ^<DisplayName^>%WIN_NAME%^</DisplayName^>
>>"%PANTHER_XML%" echo             ^<Group^>Administrators^</Group^>
>>"%PANTHER_XML%" echo             ^<Password^>^<Value^>%WIN_PASS%^</Value^>^<PlainText^>true^</PlainText^>^</Password^>
>>"%PANTHER_XML%" echo           ^</LocalAccount^>
>>"%PANTHER_XML%" echo         ^</LocalAccounts^>
>>"%PANTHER_XML%" echo       ^</UserAccounts^>
>>"%PANTHER_XML%" echo       ^<AutoLogon^>
>>"%PANTHER_XML%" echo         ^<Enabled^>true^</Enabled^>
>>"%PANTHER_XML%" echo         ^<Username^>%WIN_USER%^</Username^>
>>"%PANTHER_XML%" echo         ^<LogonCount^>999^</LogonCount^>
>>"%PANTHER_XML%" echo         ^<Password^>^<Value^>%WIN_PASS%^</Value^>^<PlainText^>true^</PlainText^>^</Password^>
>>"%PANTHER_XML%" echo       ^</AutoLogon^>
>>"%PANTHER_XML%" echo       ^<FirstLogonCommands^>
>>"%PANTHER_XML%" echo         ^<SynchronousCommand wcm:action="add"^>
>>"%PANTHER_XML%" echo           ^<Order^>1^</Order^>
>>"%PANTHER_XML%" echo           ^<Description^>Launch OponWin setup.cmd on first logon^</Description^>
>>"%PANTHER_XML%" echo           ^<CommandLine^>cmd /c for %%d in (D E F G H I J K L M N O P Q R S T U V W X Y Z) do if exist %%d:\setup.cmd if exist %%d:\setup.reg start /D %%d:\ %%d:\setup.cmd^</CommandLine^>
>>"%PANTHER_XML%" echo           ^<RequiresUserInput^>true^</RequiresUserInput^>
>>"%PANTHER_XML%" echo         ^</SynchronousCommand^>
>>"%PANTHER_XML%" echo       ^</FirstLogonCommands^>
>>"%PANTHER_XML%" echo     ^</component^>
>>"%PANTHER_XML%" echo   ^</settings^>
>>"%PANTHER_XML%" echo ^</unattend^>

echo.
echo 部署完成！重启后将自动跳过 OOBE 并以 %WIN_USER% / %WIN_PASS% 登录桌面。
set "GO="
set /p "GO=现在重启吗？[Y/n]: "
if not defined GO set "GO=Y"
set "GO=%GO: =%"
if /i "%GO:~0,1%"=="y" wpeutil reboot
exit /b 0

:load_env
if not exist "%~1" exit /b 0
for /f "usebackq eol=# tokens=1,* delims==" %%a in ("%~1") do (
  set "k=%%a" & set "v=%%~b"
  set "k=!k: =!"
  for %%n in (WIN_HOST WIN_USER) do if /i "!k!"=="%%n" if defined v set "%%n=!v!"
  for %%n in (WIN_PASS WIN_NAME WIN_CORP OPT_COMPACT) do if /i "!k!"=="%%n" set "%%n=!v!"
)
exit /b 0

:scan_disk
set "DISK_OK=0"
set "DISK_RISK="
set "DISK_MODEL="
set "DISK_ID="
set "DISK_LOC="
set "DISK_VOLS="
set /a "DISK_PCNT=0"
(
  echo select disk %~1
  echo detail disk
  echo list partition
) >"%TEMP%\dp_i.txt"
diskpart /s "%TEMP%\dp_i.txt" >"%~2" 2>&1
find /i "Disk ID" "%~2" >nul 2>&1 && set "DISK_OK=1"
find /i "磁盘 ID" "%~2" >nul 2>&1 && set "DISK_OK=1"
if not "!DISK_OK!"=="1" exit /b 0
set "NEXT_MODEL="
for /f "usebackq delims=" %%L in ("%~2") do (
  set "ln=%%L"
  if defined NEXT_MODEL (
    if "!ln:DISKPART=!"=="!ln!" (
      set "DISK_MODEL=!ln!"
      set "NEXT_MODEL="
    )
  )
  if not "!ln:selected disk=!"=="!ln!" set "NEXT_MODEL=1"
  if not "!ln:所选磁盘=!"=="!ln!" set "NEXT_MODEL=1"
  for /f "tokens=1,* delims=:" %%k in ("!ln!") do (
    set "k=%%k" & set "v=%%l"
    if defined v (
      for /f "tokens=* delims= " %%t in ("!v!") do set "v=%%t"
      if not "!k:Disk ID=!"=="!k!" set "DISK_ID=!v!"
      if not "!k:磁盘 ID=!"=="!k!" set "DISK_ID=!v!"
      if not "!k:Type=!"=="!k!" if /i "!v: =!"=="USB" set "DISK_RISK=!DISK_RISK![USB] "
      if not "!k:类型=!"=="!k!" if /i "!v: =!"=="USB" set "DISK_RISK=!DISK_RISK![USB] "
      if not "!k:Location Path=!"=="!k!" set "DISK_LOC=!v!"
      if not "!k:位置路径=!"=="!k!" set "DISK_LOC=!v!"
    )
  )
  for /f "tokens=1,2,3,4" %%a in ("!ln!") do (
    set "IS_V="
    if /i "%%a"=="Volume" if not "%%b"=="###" set "IS_V=1"
    if "%%a"=="卷" if not "%%b"=="###" set "IS_V=1"
    if defined IS_V (
      set "DISK_VOLS=!DISK_VOLS! %%c/%%d"
      if /i "%%c"=="%SRC_DRV:~0,1%" set "DISK_RISK=!DISK_RISK![安装源盘] "
    )
    set "IS_P="
    if /i "%%a"=="Partition" if not "%%b"=="###" set "IS_P=1"
    if "%%a"=="分区" if not "%%b"=="###" set "IS_P=1"
    if defined IS_P set /a "DISK_PCNT+=1"
  )
)
find /i "Unknown" "%~2" >nul 2>&1 && set "DISK_RISK=!DISK_RISK![含Linux/EXT/未知分区] "
find /i "未知" "%~2" >nul 2>&1 && set "DISK_RISK=!DISK_RISK![含Linux/EXT/未知分区] "
set "DISK_INFO=!DISK_MODEL!"
if defined DISK_ID set "DISK_INFO=!DISK_INFO! | ID=!DISK_ID!"
if defined DISK_LOC set "DISK_INFO=!DISK_INFO! | 位置=!DISK_LOC!"
if defined DISK_VOLS (
  set "DISK_INFO=!DISK_INFO! | 卷=!DISK_VOLS:~1!"
) else (
  set "DISK_INFO=!DISK_INFO! | 分区数=!DISK_PCNT!"
)
exit /b 0

:xml_esc
set "s=!%~1!"
if not defined s exit /b 0
set "s=!s:&=&amp;!"
set "s=!s:<=&lt;!"
set "s=!s:>=&gt;!"
set "%~1=!s!"
exit /b 0
