# OponWin

极简、全程无人值守的 Windows 10 / 11 全版本通用装机与优化套件（与 [OponWrt](https://github.com/Yonsm/OponWrt)、[OponLin](https://github.com/Yonsm/OponLin) 对应），直接复用原版镜像，零大 ISO 重打包，零配置文件开箱即用。

- **全版本完整支持**：Home / Pro / Enterprise / IoT / LTSC 全版本（推荐 Windows 11 IoT Enterprise LTSC 2024），`setup.cmd` 自动识别虚拟机、系统语言（中/英文）、GVLK 密钥与 UWF 阶段。
- **物理机零构建 + 虚拟机自动发现**：物理机无需 `build.sh`，直接复用原版 ISO 配合 `install.cmd` / `setup.cmd`；`build.sh` 仅用于 macOS 虚拟机建机、收尾与快照。
- **默认凭据**：主机名 `Win`、管理员 `admin`、密码 `12345678`（建机时可按 `e` 交互修改，或用环境变量覆盖）。

## 一、虚拟机怎么装（macOS：首选 [Thufur](https://github.com/zhs852/thufur)，兼容 VMware Fusion）

> **强烈推荐 [Thufur](https://github.com/zhs852/thufur)**：轻量开源的 macOS 原生虚拟机，采用纯文本 `config.toml` 与单目录包结构，配合本脚本支持 SSH 直连与 APFS 秒级零拷贝快照。

### 一）准备原版镜像

推荐使用 **Windows 11 IoT Enterprise LTSC 2024**（原生精简、无消费级预装、10 年支持周期），放到**执行 `build.sh` 时的当前目录**即可（放仓库根目录也可以，`.gitignore` 已忽略 ISO、引导盘及虚拟机目录）；未找到本地 ISO 时，也支持通过 `SRC_ISO=https://...` 或交互粘贴直链，经确认后优先用 `aria2c`（回退 `curl`）断点续传下载并校验：

| 适用平台 | 语言与策略 | 推荐原版 ISO 文件名 | SHA-256 校验码 |
|---|---|---|---|
| **x64**（物理机 / x64 虚拟机） | 简体中文原版，装后自动切 IoT 版 | `zh-cn_windows_11_enterprise_ltsc_2024_x64_dvd_cff9cd2d.iso` | `2cb21649590c8cf770cd93556596dff4fd800f24d267a9be9d9ce0ee9e03f5ac` |
| **macOS Apple Silicon（ARM64）** | 英文原版，装后自动补装简体中文 | `en-us_windows_11_iot_enterprise_ltsc_2024_arm64_dvd_ec517836.iso` | `f8f068cdc90c894a55d8c8530db7c193234ba57bb11d33b71383839ac41246b4` |

<details>
<summary>ISO 官方下载渠道与校验方法</summary>

- **下载注意**：请选择**正式原版**而非 90 天 Evaluation 评估版（评估版无法直接用产品密钥转正式版）。
- **正式原版官方通道**：[Microsoft 365 管理中心（企业批量许可）](https://admin.microsoft.com) 或 [Visual Studio 订阅（MSDN）](https://my.visualstudio.com)。
- **微软评估中心**（仅 90 天评估版，供测试参考）：[Windows 11 IoT Enterprise LTSC Evaluation](https://www.microsoft.com/en-us/evalcenter/download-windows-11-iot-enterprise-ltsc-eval)。
- **完整性校验**：下载后运行 `shasum -a 256 <iso文件名>`，核对与上表 SHA-256 一致即可。

</details>

### 二）一键建机并开机

在存放原版 ISO 的目录运行 `build.sh`（自动探测原版 ISO、界面语言与 Thufur / VMware Fusion），建机后默认回车自动开机（未自动打开时双击 `Win.thufur` 或 `Win.vmwarevm`；出现 `Press any key to boot from CD or DVD...` 时按任意键）：

```bash
cd /path/to/your-iso-dir && /path/to/OponWin/build.sh
# 按需用环境变量临时覆盖单项（含 OPT_* 开关）：
WIN_PASS=yourpass OPT_SHUANGPIN=1 /path/to/OponWin/build.sh
```

### 三）自动装完并运行装后优化

等待自动安装进入桌面，首次登录后会自动弹出 `OPONWIN\setup.cmd`（如未自动弹出可手动打开 `OPONWIN` 盘双击运行）：

```cmd
setup.cmd         :: 逐项回车确认；全默认免交互加 /y（可附加 /zh 或 /en 切界面语言）
```

完成后按提示重启；若 Thufur 首轮网卡未就绪导致 OpenSSH 或中文包未装完，重启联网后再跑一次即可。

### 四）收尾与快照管理

验收桌面、网络与 SSH（Thufur 可直接运行 `build.sh ssh` 免记端口连接），回到 macOS 同一目录执行收尾（清理、关机、弹出安装介质并创建 `Baseline` 基线快照；原版 ISO 会保留）：

```bash
./build.sh finish     # 收尾（直接运行 ./build.sh 回车也能自动识别）
./build.sh snapshot   # 后续随时新建快照
./build.sh restore    # 从快照回滚并可选立即开机（保留原快照，可反复回滚）
./build.sh ssh        # Thufur 免记端口一键 SSH 直连
```

## 二、物理机怎么装（无需 `build.sh`，含可选 UWF 只读还原）

### 一）全新原版安装

1. 将原版 Windows 10/11 ISO 内容与本仓库文件放到同一 U 盘或本地分区（无 U 盘时可在旧 Windows **直接双击运行 `prepare.cmd`** 添加 `OponWin PE` 启动项）。
2. 进入 PE 后按 `Shift+F10` 打开命令行运行 `install.cmd`：自动绕过 Win11 硬件限制并推荐安全目标盘（风险盘需 `YES` + `WIPE` 双重确认），确认计算机名后自动调用原版 `setup.exe` 完成安装。
3. 首次进入桌面后**直接双击运行 `setup.cmd`**（自动请求管理员权限）；如需开启 **UWF 内存只读还原**（Enterprise / IoT / LTSC），在交互项 `13b` 选 `Y` 或在管理员 CMD 预设 `OPT_UWF=1`（如 `set OPT_UWF=1 && setup.cmd /y`；Phase 1 启用组件后重启，Phase 2 再次运行 `setup.cmd` 会自动识别并完成配置）。

### 二）已有 Windows 系统

无需重装，直接把仓库里的 `setup.cmd` 与 `setup.reg` 拷到目标机器，**双击运行 `setup.cmd`**（自动请求管理员权限，或在管理员 CMD 运行 `setup.cmd /y`）。

## 三、详细说明（以下内容一般不用看）

> 正常装机看上面几步就够了；以下仅在需要自定义参数、了解 UWF 细节或排查问题时查阅。

### 一）默认装后优化内容、环境变量覆盖与自动密钥（GVLK / KMS）

配置优先级：**命令行环境变量 > 脚本内置默认**。

- **默认装后改动**：启用自动登录与静默 UAC、高性能电源与禁休眠/页面文件、纯蓝桌面与经典图标、任务栏与资源管理器精简、禁用防火墙 / Defender / Windows Update、启用 OpenSSH、卸载 OneDrive 并对批量版自动 KMS 激活（物理机默认开 RDP、虚拟机默认关），全部开关均支持交互逐项调整或通过 `OPT_*` 预设。
- **核心变量**：`WIN_HOST`（默认 `Win`）、`WIN_USER`（默认 `admin`）、`WIN_PASS`（默认 `12345678`）、`WIN_NAME`（显示名与注册所有者，默认留空）、`WIN_CORP`（组织名，默认留空）、`WIN_TIMEZONE`（默认 `China Standard Time`，留空不改）、`WIN_LABEL`（默认 `WIN`，留空不改）、`WIN_TEMP`（默认 `C:\TEMP`，留空不改）、`WIN_KEY`（默认 `auto`）、`WIN_KMS_HOST`（默认 `kms.03k.org`）、`UWF_OVERLAY_MB`（留空按物理内存 1/2 自动计算 `[1024..16384]` MB）。
- **构建变量**：`SRC_ISO`（本地路径或 `http(s)://` 直链）、`SSH_KEYS`（默认 `~/.ssh/authorized_keys`）、`VM_DIR`、`VM_CPUS`、`VM_MEM_MB`、`VM_DISK_GB`（默认 `100`）、`SSH_PORT`（Thufur 默认 `2222`）、`VM_ARCH`。
- **示例**：
  - CMD：`set OPT_SHUANGPIN=1 && setup.cmd /y`
  - PowerShell：`$env:OPT_SHUANGPIN=1; .\setup.cmd /y`
  - macOS 构建透传：`OPT_SHUANGPIN=1 ./build.sh`

**`WIN_KEY=auto` 自动密钥与 KMS 说明**：
- `WIN_KEY=auto` 会根据当前 Windows 的 `EditionID` 与 `CurrentBuild` 自动匹配微软官方公开的 [GVLK（通用批量许可 KMS 客户端密钥）](https://learn.microsoft.com/en-us/windows-server/get-started/kms-client-activation-keys)：
  - Win11 LTSC 2024（`EnterpriseS` / `IoTEnterpriseS`，Build ≥ 26100）：`KBN8V-HFGQ4-MGXVD-347P6-PDQGT`（IoT Enterprise LTSC 2024，10 年支持）
  - Win10 LTSC 2019 / 2021（`EnterpriseS` / `IoTEnterpriseS`，Build < 26100）：`M7XTQ-FN8P6-TTKYV-9D4CC-J462D`
  - Win10 / 11 Pro（`Professional`）：`W269N-WFGWX-YVC9B-4J6C9-T83GX`
  - Win10 / 11 Enterprise（`Enterprise`）：`NPPR9-FWDCX-D2C8J-H872K-2YT43`
  - Home 版（`Core`）或未匹配版本：自动跳过，不覆盖 OEM / 数字许可证。
- `WIN_KEY=auto` 下，已激活的系统不会重复覆盖原有授权（保留物理机 OEM / 数字许可 / MAK，仅在未激活或 LTSC 2024 切 IoT 版时应用 GVLK）；GVLK 需配合 `WIN_KMS_HOST`（180 天有效期，联网自动续期）；自有 MAK 或显式指定版本密钥直接填 `WIN_KEY`，留空则不修改授权。
- **UWF 机器注意**：开启 UWF 只读还原后重启会丢弃 C 盘写入，180 天 KMS 续期无法持久化；长期运行时需到期前临时关闭 UWF 续期一次（或使用永久激活）。

### 二）全部命令与 `OPT_*` 开关

**`./build.sh`（仅用于 macOS 虚拟机；物理机无需此脚本）**：
```bash
./build.sh                                # 交互菜单：自动识别已有虚拟机（收尾/快照/还原）或新建目标
./build.sh thufur                         # 构建或刷新 Thufur 虚拟机
./build.sh vmware                         # 构建或刷新 VMware Fusion 虚拟机
./build.sh finish [thufur|vmware]         # 装完收尾：清理、关机、弹出介质并建基线快照
./build.sh snapshot [thufur|vmware] [名称] # 为已关机虚拟机创建快照（默认 Baseline，已有则按时间戳命名）
./build.sh restore [thufur|vmware] [名称]  # 还原到指定快照（保留原快照，可反复回滚）
./build.sh ssh [命令...]                   # 免记端口直连 Thufur 虚拟机 SSH
```

> **Thufur 快照机制**：有 `thufur` CLI 时走 QCOW2 内部快照；使用 Thufur App 时在 APFS 卷上走 `cp -c -R` 秒级零拷贝克隆（如 `Win-Baseline.thufur`），非 APFS 卷自动回退整包复制，还原采用两段式原子切换且保留原快照。

**`setup.cmd`**（支持 `/y`、`/zh`、`/en`；默认 `Y`，标 `*` 为默认 `N`，虚拟机下 `OPT_RDP` 默认 `N`）：
`OPT_AUTOLOGON`（自动登录/静默 UAC/禁锁屏）、`OPT_PWR`（高性能/禁休眠）、`OPT_NOPAGE`（禁页面文件）、`OPT_DESKTOP`（纯蓝桌面/经典图标）、`OPT_TASKPIN`（任务栏固定图标）、`OPT_TASKUI`（任务栏布局/视觉精简）、`OPT_EXPLORER`（资源管理器视图）、`OPT_PINYIN`（微软拼音基础偏好）、`OPT_SHUANGPIN`*（微软拼音双拼）、`OPT_RDP`（远程桌面）、`OPT_GUEST`（静默装 VMware/Thufur Tools）、`OPT_SSH`（OpenSSH 服务）、`OPT_TELNET`（Telnet 客户端）、`OPT_NOFW`（关防火墙）、`OPT_NODEF`（禁 Defender）、`OPT_NOWU`（禁 Windows Update）、`OPT_SPACE`（释放磁盘空间）、`OPT_COMPACT`*（CompactOS 压缩）、`OPT_CLEAN`（清临时目录与 `Windows.old`）、`OPT_TELEMETRY`（禁遥测/后台/FOD）、`OPT_UWF`*（UWF 内存只读还原）、`OPT_SEARCH`（搜索索引，开 UWF 时默认 `N`）、`OPT_ONEDRIVE`（卸载 OneDrive）、`OPT_APPX`（精简消费级 AppX）、`OPT_ZH`（Win11 补装简体中文）、`OPT_ZH_FEAT`*（中文手写/语音/TTS/OCR）。

### 三）UWF 内存只读还原与空间计算说明

- **动态按需分配**：UWF RAM Overlay 仅在向 C 盘写入数据时按需占用内核非分页池，平时不预占内存。`setup.cmd` 默认按物理内存 **1/2** 自动设置上限（范围 `[1024..16384]` MB，可通过 `UWF_OVERLAY_MB` 覆盖），在尽量放大可写空间的同时给系统留足另一半内存，防止默认关闭页面文件时还没到 UWF 预警就先触发 OOM。
- **实际可写入上限 = `min(C盘物理剩余空间, Overlay上限)`**（再扣除系统后台写入与 NTFS 元数据，且扇区级拦截下删除临时文件不一定立即完全回收已占块）：
  - **例 1（8G 内存 + C 盘剩 8G）**：自动分配 4G Overlay，瓶颈在 Overlay，实际可写约 **3.5–4G**；此时**没必要开 `OPT_COMPACT`**，多省出 2G 磁盘空间也不会增加可写量。
  - **例 2（16G 内存 + C 盘剩 4G）**：自动分配 8G Overlay，瓶颈在 C 盘物理剩余空间，写满约 **4G** 时 NTFS 就会先报「磁盘空间不足」；此时开启 **`OPT_COMPACT=1`** 释放 1.5–2G 磁盘空间可直接扩大可写上限。
- **写满后果与大文件建议**：Overlay 达 80% 弹预警、90% 弹临界告警、100% 后新写入直接报 I/O 或空间不足失败（系统关键写入受阻时可能卡死或重启，重启后还原如初）。读写大文件或需持久化的数据应放到未受保护分区（如 D 盘）、外置盘或通过 `uwfmgr file add-exclusion` 排除目录。
- **后续维护**：保护生效期间对 C 盘的所有修改重启后均会丢弃；需装软件、改配置或 KMS 续期时，先运行 `uwfmgr filter disable` 并重启，维护完成后再 `uwfmgr filter enable` 并重启。

### 四）常见问题与手动收尾

- **Thufur 桌面右下角「测试模式」水印**：Thufur 驱动签名所需，**切勿执行 `bcdedit /set testsigning off`**，否则会导致驱动失效。
- **Thufur 画面发糊**：在 Thufur 设置中开启「使用物理分辨率」，再在 Windows「设置 → 系统 → 显示 → 缩放」中调大缩放比例（如 150% / 200%）。
- **手动收尾**：在 Windows 内正常关机后，于 Thufur 虚拟机设置中移除安装 ISO 与可移动盘（或于 VMware 设置中断开两张 CD/DVD 光盘），再执行 `./build.sh snapshot`（或直接 `cp -c -R Win.thufur Win-Baseline.thufur`）创建基线快照即可。

### 五）文件清单

| 文件 | 作用 |
|---|---|
| `build.sh` | macOS 虚拟机无人值守建机/收尾/快照脚本（支持 Thufur 与 VMware Fusion） |
| `setup.cmd` | 全设备全版本通用装后优化脚本（自动检测虚拟机/语言/版本 GVLK/UWF，支持 `/y` 与 `OPT_*`） |
| `setup.reg` | 桌面、任务栏、文件夹视图与微软拼音基础设置 |
| `install.cmd` | PE 内通用安装定位脚本（安全磁盘推荐、风险盘 `YES` + `WIPE` 双重确认） |
| `prepare.cmd` | 可选：无 U 盘时在现有 Windows 添加 `OponWin PE` 启动项 |
| `unattend.xml` | 通用应答模板（含 Win11 `LabConfig` 绕过、`BypassNRO`、离线关篡改保护与休眠/页面文件） |
