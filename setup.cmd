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
set "DEF_RDP=Y"
if /i "%MODE%"=="WinW" set "DEF_RDP=N"
call :ask OPT_RDP "6) Enable Remote Desktop (RDP)" "Direct GUI remote control over LAN/VM" "Opens TCP 3389 listener" %DEF_RDP%
call :ask OPT_SSH "7) Enable OpenSSH Server (+ authorized_keys)" "Passwordless terminal and SCP access" "Opens TCP 22 listener" Y
call :ask OPT_TELNET "8) Enable Telnet Client" "Handy for quick port and legacy device debugging" "Installs legacy unencrypted client feature" Y
call :ask OPT_NOFW "9) Disable Windows Firewall (All Profiles)" "Zero inbound blocking for LAN/VM dev and testing" "No host firewall if directly exposed to untrusted/public networks" Y
call :ask OPT_NODEF "10) Disable Windows Defender" "Zero AV CPU/disk spikes and no false positives" "No built-in real-time antivirus protection" Y
call :ask OPT_NOWU "11) Disable Windows Update" "No background downloads or unexpected forced reboots" "No automatic security patches" Y
call :ask OPT_SPACE "12) Reclaim Disk Space (disable ReservedStorage/Restore/WinRE + clean WinSxS)" "Saves ~8-10GB disk space" "No System Restore points or WinRE recovery environment" Y
call :ask OPT_COMPACT "12b) Enable CompactOS System Compression" "Saves ~1.5-2GB extra disk space (useful on 16GB drives)" "Adds setup time and slight CPU decompression overhead" N
call :ask OPT_TELEMETRY "13) Disable Telemetry, Cloud/BG Policies, Extra Services and Unused FODs" "Lower RAM usage and fewer background wakeups" "Removes QuickAssist, HelloFace, MathRecognizer, StepsRecorder" Y
set "DEF_SEARCH=Y"
if /i "%MODE%"=="WinO" set "DEF_SEARCH=N"
call :ask OPT_SEARCH "13b) Enable Windows Search Index (WSearch, Start Menu + Users)" "Instant Start Menu search without full-drive indexing" "Background indexing uses extra RAM and disk writes" %DEF_SEARCH%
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
set "MON_TIMEOUT=10"
if /i "%MODE%"=="WinW" set "MON_TIMEOUT=0"
powercfg /x -monitor-timeout-ac %MON_TIMEOUT% >nul 2>&1
powercfg /x -monitor-timeout-dc %MON_TIMEOUT% >nul 2>&1
powercfg /x -standby-timeout-ac 0 >nul 2>&1
powercfg /x -standby-timeout-dc 0 >nul 2>&1
:step3_page
if /i not "%OPT_NOPAGE%"=="Y" goto step4
reg add "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management" /v PagingFiles /t REG_MULTI_SZ /d "" /f >nul
reg add "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management" /v ExistingPageFiles /t REG_MULTI_SZ /d "" /f >nul
del /f /q C:\pagefile.sys D:\pagefile.sys >nul 2>&1

:step4
echo [4/12] Solid blue desktop (%OPT_UI%)
if /i not "%OPT_UI%"=="Y" goto step6_sp
reg delete "HKCU\Control Panel\Desktop" /v TranscodedImageCache /f >nul 2>&1
del /f /q "%APPDATA%\Microsoft\Windows\Themes\TranscodedWallpaper" >nul 2>&1
del /f /q "%APPDATA%\Microsoft\Windows\Themes\CachedFiles\*" >nul 2>&1
reg add "HKCU\Control Panel\Desktop" /v WallPaper /t REG_SZ /d "" /f >nul
reg add "HKCU\Control Panel\Desktop" /v WallpaperStyle /t REG_SZ /d "10" /f >nul
reg add "HKCU\Control Panel\Desktop" /v TileWallpaper /t REG_SZ /d "0" /f >nul
reg add "HKCU\Control Panel\Colors" /v Background /t REG_SZ /d "0 99 177" /f >nul
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Wallpapers" /v BackgroundType /t REG_DWORD /d 1 /f >nul
powershell -NoProfile -Command "Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; [ComImport,Guid(\"B92B56A9-8B55-4E14-9A89-0199BBB6F93B\"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)] public interface IDW { void SetWallpaper([MarshalAs(UnmanagedType.LPWStr)] string m,[MarshalAs(UnmanagedType.LPWStr)] string w); [return:MarshalAs(UnmanagedType.LPWStr)] string GetWallpaper([MarshalAs(UnmanagedType.LPWStr)] string m); [return:MarshalAs(UnmanagedType.LPWStr)] string GetMonitorDevicePathAt(uint i); uint GetMonitorDevicePathCount(); void GetMonitorRECT([MarshalAs(UnmanagedType.LPWStr)] string m, out long r); void SetBackgroundColor(uint c); uint GetBackgroundColor(); } public class DW { public static void SetSolid(uint c){ var d=(IDW)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid(\"C2CF3110-460E-4fc1-B9D0-8A1C0C9CC4BD\"))); d.SetBackgroundColor(c); d.SetWallpaper(null,\"\"); } }'; [DW]::SetSolid(0x00B16300)" >nul 2>&1

echo [5/12] Desktop icons (%OPT_UI%)
for %%g in (
  "{645FF040-5081-101B-9F08-00AA002F954E}"
  "{5399E694-6CE5-4D6C-8FCE-1D8870FDCBA0}"
  "{59031a47-3f72-44a7-89c5-5595fe6b30ee}"
  "{F02C1A0D-BE21-4350-88B0-7367FC96EF3C}"
  "{20D04FE0-3AEA-1069-A2D8-08002B30309D}"
) do reg add "HKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel" /v %%g /t REG_DWORD /d 0 /f >nul
del /f /q "%PUBLIC%\Desktop\Microsoft Edge.lnk" "%USERPROFILE%\Desktop\Microsoft Edge.lnk" >nul 2>&1

echo [6/12] Registry tweaks + taskbar pins + visual tweaks (%OPT_UI%)
if exist "%SD%\setup.reg" reg import "%SD%\setup.reg" >nul 2>&1
powershell -NoProfile -Command "$ws=New-Object -ComObject WScript.Shell; $d=Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar'; New-Item -ItemType Directory -Path $d -Force|Out-Null; Remove-Item (Join-Path $d 'Run.lnk') -Force -EA SilentlyContinue; $items=@(@('Command Prompt.lnk','$env:SystemRoot\System32\cmd.exe','',''),@('File Explorer.lnk','$env:SystemRoot\explorer.exe','',''),@('Notepad.lnk','$env:SystemRoot\System32\notepad.exe','','')); foreach($i in $items){$s=$ws.CreateShortcut((Join-Path $d $i[0])); $s.TargetPath=$ExecutionContext.InvokeCommand.ExpandString($i[1]); if($i[2]){$s.Arguments=$i[2]}; if($i[3]){$s.IconLocation=$ExecutionContext.InvokeCommand.ExpandString($i[3])}; if($i[0] -eq 'File Explorer.lnk'){$s.WindowStyle=3}; $s.Save()}; $edge=@(\"${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe\",\"$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe\")|Where-Object{Test-Path $_}|Select-Object -First 1; if($edge){$s=$ws.CreateShortcut((Join-Path $d 'Microsoft Edge.lnk')); $s.TargetPath=$edge; $s.Save()}; $wl='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'; Set-ItemProperty -Path $wl -Name AutoRestartShell -Value 0 -EA SilentlyContinue; Stop-Process -Name explorer -Force -EA SilentlyContinue; Start-Sleep -Milliseconds 600; $k='HKCU:\Software\Microsoft\Windows\Shell\Bags\1\Desktop'; if(-not(Test-Path $k)){New-Item -Path $k -Force|Out-Null}; $c=(Get-ItemProperty -Path $k -Name FFlags -EA SilentlyContinue).FFlags; if($null -eq $c){$c=0x40200224}; New-ItemProperty -Path $k -Name FFlags -PropertyType DWord -Value ($c -bor 1) -Force|Out-Null; Set-ItemProperty -Path $wl -Name AutoRestartShell -Value 1 -EA SilentlyContinue; Start-Process explorer.exe" >nul 2>&1
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Search" /v SearchboxTaskbarMode /t REG_DWORD /d 1 /f >nul
reg add "HKCU\Software\Policies\Microsoft\Windows\Explorer" /v DisableSearchBoxSuggestions /t REG_DWORD /d 1 /f >nul
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer" /v EnableAutoTray /t REG_DWORD /d 0 /f >nul
reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" /v NoAutoTrayNotify /t REG_DWORD /d 1 /f >nul
powershell -NoProfile -Command "$ni='HKCU:\Control Panel\NotifyIconSettings'; if(Test-Path $ni){Get-ChildItem $ni|ForEach-Object{New-ItemProperty -Path $_.PSPath -Name IsPromoted -PropertyType DWord -Value 1 -Force|Out-Null}}" >nul 2>&1
for %%v in (TaskbarAnimations ListviewAlphaSelect ListviewShadow) do reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v %%v /t REG_DWORD /d 0 /f >nul
if "%IS_WIN11%"=="1" (
  for %%v in (TaskbarAl TaskbarDa) do reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v %%v /t REG_DWORD /d 0 /f >nul
  reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot" /v TurnOffWindowsCopilot /t REG_DWORD /d 1 /f >nul
)
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" /v EnableTransparency /t REG_DWORD /d 0 /f >nul
reg add "HKCU\Control Panel\Desktop\WindowMetrics" /v MinAnimate /t REG_SZ /d "0" /f >nul
reg add "HKCU\Control Panel\Desktop" /v UserPreferencesMask /t REG_BINARY /d 9012038010000000 /f >nul
reg add "HKCU\Software\Microsoft\Windows\DWM" /v EnableAeroPeek /t REG_DWORD /d 0 /f >nul
for %%v in (ContentDeliveryAllowed FeatureManagementEnabled) do reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v %%v /t REG_DWORD /d 0 /f >nul

:step6_sp
if /i "%OPT_SHUANGPIN%"=="Y" reg add "HKCU\Software\Microsoft\InputMethod\Settings\CHS" /v "Enable Double Pinyin" /t REG_DWORD /d 1 /f >nul

echo [7/12] VMware Tools + RDP (%OPT_RDP%) + Firewall off (%OPT_NOFW%)
set "VMT="
for %%e in (setup64.exe setup.exe) do if not defined VMT if exist "%SD%\vmware-tools\%%e" set "VMT=%SD%\vmware-tools\%%e"
if not defined VMT goto net_ok
sc query VMTools >nul 2>&1 && goto net_ok
echo   Installing VMware Tools silently...
start /wait "" "%VMT%" /s /v"/qn REBOOT=ReallySuppress"
for /l %%i in (1,1,30) do (
  sc query VMTools >nul 2>&1 && (ipconfig 2>nul | findstr /i "IPv4" | findstr /v "169.254." >nul) && goto net_ok
  timeout /t 2 /nobreak >nul
)
:net_ok
if /i "%OPT_RDP%"=="Y" (
  reg add "HKLM\SYSTEM\CurrentControlSet\Control\Terminal Server" /v fDenyTSConnections /t REG_DWORD /d 0 /f >nul
  netsh advfirewall firewall set rule group="@FirewallAPI.dll,-28752" new enable=Yes >nul 2>&1
) else (
  reg add "HKLM\SYSTEM\CurrentControlSet\Control\Terminal Server" /v fDenyTSConnections /t REG_DWORD /d 1 /f >nul
  sc stop TermService >nul 2>&1
  sc config TermService start= demand >nul 2>&1
)
if /i "%OPT_NOFW%"=="Y" netsh advfirewall set allprofiles state off >nul 2>&1

echo [8/12] OpenSSH (%OPT_SSH%) + Telnet (%OPT_TELNET%)
if /i not "%OPT_SSH%"=="Y" goto step8_telnet
sc query sshd >nul 2>&1 && goto ssh_cfg
sc config wuauserv start= demand >nul 2>&1
powershell -NoProfile -Command "Add-WindowsCapability -Online -Name OpenSSH.Server~~~~0.0.1.0" >nul
:ssh_cfg
for %%s in (sshd ssh-agent) do (
  sc config %%s start= auto >nul 2>&1
  net start %%s >nul 2>&1
)
netsh advfirewall firewall show rule name="OpenSSH-Server-In-TCP" >nul 2>&1 || netsh advfirewall firewall add rule name="OpenSSH-Server-In-TCP" dir=in action=allow protocol=TCP localport=22 >nul 2>&1
if exist "%SD%\authorized_keys" (
  if not exist "%ProgramData%\ssh" mkdir "%ProgramData%\ssh"
  copy /y "%SD%\authorized_keys" "%ProgramData%\ssh\administrators_authorized_keys" >nul
  icacls "%ProgramData%\ssh\administrators_authorized_keys" /inheritance:r /grant "*S-1-5-18:(F)" "*S-1-5-32-544:(F)" >nul 2>&1
)
:step8_telnet
if /i "%OPT_TELNET%"=="Y" (
  dism /english /online /get-featureinfo /featurename:TelnetClient 2>nul | findstr /C:"Enabled" >nul || dism /online /enable-feature /featurename:TelnetClient /norestart >nul
)

echo [9/12] Language (%OPT_ZH%) + Activation
if /i not "%OPT_ZH%"=="Y" goto step9_key
:zh_try
powershell -NoProfile -Command "if(-not(Get-InstalledLanguage -Language zh-CN -ErrorAction SilentlyContinue)){sc.exe config wuauserv start= demand | Out-Null; if($env:OPT_ZH_FEAT -eq 'Y'){Write-Host '  Installing zh-CN language pack + full features...'; Install-Language zh-CN}else{Write-Host '  Installing zh-CN language pack (UI + BasicTyping)...'; Install-Language zh-CN -ExcludeFeatures; Add-WindowsCapability -Online -Name Language.Basic~~~zh-CN~0.0.1.0 -ErrorAction SilentlyContinue | Out-Null}}; if(Get-InstalledLanguage -Language zh-CN -ErrorAction SilentlyContinue){Set-WinUserLanguageList -LanguageList zh-CN,en-US -Force; Set-WinUILanguageOverride -Language zh-CN; Set-Culture zh-CN; Set-WinHomeLocation -GeoId 45; Set-WinSystemLocale zh-CN; Copy-UserInternationalSettingsToSystem -WelcomeScreen $true -NewUser $true; exit 0}; exit 1"
if not errorlevel 1 goto step9_key
echo   [WARN] zh-CN language pack install failed (network issue or pending CBS reboot).
if /i "%AUTO%"=="/y" goto zh_fail_note
set "ZH_RETRY="
set /p "ZH_RETRY=  Retry zh-CN install now? [Y/n]: "
if not defined ZH_RETRY goto zh_try
set "ZH_RETRY=!ZH_RETRY: =!"
if /i "!ZH_RETRY:~0,1!"=="y" goto zh_try
:zh_fail_note
echo   [Recovery] Continuing without zh-CN. To finish later:
echo     1. Reboot first to clear any pending CBS/WU lock.
echo     2. Re-run setup.cmd as Administrator (idempotent; auto re-enables WU for zh-CN).
:step9_key
if defined WIN_KEY cscript //nologo "%SystemRoot%\System32\slmgr.vbs" /ipk %WIN_KEY% >nul 2>&1
if defined WIN_KMS_HOST cscript //nologo "%SystemRoot%\System32\slmgr.vbs" /skms %WIN_KMS_HOST% >nul 2>&1
if defined WIN_KEY cscript //nologo "%SystemRoot%\System32\slmgr.vbs" /ato >nul 2>&1
if not defined WIN_KEY if defined WIN_KMS_HOST cscript //nologo "%SystemRoot%\System32\slmgr.vbs" /ato >nul 2>&1

echo [10/12] Defender off (%OPT_NODEF%)
if /i not "%OPT_NODEF%"=="Y" goto step11
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows Defender" /v DisableAntiSpyware /t REG_DWORD /d 1 /f >nul
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection" /v DisableRealtimeMonitoring /t REG_DWORD /d 1 /f >nul
reg add "HKLM\SOFTWARE\Microsoft\Windows Defender\Features" /v TamperProtection /t REG_DWORD /d 4 /f >nul 2>&1
powershell -NoProfile -Command "Set-MpPreference -DisableRealtimeMonitoring $true -DisableBehaviorMonitoring $true -DisableIOAVProtection $true -DisableScriptScanning $true -MAPSReporting Disabled -SubmitSamplesConsent NeverSend" >nul 2>&1
sc config WinDefend start= disabled >nul 2>&1
net stop WinDefend >nul 2>&1
net stop Sense >nul 2>&1
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows Defender Security Center\Systray" /v HideSystray /t REG_DWORD /d 1 /f >nul
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows Defender Security Center\Notifications" /v DisableNotifications /t REG_DWORD /d 1 /f >nul
reg delete "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Run" /v SecurityHealth /f >nul 2>&1
taskkill /f /im SecurityHealthSystray.exe >nul 2>&1

:step11
echo [11/12] Space (%OPT_SPACE%) + Telemetry/FOD (%OPT_TELEMETRY%) + OneDrive (%OPT_ONEDRIVE%) + AppX (%OPT_APPX%) + Mode (%MODE%)
if /i not "%OPT_SPACE%"=="Y" goto step11_tel
dism /online /set-reservedstoragestate /state:disabled >nul 2>&1
powershell -NoProfile -Command "Disable-ComputerRestore -Drive 'C:\'" >nul 2>&1
vssadmin delete shadows /all /quiet >nul 2>&1
reg add "HKLM\SYSTEM\CurrentControlSet\Control\CrashControl" /v CrashDumpEnabled /t REG_DWORD /d 0 /f >nul
reagentc /disable >nul 2>&1
if exist "C:\Windows\System32\Recovery\Winre.wim" (
  attrib -h -s -r "C:\Windows\System32\Recovery\Winre.wim" >nul 2>&1
  del /f /q "C:\Windows\System32\Recovery\Winre.wim" >nul 2>&1
)
fsutil behavior set disablelastaccess 1 >nul

:step11_tel
if /i not "%OPT_TELEMETRY%"=="Y" goto step11_od
reg add "HKLM\SOFTWARE\Microsoft\Windows\Windows Error Reporting" /v Disabled /t REG_DWORD /d 1 /f >nul
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\StorageSense" /v AllowStorageSenseGlobal /t REG_DWORD /d 0 /f >nul
reg add "HKLM\SOFTWARE\Policies\Microsoft\Edge" /v StartupBoostEnabled /t REG_DWORD /d 0 /f >nul
reg add "HKLM\SOFTWARE\Policies\Microsoft\Edge" /v BackgroundModeEnabled /t REG_DWORD /d 0 /f >nul
for %%v in (HideFirstRunExperience NewTabPageQuickLinksEnabled SyncDisabled) do reg add "HKLM\SOFTWARE\Policies\Microsoft\Edge" /v %%v /t REG_DWORD /d 1 /f >nul
for %%v in (NewTabPageContentEnabled NewTabPageHideDefaultTopSites ShowRecommendationsEnabled EdgeShoppingAssistantEnabled HubsSidebarEnabled SpotlightExperiencesAndRecommendationsEnabled DefaultBrowserSettingEnabled DiagnosticData PersonalizationReportingEnabled BrowserSignin UserFeedbackAllowed AutofillCreditCardEnabled PromotionalTabsEnabled) do reg add "HKLM\SOFTWARE\Policies\Microsoft\Edge" /v %%v /t REG_DWORD /d 0 /f >nul
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization" /v DODownloadMode /t REG_DWORD /d 0 /f >nul
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\GameDVR" /v AllowAutoGameMode /t REG_DWORD /d 0 /f >nul
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent" /v DisableWindowsConsumerFeatures /t REG_DWORD /d 1 /f >nul
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent" /v DisableSoftLanding /t REG_DWORD /d 1 /f >nul
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\DataCollection" /v AllowTelemetry /t REG_DWORD /d 0 /f >nul
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy" /v LetAppsRunInBackground /t REG_DWORD /d 2 /f >nul
for %%s in (SysMain DiagTrack WerSvc Spooler edgeupdate edgeupdatem MapsBroker RemoteRegistry RetailDemo XblAuthManager XblGameSave XboxGipSvc XboxNetApiSvc) do (
  sc stop %%s >nul 2>&1
  sc config %%s start= disabled >nul 2>&1
)
for /f "tokens=1 delims=," %%t in ('schtasks /query /fo csv /nh 2^>nul ^| findstr /i "MicrosoftEdgeUpdate"') do (
  schtasks /change /tn %%t /disable >nul 2>&1
)
for %%t in ("\Microsoft\Windows\Customer Experience Improvement Program\Consolidator" "\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip" "\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser") do (
  schtasks /change /tn %%t /disable >nul 2>&1
)
for %%v in (EnablePrefetcher EnableSuperfetch) do reg add "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters" /v %%v /t REG_DWORD /d 0 /f >nul
powershell -NoProfile -Command "Get-WindowsCapability -Online | Where-Object {$_.State -eq 'Installed' -and $_.Name -match '^(App\.Support\.QuickAssist|MathRecognizer|App\.StepsRecorder|Hello\.Face)'} | Remove-WindowsCapability -Online -ErrorAction SilentlyContinue | Out-Null" >nul 2>&1

if /i "%OPT_SEARCH%"=="Y" (
  sc config WSearch start= delayed-auto >nul 2>&1
  net start WSearch >nul 2>&1
) else (
  sc stop WSearch >nul 2>&1
  sc config WSearch start= disabled >nul 2>&1
)

:step11_od
if /i not "%OPT_ONEDRIVE%"=="Y" goto step11_appx
taskkill /f /im OneDrive.exe >nul 2>&1
if exist "%SystemRoot%\SysWOW64\OneDriveSetup.exe" "%SystemRoot%\SysWOW64\OneDriveSetup.exe" /uninstall >nul 2>&1
if exist "%SystemRoot%\System32\OneDriveSetup.exe" "%SystemRoot%\System32\OneDriveSetup.exe" /uninstall >nul 2>&1
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\OneDrive" /v DisableFileSyncNGSC /t REG_DWORD /d 1 /f >nul

:step11_appx
if /i not "%OPT_APPX%"=="Y" goto step11_mode
powershell -NoProfile -Command "$re='^(Microsoft\.(BingNews|BingWeather|BingSearch|GetHelp|Getstarted|MicrosoftOfficeHub|MicrosoftSolitaireCollection|People|Todos|WindowsFeedbackHub|XboxApp|XboxGamingOverlay|XboxIdentityProvider|XboxSpeechToTextOverlay|Xbox\.TCUI|YourPhone|ZuneMusic|ZuneVideo|549981C3F5F10|OutlookForWindows)|Clipchamp\.Clipchamp|MicrosoftCorporationII\.QuickAssist|MicrosoftTeams|MSTeams)$'; Get-AppxProvisionedPackage -Online | Where-Object {$_.DisplayName -match $re} | Remove-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Out-Null; Get-AppxPackage -AllUsers | Where-Object {$_.Name -match $re} | Remove-AppxPackage -AllUsers -ErrorAction SilentlyContinue | Out-Null" >nul 2>&1

:step11_mode
if /i "%MODE%"=="WinO" (
  dism /english /online /get-featureinfo /featurename:Client-UnifiedWriteFilter 2>nul | findstr /C:"Enabled" >nul
  if errorlevel 1 (
    echo   WinO Phase 1: cleanup + installing UWF, reboot and run again
    dism /online /cleanup-image /startcomponentcleanup /resetbase
    if /i "%OPT_COMPACT%"=="Y" compact /compactos:always
    dism /online /enable-feature /featurename:Client-UnifiedWriteFilter /norestart >nul
    goto wu_off
  )
  uwfmgr overlay set-size 4096
  uwfmgr overlay set-warningthreshold 3276
  uwfmgr overlay set-criticalthreshold 3686
  uwfmgr volume protect C:
  uwfmgr filter enable
  echo   WinO Phase 2 ready. Reboot to activate UWF.
) else (
  if /i "%OPT_SPACE%"=="Y" (
    echo   Cleaning up WinSxS component store...
    dism /online /cleanup-image /startcomponentcleanup /resetbase
  )
  if /i "%OPT_COMPACT%"=="Y" compact /compactos:always
)

:wu_off
echo [12/12] Windows Update off (%OPT_NOWU%) + clean temp
if /i not "%OPT_NOWU%"=="Y" goto step12_temp
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" /v NoAutoUpdate /t REG_DWORD /d 1 /f >nul
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" /v AUOptions /t REG_DWORD /d 2 /f >nul
for %%s in (wuauserv UsoSvc WaaSMedicSvc) do net stop %%s >nul 2>&1
for %%s in (wuauserv UsoSvc) do sc config %%s start= disabled >nul 2>&1
reg add "HKLM\SYSTEM\CurrentControlSet\Services\WaaSMedicSvc" /v Start /t REG_DWORD /d 4 /f >nul 2>&1
rd /s /q "%SystemRoot%\SoftwareDistribution\Download" >nul 2>&1
mkdir "%SystemRoot%\SoftwareDistribution\Download" >nul 2>&1
:step12_temp
for %%d in ("%SystemRoot%\Temp" "%LOCALAPPDATA%\Temp" "C:\TEMP") do (
  if exist "%%~d" (
    del /f /s /q "%%~d\*" >nul 2>&1
    for /d %%s in ("%%~d\*") do rd /s /q "%%~s" >nul 2>&1
  )
)
if not exist "%SystemRoot%\Temp" mkdir "%SystemRoot%\Temp" >nul 2>&1
if not exist "C:\TEMP" mkdir "C:\TEMP" >nul 2>&1
rd /s /q C:\PerfLogs C:\PerfLog >nul 2>&1
if exist C:\Windows.old (
  takeown /F C:\Windows.old /A /R /D Y >nul 2>&1
  icacls C:\Windows.old /grant *S-1-5-32-544:F /T /C /Q >nul 2>&1
  rd /s /q C:\Windows.old >nul 2>&1
)
powershell -NoProfile -Command "$svc=Get-CimInstance Win32_Service | Where-Object Name -like WpnUserService*; if($svc -and $svc.ProcessId -gt 0){Stop-Process -Id $svc.ProcessId -Force -EA SilentlyContinue}; Start-Sleep -Milliseconds 500; Remove-Item \"$env:LOCALAPPDATA\Microsoft\Windows\Notifications\wpndatabase.db*\" -Force -EA SilentlyContinue; if($svc){Start-Service $svc.Name -EA SilentlyContinue}" >nul 2>&1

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
