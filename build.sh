#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

set -a
source config.example.env
[[ -f config.env ]] && source config.env
export STAGE="/tmp/oponwin_stage"
set +a

TOOLS_MNT="/tmp/oponwin_tools"
cleanup() {
  [[ -d "$TOOLS_MNT" ]] && hdiutil detach -force "$TOOLS_MNT" >/dev/null 2>&1 || true
  rm -rf "$STAGE" "$TOOLS_MNT" /tmp/oponwin_winw.iso
}
trap cleanup EXIT
cleanup
mkdir -p "$STAGE"

# 1. 渲染 setup.cmd、install.cmd 与 WinW (arm64) autounattend.xml
python3 - << 'PY'
import os
from xml.sax.saxutils import escape

stage = os.environ['STAGE']
reps = {
    '__USER__': os.environ.get('WIN_USER', 'admin'),
    '__FULLNAME__': os.environ.get('WIN_FULLNAME', 'Yonsm'),
    '__ORG__': os.environ.get('WIN_ORG', 'Yonsm.NET'),
    '__PASS__': os.environ.get('WIN_PASS', '12345678'),
    '__AUTO_LOGON__': os.environ.get('AUTO_LOGON', '1'),
    '__KEY__': os.environ.get('WIN_KEY', ''),
    '__KMS_HOST__': os.environ.get('WIN_KMS_HOST', ''),
}
for name in ('setup.cmd', 'install.cmd'):
    with open(name, 'r', encoding='utf-8') as f:
        s = f.read().replace('\r\n', '\n')
    for k, v in reps.items():
        s = s.replace(k, v)
    with open(f'{stage}/{name}', 'wb') as f:
        f.write(s.replace('\n', '\r\n').encode('utf-8'))

with open('unattend.xml', 'r', encoding='utf-8') as f:
    u = f.read()
def intl_comp(name, extra=''):
    return (
        f'    <component name="{name}" processorArchitecture="arm64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">\n'
        f'{extra}'
        '      <InputLocale>en-US</InputLocale>\n'
        '      <SystemLocale>en-US</SystemLocale>\n'
        '      <UILanguage>en-US</UILanguage>\n'
        '      <UserLocale>en-US</UserLocale>\n'
        '    </component>'
    )
for pass_name, comp, extra in (
    ('windowsPE', 'Microsoft-Windows-International-Core-WinPE', '      <SetupUILanguage><UILanguage>en-US</UILanguage></SetupUILanguage>\n'),
    ('oobeSystem', 'Microsoft-Windows-International-Core', ''),
):
    anchor = f'  <settings pass="{pass_name}">'
    assert anchor in u, f'missing {anchor}'
    u = u.replace(anchor, f'{anchor}\n{intl_comp(comp, extra)}', 1)
img_name = os.environ.get('WINW_IMAGE_NAME', '')
img_from = (
    f'          <InstallFrom><MetaData wcm:action="add"><Key>/IMAGE/NAME</Key>'
    f'<Value>{escape(img_name)}</Value></MetaData></InstallFrom>\n'
    if img_name else ''
)
win_key = reps['__KEY__'].strip()
product_key = (
    f'        <ProductKey><Key>{escape(win_key)}</Key><WillShowUI>OnError</WillShowUI></ProductKey>\n'
    if win_key else ''
)
xml_reps = {
    '        __PRODUCT_KEY__\n': product_key,
    '__INSTALL_FROM__': img_from,
    '__ARCH__': 'arm64',
    '__DISK__': '0',
    '__HOST__': 'WinW',
    **{k: escape(reps[k]) for k in ('__USER__', '__FULLNAME__', '__ORG__', '__PASS__')},
}
for k, v in xml_reps.items():
    u = u.replace(k, v)
with open(f'{stage}/autounattend.xml', 'wb') as f:
    f.write(u.encode('utf-8'))
PY

cp setup.reg prepare.cmd "$STAGE/"
xmllint --noout "$STAGE/autounattend.xml"

# 2. 汇总可插拔 SSH_KEYS -> authorized_keys
if [[ -n "${SSH_KEYS:-}" ]]; then
  : > "$STAGE/authorized_keys"
  for kp in $SSH_KEYS; do
    kp="${kp/#\~/$HOME}"
    [[ -f "$kp" ]] && awk 'NF' "$kp" >> "$STAGE/authorized_keys"
  done
  [[ ! -s "$STAGE/authorized_keys" ]] && rm -f "$STAGE/authorized_keys"
fi

# 3. 可选提取本机 VMware Tools (arm64)
TOOLS_ISO="/Volumes/USR/Applications/VMWare.app/Contents/Library/isoimages/arm64/windows.iso"
if [[ "${VMWARE_TOOLS:-auto}" == "auto" && -f "$TOOLS_ISO" ]]; then
  mkdir -p "$TOOLS_MNT" "$STAGE/vmware-tools"
  hdiutil attach "$TOOLS_ISO" -nobrowse -readonly -mountpoint "$TOOLS_MNT" >/dev/null 2>&1
  cp -R "$TOOLS_MNT"/* "$STAGE/vmware-tools/"
  hdiutil detach -force "$TOOLS_MNT" >/dev/null 2>&1 || true
  chmod -R u+w "$STAGE/vmware-tools"
fi

# 4. 生成轻量 WinW 引导 ISO
MKISOFS="/Volumes/USR/Applications/VMWare.app/Contents/Library/mkisofs"
"$MKISOFS" -J -joliet-long -r -V OPONWIN -o /tmp/oponwin_winw.iso "$STAGE" >/dev/null 2>&1
mkdir -p "$(dirname "$ISO_OUT")"
cp /tmp/oponwin_winw.iso "$ISO_OUT"
ls -lh "$ISO_OUT"

