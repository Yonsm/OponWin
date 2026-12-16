# OponWin

极简、可插拔的 Windows 10 / 11 全版本通用自动装机与优化套件（与 `OponWrt` 对应），直接复用原版镜像，零大 ISO 重打包。

## 命名约定（WinO / WinW / WinS）

- **`WinO`**：Optane / Overlay（N5105 16G 傲腾版，自动识别 + UWF 4096MB 纯还原 + 可选 CompactOS）
- **`WinW`**：VMware VM（Apple Silicon VMware Fusion ARM64 虚拟机版，自动分区 + 精简优化 + 可选 VMware Tools）
- **`WinS`**：Standard（通用标准版，支持 Win10 / Win11 全版本，不含 CompactOS 与 UWF）

## 文件清单

| 文件 | 作用 |
|---|---|
| `setup.cmd` | 全设备全版本通用装后脚本（利弊交互开关，默认回车采纳最佳预设、`/y` 全默认免交互；覆盖电源/纯蓝视觉/任务栏与全量托盘/双拼/RDP/SSH/Defender/WU/Edge/索引/CompactOS/深度精简与 Win11 中文补装） |
| `setup.reg` | 桌面、任务栏、文件夹视图与微软拼音基础设置 |
| `install.cmd` | PE 内通用安装定位脚本（列出全部磁盘、默认推荐最安全盘、风险盘 `YES` + `WIPE` 双重确认，支持读取 `config.env`） |
| `prepare.cmd` | 可选：无 U 盘时在现有 Windows 添加 `OponWin PE` 启动项（仅负责引导进 PE，支持 `D:\` 与 `D:\Win`） |
| `unattend.xml` | 通用应答模板（含 Win11 `LabConfig` 绕过、`BypassNRO`、离线关篡改保护与休眠/页面文件） |
| `config.example.env` | 配置模板（复制为 `config.env` 后生效，`config.env` 已加入 `.gitignore`） |
| `build.sh` | 一键渲染配置、生成轻量 `winw-setup.iso`，并在 `WINW_VM_DIR` 不存在时按宿主机硬件自适应创建并调优 `WinW.vmwarevm` |

## 快速开始

### 1. 准备本地配置

```bash
cp config.example.env config.env
# 按需编辑 WIN_USER / WIN_PASS / WIN_KEY / SSH_KEYS / WINW_VM_DIR
./build.sh
```

### 2. WinW（VMware Fusion 虚拟机）

1. `./build.sh` 会自动生成 `winw-setup.iso`（48MB）并在目标不存在时创建 `WinW.vmwarevm`。
2. 启动虚拟机：光驱 1 挂载原版 ARM64 ISO，光驱 2 挂载 `winw-setup.iso`，全自动完成分区与系统安装。
3. 进入桌面后以管理员运行光驱 2 中的 `setup.cmd /y`。

### 3. WinO / WinS（物理机原版安装）

1. 将原版 Windows 10/11 ISO 内容与本仓库文件放到同一 U 盘或本地分区（无 U 盘时可在旧 Windows 以管理员运行 `prepare.cmd` 添加 `OponWin PE` 启动项）。
2. 进入 PE 后按 `Shift+F10` 打开命令行，运行 `install.cmd`：
   - 自动绕过 Win11 硬件限制并列出全部磁盘；
   - 直接回车选用默认推荐的安全磁盘，风险盘（USB/安装源盘/含 Linux 分区）需 `YES` + `WIPE` 双重确认；
   - 输入主机名/模式（`WinS` 或 `WinO`）后自动调用原版 `setup.exe` 完成安装。
3. 首次进入桌面后以管理员运行 `setup.cmd`（`WinO` 需按提示重启两次以完成 UWF 启用；小盘可按需开启 CompactOS）。
