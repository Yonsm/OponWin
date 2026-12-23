@echo off
chcp 65001 >nul
setlocal EnableExtensions
net session >nul 2>&1 || (powershell -NoProfile -Command "Start-Process cmd -Verb RunAs -ArgumentList '/c call \"%~f0\" %*'" & exit /b)

set "SD=%~dp0"
if "%SD:~-1%"=="\" set "SD=%SD:~0,-1%"
set "WIM="
for %%p in ("%SD%" "%SD%\.." "D:\" "D:\Win") do (
  if not defined WIM if exist "%%~fp\sources\boot.wim" if exist "%%~fp\boot\boot.sdi" set "WIM=%%~fp"
)
if not defined WIM (
  echo [ERROR] 未找到 sources\boot.wim 与 boot\boot.sdi，请先将原版 ISO 解压到 D:\ 或 D:\Win
  pause & exit /b 1
)
if "%WIM:~-1%"=="\" set "WIM=%WIM:~0,-1%"

set "DRV=%WIM:~0,2%"
set "SUB=%WIM:~2%"
echo 引导源: %WIM%\sources\boot.wim

bcdedit /create {ramdiskoptions} /d "OponWin PE" >nul 2>&1
bcdedit /set {ramdiskoptions} ramdisksdidevice partition=%DRV% >nul || goto err
bcdedit /set {ramdiskoptions} ramdisksdipath "%SUB%\boot\boot.sdi" >nul || goto err

set "ENTRY=%WIM%\pe-entry.txt"
set "GUID="
if exist "%ENTRY%" set /p GUID=<"%ENTRY%"
if defined GUID bcdedit /enum "%GUID%" >nul 2>&1 || set "GUID="
if not defined GUID (
  for /f "tokens=2 delims={}" %%g in ('bcdedit /create /d "OponWin PE" /application osloader') do set "GUID={%%g}"
  if not defined GUID goto err
  >"%ENTRY%" echo %GUID%
)

bcdedit /set %GUID% device "ramdisk=[%DRV%]%SUB%\sources\boot.wim,{ramdiskoptions}" >nul || goto err
bcdedit /set %GUID% osdevice "ramdisk=[%DRV%]%SUB%\sources\boot.wim,{ramdiskoptions}" >nul || goto err
bcdedit /set %GUID% path \windows\system32\winload.efi >nul || goto err
bcdedit /set %GUID% systemroot \windows >nul || goto err
bcdedit /set %GUID% winpe yes >nul || goto err
bcdedit /displayorder %GUID% /addlast >nul || goto err
bcdedit /timeout 10 >nul || goto err

echo 已添加启动项: OponWin PE (%GUID%)
echo 下一步: 重启 -^> 选 "OponWin PE" -^> Shift+F10 -^> 运行 install.cmd
set "GO="
set /p "GO=现在重启吗？[y/N]: "
if defined GO set "GO=%GO: =%"
if /i "%GO:~0,1%"=="y" shutdown /r /t 3
exit /b 0

:err
echo [ERROR] bcdedit 写入失败，请确认当前系统为 UEFI 引导
pause & exit /b 1
