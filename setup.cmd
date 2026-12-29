@echo off
:: ============================================================
::  OponWin setup.cmd - Universal Windows 10/11 post-install
::  Auto-detects VM, UI language, Windows edition GVLK & UWF Phase 2.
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
net session >nul 2>&1 && goto elevated
set "_ELEV_ENV=%TEMP%\oponwin_elev.env"
(for %%v in (WIN_USER WIN_HOST WIN_NAME WIN_CORP WIN_PASS WIN_TIMEZONE WIN_LABEL WIN_TEMP WIN_KEY WIN_KMS_HOST UWF_OVERLAY_MB WIN_DRIVERS OPT_AUTOLOGON OPT_PWR OPT_NOPAGE OPT_DESKTOP OPT_TASKPIN OPT_TASKUI OPT_EXPLORER OPT_PINYIN OPT_SHUANGPIN OPT_RDP OPT_SMB OPT_GUEST OPT_DRIVERS OPT_SSH OPT_TELNET OPT_NOFW OPT_NODEF OPT_NOWU OPT_SPACE OPT_COMPACT OPT_CLEAN OPT_TELEMETRY OPT_UWF OPT_SEARCH OPT_ONEDRIVE OPT_APPX OPT_ZH OPT_ZH_FEAT) do if defined %%v echo %%v=!%%v!) >"%_ELEV_ENV%"
powershell -NoProfile -Command "Start-Process cmd -Verb RunAs -ArgumentList '/c chcp 65001>nul & call \"%~f0\" %*'"
exit /b
:elevated

set "SD=%~dp0"
if "%SD:~-1%"=="\" set "SD=%SD:~0,-1%"

set "_ALL_ENV_VARS=WIN_USER WIN_HOST WIN_NAME WIN_CORP WIN_PASS WIN_TIMEZONE WIN_LABEL WIN_TEMP WIN_KEY WIN_KMS_HOST UWF_OVERLAY_MB WIN_DRIVERS OPT_AUTOLOGON OPT_PWR OPT_NOPAGE OPT_DESKTOP OPT_TASKPIN OPT_TASKUI OPT_EXPLORER OPT_PINYIN OPT_SHUANGPIN OPT_RDP OPT_SMB OPT_GUEST OPT_DRIVERS OPT_SSH OPT_TELNET OPT_NOFW OPT_NODEF OPT_NOWU OPT_SPACE OPT_COMPACT OPT_CLEAN OPT_TELEMETRY OPT_UWF OPT_SEARCH OPT_ONEDRIVE OPT_APPX OPT_ZH OPT_ZH_FEAT"
for %%v in (%_ALL_ENV_VARS%) do if defined %%v set "_ENV_%%v=!%%v!"
set "WIN_USER=admin"
set "WIN_HOST="
set "WIN_NAME="
set "WIN_CORP="
set "WIN_PASS=12345678"
set "_PASS_SET="
set "WIN_TIMEZONE=China Standard Time"
set "WIN_LABEL=WIN"
set "WIN_TEMP=C:\TEMP"
set "WIN_KEY=auto"
set "WIN_KMS_HOST=kms.03k.org"
set "UWF_OVERLAY_MB="
set "WIN_DRIVERS="
call :load_env "%SD%\setup.env"
if exist "%TEMP%\oponwin_elev.env" (call :load_env "%TEMP%\oponwin_elev.env" & del /f /q "%TEMP%\oponwin_elev.env" >nul 2>&1)
for %%v in (%_ALL_ENV_VARS%) do if defined _ENV_%%v set "%%v=!_ENV_%%v!"
if defined _ENV_WIN_PASS set "_PASS_SET=1"
for %%v in (WIN_HOST WIN_KEY WIN_KMS_HOST UWF_OVERLAY_MB) do if defined %%v set "%%v=!%%v: =!"

set "BUILD="
for /f "tokens=3" %%b in ('reg query "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion" /v CurrentBuild 2^>nul') do set "BUILD=%%b"
set "EDITION="
for /f "tokens=3" %%e in ('reg query "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion" /v EditionID 2^>nul') do set "EDITION=%%e"
set "IS_WIN11=0"
if defined BUILD if %BUILD% GEQ 22000 set "IS_WIN11=1"

set "KEY_AUTO=0"
set "KEY_SWITCH=0"
if /i "%WIN_KEY%"=="auto" (
  set "KEY_AUTO=1"
  set "WIN_KEY="
  for %%e in (EnterpriseS IoTEnterpriseS) do if /i "%EDITION%"=="%%e" (
    if defined BUILD if %BUILD% GEQ 26100 (set "WIN_KEY=KBN8V-HFGQ4-MGXVD-347P6-PDQGT" & if /i "%EDITION%"=="EnterpriseS" set "KEY_SWITCH=1") else (set "WIN_KEY=M7XTQ-FN8P6-TTKYV-9D4CC-J462D")
  )
  if /i "%EDITION%"=="Professional" set "WIN_KEY=W269N-WFGWX-YVC9B-4J6C9-T83GX"
  if /i "%EDITION%"=="Enterprise" set "WIN_KEY=NPPR9-FWDCX-D2C8J-H872K-2YT43"
  if not defined WIN_KEY set "WIN_KMS_HOST="
)

set "UWF_INSTALLED=0"
if exist "%SystemRoot%\System32\uwfmgr.exe" set "UWF_INSTALLED=1"
set "DEF_UWF=N"

set "UI_CULTURE="
set "IS_VM=0"
set "UWF_STATE=none"
set "MISSING_DRV=1"
for /f "tokens=1-4 delims=|" %%a in ('powershell -NoProfile -Command "$c=Get-CimInstance Win32_ComputerSystem -EA SilentlyContinue; $v=if(($c.Manufacturer+' '+$c.Model) -match 'VMware|QEMU|Thufur|Virtual|KVM|Bochs|Parallels|Xen|Hyper-V'){1}else{0}; $u='none'; if($env:UWF_INSTALLED -eq '1'){$f=Get-CimInstance -Namespace root\standardcimv2\embedded -ClassName UWF_Filter -EA SilentlyContinue; $u=if(-not $f){'unknown'}elseif($f.CurrentEnabled -and -not $f.NextEnabled){'disabling'}elseif($f.CurrentEnabled){'on'}elseif($f.NextEnabled){'pending'}else{'off'}}; $md=if(@(Get-CimInstance Win32_PnPEntity -Filter 'ConfigManagerErrorCode=28 OR ConfigManagerErrorCode=1 OR ConfigManagerErrorCode=18' -EA SilentlyContinue).Count -gt 0){1}else{0}; $ui=(Get-WinUILanguageOverride).Name; if(-not $ui){$ui=@((Get-ItemProperty 'HKCU:\Control Panel\Desktop' -Name PreferredUILanguages -EA 0).PreferredUILanguages)[0]}; if(-not $ui){$ui=(Get-Culture).Name}; $ui+'|'+$v+'|'+$u+'|'+$md" 2^>nul') do (
  set "UI_CULTURE=%%a"
  set "IS_VM=%%b"
  set "UWF_STATE=%%c"
  set "MISSING_DRV=%%d"
)
if exist "%SD%\vmware-tools" set "IS_VM=1"
if exist "%SD%\thufur-tools" set "IS_VM=1"

set "IS_ZH=0"
if /i "%UI_CULTURE:~0,2%"=="zh" set "IS_ZH=1"
if /i "%LANG_OVR%"=="zh" set "IS_ZH=1"
if /i "%LANG_OVR%"=="en" set "IS_ZH=0"
set "NEED_ZH=0"
if "%IS_WIN11%"=="1" if /i not "%UI_CULTURE%"=="zh-CN" set "NEED_ZH=1"
if "%UWF_STATE%"=="off" set "DEF_UWF=Y"

set "SKIP_ASK=0"
if /i "%AUTO%"=="/y" set "SKIP_ASK=1"
if "%IS_ZH%"=="1" (
  set "UWF_LABEL=未安装"
  if "%UWF_STATE%"=="unknown" set "UWF_LABEL=状态未知（可能需重启完成安装）"
  if "%UWF_STATE%"=="off" set "UWF_LABEL=已安装未启用"
  if "%UWF_STATE%"=="pending" set "UWF_LABEL=已安装待重启启用"
  if "%UWF_STATE%"=="disabling" set "UWF_LABEL=已关闭，待重启生效"
  if "%UWF_STATE%"=="on" set "UWF_LABEL=已启用（只读保护中）"
  echo 当前机器: %COMPUTERNAME% ^(虚拟机: %IS_VM%, 版本: %BUILD%, SKU: %EDITION%, UWF: !UWF_LABEL!^) ^|^| 语言: %UI_CULTURE%
  if "%SKIP_ASK%"=="0" echo 按回车使用默认值，输入 y/n 选择，或输入 a 接受全部剩余默认项。
) else (
  set "UWF_LABEL=not installed"
  if "%UWF_STATE%"=="unknown" set "UWF_LABEL=unknown (reboot may be pending)"
  if "%UWF_STATE%"=="off" set "UWF_LABEL=installed, disabled"
  if "%UWF_STATE%"=="pending" set "UWF_LABEL=installed, pending reboot"
  if "%UWF_STATE%"=="disabling" set "UWF_LABEL=disabled, pending reboot"
  if "%UWF_STATE%"=="on" set "UWF_LABEL=active (read-only)"
  echo Machine: %COMPUTERNAME% ^(VM: %IS_VM%, Build: %BUILD%, Edition: %EDITION%, UWF: !UWF_LABEL!^) ^|^| UI: %UI_CULTURE%
  if "%SKIP_ASK%"=="0" echo Press Enter for default, y/n to choose, or a to accept all remaining defaults.
)
if "%UWF_STATE%"=="disabling" (
  if "%IS_ZH%"=="1" (
    echo [WARN] UWF 已标记关闭但尚未重启，本次对 C 盘的更改仍会丢失。请重启后再运行 setup.cmd。
  ) else (
    echo [WARN] UWF is marked disabled but reboot is pending; changes to C: will still be discarded. Reboot and re-run setup.cmd.
  )
)
if not "%UWF_STATE%"=="on" goto uwf_banner_done
if "%IS_ZH%"=="1" goto uwf_on_zh
echo [WARN] UWF read-only protection is active; changes to C: will be discarded on reboot.
echo   To service: 1. uwfmgr filter disable  2. reboot  3. re-run setup.cmd
echo   To re-protect: uwfmgr filter enable ^&^& shutdown /r /t 0
goto uwf_on_ask
:uwf_on_zh
echo [WARN] UWF 只读保护已启用，本次对 C 盘的更改重启后会丢失。
echo   维护步骤: 1. uwfmgr filter disable  2. 重启  3. 重跑 setup.cmd
echo   恢复保护: uwfmgr filter enable ^&^& shutdown /r /t 0
:uwf_on_ask
if "%SKIP_ASK%"=="1" goto uwf_banner_done
set "UWF_DIS="
if "%IS_ZH%"=="1" (set /p "UWF_DIS=  是否现在关闭 UWF 保护并退出（需重启后生效）？[y/N]: ") else (set /p "UWF_DIS=  Disable UWF now and exit (takes effect after reboot)? [y/N]: ")
if defined UWF_DIS set "UWF_DIS=!UWF_DIS: =!"
if not defined UWF_DIS goto uwf_banner_done
if /i not "!UWF_DIS:~0,1!"=="y" goto uwf_banner_done
uwfmgr filter disable >nul
if errorlevel 1 (
  if "%IS_ZH%"=="1" (echo   [WARN] uwfmgr filter disable 失败。) else (echo   [WARN] uwfmgr filter disable failed.)
  goto uwf_banner_done
)
if "%IS_ZH%"=="1" (echo   已关闭 UWF，请重启后再运行 setup.cmd。) else (echo   UWF disabled. Reboot and re-run setup.cmd.)
pause
exit /b 0
:uwf_banner_done

call :ask OPT_AUTOLOGON Y "1) 自动登录 + 静默 UAC + 禁用锁屏" "开机直达桌面，免 UAC 提权弹窗" "公用电脑本地提权门槛降低" "1) AutoLogon + Silent UAC + Disable LockScreen" "Zero login or UAC elevation prompts" "Lower local privilege barrier on shared machines"
if /i not "%OPT_AUTOLOGON%"=="Y" goto ask_pass_done
if defined _PASS_SET goto ask_pass_done
if "%SKIP_ASK%"=="1" goto ask_pass_done
set "PASS_IN="
if "%IS_ZH%"=="1" goto ask_pass_zh
set /p "PASS_IN=   AutoLogon password [Enter = default %WIN_PASS%, - = blank]: "
goto ask_pass_apply
:ask_pass_zh
set /p "PASS_IN=   自动登录密码 [回车 = 默认 %WIN_PASS%，输入 - 表示空密码]: "
:ask_pass_apply
if defined PASS_IN (
  if "!PASS_IN!"=="-" (set "WIN_PASS=") else (set "WIN_PASS=!PASS_IN!")
)
:ask_pass_done
call :ask OPT_PWR Y "2) 高性能电源计划 + 禁用休眠" "释放与内存等大的 hiberfil.sys 并防止自动休眠断连" "笔记本功耗偏高且无法休眠" "2) High Performance Power + Disable Hibernate" "Saves RAM-sized hiberfil.sys and prevents sleep interrupts" "Higher power usage on laptops, no hibernate state"
call :ask OPT_NOPAGE Y "3) 禁用虚拟内存页面文件 (pagefile.sys)" "节省磁盘空间并减少 SSD 写入" "8GB 以下小内存高负载时可能内存不足" "3) Disable Pagefile (pagefile.sys)" "Saves disk space and SSD writes" "Low-RAM (under 8GB) systems may OOM under heavy load"
call :ask OPT_DESKTOP Y "4a) 纯蓝桌面 + 4 个经典桌面图标与自动排列布局" "清爽纯蓝背景、显示此电脑等 4 图标（不含控制面板）并自动排列" "会替换壁纸、删除桌面 Edge 快捷方式并重置图标位置" "4a) Solid Blue Desktop + Classic Icons & Layout" "Clean solid blue wallpaper, 4 classic desktop icons (no Control Panel), auto-arranged layout" "Replaces wallpaper, removes Edge shortcut, resets desktop icon positions"
call :ask OPT_TASKPIN Y "4b) 任务栏固定图标（资源管理器、记事本、CMD、Edge）" "任务栏开箱即用常用工具快捷方式" "会覆盖现有任务栏固定图标" "4b) Taskbar Pinned Icons (Explorer, Notepad, CMD, Edge)" "Ready-to-use classic shortcuts pinned to the taskbar" "Overwrites existing taskbar pinned items"
call :ask OPT_TASKUI Y "4c) 任务栏布局 + 视觉性能精简" "任务栏左对齐、托盘图标全显、关闭动画/透明/Copilot" "会关闭视觉特效、Aero 预览、搜索建议与 Copilot" "4c) Taskbar Layout + Visual Performance Tweaks" "Left-aligned taskbar, full tray icons, no animations/transparency/Copilot" "Disables visual effects, Aero Peek, search suggestions and Copilot"
call :ask OPT_EXPLORER Y "4d) 资源管理器视图偏好 (setup.reg) + Win11 传统右键菜单" "展开左侧导航窗格、显示状态栏、统一文件夹视图并恢复 Win11 传统右键菜单" "会重置自定义文件夹视图并隐藏已知文件扩展名" "4d) File Explorer View Preferences (setup.reg) + Win11 Classic Context Menu" "Expands nav pane, shows status bar, consistent folder view and classic Win11 context menu" "Resets custom Explorer folder views and hides known file extensions"
call :ask OPT_PINYIN Y "4e) 微软拼音基础偏好 (setup.reg)" "开启云候选、动态调频与自学习，关闭贴纸推荐" "微软拼音会发起云候选词查询" "4e) Microsoft Pinyin IME Preferences (setup.reg)" "Enables cloud candidates, dynamic ranking, self-learning; disables stickers" "Enables cloud candidate queries in Microsoft Pinyin"
call :ask OPT_SHUANGPIN N "5) 启用微软拼音双拼方案" "习惯双拼的用户中文输入更高效" "关闭前会取代常规全拼输入" "5) Microsoft Pinyin Double Pinyin (Shuangpin)" "Faster Chinese typing if you use Shuangpin layout" "Breaks normal Full Pinyin (Quanpin) input until disabled"
set "DEF_RDP=Y"
if "%IS_VM%"=="1" set "DEF_RDP=N"
call :ask OPT_RDP %DEF_RDP% "6) 启用远程桌面 (RDP)" "支持局域网或宿主机直接图形远程控制" "会开放 TCP 3389 监听端口" "6) Enable Remote Desktop (RDP)" "Direct GUI remote control over LAN/VM" "Opens TCP 3389 listener"
if not defined OPT_GUEST set "OPT_GUEST=Y"
set "OPT_GUEST=%OPT_GUEST: =%"
if "%OPT_GUEST%"=="1" set "OPT_GUEST=Y"
if "%OPT_GUEST%"=="0" set "OPT_GUEST=N"
set "DEF_DRIVERS=Y"
if "%MISSING_DRV%"=="0" set "DEF_DRIVERS=N"
if "%UWF_STATE%"=="off" set "DEF_DRIVERS=N"
if not defined WIN_DRIVERS if exist "D:\Drivers\" set "WIN_DRIVERS=D:\Drivers"
if defined WIN_DRIVERS goto drv_ask_found
if "%IS_VM%"=="1" goto drv_skip
if "%DEF_DRIVERS%"=="N" goto drv_skip
if defined OPT_DRIVERS goto drv_ask_done
if "%SKIP_ASK%"=="1" goto drv_skip
echo.
set "DRV_IN="
if "%IS_ZH%"=="1" goto drv_prompt_zh
echo 6b) Install local drivers (D:\Drivers not found)
set /p "DRV_IN=   Enter driver folder path (Enter to skip): "
goto drv_prompt_done
:drv_prompt_zh
echo 6b) 离线安装本地驱动（未找到 D:\Drivers）
set /p "DRV_IN=   输入本地驱动文件夹路径（直接回车跳过）: "
:drv_prompt_done
if defined DRV_IN set "DRV_IN=!DRV_IN:"=!"
if defined DRV_IN if "!DRV_IN:~-1!"=="\" set "DRV_IN=!DRV_IN:~0,-1!"
if not defined DRV_IN goto drv_skip
set "WIN_DRIVERS=!DRV_IN!"
set "OPT_DRIVERS=Y"
goto drv_ask_done
:drv_ask_found
if "%WIN_DRIVERS:~-1%"=="\" set "WIN_DRIVERS=%WIN_DRIVERS:~0,-1%"
call :ask OPT_DRIVERS %DEF_DRIVERS% "6b) 离线安装本地驱动 (%WIN_DRIVERS%)" "批量安装目录下所有 .inf 纯驱动，网卡就绪后便于自动装 OpenSSH 与激活" "会扫描并安装该目录下匹配本机硬件的全部驱动" "6b) Install local drivers (%WIN_DRIVERS%)" "Bulk-installs matching .inf drivers so networking works before OpenSSH & activation" "Installs all matching drivers found under this folder"
goto drv_ask_done
:drv_skip
if not defined OPT_DRIVERS set "OPT_DRIVERS=N"
:drv_ask_done
call :ask OPT_SMB Y "6c) 启用局域网 SMB 管理共享 (C$/D$)" "允许本地管理员从局域网挂载 C$/D$ 并放行文件共享" "会在局域网开放管理共享与 TCP 445 端口" "6c) Enable LAN SMB Admin Shares (C$/D$)" "Allows local admin accounts to mount C$/D$ over LAN and enables File Sharing" "Exposes admin shares and TCP 445 on LAN"
call :ask OPT_SSH Y "7) 启用 OpenSSH 服务 (+ authorized_keys)" "支持终端免密登录与 SCP 文件传输" "会开放 TCP 22 监听端口" "7) Enable OpenSSH Server (+ authorized_keys)" "Passwordless terminal and SCP access" "Opens TCP 22 listener"
call :ask OPT_TELNET Y "8) 启用 Telnet 客户端" "方便快速测试端口与调试老旧网络设备" "安装传统明文客户端组件" "8) Enable Telnet Client" "Handy for quick port and legacy device debugging" "Installs legacy unencrypted client feature"
call :ask OPT_NOFW Y "9) 关闭 Windows 防火墙（全部配置文件）" "局域网与虚拟机开发测试零拦截" "直接暴露在公网或不可信网络时缺少主机防火墙" "9) Disable Windows Firewall (All Profiles)" "Zero inbound blocking for LAN/VM dev and testing" "No host firewall if directly exposed to untrusted/public networks"
call :ask OPT_NODEF Y "10) 禁用 Windows Defender" "消除实时扫描 CPU/磁盘占用与误报" "关闭系统自带实时防病毒保护" "10) Disable Windows Defender" "Zero AV CPU/disk spikes and no false positives" "No built-in real-time antivirus protection"
call :ask OPT_NOWU Y "11) 禁用 Windows Update 自动更新" "杜绝后台下载与意外强制重启" "不再自动接收系统安全补丁" "11) Disable Windows Update" "No background downloads or unexpected forced reboots" "No automatic security patches"
call :ask OPT_SPACE Y "12) 释放磁盘空间（关保留存储/还原/WinRE + 清理 WinSxS）" "可节省约 8-10GB 磁盘空间" "无系统还原点与 WinRE 恢复环境" "12) Reclaim Disk Space (disable ReservedStorage/Restore/WinRE + clean WinSxS)" "Saves ~8-10GB disk space" "No System Restore points or WinRE recovery environment"
call :ask OPT_COMPACT N "12b) 启用 CompactOS 系统压缩" "额外节省约 1.5-2GB 空间（适合 16GB 小盘）" "增加安装耗时并带来轻微 CPU 解压开销" "12b) Enable CompactOS System Compression" "Saves ~1.5-2GB extra disk space (useful on 16GB drives)" "Adds setup time and slight CPU decompression overhead"
call :ask OPT_CLEAN Y "12c) 清理临时目录、PerfLogs、Windows.old 与通知数据库" "清理安装残留与临时文件，释放空间" "会删除 C:\Windows.old（覆盖升级后无法回退旧系统）" "12c) Clean Temp Folders, PerfLogs, Windows.old and Notification DB" "Frees leftover install/temp files and resets stale notifications" "Deletes C:\Windows.old (cannot roll back an in-place upgrade)"
call :ask OPT_TELEMETRY Y "13) 禁用遥测、后台/Edge 策略、非必要服务与 FOD" "降低内存占用与后台唤醒频率" "会移除快速助手、人脸登录、数学识别与步骤记录器" "13) Disable Telemetry, Cloud/BG Policies, Extra Services and Unused FODs" "Lower RAM usage and fewer background wakeups" "Removes QuickAssist, HelloFace, MathRecognizer, StepsRecorder"
call :ask OPT_UWF %DEF_UWF% "13b) 启用 UWF 内存只读还原保护（Enterprise/IoT/LTSC）" "写入仅驻留内存、重启自动还原（两阶段启用，缓存自适应）" "仅限 Enterprise/IoT/LTSC，开启后 C 盘重启不保留更改" "13b) Enable UWF RAM Overlay Read-Only Protection (Enterprise/IoT/LTSC)" "Writes stay in RAM and reset on reboot (2-phase setup, auto-sized)" "Requires Enterprise/IoT/LTSC; changes on C: are discarded on reboot"
set "DEF_SEARCH=Y"
if /i "%OPT_UWF%"=="Y" set "DEF_SEARCH=N"
call :ask OPT_SEARCH %DEF_SEARCH% "13c) 启用 Windows 搜索索引 (WSearch)" "开始菜单即搜即得且不做全盘重索引" "后台索引会占用少量内存与磁盘写入" "13c) Enable Windows Search Index (WSearch, Start Menu + Users)" "Instant Start Menu search without full-drive indexing" "Background indexing uses extra RAM and disk writes"
call :ask OPT_ONEDRIVE Y "14) 卸载并禁用 OneDrive" "彻底移除 OneDrive 同步组件与侧边栏入口" "无法使用系统内置 OneDrive 同步" "14) Uninstall and Disable OneDrive" "Removes OneDrive sync agent and Explorer clutter" "Built-in OneDrive sync unavailable"
call :ask OPT_APPX Y "15) 精简消费级预装 AppX 应用（Home/Pro 收益大，LTSC 极少）" "净化开始菜单，Home/Pro 可省 1-2GB" "卸载预装消费级应用（保留终端/记事本/商店）" "15) Remove Consumer AppX Bloat (main benefit on Home/Pro; minimal on LTSC)" "Cleaner Start menu, saves ~1-2GB on Home/Pro" "Removes preinstalled consumer apps (keeps Terminal/Notepad/Store)"
if "%NEED_ZH%"=="1" (call :ask OPT_ZH Y "16) 安装简体中文语言包并切换系统/界面语言" "启用完整中文界面与微软拼音输入法" "需要联网下载（约 1-3 分钟）并重启" "16) Install zh-CN Language Pack and switch UI/system locale to Chinese" "Full Chinese UI and Microsoft Pinyin IME" "Requires internet (~1-3 min download) and reboot") else if not defined OPT_ZH set "OPT_ZH=N"
if /i "%OPT_ZH%"=="Y" (call :ask OPT_ZH_FEAT N "16b) 附加安装中文手写、语音识别、TTS 与 OCR" "支持中文手写输入、语音与文字识别" "额外下载约 500MB-1GB 且安装更慢" "16b) Also install extra zh-CN Features (Handwriting, Speech, TTS, OCR)" "Enables Chinese handwriting, voice recognition, TTS and OCR" "Adds ~500MB-1GB download and much longer install time") else if not defined OPT_ZH_FEAT set "OPT_ZH_FEAT=N"

echo.
echo Plan: AutoLogon=%OPT_AUTOLOGON% Pwr=%OPT_PWR% NoPage=%OPT_NOPAGE% Desktop=%OPT_DESKTOP% TaskPin=%OPT_TASKPIN% TaskUI=%OPT_TASKUI% Explorer=%OPT_EXPLORER% Pinyin=%OPT_PINYIN% Shuangpin=%OPT_SHUANGPIN%
echo       RDP=%OPT_RDP% SMB=%OPT_SMB% Drivers=%OPT_DRIVERS% SSH=%OPT_SSH% Telnet=%OPT_TELNET% NoFW=%OPT_NOFW% NoDef=%OPT_NODEF% NoWU=%OPT_NOWU% Space=%OPT_SPACE% Compact=%OPT_COMPACT% Clean=%OPT_CLEAN%
echo       Telemetry=%OPT_TELEMETRY% UWF=%OPT_UWF% Search=%OPT_SEARCH% NoOneDrive=%OPT_ONEDRIVE% NoAppX=%OPT_APPX% zh-CN=%OPT_ZH% zh-Feat=%OPT_ZH_FEAT%

echo.
echo [1/12] Base system
if defined WIN_HOST if /i not "%WIN_HOST%"=="%COMPUTERNAME%" (
  echo   Renaming computer to "%WIN_HOST%"...
  powershell -NoProfile -Command "Rename-Computer -NewName $env:WIN_HOST -Force" >nul 2>&1
)
net user "%WIN_USER%" >nul 2>&1 || (if defined USERNAME net user "%USERNAME%" >nul 2>&1 && set "WIN_USER=%USERNAME%")
if defined WIN_NAME (
  reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion" /v RegisteredOwner /t REG_SZ /d "%WIN_NAME%" /f >nul
  net user "%WIN_USER%" /fullname:"%WIN_NAME%" >nul 2>&1
)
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

echo [2/12] AutoLogon + silent UAC + NoLockScreen (%OPT_AUTOLOGON%)
if /i not "%OPT_AUTOLOGON%"=="Y" goto step3
set "WL=HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon"
set "AUTOLOGON_DOM=%COMPUTERNAME%"
if defined WIN_HOST set "AUTOLOGON_DOM=%WIN_HOST%"
net user "%WIN_USER%" >nul 2>&1 && (
  reg add "%WL%" /v AutoAdminLogon /t REG_SZ /d "1" /f >nul
  reg add "%WL%" /v DefaultUserName /t REG_SZ /d "%WIN_USER%" /f >nul
  reg add "%WL%" /v DefaultPassword /t REG_SZ /d "%WIN_PASS%" /f >nul
  reg add "%WL%" /v DefaultDomainName /t REG_SZ /d "%AUTOLOGON_DOM%" /f >nul
  reg delete "%WL%" /v AutoLogonCount /f >nul 2>&1
  reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\PasswordLess\Device" /v DevicePasswordLessBuildVersion /t REG_DWORD /d 0 /f >nul 2>&1
) || echo   [WARN] Local user "%WIN_USER%" not found; skipping AutoLogon.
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
if "%IS_VM%"=="1" set "MON_TIMEOUT=0"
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
echo [4/12] Solid blue desktop (%OPT_DESKTOP%)
if /i not "%OPT_DESKTOP%"=="Y" goto step5
reg delete "HKCU\Control Panel\Desktop" /v TranscodedImageCache /f >nul 2>&1
del /f /q "%APPDATA%\Microsoft\Windows\Themes\TranscodedWallpaper" >nul 2>&1
del /f /q "%APPDATA%\Microsoft\Windows\Themes\CachedFiles\*" >nul 2>&1
reg add "HKCU\Control Panel\Desktop" /v WallPaper /t REG_SZ /d "" /f >nul
reg add "HKCU\Control Panel\Desktop" /v WallpaperStyle /t REG_SZ /d "10" /f >nul
reg add "HKCU\Control Panel\Desktop" /v TileWallpaper /t REG_SZ /d "0" /f >nul
reg add "HKCU\Control Panel\Colors" /v Background /t REG_SZ /d "0 99 177" /f >nul
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Wallpapers" /v BackgroundType /t REG_DWORD /d 1 /f >nul
powershell -NoProfile -Command "Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; [ComImport,Guid(\"B92B56A9-8B55-4E14-9A89-0199BBB6F93B\"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)] public interface IDW { void SetWallpaper([MarshalAs(UnmanagedType.LPWStr)] string m,[MarshalAs(UnmanagedType.LPWStr)] string w); [return:MarshalAs(UnmanagedType.LPWStr)] string GetWallpaper([MarshalAs(UnmanagedType.LPWStr)] string m); [return:MarshalAs(UnmanagedType.LPWStr)] string GetMonitorDevicePathAt(uint i); uint GetMonitorDevicePathCount(); void GetMonitorRECT([MarshalAs(UnmanagedType.LPWStr)] string m, out long r); void SetBackgroundColor(uint c); uint GetBackgroundColor(); } public class DW { public static void SetSolid(uint c){ var d=(IDW)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid(\"C2CF3110-460E-4fc1-B9D0-8A1C0C9CC4BD\"))); d.SetWallpaper(null,\"\"); d.SetBackgroundColor(c); } }'; [DW]::SetSolid(0x00B16300)" >nul 2>&1

:step5
echo [5/12] Desktop icons (%OPT_DESKTOP%)
if /i not "%OPT_DESKTOP%"=="Y" goto step6
for %%g in (
  "{645FF040-5081-101B-9F08-00AA002F954E}"
  "{59031a47-3f72-44a7-89c5-5595fe6b30ee}"
  "{F02C1A0D-BE21-4350-88B0-7367FC96EF3C}"
  "{20D04FE0-3AEA-1069-A2D8-08002B30309D}"
) do reg add "HKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel" /v %%g /t REG_DWORD /d 0 /f >nul
reg add "HKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel" /v "{5399E694-6CE5-4D6C-8FCE-1D8870FDCBA0}" /t REG_DWORD /d 1 /f >nul
del /f /q "%PUBLIC%\Desktop\Microsoft Edge.lnk" "%USERPROFILE%\Desktop\Microsoft Edge.lnk" >nul 2>&1

:step6
echo [6/12] Registry tweaks + TaskPin (%OPT_TASKPIN%) + TaskUI (%OPT_TASKUI%) + Explorer (%OPT_EXPLORER%) + Pinyin (%OPT_PINYIN%)
set "ANY_REG=N"
for %%o in (%OPT_DESKTOP% %OPT_TASKPIN% %OPT_TASKUI% %OPT_EXPLORER% %OPT_PINYIN%) do if /i "%%o"=="Y" set "ANY_REG=Y"
if /i "%ANY_REG%"=="Y" if exist "%SD%\setup.reg" (
  powershell -NoProfile -Command "$p=Join-Path $env:SD 'setup.reg'; $out=@('Windows Registry Editor Version 5.00',''); $sec=''; $keep=$false; $tb='^\x22(Taskbar|DisablePreviewDesktop)'; foreach($l in Get-Content -Path $p){ if($l -match '^\[(.+)\]$'){ $sec=$Matches[1]; $keep=$false; if($sec -match '\\Explorer\\Advanced$'){$keep=($env:OPT_EXPLORER -eq 'Y' -or $env:OPT_TASKUI -eq 'Y')} elseif($sec -match '\\(DetailsContainer|Explorer\\Streams($|\\0$|\\Defaults$))$'){$keep=($env:OPT_EXPLORER -eq 'Y')} elseif($sec -match '\\(Streams\\Desktop|Shell\\Bags\\1\\Desktop)$'){$keep=($env:OPT_DESKTOP -eq 'Y')} elseif($sec -match '\\Explorer\\Taskband($|\\)'){$keep=($env:OPT_TASKPIN -eq 'Y')} elseif($sec -match '\\InputMethod\\Settings\\CHS$'){$keep=($env:OPT_PINYIN -eq 'Y')}; if($keep){$out+=$l} } elseif($keep){ if($sec -match '\\Explorer\\Advanced$'){ if($l -match $tb){if($env:OPT_TASKUI -eq 'Y'){$out+=$l}} elseif($l -eq '' -or $env:OPT_EXPLORER -eq 'Y'){$out+=$l} } else {$out+=$l} } }; Set-Content -Path (Join-Path $env:TEMP 'oponwin_sel.reg') -Value $out -Encoding Unicode"
  if exist "%TEMP%\oponwin_sel.reg" (
    reg import "%TEMP%\oponwin_sel.reg"
    del /f /q "%TEMP%\oponwin_sel.reg" >nul 2>&1
  )
)
if /i "%OPT_EXPLORER%"=="Y" if "%IS_WIN11%"=="1" reg add "HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32" /ve /t REG_SZ /d "" /f >nul
if /i "%OPT_TASKPIN%"=="Y" powershell -NoProfile -Command "$ws=New-Object -ComObject WScript.Shell; $d=Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar'; New-Item -ItemType Directory -Path $d -Force|Out-Null; Remove-Item (Join-Path $d 'Run.lnk') -Force -EA SilentlyContinue; $items=@(@('Command Prompt.lnk','$env:SystemRoot\System32\cmd.exe','',''),@('File Explorer.lnk','$env:SystemRoot\explorer.exe','',''),@('Notepad.lnk','$env:SystemRoot\System32\notepad.exe','','')); foreach($i in $items){$s=$ws.CreateShortcut((Join-Path $d $i[0])); $s.TargetPath=$ExecutionContext.InvokeCommand.ExpandString($i[1]); if($i[2]){$s.Arguments=$i[2]}; if($i[3]){$s.IconLocation=$ExecutionContext.InvokeCommand.ExpandString($i[3])}; if($i[0] -eq 'File Explorer.lnk'){$s.WindowStyle=3}; $s.Save()}; $edge=@((Join-Path ${env:ProgramFiles(x86)} 'Microsoft\Edge\Application\msedge.exe'),(Join-Path $env:ProgramFiles 'Microsoft\Edge\Application\msedge.exe'))|Where-Object{Test-Path $_}|Select-Object -First 1; if($edge){$s=$ws.CreateShortcut((Join-Path $d 'Microsoft Edge.lnk')); $s.TargetPath=$edge; $s.Save()}" >nul 2>&1
if /i "%OPT_TASKUI%"=="Y" (
  reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Search" /v SearchboxTaskbarMode /t REG_DWORD /d 1 /f >nul
  reg add "HKCU\Software\Policies\Microsoft\Windows\Explorer" /v DisableSearchBoxSuggestions /t REG_DWORD /d 1 /f >nul
  reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer" /v EnableAutoTray /t REG_DWORD /d 0 /f >nul
  reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" /v NoAutoTrayNotify /t REG_DWORD /d 1 /f >nul
  powershell -NoProfile -Command "$ni='HKCU:\Control Panel\NotifyIconSettings'; if(Test-Path $ni){Get-ChildItem $ni|ForEach-Object{New-ItemProperty -Path $_.PSPath -Name IsPromoted -PropertyType DWord -Value 1 -Force|Out-Null}}" >nul 2>&1
  for %%v in (TaskbarAnimations ListviewAlphaSelect ListviewShadow) do reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v %%v /t REG_DWORD /d 0 /f >nul
  if "%IS_WIN11%"=="1" (
    for %%v in (TaskbarAl TaskbarDa) do reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v %%v /t REG_DWORD /d 0 /f >nul 2>&1
    reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot" /v TurnOffWindowsCopilot /t REG_DWORD /d 1 /f >nul
  )
  reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" /v EnableTransparency /t REG_DWORD /d 0 /f >nul
  reg add "HKCU\Control Panel\Desktop\WindowMetrics" /v MinAnimate /t REG_SZ /d "0" /f >nul
  reg add "HKCU\Control Panel\Desktop" /v UserPreferencesMask /t REG_BINARY /d 9012038010000000 /f >nul
  reg add "HKCU\Software\Microsoft\Windows\DWM" /v EnableAeroPeek /t REG_DWORD /d 0 /f >nul
  for %%v in (ContentDeliveryAllowed FeatureManagementEnabled) do reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v %%v /t REG_DWORD /d 0 /f >nul
)
set "NEED_SHELL_RESTART=N"
for %%o in (%OPT_DESKTOP% %OPT_TASKPIN% %OPT_TASKUI% %OPT_EXPLORER%) do if /i "%%o"=="Y" set "NEED_SHELL_RESTART=Y"
if /i "%NEED_SHELL_RESTART%"=="Y" (
  powershell -NoProfile -Command "$wl='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'; Set-ItemProperty -Path $wl -Name AutoRestartShell -Value 0 -EA SilentlyContinue; Stop-Process -Name explorer -Force -EA SilentlyContinue; Start-Sleep -Milliseconds 600; if($env:OPT_DESKTOP -eq 'Y'){$k='HKCU:\Software\Microsoft\Windows\Shell\Bags\1\Desktop'; if(-not(Test-Path $k)){New-Item -Path $k -Force|Out-Null}; $c=(Get-ItemProperty -Path $k -Name FFlags -EA SilentlyContinue).FFlags; if($null -eq $c){$c=0x40200224}; New-ItemProperty -Path $k -Name FFlags -PropertyType DWord -Value ($c -bor 1) -Force|Out-Null}; Set-ItemProperty -Path $wl -Name AutoRestartShell -Value 1 -EA SilentlyContinue; Start-Process explorer.exe" >nul 2>&1
)

if /i "%OPT_SHUANGPIN%"=="Y" reg add "HKCU\Software\Microsoft\InputMethod\Settings\CHS" /v "Enable Double Pinyin" /t REG_DWORD /d 1 /f >nul

echo [7/12] Guest Tools (%OPT_GUEST%) + Drivers (%OPT_DRIVERS%) + RDP (%OPT_RDP%) + SMB (%OPT_SMB%) + Firewall off (%OPT_NOFW%)
set "DEFER_THT=0"
if /i not "%OPT_GUEST%"=="Y" goto local_drivers
set "VMT="
for %%e in (setup64.exe setup.exe) do if not defined VMT if exist "%SD%\vmware-tools\%%e" set "VMT=%SD%\vmware-tools\%%e"
if not defined VMT goto thufur_tools
sc query VMTools >nul 2>&1 && goto thufur_tools
echo   Installing VMware Tools silently...
start /wait "" "%VMT%" /s /v"/qn REBOOT=ReallySuppress"
for /l %%i in (1,1,30) do (
  sc query VMTools >nul 2>&1 && (ipconfig 2>nul | findstr /i "IPv4" | findstr /v "169.254." >nul) && goto thufur_tools
  timeout /t 2 /nobreak >nul
)
:thufur_tools
set "THT="
set "THT_AGENT="
set "DEFER_THT=0"
if exist "%SD%\thufur-tools\setup.exe" set "THT=%SD%\thufur-tools\setup.exe"
if /i "%PROCESSOR_ARCHITECTURE%"=="ARM64" if exist "%SD%\thufur-tools\windows\arm64\thufur-agent.exe" set "THT_AGENT=%SD%\thufur-tools\windows\arm64\thufur-agent.exe"
if /i "%PROCESSOR_ARCHITECTURE%"=="AMD64" if exist "%SD%\thufur-tools\windows\x64\thufur-agent.exe" set "THT_AGENT=%SD%\thufur-tools\windows\x64\thufur-agent.exe"
if not defined THT if not defined THT_AGENT goto local_drivers
set "THT_OK=0"
sc query ThufurAgent >nul 2>&1 && (
  pnputil /enum-drivers 2>nul | findstr /i "thufur.inf" >nul && set "THT_OK=1"
  if /i "%PROCESSOR_ARCHITECTURE%"=="ARM64" (
    pnputil /enum-drivers 2>nul | findstr /i "thufur-net.inf" >nul || set "THT_OK=0"
  )
)
if "%THT_OK%"=="1" goto local_drivers
reg query "HKLM\SYSTEM\CurrentControlSet\Control" /v SystemStartOptions 2>nul | findstr /i "TESTSIGNING" >nul
if errorlevel 1 (
  echo   Test Mode not active in running kernel; deferring Thufur Tools to end of setup...
  set "DEFER_THT=1"
  goto local_drivers
)
echo   Installing Thufur Tools silently...
if defined THT_AGENT (
  start /wait "" "%THT_AGENT%" install /quiet
) else (
  start /wait "" "%THT%" /quiet
)
echo   Waiting for network ready...
for /l %%i in (1,1,20) do (
  sc query ThufurAgent >nul 2>&1 && (ipconfig 2>nul | findstr /i "IPv4" | findstr /v "169.254." >nul) && (curl.exe -sf --connect-timeout 2 --max-time 3 http://www.msftconnecttest.com/connecttest.txt >nul 2>&1) && goto local_drivers
  timeout /t 2 /nobreak >nul
)
sc query ThufurAgent >nul 2>&1 || echo   [WARN] Thufur Tools install did not complete; run "%THT%" manually to inspect.
:local_drivers
if /i not "%OPT_DRIVERS%"=="Y" goto net_ok
if not defined WIN_DRIVERS goto net_ok
if not exist "%WIN_DRIVERS%" (
  echo   [WARN] Driver folder not found: "%WIN_DRIVERS%"
  goto net_ok
)
echo   Installing local drivers from "%WIN_DRIVERS%"...
pnputil /add-driver "%WIN_DRIVERS%\*.inf" /subdirs /install
for /l %%i in (1,1,10) do (
  (ipconfig 2>nul | findstr /i "IPv4" | findstr /v "169.254." >nul) && goto net_ok
  timeout /t 2 /nobreak >nul
)
:net_ok
if /i "%OPT_RDP%"=="Y" (
  reg add "HKLM\SYSTEM\CurrentControlSet\Control\Terminal Server" /v fDenyTSConnections /t REG_DWORD /d 0 /f >nul
  sc config TermService start= demand >nul 2>&1
  net start TermService >nul 2>&1
  netsh advfirewall firewall set rule group="@FirewallAPI.dll,-28752" new enable=Yes >nul 2>&1
) else (
  reg add "HKLM\SYSTEM\CurrentControlSet\Control\Terminal Server" /v fDenyTSConnections /t REG_DWORD /d 1 /f >nul
  sc stop TermService >nul 2>&1
  sc config TermService start= demand >nul 2>&1
)
if /i "%OPT_SMB%"=="Y" (
  reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" /v LocalAccountTokenFilterPolicy /t REG_DWORD /d 1 /f >nul
  reg add "HKLM\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters" /v AutoShareWks /t REG_DWORD /d 1 /f >nul
  sc config LanmanServer start= auto >nul 2>&1
  net start LanmanServer >nul 2>&1
  netsh advfirewall firewall set rule group="@FirewallAPI.dll,-28502" new enable=Yes >nul 2>&1
)
if /i "%OPT_NOFW%"=="Y" netsh advfirewall set allprofiles state off >nul 2>&1

echo [8/12] OpenSSH (%OPT_SSH%) + Telnet (%OPT_TELNET%)
if /i not "%OPT_SSH%"=="Y" goto step8_telnet
sc query sshd >nul 2>&1 && goto ssh_cfg
for %%s in (wuauserv UsoSvc) do sc config %%s start= demand >nul 2>&1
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
powershell -NoProfile -Command "if(-not(Get-InstalledLanguage -Language zh-CN -ErrorAction SilentlyContinue)){sc.exe config wuauserv start= demand | Out-Null; sc.exe config UsoSvc start= demand | Out-Null; if($env:OPT_ZH_FEAT -eq 'Y'){Write-Host '  Installing zh-CN language pack + full features...'; Install-Language zh-CN}else{Write-Host '  Installing zh-CN language pack (UI + BasicTyping)...'; Install-Language zh-CN -ExcludeFeatures; Add-WindowsCapability -Online -Name Language.Basic~~~zh-CN~0.0.1.0 -ErrorAction SilentlyContinue | Out-Null}}; if(Get-InstalledLanguage -Language zh-CN -ErrorAction SilentlyContinue){Set-WinUserLanguageList -LanguageList zh-CN,en-US -Force; Set-WinUILanguageOverride -Language zh-CN; Set-Culture zh-CN; Set-WinHomeLocation -GeoId 45; Set-WinSystemLocale zh-CN; Copy-UserInternationalSettingsToSystem -WelcomeScreen $true -NewUser $true; exit 0}; exit 1"
if not errorlevel 1 goto step9_key
if "%IS_ZH%"=="1" (echo   [WARN] 简体中文语言包安装失败（网络问题或存在待重启组件更新）。) else (echo   [WARN] zh-CN language pack install failed ^(network issue or pending CBS reboot^).)
if /i "%AUTO%"=="/y" goto zh_fail_note
set "ZH_RETRY="
if "%IS_ZH%"=="1" (set /p "ZH_RETRY=  是否立即重试安装简体中文语言包？[Y/n]: ") else (set /p "ZH_RETRY=  Retry zh-CN install now? [Y/n]: ")
if not defined ZH_RETRY goto zh_try
set "ZH_RETRY=!ZH_RETRY: =!"
if /i "!ZH_RETRY:~0,1!"=="y" goto zh_try
:zh_fail_note
if "%IS_ZH%"=="1" (echo   [恢复] 暂跳过中文包继续执行，重启后重新运行 setup.cmd 即可重试。) else (echo   [Recovery] Continuing without zh-CN. Reboot and re-run setup.cmd as Administrator to retry.)
:step9_key
if not defined WIN_KEY if not defined WIN_KMS_HOST goto step10
set "SKIP_ACT=0"
for /f "delims=" %%a in ('powershell -NoProfile -Command "$k=($env:WIN_KEY -replace '.*-',''); $m=($env:KEY_AUTO -ne '1' -or $env:KEY_SWITCH -eq '1'); $p=Get-CimInstance SoftwareLicensingProduct -Filter 'ApplicationId=''55c92734-d682-4d71-983e-d6ec3f16059f'' and PartialProductKey is not null' -EA SilentlyContinue | Where-Object {$_.LicenseStatus -eq 1 -and (-not $m -or -not $k -or $_.PartialProductKey -ieq $k)}; if($p){1}else{0}" 2^>nul') do set "SKIP_ACT=%%a"
if "%SKIP_ACT%"=="1" goto step10
if defined WIN_KEY cscript //nologo "%SystemRoot%\System32\slmgr.vbs" /ipk %WIN_KEY% >nul 2>&1
if defined WIN_KMS_HOST cscript //nologo "%SystemRoot%\System32\slmgr.vbs" /skms %WIN_KMS_HOST% >nul 2>&1
cscript //nologo "%SystemRoot%\System32\slmgr.vbs" /ato >nul 2>&1

:step10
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
echo [11/12] Space (%OPT_SPACE%) + Telemetry/FOD (%OPT_TELEMETRY%) + OneDrive (%OPT_ONEDRIVE%) + AppX (%OPT_APPX%) + UWF (%OPT_UWF%)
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
if /i not "%OPT_TELEMETRY%"=="Y" goto step11_search
reg add "HKLM\SOFTWARE\Microsoft\Windows\Windows Error Reporting" /v Disabled /t REG_DWORD /d 1 /f >nul
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\StorageSense" /v AllowStorageSenseGlobal /t REG_DWORD /d 0 /f >nul
reg add "HKLM\SOFTWARE\Policies\Microsoft\Edge" /v StartupBoostEnabled /t REG_DWORD /d 0 /f >nul
reg add "HKLM\SOFTWARE\Policies\Microsoft\Edge" /v BackgroundModeEnabled /t REG_DWORD /d 0 /f >nul
for %%v in (HideFirstRunExperience NewTabPageHideDefaultTopSites SyncDisabled HomepageIsNewTabPage) do reg add "HKLM\SOFTWARE\Policies\Microsoft\Edge" /v %%v /t REG_DWORD /d 1 /f >nul
for %%v in (NewTabPageContentEnabled NewTabPageQuickLinksEnabled NewTabPageAppLauncherEnabled ShowRecommendationsEnabled ShowMicrosoftRewards EdgeShoppingAssistantEnabled EdgeCollectionsEnabled HubsSidebarEnabled SpotlightExperiencesAndRecommendationsEnabled DefaultBrowserSettingEnabled DiagnosticData PersonalizationReportingEnabled BrowserSignin UserFeedbackAllowed AutofillCreditCardEnabled PromotionalTabsEnabled ShowHomeButton) do reg add "HKLM\SOFTWARE\Policies\Microsoft\Edge" /v %%v /t REG_DWORD /d 0 /f >nul
reg add "HKLM\SOFTWARE\Policies\Microsoft\Edge" /v NewTabPageAllowedBackgroundTypes /t REG_DWORD /d 3 /f >nul
reg add "HKLM\SOFTWARE\Policies\Microsoft\Edge" /v RestoreOnStartup /t REG_DWORD /d 5 /f >nul
powershell -NoProfile -Command "Stop-Process -Name msedge -Force -EA SilentlyContinue; $pf=Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\User Data\Default\Preferences'; if(Test-Path $pf){$j=Get-Content $pf -Raw -Encoding UTF8|ConvertFrom-Json; if(-not $j.ntp){$j|Add-Member -NotePropertyName ntp -NotePropertyValue ([pscustomobject]@{}) -Force}; @{news_feed_display='off';content_visible=$false;hide_default_top_sites=$true;quick_links_options=0;num_personal_suggestions=0;show_greeting=$false;show_image_of_day=$false;show_widgets=$false;background_image_type='off';layout_mode=3}.GetEnumerator()|ForEach-Object{$j.ntp|Add-Member -NotePropertyName $_.Key -NotePropertyValue $_.Value -Force}; if($j.ntp.PSObject.Properties['selected_feed_pivot']){$j.ntp.PSObject.Properties.Remove('selected_feed_pivot')}; [IO.File]::WriteAllText($pf,($j|ConvertTo-Json -Depth 100 -Compress),[Text.UTF8Encoding]::new($false))}" >nul 2>&1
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

:step11_search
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
if /i not "%OPT_APPX%"=="Y" goto step11_uwf
powershell -NoProfile -Command "$re='^(Microsoft\.(BingNews|BingWeather|BingSearch|GetHelp|Getstarted|MicrosoftOfficeHub|MicrosoftSolitaireCollection|People|Todos|WindowsFeedbackHub|XboxApp|XboxGamingOverlay|XboxIdentityProvider|XboxSpeechToTextOverlay|Xbox\.TCUI|YourPhone|ZuneMusic|ZuneVideo|549981C3F5F10|OutlookForWindows)|Clipchamp\.Clipchamp|MicrosoftCorporationII\.QuickAssist|MicrosoftTeams|MSTeams)$'; Get-AppxProvisionedPackage -Online | Where-Object {$_.DisplayName -match $re} | Remove-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Out-Null; Get-AppxPackage -AllUsers | Where-Object {$_.Name -match $re} | Remove-AppxPackage -AllUsers -ErrorAction SilentlyContinue | Out-Null" >nul 2>&1

:step11_uwf
set "UWF_P2=0"
if /i "%OPT_UWF%"=="Y" if "%UWF_INSTALLED%"=="1" set "UWF_P2=1"
if "%UWF_P2%"=="0" (
  if /i "%OPT_SPACE%"=="Y" (
    echo   Cleaning up WinSxS component store...
    dism /online /cleanup-image /startcomponentcleanup /resetbase
  )
  if /i "%OPT_COMPACT%"=="Y" compact /compactos:always
)
if /i not "%OPT_UWF%"=="Y" goto wu_off
if "%UWF_INSTALLED%"=="0" (
  echo   UWF Phase 1: installing UWF feature; reboot and re-run setup.cmd
  dism /online /enable-feature /featurename:Client-UnifiedWriteFilter /all /norestart >nul
  if not "!errorlevel!"=="0" if not "!errorlevel!"=="3010" echo   [WARN] UWF feature unavailable on this Windows edition ^(requires Enterprise/IoT/LTSC^).
  goto wu_off
)
set "OV_SIZE=2048"
for /f "delims=" %%m in ('powershell -NoProfile -Command "$mb=[int][math]::Floor((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory/1MB); $ov=[int][math]::Floor($mb/2/512)*512; if($ov -lt 1024){$ov=1024}; if($ov -gt 16384){$ov=16384}; $ov" 2^>nul') do set "OV_SIZE=%%m"
set "OV_IN="
if defined UWF_OVERLAY_MB (
  set "OV_IN=%UWF_OVERLAY_MB: =%"
) else if "%SKIP_ASK%"=="0" (
  if "%IS_ZH%"=="1" (
    set /p "OV_IN=  UWF 内存缓存大小 MB [回车 = 自动 %OV_SIZE%]: "
  ) else (
    set /p "OV_IN=  UWF Overlay size in MB [Enter = auto %OV_SIZE%]: "
  )
  if defined OV_IN set "OV_IN=!OV_IN: =!"
)
if defined OV_IN (
  set "OV_BAD="
  for /f "delims=0123456789" %%x in ("!OV_IN!") do set "OV_BAD=1"
  if not defined OV_BAD if !OV_IN! GEQ 512 set "OV_SIZE=!OV_IN!"
)
set /a "OV_WARN=OV_SIZE*80/100, OV_CRIT=OV_SIZE*90/100"
uwfmgr overlay set-size %OV_SIZE%
uwfmgr overlay set-criticalthreshold %OV_CRIT%
uwfmgr overlay set-warningthreshold %OV_WARN%
uwfmgr volume protect C:
uwfmgr filter enable
if "%UWF_STATE%"=="on" (
  echo   UWF config updated ^(Overlay: %OV_SIZE%MB, warn=%OV_WARN%MB, crit=%OV_CRIT%MB^). Takes effect on next reboot.
) else (
  echo   UWF Phase 2 ready ^(Overlay: %OV_SIZE%MB, warn=%OV_WARN%MB, crit=%OV_CRIT%MB^). Reboot to activate.
)

:wu_off
echo [12/12] Windows Update off (%OPT_NOWU%) + clean temp (%OPT_CLEAN%)
if /i not "%OPT_NOWU%"=="Y" goto step12_temp
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" /v NoAutoUpdate /t REG_DWORD /d 1 /f >nul
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" /v AUOptions /t REG_DWORD /d 2 /f >nul
for %%s in (wuauserv UsoSvc WaaSMedicSvc) do net stop %%s >nul 2>&1
for %%s in (wuauserv UsoSvc) do sc config %%s start= disabled >nul 2>&1
reg add "HKLM\SYSTEM\CurrentControlSet\Services\WaaSMedicSvc" /v Start /t REG_DWORD /d 4 /f >nul 2>&1
rd /s /q "%SystemRoot%\SoftwareDistribution\Download" >nul 2>&1
mkdir "%SystemRoot%\SoftwareDistribution\Download" >nul 2>&1
:step12_temp
if /i not "%OPT_CLEAN%"=="Y" goto step12_done
for %%d in ("%SystemRoot%\Temp" "%LOCALAPPDATA%\Temp" "%WIN_TEMP%") do (
  if not "%%~d"=="" if exist "%%~d" (
    del /f /s /q "%%~d\*" >nul 2>&1
    for /d %%s in ("%%~d\*") do rd /s /q "%%~s" >nul 2>&1
  )
)
if not exist "%SystemRoot%\Temp" mkdir "%SystemRoot%\Temp" >nul 2>&1
if defined WIN_TEMP if not exist "%WIN_TEMP%" mkdir "%WIN_TEMP%" >nul 2>&1
rd /s /q C:\PerfLogs C:\PerfLog >nul 2>&1
if exist C:\Windows.old (
  takeown /F C:\Windows.old /A /R /D Y >nul 2>&1
  icacls C:\Windows.old /grant *S-1-5-32-544:F /T /C /Q >nul 2>&1
  rd /s /q C:\Windows.old >nul 2>&1
)
powershell -NoProfile -Command "$svc=Get-CimInstance Win32_Service | Where-Object Name -like WpnUserService*; if($svc -and $svc.ProcessId -gt 0){Stop-Process -Id $svc.ProcessId -Force -EA SilentlyContinue}; Start-Sleep -Milliseconds 500; Remove-Item \"$env:LOCALAPPDATA\Microsoft\Windows\Notifications\wpndatabase.db*\" -Force -EA SilentlyContinue; if($svc){Start-Service $svc.Name -EA SilentlyContinue}" >nul 2>&1

:step12_done
if "%DEFER_THT%"=="1" (
  echo   Installing Thufur Tools silently ^(will reboot to enable Test Mode^)...
  if defined THT_AGENT (
    start /wait "" "%THT_AGENT%" install /quiet
  ) else (
    start /wait "" "%THT%" /quiet
  )
)
echo.
set "DONE_UWF_P1=0"
if /i "%OPT_UWF%"=="Y" if "%UWF_INSTALLED%"=="0" set "DONE_UWF_P1=1"
if "%DONE_UWF_P1%"=="1" (
  if "%IS_ZH%"=="1" (echo 下一步：请先重启，再重新运行 setup.cmd 完成 UWF 第二阶段启用。) else (echo Next: Reboot first, then re-run setup.cmd to finish UWF Phase 2.)
) else if "%IS_VM%"=="1" (
  if "%IS_ZH%"=="1" (echo 提示：重启确认无误并关机后，回到 macOS 运行 ./build.sh 收尾（弹出安装介质并创建基线快照）。) else (echo Next: After rebooting to verify and shutting down, run ./build.sh on macOS to finalize.)
)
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
  for %%n in (WIN_HOST WIN_PASS WIN_NAME WIN_CORP WIN_TIMEZONE WIN_LABEL WIN_TEMP WIN_KEY WIN_KMS_HOST UWF_OVERLAY_MB WIN_DRIVERS) do if /i "!k!"=="%%n" set "%%n=!v!"
  if /i "!k!"=="WIN_PASS" set "_PASS_SET=1"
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
if "%IS_ZH%"=="1" goto ask_zh
echo %~6
echo    + Pro: %~7
echo    - Con: %~8
set "ANS="
if /i "%~2"=="Y" (set /p "ANS=   Apply? [Y/n/a]: ") else (set /p "ANS=   Apply? [y/N/a]: ")
goto ask_read
:ask_zh
echo %~3
echo    + 优点: %~4
echo    - 风险: %~5
set "ANS="
if /i "%~2"=="Y" (set /p "ANS=   是否应用? [Y/n/a]: ") else (set /p "ANS=   是否应用? [y/N/a]: ")
:ask_read
if defined ANS (
  set "ANS=!ANS: =!"
  if /i "!ANS:~0,1!"=="y" set "%~1=Y"
  if /i "!ANS:~0,1!"=="n" set "%~1=N"
  if /i "!ANS:~0,1!"=="a" set "SKIP_ASK=1"
)
exit /b 0
