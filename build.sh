#!/usr/bin/env bash
set -euo pipefail
WORK_DIR="$(pwd)"
REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$REPO_DIR"

# 自动检测中英文界面（优先 LC_ALL/LANG，回退 macOS AppleLanguages）
IS_ZH=0
_lang="${LC_ALL:-${LANG:-}}"
if [[ -z "$_lang" || "$_lang" == C* || "$_lang" == POSIX* ]]; then
  _lang=$(defaults read -g AppleLanguages 2>/dev/null | awk -F'"' 'NR==2{print $2}' || true)
fi
[[ "$_lang" == zh* ]] && IS_ZH=1
T() { (( IS_ZH )) && printf '%s' "$1" || printf '%s' "$2"; }

if [[ "$(uname -s)" != "Darwin" ]]; then
  printf '%s\n' "$(T "build.sh 仅支持 macOS 虚拟机；物理机请直接使用 install.cmd / setup.cmd。" "build.sh is for macOS VMs only; on physical PCs use install.cmd / setup.cmd directly.")" >&2
  exit 1
fi

# 配置优先级：命令行环境变量 > 脚本内置默认（新建虚拟机时可按 e 交互修改）
_SETUP_VARS=(
  WIN_HOST WIN_USER WIN_NAME WIN_CORP WIN_PASS
  WIN_TIMEZONE WIN_LABEL WIN_TEMP WIN_KEY WIN_KMS_HOST UWF_OVERLAY_MB
)

# 默认值（均可通过交互自定义或命令行环境变量覆盖）
WIN_HOST="${WIN_HOST-Win}"
WIN_USER="${WIN_USER-admin}"
WIN_PASS="${WIN_PASS-12345678}"
SSH_KEYS="${SSH_KEYS-~/.ssh/authorized_keys}"
VM_DISK_GB="${VM_DISK_GB-100}"
SSH_PORT="${SSH_PORT-2222}"

resolve_path() {
  local p="${1:-}"
  [[ -z "$p" ]] && return 0
  [[ "$p" == http://* || "$p" == https://* ]] && { echo "$p"; return 0; }
  p="${p/#\~/$HOME}"
  [[ "$p" == /* ]] && echo "$p" || echo "$WORK_DIR/$p"
}
for _var in SRC_ISO VM_DIR THUFUR_TOOLS_ISO; do
  [[ -n "${!_var:-}" ]] && printf -v "$_var" '%s' "$(resolve_path "${!_var}")"
done
VMWARE_VM_DIR="$WORK_DIR/${WIN_HOST:-Win}.vmwarevm"
THUFUR_VM_DIR="$WORK_DIR/${WIN_HOST:-Win}.thufur"
if [[ -n "${VM_DIR:-}" ]]; then
  case "$VM_DIR" in
    *.vmwarevm) VMWARE_VM_DIR="$VM_DIR" ;;
    *.thufur) THUFUR_VM_DIR="$VM_DIR" ;;
    *) VMWARE_VM_DIR="$VM_DIR"; THUFUR_VM_DIR="$VM_DIR" ;;
  esac
else
  if [[ ! -f "$THUFUR_VM_DIR/config.toml" ]]; then
    _t_found=()
    shopt -s nullglob
    for _d in "$WORK_DIR"/*.thufur; do
      [[ -f "$_d/config.toml" ]] || continue
      _bn=$(basename "$_d" .thufur)
      _is_snap=0
      _p="$_bn"
      while [[ "$_p" == *-* ]]; do
        _p="${_p%-*}"
        [[ -f "$WORK_DIR/${_p}.thufur/config.toml" ]] && { _is_snap=1; break; }
      done
      (( _is_snap == 0 )) && _t_found+=("$_d")
    done
    shopt -u nullglob
    (( ${#_t_found[@]} == 1 )) && THUFUR_VM_DIR="${_t_found[0]}"
    unset _t_found _d _bn _is_snap _p
  fi
  if [[ ! -f "$VMWARE_VM_DIR/Win.vmx" ]]; then
    _w_found=()
    shopt -s nullglob
    for _d in "$WORK_DIR"/*.vmwarevm; do
      [[ -f "$_d/Win.vmx" ]] && _w_found+=("$_d")
    done
    shopt -u nullglob
    (( ${#_w_found[@]} == 1 )) && VMWARE_VM_DIR="${_w_found[0]}"
    unset _w_found _d
  fi
fi

STAGE="/tmp/oponwin_stage"
TOOLS_MNT="/tmp/oponwin_tools"
IMG_MNT="/tmp/oponwin_img"
TMP_ISO="/tmp/oponwin_vmware.iso"
TMP_IMG="/tmp/oponwin_thufur.img"
PICKED_ISO=""
PICKED_ARCH=""
ISO_PROMPTED_SKIP=0

cleanup() {
  for mnt in "$TOOLS_MNT" "$IMG_MNT"; do
    [[ -d "$mnt" ]] && hdiutil detach -force "$mnt" >/dev/null 2>&1 || true
  done
  rm -rf "$STAGE" "$TOOLS_MNT" "$IMG_MNT" "$TMP_ISO" "$TMP_IMG"
}
trap cleanup EXIT

find_first() {
  local flag="$1" p; shift
  for p in "$@"; do
    [[ -n "$p" ]] && test "$flag" "$p" && { echo "$p"; return 0; }
  done
  return 1
}

vmware_lib() {
  find_first "$1" "/Applications/VMware Fusion.app/Contents/Library/$2" "$HOME/Applications/VMware Fusion.app/Contents/Library/$2" "$HOME/Applications/VMWare.app/Contents/Library/$2" || true
}

thufur_cli() {
  local b
  b=$(command -v thufur 2>/dev/null || true)
  [[ -n "$b" ]] && "$b" --version >/dev/null 2>&1 && echo "$b" || true
}

arch_from_name() {
  case "$(basename "$1" | tr '[:upper:]' '[:lower:]')" in
    *arm64*|*aarch64*) echo "arm64" ;;
    *x64*|*amd64*|*x86_64*) echo "amd64" ;;
  esac
}

# 单次 bsdtar -tf 校验原版 Windows ISO（sources/install.*）并识别架构（arm64/amd64）
probe_win_iso() {
  local f="$1" res
  [[ -f "$f" ]] || return 1
  command -v bsdtar >/dev/null 2>&1 || return 1
  res=$(bsdtar -tf "$f" 2>/dev/null | awk '
    {
      l = tolower($0)
      if (l ~ /(^|\/)sources\/install\.(wim|esd|swm)$/) inst = 1
      else if (l ~ /(^|\/)efi\/boot\/bootaa64\.efi$/) aa64 = 1
      else if (l ~ /(^|\/)efi\/boot\/bootx64\.efi$/) x64 = 1
    }
    END {
      if (!inst) exit 1
      if (aa64 && !x64) print "arm64"
      else if (x64 && !aa64) print "amd64"
      else print "unknown"
    }') || return 1
  [[ "$res" == "unknown" ]] && res=$(arch_from_name "$f")
  echo "${res:-unknown}"
}

download_file() {
  local url="$1" dest="$2"
  mkdir -p "$(dirname "$dest")"
  if command -v aria2c >/dev/null 2>&1; then
    aria2c -c -x 8 -s 8 -k 1M --file-allocation=none --max-tries=5 --retry-wait=2 \
      -d "$(dirname "$dest")" -o "$(basename "$dest")" "$url"
  else
    curl -fL -C - --retry 5 --retry-delay 2 --progress-bar -o "$dest" "$url"
  fi
}

known_iso_sha256() {
  case "$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')" in
    zh-cn_windows_11_enterprise_ltsc_2024_x64_dvd_cff9cd2d.iso)
      echo "2cb21649590c8cf770cd93556596dff4fd800f24d267a9be9d9ce0ee9e03f5ac" ;;
    en-us_windows_11_iot_enterprise_ltsc_2024_arm64_dvd_ec517836.iso)
      echo "f8f068cdc90c894a55d8c8530db7c193234ba57bb11d33b71383839ac41246b4" ;;
  esac
}

fetch_win_iso() {
  local url="$1" clean fname dest expected dl_tool arch host_arch="amd64"
  case "$(uname -m)" in arm64|aarch64) host_arch="arm64" ;; esac
  clean="${url%%\?*}"
  clean="${clean%%#*}"
  fname=$(basename "$clean")
  case "$(printf '%s' "$fname" | tr '[:upper:]' '[:lower:]')" in
    *.iso) ;;
    *) fname="windows-${host_arch}.iso" ;;
  esac
  dest="$WORK_DIR/$fname"
  expected=$(known_iso_sha256 "$fname")

  if [[ -f "$dest" ]] && arch=$(probe_win_iso "$dest"); then
    if [[ -z "$expected" ]] || (cd "$WORK_DIR" && printf '%s  %s\n' "$expected" "$fname" | shasum -a 256 -c - >/dev/null 2>&1); then
      printf '%s %s [%s]\n' "$(T "本地已有有效 ISO，跳过下载：" "Valid local ISO exists, skipping download:")" "$fname" "$arch" >&2
      PICKED_ISO="$dest"; PICKED_ARCH="$arch"
      CUR_ISO="$dest"; CUR_ARCH="$arch"
      return 0
    fi
  fi

  if [[ ! -t 0 ]]; then
    printf '%s %s\n' "$(T "非交互模式不自动下载 ISO，请交互运行确认或提前下载到：" "Non-interactive mode will not download ISO without confirmation; download manually to:")" "$dest" >&2
    return 1
  fi
  command -v aria2c >/dev/null 2>&1 && dl_tool="aria2c" || dl_tool="curl"
  if ! ask_yn "$(T "是否使用 ${dl_tool} 下载 ISO 到 ${dest}？（来源：${url}）" "Download ISO via ${dl_tool} to ${dest}? (URL: ${url})")" Y; then
    printf '%s\n' "$(T "已取消下载 ISO。" "ISO download cancelled.")" >&2
    return 1
  fi
  download_file "$url" "$dest"
  if [[ -n "$expected" ]]; then
    printf '%s\n' "$(T "正在校验 SHA-256..." "Verifying SHA-256...")" >&2
    (cd "$WORK_DIR" && printf '%s  %s\n' "$expected" "$fname" | shasum -a 256 -c -) >&2
  fi
  arch=$(probe_win_iso "$dest") || {
    printf '%s %s\n' "$(T "下载的文件不是有效的原版 Windows ISO（缺少 sources/install.*）：" "Downloaded file is not a valid Windows ISO (missing sources/install.*):")" "$dest" >&2
    return 1
  }
  PICKED_ISO="$dest"; PICKED_ARCH="$arch"
  CUR_ISO="$dest"; CUR_ARCH="$arch"
}

# 在当前 shell 选中原版 ISO（写入 CUR_ISO / CUR_ARCH 并缓存 PICKED_ISO / PICKED_ARCH）
pick_src_iso() {
  local override="${1:-}"
  CUR_ISO=""; CUR_ARCH=""
  if [[ -n "$override" ]]; then
    if [[ "$override" == http://* || "$override" == https://* ]]; then
      fetch_win_iso "$override"; return $?
    fi
    CUR_ISO="$override"
    [[ -f "$CUR_ISO" ]] && printf '%s %s\n' "$(T "使用指定 ISO：" "Using ISO:")" "$(basename "$CUR_ISO")" >&2
    return 0
  fi
  if [[ -n "${SRC_ISO:-}" ]]; then
    if [[ "$SRC_ISO" == http://* || "$SRC_ISO" == https://* ]]; then
      fetch_win_iso "$SRC_ISO"; return $?
    fi
    CUR_ISO="$SRC_ISO"
    [[ -f "$CUR_ISO" ]] && printf '%s %s\n' "$(T "使用指定 ISO：" "Using ISO:")" "$(basename "$CUR_ISO")" >&2
    return 0
  fi
  if [[ -n "$PICKED_ISO" ]]; then CUR_ISO="$PICKED_ISO"; CUR_ARCH="$PICKED_ARCH"; return 0; fi

  local host_arch="amd64"
  case "$(uname -m)" in arm64|aarch64) host_arch="arm64" ;; esac

  local dirs=("$WORK_DIR")
  [[ "$REPO_DIR" != "$WORK_DIR" ]] && dirs+=("$REPO_DIR")
  local match_isos=() match_archs=() other_isos=() other_archs=()
  local dir f arch
  shopt -s nullglob nocaseglob
  for dir in "${dirs[@]}"; do
    for f in "$dir"/*.iso; do
      arch=$(probe_win_iso "$f") || continue
      if [[ "$arch" == "$host_arch" ]]; then
        match_isos+=("$f"); match_archs+=("$arch")
      else
        other_isos+=("$f"); other_archs+=("$arch")
      fi
    done
  done
  shopt -u nullglob nocaseglob

  local isos=(${match_isos[@]+"${match_isos[@]}"} ${other_isos[@]+"${other_isos[@]}"})
  local archs=(${match_archs[@]+"${match_archs[@]}"} ${other_archs[@]+"${other_archs[@]}"})
  local n=${#isos[@]}
  if (( n == 0 )); then
    if [[ -t 0 ]]; then
      local rec_iso="zh-cn_windows_11_enterprise_ltsc_2024_x64_dvd_cff9cd2d.iso" dl_url="" dl_tool
      [[ "$host_arch" == "arm64" ]] && rec_iso="en-us_windows_11_iot_enterprise_ltsc_2024_arm64_dvd_ec517836.iso"
      command -v aria2c >/dev/null 2>&1 && dl_tool="aria2c" || dl_tool="curl"
      printf '%s\n' "$(T "当前目录未找到原版 Windows ISO（推荐 ${host_arch}：${rec_iso}）。" "No Windows ISO found in current directory (recommended for ${host_arch}: ${rec_iso}).")" >&2
      read -r -p "$(T "可粘贴 ISO 直链（http/https）用 ${dl_tool} 下载，直接回车跳过: " "Paste an ISO URL (http/https) to download via ${dl_tool}, or press Enter to skip: ")" dl_url || { ISO_PROMPTED_SKIP=1; return 0; }
      dl_url="${dl_url#"${dl_url%%[![:space:]]*}"}"
      dl_url="${dl_url%"${dl_url##*[![:space:]]}"}"
      if [[ "$dl_url" == http://* || "$dl_url" == https://* ]]; then
        fetch_win_iso "$dl_url"; return $?
      fi
      ISO_PROMPTED_SKIP=1
    fi
    return 0
  fi

  local idx=0
  if (( n == 1 )) || [[ ! -t 0 ]]; then
    printf '%s %s [%s]\n' "$(T "自动选中 ISO：" "Auto-selected ISO:")" "$(basename "${isos[0]}")" "${archs[0]}" >&2
  else
    printf '%s\n' "$(T "检测到多个原版 Windows ISO：" "Multiple Windows ISOs found:")" >&2
    local i pick
    for (( i=0; i<n; i++ )); do
      printf '  [%d] %s [%s]\n' "$((i+1))" "$(basename "${isos[i]}")" "${archs[i]}" >&2
    done
    read -r -p "$(T "请选择 ISO [默认 1]: " "Select ISO [default 1]: ")" pick || return 1
    pick="${pick:-1}"
    if ! [[ "$pick" =~ ^[0-9]+$ ]] || (( pick < 1 || pick > n )); then
      printf '%s %s\n' "$(T "无效选择：" "Invalid choice:")" "$pick" >&2
      return 1
    fi
    idx=$((pick - 1))
  fi
  PICKED_ISO="${isos[idx]}"; PICKED_ARCH="${archs[idx]}"
  CUR_ISO="$PICKED_ISO"; CUR_ARCH="$PICKED_ARCH"
}

pick_image_name() {
  local override="${1:-}" iso_path="${2:-}" base
  [[ -n "$override" ]] && { echo "$override"; return 0; }
  base=$(basename "$iso_path" | tr '[:upper:]' '[:lower:]')
  if [[ "$base" == *11* && "$base" == *ltsc* ]]; then
    [[ "$base" == *iot* ]] && echo "Windows 11 IoT Enterprise LTSC" || echo "Windows 11 Enterprise LTSC"
  fi
}

detect_arch() {
  local iso_path="${1:-}" override="${2:-auto}" cached="${3:-}" val res
  val=$(printf '%s' "$override" | tr '[:upper:]' '[:lower:]')
  case "$val" in
    arm64|aarch64) echo "arm64"; return 0 ;;
    x64|amd64|x86_64) echo "amd64"; return 0 ;;
    ""|auto) ;;
    *) echo "Unsupported architecture: $override (use auto|arm64|x64)" >&2; return 1 ;;
  esac
  [[ "$cached" == "arm64" || "$cached" == "amd64" ]] && { echo "$cached"; return 0; }
  if [[ -n "$iso_path" && -f "$iso_path" ]]; then
    res=$(probe_win_iso "$iso_path" || true)
    [[ "$res" == "arm64" || "$res" == "amd64" ]] && { echo "$res"; return 0; }
  fi
  if [[ -n "$iso_path" ]]; then
    res=$(arch_from_name "$iso_path")
    [[ -n "$res" ]] && { echo "$res"; return 0; }
  fi
  case "$(uname -m)" in arm64|aarch64) echo "arm64" ;; *) echo "amd64" ;; esac
}

# 按宿主机硬件自适应 CPU（逻辑核 1/2 向上取偶，[2..8]）与内存（总内存 1/3 对齐 2GB，[4096..16384]）
calc_vm_resources() {
  local cpus_override="${1:-}" mem_override="${2:-}" host_cpus host_mem_mb
  host_cpus=$(sysctl -n hw.ncpu 2>/dev/null || echo 8)
  host_mem_mb=$(( $(sysctl -n hw.memsize 2>/dev/null || echo 17179869184) / 1048576 ))
  if [[ -n "$cpus_override" ]]; then
    VM_CPUS="$cpus_override"
  else
    VM_CPUS=$(( ((host_cpus / 2 + 1) / 2) * 2 ))
    (( VM_CPUS < 2 )) && VM_CPUS=2
    (( VM_CPUS > 8 )) && VM_CPUS=8
  fi
  if [[ -n "$mem_override" ]]; then
    VM_MEM_MB="$mem_override"
  else
    VM_MEM_MB=$(( ((host_mem_mb / 3 + 1024) / 2048) * 2048 ))
    (( VM_MEM_MB < 4096 )) && VM_MEM_MB=4096
    (( VM_MEM_MB > 16384 )) && VM_MEM_MB=16384
  fi
  return 0
}

confirm_vm_config() {
  local plat="$1" ans inp pass_txt ssh_txt mem_gb=$(( VM_MEM_MB / 1024 ))
  [[ ! -t 0 ]] && return 0
  pass_txt="${WIN_PASS:-$(T "<空>" "<empty>")}"
  if [[ "$plat" == "thufur" ]]; then
    ssh_txt="${CUR_SSH_PORT:-$(T "关闭" "off")}"
    printf '%s\n' "$(T "即将创建 Thufur 虚拟机：$(basename "$CUR_VM_DIR")（主机名 ${CUR_HOST}，账号 ${WIN_USER}，${VM_CPUS} vCPU / ${mem_gb} GB / ${CUR_DISK_GB} GB / SSH ${ssh_txt}）" "Creating Thufur VM: $(basename "$CUR_VM_DIR") (host ${CUR_HOST}, user ${WIN_USER}, ${VM_CPUS} vCPU / ${mem_gb} GB / ${CUR_DISK_GB} GB / SSH ${ssh_txt})")"
  else
    printf '%s\n' "$(T "即将创建 VMware 虚拟机：$(basename "$CUR_VM_DIR")（主机名 ${CUR_HOST}，账号 ${WIN_USER}，${VM_CPUS} vCPU / ${mem_gb} GB / ${CUR_DISK_GB} GB）" "Creating VMware VM: $(basename "$CUR_VM_DIR") (host ${CUR_HOST}, user ${WIN_USER}, ${VM_CPUS} vCPU / ${mem_gb} GB / ${CUR_DISK_GB} GB)")"
  fi
  read -r -p "$(T "按回车使用默认配置，输入 e 逐项自定义，输入 n 取消 [Y/e/n]: " "Press Enter for defaults, e to customize, n to cancel [Y/e/n]: ")" ans || return 1
  case "${ans:-Y}" in
    [Yy]*)
      read -r -p "$(T "  登录密码（回车保持 ${pass_txt}）: " "  Login password (Enter to keep ${pass_txt}): ")" inp || return 1
      [[ -n "$inp" ]] && export WIN_PASS="$inp"
      return 0
      ;;
    [Nn]*) printf '%s\n' "$(T "已取消创建。" "Cancelled.")"; return 1 ;;
    [Ee]*)
      read -r -p "$(T "  主机名 / 虚拟机名（同步作为目录名与系统计算机名）[${CUR_HOST}]: " "  Hostname / VM name (bundle & computer name) [${CUR_HOST}]: ")" inp || return 1
      if [[ -n "$inp" ]]; then
        CUR_HOST="$inp"
        if [[ -z "${VM_DIR:-}" ]]; then
          [[ "$plat" == "thufur" ]] && CUR_VM_DIR="$WORK_DIR/${CUR_HOST}.thufur" || CUR_VM_DIR="$WORK_DIR/${CUR_HOST}.vmwarevm"
        fi
      fi
      read -r -p "$(T "  管理员用户名（本机登录与 SSH 账号）[${WIN_USER}]: " "  Admin username (local & SSH login) [${WIN_USER}]: ")" inp || return 1
      [[ -n "$inp" ]] && export WIN_USER="$inp"
      read -r -p "$(T "  登录密码（用于 RDP/SMB/SSH，不建议留空）[${WIN_PASS}]: " "  Login password (required for RDP/SMB/SSH) [${WIN_PASS}]: ")" inp || return 1
      [[ -n "$inp" ]] && export WIN_PASS="$inp"
      read -r -p "$(T "  显示名 / 注册所有者（登录界面与 winver，留空跳过）[${WIN_NAME:-}]: " "  Display name / Registered owner (leave blank to skip) [${WIN_NAME:-}]: ")" inp || return 1
      [[ -n "$inp" ]] && export WIN_NAME="$inp"
      read -r -p "$(T "  组织名（winver 注册组织，留空跳过）[${WIN_CORP:-}]: " "  Organization (RegisteredOrganization, leave blank to skip) [${WIN_CORP:-}]: ")" inp || return 1
      [[ -n "$inp" ]] && export WIN_CORP="$inp"
      read -r -p "$(T "  CPU 核数（分配给虚拟机的逻辑核心）[${VM_CPUS}]: " "  vCPUs (virtual CPU cores) [${VM_CPUS}]: ")" inp || return 1
      [[ "$inp" =~ ^[0-9]+$ ]] && (( inp >= 1 )) && VM_CPUS="$inp"
      read -r -p "$(T "  内存 GB（分配给虚拟机的内存）[${mem_gb}]: " "  Memory GB (RAM allocated to VM) [${mem_gb}]: ")" inp || return 1
      [[ "$inp" =~ ^[0-9]+$ ]] && (( inp >= 1 )) && VM_MEM_MB=$(( inp * 1024 ))
      read -r -p "$(T "  磁盘容量 GB（系统盘上限，按需动态占用）[${CUR_DISK_GB}]: " "  Disk size GB (thin-provisioned max) [${CUR_DISK_GB}]: ")" inp || return 1
      [[ "$inp" =~ ^[0-9]+$ ]] && (( inp >= 16 )) && CUR_DISK_GB="$inp"
      if [[ "$plat" == "thufur" ]]; then
        read -r -p "$(T "  SSH 宿主机端口（映射至客户机 22，填 0 关闭）[${CUR_SSH_PORT:-0}]: " "  SSH host port (forwards to guest 22, 0=off) [${CUR_SSH_PORT:-0}]: ")" inp || return 1
        if [[ "$inp" == "0" ]]; then CUR_SSH_PORT=""; elif [[ "$inp" =~ ^[0-9]+$ ]]; then CUR_SSH_PORT="$inp"; fi
      fi
      return 0
      ;;
    *) printf '%s %s\n' "$(T "无效选择：" "Invalid choice:")" "$ans" >&2; return 1 ;;
  esac
}

# 渲染公共部署目录（setup.env、autounattend.xml、setup.cmd、install.cmd、setup.reg、prepare.cmd、authorized_keys）
render_stage() {
  local platform="$1" host_name="$2" arch="$3" img_name="${4:-}" src_iso="${5:-}"
  rm -rf "$STAGE"
  mkdir -p "$STAGE"

  # 写入合并后的有效 setup.env（含核心变量及所有已设置的 OPT_* 开关）
  {
    printf 'WIN_HOST=%s\r\n' "$host_name"
    local v
    for v in "${_SETUP_VARS[@]}"; do
      [[ "$v" == "WIN_HOST" ]] && continue
      [[ "${!v+x}" == "x" ]] && printf '%s=%s\r\n' "$v" "${!v}"
    done
    while IFS= read -r v; do
      [[ -n "$v" ]] && printf '%s=%s\r\n' "$v" "${!v}"
    done < <(compgen -e OPT_ | sort || true)
  } > "$STAGE/setup.env"

  STAGE="$STAGE" TARGET_PLATFORM="$platform" TARGET_HOST="$host_name" TARGET_ARCH="$arch" TARGET_IMAGE_NAME="$img_name" TARGET_ISO="$src_iso" python3 - << 'PY'
import os, re, subprocess
from xml.sax.saxutils import escape

stage = os.environ['STAGE']
arch = os.environ['TARGET_ARCH']
iso_path = os.environ.get('TARGET_ISO', '')
lang = ''
if iso_path and os.path.isfile(iso_path):
    r = subprocess.run(['bsdtar', '-xOf', iso_path, '*[sS][oO][uU][rR][cC][eE][sS]/[lL][aA][nN][gG].[iI][nN][iI]'], capture_output=True, text=True)
    m = re.search(r'(?m)^\s*([a-zA-Z]{2,3}-[a-zA-Z0-9-]+)\s*=\s*3\b', r.stdout)
    if m:
        lang = m.group(1)
if not lang:
    b = os.path.basename(iso_path).lower()
    lang = 'zh-CN' if ('zh-cn' in b or 'zh_cn' in b or 'chinese_simplified' in b) else ('zh-TW' if ('zh-tw' in b or 'zh_tw' in b or 'chinese_traditional' in b) else 'en-US')
with open('unattend.xml', 'r', encoding='utf-8') as f:
    u = f.read()

def intl_comp(name, extra=''):
    return (
        f'    <component name="{name}" processorArchitecture="{arch}" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">\n'
        f'{extra}'
        f'      <InputLocale>{lang}</InputLocale>\n'
        f'      <SystemLocale>{lang}</SystemLocale>\n'
        f'      <UILanguage>{lang}</UILanguage>\n'
        f'      <UserLocale>{lang}</UserLocale>\n'
        '    </component>'
    )

for pass_name, comp, extra in (
    ('windowsPE', 'Microsoft-Windows-International-Core-WinPE', f'      <SetupUILanguage><UILanguage>{lang}</UILanguage></SetupUILanguage>\n'),
    ('oobeSystem', 'Microsoft-Windows-International-Core', ''),
):
    anchor = f'  <settings pass="{pass_name}">'
    assert anchor in u, f'missing {anchor}'
    u = u.replace(anchor, f'{anchor}\n{intl_comp(comp, extra)}', 1)

if os.environ['TARGET_PLATFORM'] == 'thufur':
    spec_end = '      </RunSynchronous>\n    </component>\n  </settings>\n  <settings pass="oobeSystem">'
    assert spec_end in u, 'missing specialize RunSynchronous end anchor'
    u = u.replace(
        spec_end,
        '        <RunSynchronousCommand wcm:action="add"><Order>6</Order><Path>bcdedit /set testsigning on</Path></RunSynchronousCommand>\n' + spec_end,
        1,
    )

img_name = os.environ.get('TARGET_IMAGE_NAME', '')
img_from = (
    f'          <InstallFrom><MetaData wcm:action="add"><Key>/IMAGE/NAME</Key>'
    f'<Value>{escape(img_name)}</Value></MetaData></InstallFrom>\n'
    if img_name else ''
)
win_key = os.environ.get('WIN_KEY', '').strip()
iot_key = 'KBN8V-HFGQ4-MGXVD-347P6-PDQGT'
if win_key.lower() == 'auto':
    pe_key = iot_key if 'iot' in img_name.lower() else ''
elif win_key and not (win_key.upper() == iot_key and 'iot' not in img_name.lower()):
    pe_key = win_key
else:
    pe_key = ''
product_key = (
    f'        <ProductKey><Key>{escape(pe_key)}</Key><WillShowUI>OnError</WillShowUI></ProductKey>\n'
    if pe_key else ''
)
xml_reps = {
    '        __PRODUCT_KEY__\n': product_key,
    '__INSTALL_FROM__': img_from,
    '__ARCH__': arch,
    '__DISK__': '0',
    '__HOST__': escape(os.environ['TARGET_HOST']),
    '__USER__': escape(os.environ.get('WIN_USER', 'admin')),
    '__FULLNAME__': escape(os.environ.get('WIN_NAME', '')),
    '__ORG__': escape(os.environ.get('WIN_CORP', '')),
    '__PASS__': escape(os.environ.get('WIN_PASS', '12345678')),
}
for k, v in xml_reps.items():
    u = u.replace(k, v)
with open(f'{stage}/autounattend.xml', 'wb') as f:
    f.write(u.encode('utf-8'))
PY

  cp setup.cmd install.cmd setup.reg prepare.cmd "$STAGE/"
  xmllint --noout "$STAGE/autounattend.xml"

  if [[ -n "${SSH_KEYS:-}" ]]; then
    : > "$STAGE/authorized_keys"
    local kp
    for kp in $SSH_KEYS; do
      kp="${kp/#\~/$HOME}"
      [[ -f "$kp" ]] && awk 'NF' "$kp" >> "$STAGE/authorized_keys"
    done
    [[ ! -s "$STAGE/authorized_keys" ]] && rm -f "$STAGE/authorized_keys"
  fi
  return 0
}

extract_iso() {
  local iso_path="$1" dest_dir="$2" dev
  hdiutil detach -force "$TOOLS_MNT" >/dev/null 2>&1 || true
  rm -rf "$TOOLS_MNT"
  mkdir -p "$TOOLS_MNT" "$dest_dir"
  dev=$(hdiutil attach "$iso_path" -nobrowse -readonly -mountpoint "$TOOLS_MNT" 2>/dev/null | awk 'NR==1{print $1}')
  cp -RX "$TOOLS_MNT"/* "$dest_dir/"
  hdiutil detach -force "${dev:-$TOOLS_MNT}" >/dev/null 2>&1 || true
  chmod -R u+w "$dest_dir"
}

build_vmware() {
  local iso_out="$WORK_DIR/vmware-setup.iso" src_iso img_name win_arch vdisk_mgr
  CUR_HOST="${WIN_HOST:-Win}"; CUR_VM_DIR="$VMWARE_VM_DIR"; CUR_DISK_GB="${VM_DISK_GB:-100}"
  pick_src_iso ""
  src_iso="$CUR_ISO"
  img_name=$(pick_image_name "${WIN_IMAGE_NAME:-}" "$src_iso")
  if [[ -z "$src_iso" || ! -f "$src_iso" ]]; then
    if [[ -n "$CUR_VM_DIR" && ! -f "$CUR_VM_DIR/Win.vmx" ]]; then
      if (( ISO_PROMPTED_SKIP == 0 )); then
        printf '%s %s\n' "$(T "未找到原版 Windows ISO：" "Windows ISO not found:")" "${src_iso:-<none>}" >&2
      fi
      printf '%s\n' "$(T "请将原版 Windows ISO 放到当前目录（或通过 SRC_ISO 指定路径），详见 README。" "Place a Windows ISO in the current directory (or set SRC_ISO). See README.")" >&2
      return 1
    fi
    printf '[WARN] %s %s\n' "$(T "未找到原版 ISO，仅刷新引导盘：" "Windows ISO not found; refreshing setup ISO only:")" "$iso_out" >&2
  fi
  win_arch=$(detect_arch "$src_iso" "${VM_ARCH:-auto}" "$CUR_ARCH")
  vdisk_mgr=$(vmware_lib -x vmware-vdiskmanager)
  if [[ -n "$CUR_VM_DIR" && ! -f "$CUR_VM_DIR/Win.vmx" && -n "$vdisk_mgr" ]]; then
    calc_vm_resources "${VM_CPUS:-}" "${VM_MEM_MB:-}"
    confirm_vm_config vmware || return 0
    VMWARE_VM_DIR="$CUR_VM_DIR"
  fi
  local host_name="$CUR_HOST"
  echo "==> Building ${host_name} (VMware Fusion, ${win_arch})..."
  render_stage "vmware" "$host_name" "$win_arch" "$img_name" "$src_iso"

  local tools_iso=""
  if [[ "$win_arch" == "arm64" ]]; then
    tools_iso=$(vmware_lib -f isoimages/arm64/windows.iso)
  else
    tools_iso=$(vmware_lib -f isoimages/x86_x64/windows.iso)
    [[ -z "$tools_iso" ]] && tools_iso=$(vmware_lib -f isoimages/windows.iso)
  fi
  if [[ -n "$tools_iso" ]]; then
    extract_iso "$tools_iso" "$STAGE/vmware-tools"
  else
    printf '[WARN] %s\n' "$(T "未找到 VMware Tools 镜像，引导盘将不含驱动。恢复：安装 VMware Fusion 后重跑 $0 刷新引导盘，或在 Windows 内手动安装。" "VMware Tools ISO not found; setup ISO will omit drivers. Fix: install VMware Fusion and re-run $0 to refresh, or install manually in Windows.")" >&2
  fi

  local mkisofs_bin
  mkisofs_bin=$(vmware_lib -x mkisofs)
  rm -f "$TMP_ISO"
  if [[ -n "$mkisofs_bin" ]]; then
    "$mkisofs_bin" -J -joliet-long -r -V OPONWIN -o "$TMP_ISO" "$STAGE" >/dev/null 2>&1
  else
    hdiutil makehybrid -quiet -iso -joliet -default-volume-name OPONWIN -o "$TMP_ISO" "$STAGE"
  fi
  mkdir -p "$(dirname "$iso_out")"
  mv -f "$TMP_ISO" "$iso_out"
  ls -lh "$iso_out"

  if [[ -n "${VMWARE_VM_DIR:-}" && -f "$VMWARE_VM_DIR/Win.vmx" ]]; then
    if vmware_is_running; then
      printf '[WARN] %s\n' "$(T "VMware 虚拟机正在运行，引导盘已更新，建议关机后再刷新以生效。" "VMware VM is running; setup ISO updated—shut down VM to apply .vmx changes.")" >&2
    fi
    python3 - "$VMWARE_VM_DIR/Win.vmx" "$iso_out" << 'PY'
import re, sys
p, iso = sys.argv[1], sys.argv[2]
with open(p, 'r', encoding='utf-8') as f:
    s = f.read()
s2 = re.sub(r'(?m)^sata0:2\.fileName\s*=\s*".*"$', f'sata0:2.fileName = "{iso}"', s)
s2 = re.sub(r'(?m)^sata0:2\.present\s*=\s*".*"$', 'sata0:2.present = "TRUE"', s2)
if s2 != s:
    with open(p, 'w', encoding='utf-8') as f:
        f.write(s2)
    print(f'Re-attached setup ISO: {p}')
PY
    printf '%s\n' "$(T "下一步：" "Next steps:")"
    printf '  1. %s\n' "$(T "启动 $(basename "$VMWARE_VM_DIR")，进桌面运行 OPONWIN\\setup.cmd" "Start $(basename "$VMWARE_VM_DIR") and run OPONWIN\\setup.cmd on desktop")"
    printf '  2. %s\n' "$(T "完成后回到 macOS 运行 $0 finish 收尾" "Return to macOS and run $0 finish to finalize")"
    return 0
  fi

  if [[ -n "${VMWARE_VM_DIR:-}" && ! -f "$VMWARE_VM_DIR/Win.vmx" && -n "$vdisk_mgr" ]]; then
    local vm_vram_kb=4194304 guest_os="arm-windows11-64" vm_uuid
    (( VM_MEM_MB >= 12288 )) && vm_vram_kb=8388608
    if [[ "$win_arch" != "arm64" ]]; then
      [[ "$(printf '%s' "$src_iso" | tr '[:upper:]' '[:lower:]')" == *win*10* ]] && guest_os="windows9-64" || guest_os="windows11-64"
    fi
    vm_uuid=$(python3 -c 'import uuid; b=uuid.uuid4().bytes; print("52 "+" ".join(f"{x:02x}" for x in b[1:8])+"-"+" ".join(f"{x:02x}" for x in b[8:16]))')

    mkdir -p "$VMWARE_VM_DIR"
    [[ ! -f "$VMWARE_VM_DIR/Win.vmdk" ]] && "$vdisk_mgr" -c -s "${CUR_DISK_GB}GB" -a lsilogic -t 0 "$VMWARE_VM_DIR/Win.vmdk" >/dev/null
    cat << VMXEOF > "$VMWARE_VM_DIR/Win.vmx"
.encoding = "UTF-8"
config.version = "8"
virtualHW.version = "22"
mks.enable3d = "TRUE"
svga.graphicsMemoryKB = "$vm_vram_kb"
gui.fitGuestUsingNativeDisplayResolution = "TRUE"
mainMem.useNamedFile = "FALSE"
pciBridge4.present = "TRUE"
pciBridge4.virtualDev = "pcieRootPort"
pciBridge4.functions = "8"
pciBridge5.present = "TRUE"
pciBridge5.virtualDev = "pcieRootPort"
pciBridge5.functions = "8"
pciBridge6.present = "TRUE"
pciBridge6.virtualDev = "pcieRootPort"
pciBridge6.functions = "8"
pciBridge7.present = "TRUE"
pciBridge7.virtualDev = "pcieRootPort"
pciBridge7.functions = "8"
vmci0.present = "TRUE"
hpet0.present = "TRUE"
nvram = "Win.nvram"
virtualHW.productCompatibility = "hosted"
powerType.powerOff = "soft"
powerType.powerOn = "soft"
powerType.suspend = "soft"
powerType.reset = "soft"
displayName = "$host_name"
firmware = "efi"
guestOS = "$guest_os"
tools.syncTime = "TRUE"
tools.remindInstall = "FALSE"
tools.upgrade.policy = "upgradeAtPowerCycle"
sound.autoDetect = "TRUE"
sound.virtualDev = "hdaudio"
sound.fileName = "-1"
sound.present = "TRUE"
numvcpus = "$VM_CPUS"
cpuid.coresPerSocket = "$VM_CPUS"
memsize = "$VM_MEM_MB"
sata0.present = "TRUE"
nvme0.present = "TRUE"
nvme0:0.fileName = "Win.vmdk"
nvme0:0.present = "TRUE"
sata0:1.deviceType = "cdrom-image"
sata0:1.fileName = "$src_iso"
sata0:1.present = "TRUE"
sata0:2.deviceType = "cdrom-image"
sata0:2.fileName = "$iso_out"
sata0:2.present = "TRUE"
usb.present = "TRUE"
usb_xhci.present = "TRUE"
ethernet0.connectionType = "nat"
ethernet0.addressType = "generated"
ethernet0.linkStatePropagation.enable = "TRUE"
ethernet0.virtualDev = "vmxnet3"
ethernet0.present = "TRUE"
floppy0.present = "FALSE"
extendedConfigFile = "Win.vmxf"
cleanShutdown = "TRUE"
uuid.action = "keep"
VMXEOF
    cat << VMXFEOF > "$VMWARE_VM_DIR/Win.vmxf"
<?xml version="1.0"?>
<Foundry>
<VM>
<VMId type="string">$vm_uuid</VMId>
<ClientMetaData>
<clientMetaDataAttributes/>
<HistoryEventList/></ClientMetaData>
<vmxPathName type="string">Win.vmx</vmxPathName></VM></Foundry>
VMXFEOF
    echo "Created VM: $VMWARE_VM_DIR (${VM_CPUS} vCPU, $((VM_MEM_MB/1024)) GB RAM, $((vm_vram_kb/1024)) MB VRAM)"
    printf '%s\n' "$(T "下一步：" "Next steps:")"
    printf '  1. %s\n' "$(T "打开 $(basename "$VMWARE_VM_DIR") 自动装机，进桌面自动弹出 OPONWIN\\setup.cmd" "Open $(basename "$VMWARE_VM_DIR") for unattended install (auto-runs OPONWIN\\setup.cmd on first logon)")"
    printf '  2. %s\n' "$(T "装完回到 macOS 运行 $0 finish 收尾并建快照" "Return to macOS and run $0 finish to finalize & snapshot")"
    prompt_start_vm vmware "$VMWARE_VM_DIR"
  elif [[ -n "${VMWARE_VM_DIR:-}" && ! -f "$VMWARE_VM_DIR/Win.vmx" ]]; then
    printf '[WARN] %s %s\n' "$(T "未检测到 VMware Fusion，已仅生成引导盘：" "VMware Fusion not found; generated setup ISO only:")" "$iso_out" >&2
    printf '%s\n' "$(T "下一步：将 $iso_out 挂载为虚拟机第二光驱，进桌面运行 OPONWIN\\setup.cmd。" "Next: attach $iso_out as a second CD/DVD drive and run OPONWIN\\setup.cmd on desktop.")"
  fi
}

build_thufur() {
  local src_iso img_name img_out="$WORK_DIR/thufur-setup.img" win_arch thufur_arch thufur_chipset
  CUR_HOST="${WIN_HOST:-Win}"; CUR_VM_DIR="$THUFUR_VM_DIR"; CUR_DISK_GB="${VM_DISK_GB:-100}"; CUR_SSH_PORT="${SSH_PORT:-}"
  pick_src_iso ""
  src_iso="$CUR_ISO"
  img_name=$(pick_image_name "${WIN_IMAGE_NAME:-}" "$src_iso")
  if [[ -z "$src_iso" || ! -f "$src_iso" ]]; then
    if [[ -n "$CUR_VM_DIR" && ! -f "$CUR_VM_DIR/config.toml" ]]; then
      if (( ISO_PROMPTED_SKIP == 0 )); then
        printf '%s %s\n' "$(T "未找到原版 Windows ISO：" "Windows ISO not found:")" "${src_iso:-<none>}" >&2
      fi
      printf '%s\n' "$(T "请将原版 Windows ISO 放到当前目录（或通过 SRC_ISO 指定路径），详见 README。" "Place a Windows ISO in the current directory (or set SRC_ISO). See README.")" >&2
      return 1
    fi
    local warn_img="$img_out"
    [[ -n "$CUR_VM_DIR" ]] && warn_img="$CUR_VM_DIR/Removable/Setup.img"
    printf '[WARN] %s %s\n' "$(T "未找到原版 ISO，仅刷新引导盘：" "Windows ISO not found; refreshing setup image only:")" "$warn_img" >&2
  fi
  win_arch=$(detect_arch "$src_iso" "${VM_ARCH:-auto}" "$CUR_ARCH")
  if [[ "$win_arch" == "arm64" ]]; then
    thufur_arch="aarch64"; thufur_chipset="virt"
  else
    thufur_arch="x86_64"; thufur_chipset="q35"
  fi
  if [[ -n "$CUR_VM_DIR" && ! -f "$CUR_VM_DIR/config.toml" ]]; then
    calc_vm_resources "${VM_CPUS:-}" "${VM_MEM_MB:-}"
    confirm_vm_config thufur || return 0
    THUFUR_VM_DIR="$CUR_VM_DIR"
  fi
  if [[ -n "${THUFUR_VM_DIR:-}" ]]; then
    img_out="$THUFUR_VM_DIR/Removable/Setup.img"
    if [[ -f "$THUFUR_VM_DIR/config.toml" ]] && thufur_is_running; then
      printf '[WARN] %s\n' "$(T "Thufur 虚拟机正在运行，建议关机后再刷新引导盘以避免客户机缓存不一致。" "Thufur VM is running; shut down VM before refreshing setup image to avoid stale FAT cache.")" >&2
    fi
  fi
  local host_name="$CUR_HOST"
  echo "==> Building ${host_name} (Thufur, ${win_arch}/${thufur_chipset})..."
  render_stage "thufur" "$host_name" "$win_arch" "$img_name" "$src_iso"

  local tools_iso=""
  tools_iso=$(find_first -f \
    "${THUFUR_TOOLS_ISO:-}" \
    "/Applications/Thufur.app/Contents/Resources/Thufur Tools.iso" \
    "$HOME/Applications/Thufur.app/Contents/Resources/Thufur Tools.iso" || true)
  if [[ -n "$tools_iso" ]]; then
    extract_iso "$tools_iso" "$STAGE/thufur-tools"
  else
    printf '[WARN] %s\n' "$(T "未找到 Thufur Tools.iso，引导盘将不含驱动/剪贴板。恢复：安装 Thufur 或设置 THUFUR_TOOLS_ISO 后重跑 $0 刷新，或在 Windows 内手动安装。" "Thufur Tools.iso not found; setup image will omit drivers/clipboard. Fix: install Thufur or set THUFUR_TOOLS_ISO and re-run $0 to refresh, or install manually in Windows.")" >&2
  fi

  local stage_mb img_mb img_dev
  stage_mb=$(du -sm "$STAGE" | awk '{print $1}')
  img_mb=$(( stage_mb + 16 ))
  (( img_mb < 16 )) && img_mb=16

  hdiutil detach -force "$IMG_MNT" >/dev/null 2>&1 || true
  rm -rf "$IMG_MNT" "$TMP_IMG"
  mkdir -p "$IMG_MNT"
  dd if=/dev/zero of="$TMP_IMG" bs=1m count="$img_mb" 2>/dev/null
  img_dev=$(hdiutil attach -imagekey diskimage-class=CRawDiskImage -nomount "$TMP_IMG" 2>/dev/null | awk 'NR==1{print $1}')
  [[ -n "$img_dev" ]] || { echo "Failed to attach temp image: $TMP_IMG" >&2; return 1; }
  diskutil eraseDisk MS-DOS OPONWIN MBRFormat "$img_dev" >/dev/null
  diskutil unmount "${img_dev}s1" >/dev/null 2>&1 || true
  diskutil mount -mountPoint "$IMG_MNT" "${img_dev}s1" >/dev/null
  COPYFILE_DISABLE=1 cp -RX "$STAGE"/* "$IMG_MNT/"
  find "$IMG_MNT" -name '._*' -delete
  sync
  hdiutil detach -force "${img_dev:-$IMG_MNT}" >/dev/null 2>&1 || true

  mkdir -p "$(dirname "$img_out")"
  mv -f "$TMP_IMG" "$img_out"
  ls -lh "$img_out"

  if [[ -z "${THUFUR_VM_DIR:-}" ]]; then
    printf '%s\n' "$(T "下一步：将 $img_out 挂载为虚拟机可移动磁盘，进桌面运行 OPONWIN\\setup.cmd。" "Next: attach $img_out as a removable disk and run OPONWIN\\setup.cmd on desktop.")"
    return 0
  fi

  if [[ -f "$THUFUR_VM_DIR/config.toml" ]]; then
    python3 - "$THUFUR_VM_DIR/config.toml" << 'PY'
import re, sys
p = sys.argv[1]
with open(p, 'r', encoding='utf-8') as f:
    s = f.read()
if re.search(r'(?m)^removable\s*=', s):
    s2 = re.sub(r'(?m)^removable\s*=.*$', 'removable = "Removable/Setup.img"', s, count=1)
else:
    s2 = re.sub(r'(?m)^(\[storage\]\s*\n(?:media\s*=.*\n)?)', r'\1removable = "Removable/Setup.img"\n', s, count=1)
if s2 != s:
    with open(p, 'w', encoding='utf-8') as f:
        f.write(s2)
PY
    echo "Updated removable setup image: $THUFUR_VM_DIR/Removable/Setup.img"
    printf '%s\n' "$(T "下一步：" "Next steps:")"
    printf '  1. %s\n' "$(T "启动 $(basename "$THUFUR_VM_DIR")，进桌面运行 OPONWIN\\setup.cmd" "Start $(basename "$THUFUR_VM_DIR") and run OPONWIN\\setup.cmd on desktop")"
    printf '  2. %s\n' "$(T "完成后回到 macOS 运行 $0 finish 收尾" "Return to macOS and run $0 finish to finalize")"
    return 0
  fi

  local thufur_bin qemu_img_bin
  thufur_bin=$(thufur_cli)
  qemu_img_bin=$(command -v qemu-img 2>/dev/null || true)

  local vm_uuid media_list='"Disks/Disk.qcow2"' ssh_port_toml=""
  vm_uuid=$(python3 -c 'import uuid; print(uuid.uuid4())')
  if [[ -n "${CUR_SSH_PORT:-}" ]]; then
    ssh_port_toml=$(printf '\n[[network.port_mappings]]\nprotocol = "tcp"\nhost_port = %s\nguest_port = 22' "$CUR_SSH_PORT")
  fi

  mkdir -p "$THUFUR_VM_DIR/Disks" "$THUFUR_VM_DIR/Images" "$THUFUR_VM_DIR/Removable"
  if [[ ! -f "$THUFUR_VM_DIR/Disks/Disk.qcow2" ]]; then
    if [[ -n "$thufur_bin" ]]; then
      "$thufur_bin" disk create "$THUFUR_VM_DIR/Disks/Disk.qcow2" "${CUR_DISK_GB}G" >/dev/null
    elif [[ -n "$qemu_img_bin" ]]; then
      "$qemu_img_bin" create -q -f qcow2 "$THUFUR_VM_DIR/Disks/Disk.qcow2" "${CUR_DISK_GB}G"
    else
      python3 - "$THUFUR_VM_DIR/Disks/Disk.qcow2" "$CUR_DISK_GB" << 'PY'
import struct, sys
path = sys.argv[1]
bits, size = 16, int(sys.argv[2]) << 30
cluster = 1 << bits
l1_size = (size + cluster * (cluster // 8) - 1) // (cluster * (cluster // 8))
l1_clusters = max(1, (l1_size * 8 + cluster - 1) // cluster)
used = 3 + l1_clusters
hdr = bytearray(104)
hdr[0:4] = b'QFI\xfb'
struct.pack_into('>I', hdr, 4, 3)
struct.pack_into('>IQ', hdr, 20, bits, size)
struct.pack_into('>IQQI', hdr, 36, l1_size, 3 * cluster, cluster, 1)
struct.pack_into('>II', hdr, 96, 4, 104)
with open(path, 'wb') as f:
    f.write(hdr)
    f.seek(cluster)
    f.write(struct.pack('>Q', 2 * cluster))
    f.seek(2 * cluster)
    f.write(b'\x00\x01' * used)
    f.truncate(used * cluster)
PY
    fi
  fi

  if [[ -n "$src_iso" && -f "$src_iso" ]]; then
    local iso_base
    iso_base=$(basename "$src_iso")
    cp -c "$src_iso" "$THUFUR_VM_DIR/Images/$iso_base" 2>/dev/null || cp "$src_iso" "$THUFUR_VM_DIR/Images/$iso_base"
    media_list="\"Images/$iso_base\", \"Disks/Disk.qcow2\""
  fi

  cat << TOMLEOF > "$THUFUR_VM_DIR/config.toml"
id = "$vm_uuid"
name = "$host_name"

[guest]
kind = "windows"

[hardware]
architecture = "$thufur_arch"
chipset = "$thufur_chipset"
cpus = $VM_CPUS
memory = $VM_MEM_MB
tpm = true
serial = false
vmport = true

[boot]
firmware = "uefi"
secure_boot = false

[graphics]
enabled = true
auto_resize = true
identity = "thufur"

[audio]
enabled = true
input = true

[network]
enabled = true
mode = "nat"
${ssh_port_toml}

[storage]
media = [$media_list]
removable = "Removable/Setup.img"

[tools]
clipboard = "both"
commands = true
TOMLEOF

  [[ -n "$thufur_bin" ]] && "$thufur_bin" check "$THUFUR_VM_DIR" >/dev/null 2>&1 || true
  echo "Created VM: $THUFUR_VM_DIR (${VM_CPUS} vCPU, $((VM_MEM_MB/1024)) GB RAM)"
  printf '%s\n' "$(T "下一步：" "Next steps:")"
  printf '  1. %s\n' "$(T "启动 $(basename "$THUFUR_VM_DIR") 自动装机，进桌面自动弹出 OPONWIN\\setup.cmd" "Start $(basename "$THUFUR_VM_DIR") for unattended install (auto-runs OPONWIN\\setup.cmd on first logon)")"
  printf '  2. %s\n' "$(T "装完回到 macOS 运行 $0 finish 收尾并建快照" "Return to macOS and run $0 finish to finalize & snapshot")"
  prompt_start_vm thufur "$THUFUR_VM_DIR"
}

ask_yn() {
  local prompt="$1" default="${2:-Y}" ans
  if [[ "$default" == "Y" ]]; then
    read -r -p "$prompt [Y/n]: " ans || return 1
    [[ -z "$ans" || "$ans" =~ ^[Yy] ]]
  else
    read -r -p "$prompt [y/N]: " ans || return 1
    [[ "$ans" =~ ^[Yy] ]]
  fi
}

prompt_start_vm() {
  local plat="$1" vm_dir="$2" mode="${3:-install}" vmrun_bin prompt_msg
  [[ -t 0 && -d "$vm_dir" ]] || return 0
  if [[ "$mode" == "use" ]]; then
    prompt_msg="$(T "是否立即启动 $(basename "$vm_dir")？" "Start $(basename "$vm_dir") now?")"
  else
    prompt_msg="$(T "是否立即启动 $(basename "$vm_dir") 开始安装？" "Start $(basename "$vm_dir") now to begin installation?")"
  fi
  if ask_yn "$prompt_msg" Y; then
    if [[ "$plat" == "vmware" ]]; then
      vmrun_bin=$(vmware_lib -x vmrun)
      if [[ -n "$vmrun_bin" && -f "$vm_dir/Win.vmx" ]]; then
        "$vmrun_bin" start "$vm_dir/Win.vmx" gui >/dev/null 2>&1 || open "$vm_dir"
      else
        open "$vm_dir"
      fi
    else
      open "$vm_dir"
    fi
  fi
}

thufur_ssh_port() {
  awk -F'=' '/^[[:space:]]*host_port[[:space:]]*=/{gsub(/[^0-9]/,"",$2); print $2; exit}' "$THUFUR_VM_DIR/config.toml" 2>/dev/null || true
}

ssh_thufur() {
  local ssh_port
  if [[ -z "${THUFUR_VM_DIR:-}" || ! -f "$THUFUR_VM_DIR/config.toml" ]]; then
    echo "Thufur VM not found: ${THUFUR_VM_DIR:-<unset>}" >&2
    return 1
  fi
  ssh_port=$(thufur_ssh_port)
  if [[ -z "$ssh_port" ]]; then
    printf '%s\n' "$(T "未在 config.toml 中检测到 SSH 端口映射。" "No SSH port mapping found in config.toml.")" >&2
    return 1
  fi
  if ! thufur_is_running; then
    printf '%s\n' "$(T "Thufur 虚拟机未运行。" "Thufur VM is not running.")" >&2
    if [[ -t 0 ]]; then
      prompt_start_vm thufur "$THUFUR_VM_DIR" use
      return 0
    fi
    return 1
  fi
  exec ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -p "$ssh_port" "${WIN_USER:-admin}@127.0.0.1" "$@"
}

vmware_is_running() {
  [[ -n "${VMWARE_VM_DIR:-}" ]] && ls -d "$VMWARE_VM_DIR"/*.lck >/dev/null 2>&1
}

thufur_is_running() {
  [[ -n "${THUFUR_VM_DIR:-}" && -f "$THUFUR_VM_DIR/Disks/Disk.qcow2" ]] && lsof "$THUFUR_VM_DIR/Disks/Disk.qcow2" >/dev/null 2>&1
}

snapshot_vmware() {
  local custom_name="${1:-}" vmrun_bin snap_name
  if [[ -z "${VMWARE_VM_DIR:-}" || ! -f "$VMWARE_VM_DIR/Win.vmx" ]]; then
    echo "VMware VM not found: ${VMWARE_VM_DIR:-<unset>}" >&2; return 1
  fi
  if vmware_is_running; then
    printf '%s\n' "$(T "VMware 虚拟机正在运行，请先关机后再创建快照。" "VMware VM is running; shut it down before taking a snapshot.")" >&2
    return 1
  fi
  vmrun_bin=$(vmware_lib -x vmrun)
  if [[ -z "$vmrun_bin" ]]; then
    printf '%s\n' "$(T "未检测到 vmrun，请在 VMware Fusion 中手动创建快照。" "vmrun not found; please create a snapshot in VMware Fusion.")"
    return 0
  fi
  snap_name="${custom_name:-Baseline}"
  if [[ -z "$custom_name" ]] && "$vmrun_bin" listSnapshots "$VMWARE_VM_DIR/Win.vmx" 2>/dev/null | grep -qx "Baseline"; then
    snap_name="Snap-$(date +%Y%m%d-%H%M%S)"
  fi
  if ask_yn "$(T "是否为 $(basename "$VMWARE_VM_DIR") 创建快照（${snap_name}）？" "Create snapshot (${snap_name}) for $(basename "$VMWARE_VM_DIR")?")" Y; then
    "$vmrun_bin" snapshot "$VMWARE_VM_DIR/Win.vmx" "$snap_name"
    printf '%s %s\n' "$(T "已创建快照：" "Created snapshot:")" "$snap_name"
    if [[ "${FUNCNAME[1]:-}" != finish_* ]]; then printf '%s\n' "$(T "下一步：可直接启动 $(basename "$VMWARE_VM_DIR") 使用；需要回滚时先关机再运行 $0 restore。" "Next: start $(basename "$VMWARE_VM_DIR") as usual; to roll back later, shut down and run $0 restore.")"; fi
  fi
}

snapshot_thufur() {
  local custom_name="${1:-}" thufur_bin
  if [[ -z "${THUFUR_VM_DIR:-}" || ! -f "$THUFUR_VM_DIR/config.toml" ]]; then
    echo "Thufur VM not found: ${THUFUR_VM_DIR:-<unset>}" >&2; return 1
  fi
  if thufur_is_running; then
    printf '%s\n' "$(T "Thufur 虚拟机正在运行，请先关机后再创建快照。" "Thufur VM is running; shut it down before taking a snapshot.")" >&2
    return 1
  fi
  thufur_bin=$(thufur_cli)
  if [[ -n "$thufur_bin" ]]; then
    local snap_name="${custom_name:-Baseline}"
    if [[ -z "$custom_name" ]] && "$thufur_bin" snapshot list "$THUFUR_VM_DIR" 2>/dev/null | awk -F'	' '$NF == "Baseline" { found=1 } END { exit !found }'; then
      snap_name="Snap-$(date +%Y%m%d-%H%M%S)"
    fi
    if ask_yn "$(T "是否为 $(basename "$THUFUR_VM_DIR") 创建快照（${snap_name}）？" "Create snapshot (${snap_name}) for $(basename "$THUFUR_VM_DIR")?")" Y; then
      if "$thufur_bin" snapshot create "$THUFUR_VM_DIR" "$snap_name"; then
        printf '%s %s\n' "$(T "已创建快照：" "Created snapshot:")" "$snap_name"
        if [[ "${FUNCNAME[1]:-}" != finish_* ]]; then printf '%s\n' "$(T "下一步：可直接启动 $(basename "$THUFUR_VM_DIR") 使用；需要回滚时先关机再运行 $0 restore。" "Next: start $(basename "$THUFUR_VM_DIR") as usual; to roll back later, shut down and run $0 restore.")"; fi
      else
        printf '[WARN] %s\n' "$(T "自动创建快照失败，请稍后重试或手动备份虚拟机目录。" "Snapshot failed; retry later or back up the VM bundle manually.")" >&2
      fi
    fi
    return 0
  fi
  local snap_base="${THUFUR_VM_DIR%/}" snap_dir snap_name snap_hint
  snap_base="${snap_base%.thufur}"
  if [[ -n "$custom_name" ]]; then
    if [[ "$custom_name" == */* || "$custom_name" == *..* ]]; then
      printf '%s %s\n' "$(T "无效快照名（不能包含 / 或 ..）：" "Invalid snapshot name (cannot contain / or ..):")" "$custom_name" >&2
      return 1
    fi
    snap_dir="${snap_base}-${custom_name}.thufur"
  else
    snap_dir="${snap_base}-Baseline.thufur"
    [[ -e "$snap_dir" ]] && snap_dir="${snap_base}-$(date +%Y%m%d-%H%M%S).thufur"
  fi
  if [[ -e "$snap_dir" ]]; then
    printf '%s %s\n' "$(T "快照目录已存在：" "Snapshot already exists:")" "$snap_dir" >&2
    return 1
  fi
  snap_name=$(basename "$snap_dir")
  if df -T apfs "$THUFUR_VM_DIR" >/dev/null 2>&1; then
    snap_hint=$(T "APFS 零拷贝" "APFS zero-copy clone")
  else
    snap_hint=$(T "整包复制，非 APFS 卷" "full bundle copy, non-APFS")
  fi
  if ask_yn "$(T "是否为 $(basename "$THUFUR_VM_DIR") 创建快照备份（${snap_name}，${snap_hint}）？" "Create snapshot backup for $(basename "$THUFUR_VM_DIR") (${snap_name}, ${snap_hint})?")" Y; then
    if (cp -c -R "$THUFUR_VM_DIR" "$snap_dir" 2>/dev/null || { rm -rf "$snap_dir" && cp -R "$THUFUR_VM_DIR" "$snap_dir"; }); then
      rm -f "$snap_dir/.lock"
      printf '%s %s\n' "$(T "已创建快照备份：" "Created snapshot backup:")" "$snap_dir"
      if [[ "${FUNCNAME[1]:-}" != finish_* ]]; then printf '%s\n' "$(T "下一步：可直接启动 $(basename "$THUFUR_VM_DIR") 使用；需要回滚时先关机再运行 $0 restore。" "Next: start $(basename "$THUFUR_VM_DIR") as usual; to roll back later, shut down and run $0 restore.")"; fi
    else
      rm -rf "$snap_dir"
      printf '[WARN] %s\n' "$(T "快照备份失败。" "Snapshot backup failed.")" >&2
      return 1
    fi
  fi
}

restore_vmware() {
  local target_name="${1:-}" vmrun_bin snaps=() line i pick
  if [[ -z "${VMWARE_VM_DIR:-}" || ! -f "$VMWARE_VM_DIR/Win.vmx" ]]; then
    echo "VMware VM not found: ${VMWARE_VM_DIR:-<unset>}" >&2; return 1
  fi
  if vmware_is_running; then
    printf '%s\n' "$(T "VMware 虚拟机正在运行，请先关机后再还原快照。" "VMware VM is running; shut it down before restoring.")" >&2
    return 1
  fi
  vmrun_bin=$(vmware_lib -x vmrun)
  if [[ -z "$vmrun_bin" ]]; then
    printf '%s\n' "$(T "未检测到 vmrun，请在 VMware Fusion 中手动还原快照。" "vmrun not found; please restore in VMware Fusion.")" >&2
    return 1
  fi
  while IFS= read -r line; do
    [[ -n "$line" ]] && snaps+=("$line")
  done < <("$vmrun_bin" listSnapshots "$VMWARE_VM_DIR/Win.vmx" 2>/dev/null | tail -n +2)
  if (( ${#snaps[@]} == 0 )); then
    printf '%s\n' "$(T "未找到可还原的 VMware 快照。" "No VMware snapshots found.")" >&2
    return 1
  fi
  if [[ -z "$target_name" ]]; then
    if (( ${#snaps[@]} == 1 )); then
      target_name="${snaps[0]}"
    elif [[ ! -t 0 ]]; then
      printf '%s\n' "$(T "存在多个快照，非交互模式请指定快照名：$0 restore vmware <快照名>" "Multiple snapshots found; specify name: $0 restore vmware <name>")" >&2
      return 1
    else
      printf '%s\n' "$(T "检测到 $(basename "$VMWARE_VM_DIR") 的可用快照：" "Available snapshots for $(basename "$VMWARE_VM_DIR"):")"
      for (( i=0; i<${#snaps[@]}; i++ )); do printf '  [%d] %s\n' "$((i+1))" "${snaps[i]}"; done
      read -r -p "$(T "请选择要还原的快照 [默认 1]: " "Select snapshot to restore [default 1]: ")" pick || return 1
      pick="${pick:-1}"
      if ! [[ "$pick" =~ ^[0-9]+$ ]] || (( pick < 1 || pick > ${#snaps[@]} )); then
        printf '%s %s\n' "$(T "无效选择：" "Invalid choice:")" "$pick" >&2; return 1
      fi
      target_name="${snaps[pick-1]}"
    fi
  fi
  if ask_yn "$(T "确认将 $(basename "$VMWARE_VM_DIR") 还原到快照「${target_name}」？当前未保存更改将丢失" "Restore $(basename "$VMWARE_VM_DIR") to snapshot '${target_name}'? Current changes will be lost")" N; then
    "$vmrun_bin" revertToSnapshot "$VMWARE_VM_DIR/Win.vmx" "$target_name"
    printf '%s %s\n' "$(T "已还原到快照：" "Restored to snapshot:")" "$target_name"
    printf '%s\n' "$(T "下一步：原快照已保留，可直接启动 $(basename "$VMWARE_VM_DIR") 继续使用。" "Next: snapshot kept intact; start $(basename "$VMWARE_VM_DIR") to continue.")"
    prompt_start_vm vmware "$VMWARE_VM_DIR" use
  fi
}

restore_thufur() {
  local target_name="${1:-}" thufur_bin
  if [[ -z "${THUFUR_VM_DIR:-}" || ! -f "$THUFUR_VM_DIR/config.toml" ]]; then
    echo "Thufur VM not found: ${THUFUR_VM_DIR:-<unset>}" >&2; return 1
  fi
  if thufur_is_running; then
    printf '%s\n' "$(T "Thufur 虚拟机正在运行，请先关机后再还原快照。" "Thufur VM is running; shut it down before restoring.")" >&2
    return 1
  fi
  thufur_bin=$(thufur_cli)
  if [[ -n "$thufur_bin" ]]; then
    local snap_ids=() snap_labels=() sid sts sname target_id="" target_label="" i pick
    while IFS=$'\t' read -r sid sts sname; do
      [[ -z "$sid" && -z "$sname" ]] && continue
      if [[ -z "$sname" ]]; then
        sname="$sid"; sts="-"
      fi
      if [[ "$sid" != "-" && -n "$sid" ]]; then
        snap_ids+=("$sid")
      else
        snap_ids+=("$sname")
      fi
      if [[ "$sts" != "-" && -n "$sts" ]]; then
        snap_labels+=("${sname} (${sts})")
      else
        snap_labels+=("$sname")
      fi
    done < <("$thufur_bin" snapshot list "$THUFUR_VM_DIR" 2>/dev/null || true)
    if (( ${#snap_ids[@]} == 0 )); then
      printf '%s\n' "$(T "未找到可还原的 Thufur 快照。" "No Thufur snapshots found.")" >&2
      return 1
    fi
    if [[ -z "$target_name" ]]; then
      if (( ${#snap_ids[@]} == 1 )); then
        target_id="${snap_ids[0]}"
        target_label="${snap_labels[0]}"
      elif [[ ! -t 0 ]]; then
        printf '%s\n' "$(T "存在多个快照，非交互模式请指定快照名：$0 restore thufur <快照名>" "Multiple snapshots found; specify name: $0 restore thufur <name>")" >&2
        return 1
      else
        printf '%s\n' "$(T "检测到 $(basename "$THUFUR_VM_DIR") 的可用快照：" "Available snapshots for $(basename "$THUFUR_VM_DIR"):")"
        for (( i=0; i<${#snap_labels[@]}; i++ )); do printf '  [%d] %s\n' "$((i+1))" "${snap_labels[i]}"; done
        read -r -p "$(T "请选择要还原的快照 [默认 1]: " "Select snapshot to restore [default 1]: ")" pick || return 1
        pick="${pick:-1}"
        if ! [[ "$pick" =~ ^[0-9]+$ ]] || (( pick < 1 || pick > ${#snap_ids[@]} )); then
          printf '%s %s\n' "$(T "无效选择：" "Invalid choice:")" "$pick" >&2; return 1
        fi
        target_id="${snap_ids[pick-1]}"
        target_label="${snap_labels[pick-1]}"
      fi
    else
      target_id="$target_name"
      target_label="$target_name"
    fi
    if ask_yn "$(T "确认将 $(basename "$THUFUR_VM_DIR") 还原到快照「${target_label}」？当前未保存更改将丢失" "Restore $(basename "$THUFUR_VM_DIR") to snapshot '${target_label}'? Current changes will be lost")" N; then
      "$thufur_bin" snapshot restore "$THUFUR_VM_DIR" "$target_id"
      printf '%s %s\n' "$(T "已还原到快照：" "Restored to snapshot:")" "$target_label"
      printf '%s\n' "$(T "下一步：原快照已保留，可直接启动 $(basename "$THUFUR_VM_DIR") 继续使用。" "Next: snapshot kept intact; start $(basename "$THUFUR_VM_DIR") to continue.")"
      prompt_start_vm thufur "$THUFUR_VM_DIR" use
    fi
    return 0
  fi

  local snap_base="${THUFUR_VM_DIR%/}" snap_dir="" snaps=() d i pick snap_hint tmp_restore
  snap_base="${snap_base%.thufur}"
  if [[ -n "$target_name" ]]; then
    if [[ -d "$target_name" && -f "$target_name/config.toml" ]]; then
      snap_dir="$target_name"
    elif [[ -d "${snap_base}-${target_name}.thufur" ]]; then
      snap_dir="${snap_base}-${target_name}.thufur"
    else
      printf '%s %s\n' "$(T "未找到指定快照备份：" "Snapshot backup not found:")" "$target_name" >&2
      return 1
    fi
  else
    shopt -s nullglob
    for d in "${snap_base}"-*.thufur; do
      [[ -f "$d/config.toml" ]] && snaps+=("$d")
    done
    shopt -u nullglob
    if (( ${#snaps[@]} == 0 )); then
      printf '%s\n' "$(T "未找到快照备份目录（如 $(basename "${snap_base}-Baseline.thufur")）。" "No snapshot backups found (e.g. $(basename "${snap_base}-Baseline.thufur")).")" >&2
      return 1
    elif (( ${#snaps[@]} == 1 )); then
      snap_dir="${snaps[0]}"
    elif [[ ! -t 0 ]]; then
      printf '%s\n' "$(T "存在多个快照备份，非交互模式请指定名称：$0 restore thufur <名称>" "Multiple snapshot backups found; specify name: $0 restore thufur <name>")" >&2
      return 1
    else
      printf '%s\n' "$(T "检测到 $(basename "$THUFUR_VM_DIR") 的可用快照备份：" "Available snapshot backups for $(basename "$THUFUR_VM_DIR"):")"
      for (( i=0; i<${#snaps[@]}; i++ )); do printf '  [%d] %s\n' "$((i+1))" "$(basename "${snaps[i]}")"; done
      read -r -p "$(T "请选择要还原的快照 [默认 1]: " "Select snapshot to restore [default 1]: ")" pick || return 1
      pick="${pick:-1}"
      if ! [[ "$pick" =~ ^[0-9]+$ ]] || (( pick < 1 || pick > ${#snaps[@]} )); then
        printf '%s %s\n' "$(T "无效选择：" "Invalid choice:")" "$pick" >&2; return 1
      fi
      snap_dir="${snaps[pick-1]}"
    fi
  fi
  if df -T apfs "$THUFUR_VM_DIR" >/dev/null 2>&1; then
    snap_hint=$(T "APFS 零拷贝，原快照保留" "APFS zero-copy, snapshot kept")
  else
    snap_hint=$(T "整包复制，原快照保留" "full copy, snapshot kept")
  fi
  if ask_yn "$(T "确认用 $(basename "$snap_dir") 覆盖还原 $(basename "$THUFUR_VM_DIR")（${snap_hint}）？当前更改将丢失" "Overwrite $(basename "$THUFUR_VM_DIR") from $(basename "$snap_dir") (${snap_hint})? Current changes will be lost")" N; then
    tmp_restore="${THUFUR_VM_DIR%/}.restoring.$$"
    local old_bak="${THUFUR_VM_DIR%/}.old.$$"
    rm -rf "$tmp_restore" "$old_bak"
    if (cp -c -R "$snap_dir" "$tmp_restore" 2>/dev/null || { rm -rf "$tmp_restore" && cp -R "$snap_dir" "$tmp_restore"; }); then
      rm -f "$tmp_restore/.lock"
      if mv "$THUFUR_VM_DIR" "$old_bak" && mv "$tmp_restore" "$THUFUR_VM_DIR"; then
        rm -rf "$old_bak"
        printf '%s %s <- %s\n' "$(T "已还原虚拟机：" "Restored VM:")" "$THUFUR_VM_DIR" "$(basename "$snap_dir")"
        printf '%s\n' "$(T "下一步：原快照已保留，可直接启动 $(basename "$THUFUR_VM_DIR") 继续使用。" "Next: snapshot kept intact; start $(basename "$THUFUR_VM_DIR") to continue.")"
        prompt_start_vm thufur "$THUFUR_VM_DIR" use
      else
        [[ -d "$old_bak" && ! -e "$THUFUR_VM_DIR" ]] && mv "$old_bak" "$THUFUR_VM_DIR"
        rm -rf "$tmp_restore"
        printf '[WARN] %s\n' "$(T "还原切换失败，原虚拟机已保留。" "Restore swap failed; original VM preserved.")" >&2
        return 1
      fi
    else
      rm -rf "$tmp_restore"
      printf '[WARN] %s\n' "$(T "还原失败，原虚拟机未改动。" "Restore failed; original VM untouched.")" >&2
      return 1
    fi
  fi
}

finish_vmware() {
  if [[ -z "${VMWARE_VM_DIR:-}" || ! -f "$VMWARE_VM_DIR/Win.vmx" ]]; then
    echo "VMware VM not found: ${VMWARE_VM_DIR:-<unset>}" >&2
    return 1
  fi
  local vm_name
  vm_name=$(basename "${VMWARE_VM_DIR%/}" .vmwarevm)
  printf '==> %s %s (VMware: %s)\n' "$(T "收口" "Finalizing")" "$vm_name" "$VMWARE_VM_DIR"
  local vmrun_bin is_running=0
  vmrun_bin=$(vmware_lib -x vmrun)
  vmware_is_running && is_running=1
  if (( is_running == 1 )); then
    if [[ -n "$vmrun_bin" ]] && ask_yn "$(T "VMware 虚拟机正在运行，是否通过 vmrun 正常关机以继续？" "VM is running. Gracefully shut down via vmrun?")" Y; then
      "$vmrun_bin" stop "$VMWARE_VM_DIR/Win.vmx" soft >/dev/null 2>&1 || true
      printf '%s\n' "$(T "正在等待关机完成..." "Waiting for shutdown...")"
      local i
      for i in $(seq 1 30); do
        if ! vmware_is_running; then is_running=0; break; fi
        sleep 2
      done
    fi
    if (( is_running == 1 )); then
      printf '%s %s finish\n' "$(T "虚拟机仍在运行，请先在 Windows 内正常关机后再执行：" "VM still running. Shut down Windows first, then re-run:")" "$0" >&2
      return 1
    fi
  fi
  if vmware_has_media; then
    if ask_yn "$(T "是否弹出两张安装光盘（原版 ISO 与引导盘）？" "Eject both install CD/DVD images?")" Y; then
      python3 - "$VMWARE_VM_DIR/Win.vmx" << 'PY'
import re, sys
p = sys.argv[1]
with open(p, 'r', encoding='utf-8') as f:
    s = f.read()
for dev in ('sata0:1', 'sata0:2'):
    s = re.sub(rf'(?m)^{re.escape(dev)}\.present\s*=\s*".*"$', f'{dev}.present = "FALSE"', s)
with open(p, 'w', encoding='utf-8') as f:
    f.write(s)
PY
      printf '%s %s\n' "$(T "已弹出安装光盘：" "Ejected install CDs:")" "$VMWARE_VM_DIR/Win.vmx"
    fi
  else
    printf '%s\n' "$(T "安装光盘已处于弹出状态，跳过。" "Install CDs already ejected; skipping.")"
  fi
  if ! vmware_has_media && [[ -f "$WORK_DIR/vmware-setup.iso" ]]; then
    if ask_yn "$(T "是否删除中间引导盘 vmware-setup.iso？（原版 ISO 将保留）" "Delete intermediate boot ISO vmware-setup.iso? (original ISO is kept)")" Y; then
      rm -f "$WORK_DIR/vmware-setup.iso"
      printf '%s %s\n' "$(T "已删除中间引导盘：" "Deleted intermediate boot ISO:")" "$WORK_DIR/vmware-setup.iso"
    fi
  fi
  local vdisk_mgr vmdk_path="$VMWARE_VM_DIR/Win.vmdk"
  vdisk_mgr=$(vmware_lib -x vmware-vdiskmanager)
  if [[ -n "$vdisk_mgr" && -f "$vmdk_path" ]]; then
    local sz_before sz_after
    sz_before=$(du -sh "$VMWARE_VM_DIR" 2>/dev/null | awk '{print $1}')
    if ask_yn "$(T "是否回收系统盘空洞以缩容（当前虚拟机占 ${sz_before:-未知}，会重写磁盘产生较大读写）？" "Shrink virtual disk to reclaim free space (VM currently ${sz_before:-unknown}; heavy disk I/O)?")" Y; then
      printf '%s\n' "$(T "正在回收系统盘空洞（vmware-vdiskmanager -k）..." "Shrinking virtual disk (vmware-vdiskmanager -k)...")"
      if "$vdisk_mgr" -k "$vmdk_path"; then
        sz_after=$(du -sh "$VMWARE_VM_DIR" 2>/dev/null | awk '{print $1}')
        printf '%s %s -> %s\n' "$(T "系统盘缩容完成：" "Virtual disk shrunk:")" "${sz_before:-?}" "${sz_after:-?}"
      else
        printf '[WARN] %s\n' "$(T "系统盘缩容失败，已保留原磁盘镜像。" "Disk shrink failed; original disk preserved.")" >&2
      fi
    fi
  fi
  snapshot_vmware
  printf '%s\n' "$(T "下一步：收尾完成，可直接启动 $(basename "$VMWARE_VM_DIR") 正常使用；后续可随时运行 $0 管理快照与还原。" "Next: finalized. Start $(basename "$VMWARE_VM_DIR") to use; run $0 anytime to snapshot or restore.")"
}

finish_thufur() {
  if [[ -z "${THUFUR_VM_DIR:-}" || ! -f "$THUFUR_VM_DIR/config.toml" ]]; then
    echo "Thufur VM not found: ${THUFUR_VM_DIR:-<unset>}" >&2
    return 1
  fi
  local vm_name ssh_port
  vm_name=$(basename "${THUFUR_VM_DIR%/}" .thufur)
  printf '==> %s %s (Thufur: %s)\n' "$(T "收口" "Finalizing")" "$vm_name" "$THUFUR_VM_DIR"
  local is_running=0
  thufur_is_running && is_running=1
  if (( is_running == 1 )); then
    ssh_port=$(thufur_ssh_port)
    if [[ -n "$ssh_port" ]]; then
      local ssh_opts=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=5 -p "$ssh_port")
      if ask_yn "$(T "是否先通过 SSH 清理 Windows 临时文件与缓存并执行 ReTrim？" "Clean Windows temp/cache folders and run ReTrim via SSH first?")" Y; then
        ssh "${ssh_opts[@]}" "${WIN_USER:-admin}@127.0.0.1" \
          'powershell -NoProfile -Command "foreach($p in @(\"$env:SystemRoot\Temp\",\"$env:LOCALAPPDATA\Temp\",\"$env:TEMP\",\"C:\TEMP\",\"$env:SystemRoot\SoftwareDistribution\Download\")){if($p -and (Test-Path $p)){Get-ChildItem $p -Force -EA SilentlyContinue|Remove-Item -Recurse -Force -EA SilentlyContinue}}; foreach($p in @(\"C:\PerfLogs\",\"C:\PerfLog\",\"C:\Windows.old\")){if(Test-Path $p){Remove-Item $p -Recurse -Force -EA SilentlyContinue}}; Optimize-Volume -DriveLetter C -ReTrim -EA SilentlyContinue | Out-Null"' \
          && printf '%s\n' "$(T "已清理 Windows 临时文件与缓存并完成 ReTrim。" "Cleaned Windows temp/cache files and ran ReTrim.")" \
          || printf '%s\n' "$(T "SSH 清理失败，继续后续步骤。" "SSH cleanup failed; continuing.")" >&2
      fi
      if ask_yn "$(T "虚拟机正在运行，是否通过 SSH 正常关机以继续弹出介质？" "VM is running. Shut down via SSH to eject media?")" Y; then
        ssh "${ssh_opts[@]}" "${WIN_USER:-admin}@127.0.0.1" 'powershell -NoProfile -Command -' << 'PS' || true
$d = Get-CimInstance Win32_Volume -Filter "DriveLetter='D:'" -EA SilentlyContinue
$e = Get-CimInstance Win32_Volume -Filter "DriveLetter='E:'" -EA SilentlyContinue
if ($e -and $e.DriveType -eq 5) {
  if ($d -and $d.Label -eq 'OPONWIN') {
    Remove-ItemProperty 'HKLM:\SYSTEM\MountedDevices' -Name '\DosDevices\D:','\DosDevices\E:' -EA SilentlyContinue
  } elseif (-not $d) {
    $e | Set-CimInstance -Property @{DriveLetter='D:'} -EA SilentlyContinue | Out-Null
  }
}
shutdown /s /t 0
PS
        printf '%s\n' "$(T "正在等待关机完成..." "Waiting for shutdown...")"
        local i
        for i in $(seq 1 30); do
          if ! thufur_is_running; then is_running=0; break; fi
          sleep 2
        done
      fi
    fi
    if (( is_running == 1 )); then
      printf '%s %s finish\n' "$(T "虚拟机仍在运行，请先在 Windows 内正常关机后再执行：" "VM still running. Shut down Windows first, then re-run:")" "$0" >&2
      return 1
    fi
  fi
  if thufur_has_media; then
    if ask_yn "$(T "是否弹出安装 ISO 与 Removable/Setup.img 并清理包内镜像副本？" "Eject install ISO & Removable/Setup.img and delete bundle copies?")" Y; then
      python3 - "$THUFUR_VM_DIR/config.toml" << 'PY'
import re, sys
p = sys.argv[1]
with open(p, 'r', encoding='utf-8') as f:
    s = f.read()
s = re.sub(r'(?m)^media\s*=\s*\[[^\]]*\]$', 'media = ["Disks/Disk.qcow2"]', s, count=1)
s = re.sub(r'(?m)^removable\s*=\s*".*"\n?', '', s)
with open(p, 'w', encoding='utf-8') as f:
    f.write(s)
PY
      rm -f "$THUFUR_VM_DIR/Images"/*.iso "$THUFUR_VM_DIR/Removable/Setup.img"
      printf '%s %s\n' "$(T "已弹出安装介质：" "Ejected install media:")" "$THUFUR_VM_DIR"
    fi
  else
    printf '%s\n' "$(T "安装介质已处于弹出状态，跳过。" "Install media already ejected; skipping.")"
  fi
  if [[ -f "$WORK_DIR/thufur-setup.img" ]]; then
    if ask_yn "$(T "是否删除外部中间引导盘 thufur-setup.img？（原版 ISO 将保留）" "Delete external intermediate boot disk thufur-setup.img? (original ISO is kept)")" Y; then
      rm -f "$WORK_DIR/thufur-setup.img"
      printf '%s %s\n' "$(T "已删除中间引导盘：" "Deleted intermediate boot disk:")" "$WORK_DIR/thufur-setup.img"
    fi
  fi
  local disk_qcow2="$THUFUR_VM_DIR/Disks/Disk.qcow2" qemu_img_bin=""
  qemu_img_bin=$(command -v qemu-img 2>/dev/null || true)
  if [[ -f "$disk_qcow2" && -n "$qemu_img_bin" ]]; then
    local sz_before sz_after tmp_qcow2="$THUFUR_VM_DIR/Disks/Disk.compact.qcow2"
    sz_before=$(du -h "$disk_qcow2" 2>/dev/null | awk '{print $1}')
    if ask_yn "$(T "是否回收系统盘空洞以缩容（当前 Disk.qcow2 占 ${sz_before:-未知}，需重写镜像产生较大读写，不启用耗时压缩）？" "Reclaim free space in Disk.qcow2 (currently ${sz_before:-unknown}; rewrites image with heavy I/O, no slow compression)?")" Y; then
      rm -f "$tmp_qcow2"
      printf '%s\n' "$(T "正在回收系统盘空洞（qemu-img convert，无压缩）..." "Compacting system disk (qemu-img convert, uncompressed)...")"
      if "$qemu_img_bin" convert -O qcow2 "$disk_qcow2" "$tmp_qcow2" && [[ -s "$tmp_qcow2" ]]; then
        mv -f "$tmp_qcow2" "$disk_qcow2"
        sz_after=$(du -h "$disk_qcow2" 2>/dev/null | awk '{print $1}')
        printf '%s %s -> %s\n' "$(T "系统盘缩容完成：" "System disk compacted:")" "${sz_before:-?}" "${sz_after:-?}"
      else
        rm -f "$tmp_qcow2"
        printf '[WARN] %s\n' "$(T "系统盘缩容失败，已保留原磁盘镜像。" "Disk compaction failed; original image preserved.")" >&2
      fi
    fi
  elif [[ -f "$disk_qcow2" ]]; then
    printf '[INFO] %s\n' "$(T "未安装 qemu-img，跳过 Disk.qcow2 缩容（如需回收空洞可先执行 brew install qemu 后重跑 $0 finish）。" "qemu-img not installed; skipping Disk.qcow2 compaction (install via 'brew install qemu' to enable).")"
  fi
  snapshot_thufur
  printf '%s\n' "$(T "下一步：收尾完成，可直接启动 $(basename "$THUFUR_VM_DIR") 正常使用；后续可随时运行 $0 管理快照与还原。" "Next: finalized. Start $(basename "$THUFUR_VM_DIR") to use; run $0 anytime to snapshot or restore.")"
}

vmware_has_media() {
  [[ -n "${VMWARE_VM_DIR:-}" && -f "$VMWARE_VM_DIR/Win.vmx" ]] && grep -qE '^sata0:[12]\.present[[:space:]]*=[[:space:]]*"TRUE"' "$VMWARE_VM_DIR/Win.vmx"
}

thufur_has_media() {
  [[ -n "${THUFUR_VM_DIR:-}" && -f "$THUFUR_VM_DIR/config.toml" ]] || return 1
  grep -qE '^removable[[:space:]]*=|^media[[:space:]]*=.*Images/' "$THUFUR_VM_DIR/config.toml" && return 0
  ls "$THUFUR_VM_DIR/Images"/*.iso "$THUFUR_VM_DIR/Removable/Setup.img" >/dev/null 2>&1
}

pick_target() {
  local has_t=0 has_w=0 def=1 pick
  find_first -d "/Applications/Thufur.app" "$HOME/Applications/Thufur.app" >/dev/null 2>&1 && has_t=1
  find_first -d "/Applications/VMware Fusion.app" "$HOME/Applications/VMware Fusion.app" "$HOME/Applications/VMWare.app" >/dev/null 2>&1 && has_w=1
  if (( has_t == 1 && has_w == 0 )); then echo "thufur"; return 0; fi
  if (( has_w == 1 && has_t == 0 )); then echo "vmware"; return 0; fi
  if (( has_t == 0 && has_w == 0 )); then
    printf '%s\n' "$(T "未检测到 Thufur 或 VMware Fusion（物理机标准安装无需 build.sh，直接使用 install.cmd / setup.cmd）。" "Neither Thufur nor VMware Fusion was found (physical PCs need no build.sh—use install.cmd / setup.cmd).")" >&2
    printf '%s\n' "$(T "请先安装虚拟机软件，或显式运行 $0 thufur / $0 vmware 仅离线生成引导盘。" "Install a VM app first, or run '$0 thufur' / '$0 vmware' explicitly to build setup media offline.")" >&2
    return 1
  fi
  if [[ ! -t 0 ]]; then
    printf '%s\n' "$(T "同时检测到 Thufur 与 VMware Fusion，非交互模式请显式指定：$0 thufur 或 $0 vmware" "Both Thufur and VMware Fusion found; in non-interactive mode specify '$0 thufur' or '$0 vmware'.")" >&2
    return 1
  fi
  if [[ -n "${VMWARE_VM_DIR:-}" && -f "$VMWARE_VM_DIR/Win.vmx" ]] && [[ -z "${THUFUR_VM_DIR:-}" || ! -f "$THUFUR_VM_DIR/config.toml" ]]; then
    def=2
  fi
  read -r -p "$(T "请选择虚拟机平台：[1] Thufur ($(basename "$THUFUR_VM_DIR"))  [2] VMware Fusion ($(basename "$VMWARE_VM_DIR")) [默认 ${def}]: " "Select VM platform: [1] Thufur ($(basename "$THUFUR_VM_DIR"))  [2] VMware Fusion ($(basename "$VMWARE_VM_DIR")) [default ${def}]: ")" pick || return 1
  case "${pick:-$def}" in
    1) echo "thufur" ;;
    2) echo "vmware" ;;
    *) printf '%s %s\n' "$(T "无效选择：" "Invalid choice:")" "$pick" >&2; return 1 ;;
  esac
}

pick_existing_vm() {
  local action="$1" has_w=0 has_t=0 pick
  [[ -n "${VMWARE_VM_DIR:-}" && -f "$VMWARE_VM_DIR/Win.vmx" ]] && has_w=1
  [[ -n "${THUFUR_VM_DIR:-}" && -f "$THUFUR_VM_DIR/config.toml" ]] && has_t=1
  if (( has_w == 0 && has_t == 0 )); then
    printf '%s\n' "$(T "当前目录未找到已有虚拟机。" "No existing VM found in current directory.")" >&2
    return 1
  elif (( has_w == 1 && has_t == 1 )); then
    if [[ ! -t 0 ]]; then
      printf '%s\n' "$(T "检测到多个虚拟机，非交互模式请显式指定：$0 ${action} thufur 或 $0 ${action} vmware" "Multiple VMs found; in non-interactive mode specify '$0 ${action} thufur' or '$0 ${action} vmware'.")" >&2
      return 1
    fi
    read -r -p "$(T "检测到多个虚拟机，本次操作哪个？ [1] Thufur ($(basename "$THUFUR_VM_DIR"))  [2] VMware Fusion ($(basename "$VMWARE_VM_DIR")) [默认 1]: " "Multiple VMs found. Target which? [1] Thufur ($(basename "$THUFUR_VM_DIR"))  [2] VMware Fusion ($(basename "$VMWARE_VM_DIR")) [default 1]: ")" pick || return 1
    case "${pick:-1}" in
      1) echo "thufur" ;;
      2) echo "vmware" ;;
      *) printf '%s %s\n' "$(T "无效选择：" "Invalid choice:")" "$pick" >&2; return 1 ;;
    esac
  elif (( has_t == 1 )); then
    echo "thufur"
  else
    echo "vmware"
  fi
}

run_vm_action() {
  local action="$1" arg2="${2:-}" arg3="${3:-}" plat="" extra=""
  case "$arg2" in
    ""|auto) plat=$(pick_existing_vm "$action") || return 1; extra="$arg3" ;;
    thufur) plat="thufur"; extra="$arg3" ;;
    vmware) plat="vmware"; extra="$arg3" ;;
    *)
      if [[ "$action" == "finish" ]]; then
        echo "Usage: $0 finish [thufur|vmware]" >&2; return 1
      fi
      plat=$(pick_existing_vm "$action") || return 1
      extra="$arg2"
      ;;
  esac
  "${action}_${plat}" "$extra"
}

pick_action() {
  local vm_names="" pick
  [[ -n "${THUFUR_VM_DIR:-}" && -f "$THUFUR_VM_DIR/config.toml" ]] && vm_names="$(basename "$THUFUR_VM_DIR")"
  if [[ -n "${VMWARE_VM_DIR:-}" && -f "$VMWARE_VM_DIR/Win.vmx" ]]; then
    vm_names="${vm_names:+${vm_names} / }$(basename "$VMWARE_VM_DIR")"
  fi
  if [[ -z "$vm_names" ]] || [[ ! -t 0 ]]; then pick_target; return; fi
  if thufur_has_media || vmware_has_media; then
    read -r -p "$(T "检测到虚拟机 ${vm_names}（仍挂载安装介质）：[1] 收尾（清理/关机/弹出/快照）  [2] 构建 / 刷新引导盘 [默认 1]: " "Detected VM ${vm_names} (install media attached): [1] Finish (clean/eject/snapshot)  [2] Build / refresh setup media [default 1]: ")" pick || return 1
    case "${pick:-1}" in
      1) echo "finish" ;;
      2) pick_target ;;
      *) printf '%s %s\n' "$(T "无效选择：" "Invalid choice:")" "$pick" >&2; return 1 ;;
    esac
  else
    read -r -p "$(T "检测到虚拟机 ${vm_names}（已弹出安装介质）：[1] 创建快照  [2] 还原快照  [3] 构建 / 刷新引导盘 [默认 1]: " "Detected VM ${vm_names} (already finalized): [1] Snapshot  [2] Restore snapshot  [3] Build / refresh setup media [default 1]: ")" pick || return 1
    case "${pick:-1}" in
      1) echo "snapshot" ;;
      2) echo "restore" ;;
      3) pick_target ;;
      *) printf '%s %s\n' "$(T "无效选择：" "Invalid choice:")" "$pick" >&2; return 1 ;;
    esac
  fi
}

print_usage() {
  cat <<EOF
$(T "用法: $0 [thufur|vmware|finish|snapshot|restore|ssh]（仅用于 macOS 虚拟机；物理机直接使用 install.cmd / setup.cmd）" "Usage: $0 [thufur|vmware|finish|snapshot|restore|ssh] (macOS VMs only; physical PCs use install.cmd / setup.cmd)")
  $(T "(无参数)                         自动检测平台与状态（构建 / 收尾 / 快照 / 还原）" "(no args)                        Auto-detect platform and VM state (build / finish / snapshot / restore)")
  thufur | vmware                  $(T "构建或刷新对应平台的虚拟机与引导盘" "Build or refresh setup media and VM bundle")
  finish [thufur|vmware]           $(T "装完收尾：清理、关机、弹出安装介质并创建基线快照" "Finalize after install: clean, shut down, eject media and snapshot")
  $(T "snapshot [thufur|vmware] [名称]  为已关机虚拟机创建快照（Thufur 无 CLI 时自动 APFS 零拷贝或整包备份）" "snapshot [thufur|vmware] [name]  Snapshot a stopped VM (APFS zero-copy clone or full copy without Thufur CLI)")
  $(T "restore [thufur|vmware] [名称]   将已关机虚拟机还原到指定快照（保留原快照，可反复回滚）" "restore [thufur|vmware] [name]   Restore a stopped VM from a snapshot (keeps snapshot intact)")
  ssh [命令...]                    $(T "免记端口直接 SSH 连接 Thufur 虚拟机" "SSH directly into Thufur VM using its configured port")
  -h | --help                      $(T "显示本帮助信息" "Show this help message")
EOF
}

for _arg in "$@"; do
  case "$_arg" in -h|--help) print_usage; exit 0 ;; esac
done

TARGET="${1:-}"
[[ -z "$TARGET" ]] && TARGET=$(pick_action)
case "$TARGET" in
  vmware) build_vmware ;;
  thufur) build_thufur ;;
  finish) run_vm_action finish "${2:-}" "${3:-}" ;;
  snapshot) run_vm_action snapshot "${2:-}" "${3:-}" ;;
  restore) run_vm_action restore "${2:-}" "${3:-}" ;;
  ssh) shift; ssh_thufur "$@" ;;
  *) print_usage >&2; exit 1 ;;
esac
