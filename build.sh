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

print_usage() { printf "%s\n" "Usage: $0 [--fetch] [options]"; }
if (( DO_FETCH == 1 )); then fetch_win_iso "${ARCH:-arm64}"; exit 0; fi
print_usage
