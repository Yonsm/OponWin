@echo off
chcp 65001 >nul
setlocal EnableExtensions EnableDelayedExpansion

echo [1/4] 写入 Win11 硬件绕过 (Win10 自动忽略)
for %%v in (TPM SecureBoot CPU RAM Storage) do reg add HKLM\SYSTEM\Setup\LabConfig /v Bypass%%vCheck /t REG_DWORD /d 1 /f >nul

echo [2/4] 定位安装源与应答文件
set "SD=%~dp0"
if "%SD:~-1%"=="\" set "SD=%SD:~0,-1%"
set "SRC="
for %%p in ("%SD%" "%SD%\.." "D:\Win" "C:\" "D:\" "E:\" "F:\" "G:\" "H:\" "I:\") do (
  if not defined SRC if exist "%%~fp\setup.exe" if exist "%%~fp\sources\boot.wim" set "SRC=%%~fp"
)
if not defined SRC (
  echo [ERROR] 未找到 Windows 原版安装源 ^(setup.exe + sources\boot.wim^)
  pause & exit /b 1
)
if "%SRC:~-1%"=="\" set "SRC=%SRC:~0,-1%"
set "SRC_DRV=%SRC:~0,2%"
set "UNATTEND="
for %%u in ("%SD%\unattend.xml" "%SRC%\unattend.xml") do (
  if not defined UNATTEND if exist "%%~fu" set "UNATTEND=%%~fu"
)
echo 安装源: %SRC%

echo.
echo [3/4] 列出所有磁盘并推荐最可能的目标盘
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
        echo   磁盘 %%b : 安全可选
      ) else (
        echo   磁盘 %%b : 有风险 !DISK_RISK!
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
echo [4/4] 目标磁盘 %TARGET% 详情（最后核对）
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

for %%v in (WIN_HOST WIN_USER WIN_NAME WIN_CORP WIN_PASS WIN_KEY) do if defined %%v set "_ENV_%%v=!%%v!"
set "WIN_HOST=Win"
set "WIN_USER=admin"
set "WIN_NAME="
set "WIN_CORP="
set "WIN_PASS=12345678"
set "WIN_KEY=auto"
call :load_env "%SD%\setup.env"
for %%v in (WIN_HOST WIN_USER WIN_NAME WIN_CORP WIN_PASS WIN_KEY) do if defined _ENV_%%v set "%%v=!_ENV_%%v!"

set "HOST="
set /p HOST=输入计算机名 [直接回车选 %WIN_HOST%]: 
if not defined HOST set "HOST=%WIN_HOST%"

set "ARCH=amd64"
if /i "%PROCESSOR_ARCHITECTURE%"=="ARM64" set "ARCH=arm64"

echo ====================================================================
echo 即将清空 磁盘 %TARGET% 并分区 (EFI 64MB + MSR 16MB + C:), 主机名=%HOST% (%ARCH%), 账号=%WIN_USER% / 密码=%WIN_PASS%
echo ====================================================================
set "CONFIRM="
set /p CONFIRM=请手动输入 WIPE 确认清空磁盘 %TARGET%，其他任意输入取消: 
if /i not "%CONFIRM%"=="WIPE" ( echo 已取消，未修改任何磁盘 & pause & exit /b 1 )

if not defined UNATTEND (
  "%SRC%\setup.exe"
  exit /b !ERRORLEVEL!
)
for %%v in (WIN_USER WIN_NAME WIN_CORP WIN_PASS WIN_KEY HOST) do call :xml_esc %%v
set "PK_XML="
if defined WIN_KEY if /i not "%WIN_KEY%"=="auto" (
  if /i not "%WIN_KEY%"=="KBN8V-HFGQ4-MGXVD-347P6-PDQGT" set "PK_XML=<ProductKey><Key>%WIN_KEY%</Key><WillShowUI>OnError</WillShowUI></ProductKey>"
  if /i "%ARCH%"=="arm64" if /i "%WIN_KEY%"=="KBN8V-HFGQ4-MGXVD-347P6-PDQGT" set "PK_XML=<ProductKey><Key>%WIN_KEY%</Key><WillShowUI>OnError</WillShowUI></ProductKey>"
)
set "RUN_XML=%TEMP%\unattend.xml"
>"%RUN_XML%" (
  for /f "usebackq delims=" %%L in ("%UNATTEND%") do (
    set "line=%%L"
    set "line=!line:__DISK__=%TARGET%!"
    set "line=!line:__ARCH__=%ARCH%!"
    set "line=!line:__HOST__=%HOST%!"
    set "line=!line:__USER__=%WIN_USER%!"
    set "line=!line:__FULLNAME__=%WIN_NAME%!"
    set "line=!line:__ORG__=%WIN_CORP%!"
    set "line=!line:__PASS__=%WIN_PASS%!"
    set "line=!line:__PRODUCT_KEY__=%PK_XML%!"
    set "line=!line:__INSTALL_FROM__=!"
    echo(!line!
  )
)
"%SRC%\setup.exe" /unattend:"%RUN_XML%"
exit /b %ERRORLEVEL%

:load_env
if not exist "%~1" exit /b 0
for /f "usebackq eol=# tokens=1,* delims==" %%a in ("%~1") do (
  set "k=%%a" & set "v=%%~b"
  set "k=!k: =!"
  for %%n in (WIN_HOST WIN_USER) do if /i "!k!"=="%%n" if defined v set "%%n=!v!"
  for %%n in (WIN_PASS WIN_NAME WIN_CORP WIN_KEY) do if /i "!k!"=="%%n" set "%%n=!v!"
)
exit /b 0

:scan_disk
set "DISK_OK=0"
set "DISK_RISK="
(
  echo select disk %~1
  echo detail disk
  echo list partition
) >"%TEMP%\dp_i.txt"
diskpart /s "%TEMP%\dp_i.txt" >"%~2" 2>&1
findstr /i /c:"Disk ID" /c:"磁盘 ID" "%~2" >nul || exit /b 0
set "DISK_OK=1"
findstr /i /r /c:": *USB *$" "%~2" >nul && set "DISK_RISK=!DISK_RISK![USB] "
findstr /i /c:"Volume" /c:"卷" "%~2" | findstr /i /c:" %SRC_DRV:~0,1% " >nul && set "DISK_RISK=!DISK_RISK![安装源盘] "
findstr /i /c:"Unknown" /c:"未知" "%~2" >nul && set "DISK_RISK=!DISK_RISK![含Linux/EXT/未知分区] "
exit /b 0

:xml_esc
set "s=!%~1!"
if not defined s exit /b 0
set "s=!s:&=&amp;!"
set "s=!s:<=&lt;!"
set "s=!s:>=&gt;!"
set "%~1=!s!"
exit /b 0
