#!/usr/bin/env bash
#
# Old APK Optimizer
# 自动优化老旧 Android APK（提高 targetSdk、添加兼容性属性、重新签名）
# 特别适合 2012~2016 年的 Unity 游戏
#
# 使用方法:
#   ./optimize_old_apk.sh 你的老游戏.apk
#   ./optimize_old_apk.sh 你的老游戏.apk --target-sdk 30
#   ./optimize_old_apk.sh 你的老游戏.apk --min-sdk 21 --target-sdk 28
#

set -euo pipefail

# ====================== 默认配置 ======================
DEFAULT_MIN_SDK=14
DEFAULT_TARGET_SDK=28
KEYSTORE_PASS="android"
KEY_ALIAS="oldapk"
KEY_PASS="android"

# 颜色输出
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

info()  { echo -e "${BLUE}[INFO]${NC} $*"; }
ok()    { echo -e "${GREEN}[OK]${NC} $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC} $*"; }
error() { echo -e "${RED}[ERROR]${NC} $*"; exit 1; }

# ====================== 参数解析 ======================
INPUT_APK=""
MIN_SDK=$DEFAULT_MIN_SDK
TARGET_SDK=$DEFAULT_TARGET_SDK
OUTPUT_DIR="."
KEEP_TEMP=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --min-sdk)
      MIN_SDK="$2"
      shift 2
      ;;
    --target-sdk)
      TARGET_SDK="$2"
      shift 2
      ;;
    --output-dir|-o)
      OUTPUT_DIR="$2"
      shift 2
      ;;
    --keep-temp)
      KEEP_TEMP=true
      shift
      ;;
    -h|--help)
      echo "用法: $0 <input.apk> [选项]"
      echo ""
      echo "选项:"
      echo "  --min-sdk <num>       设置 minSdkVersion (默认: $DEFAULT_MIN_SDK)"
      echo "  --target-sdk <num>    设置 targetSdkVersion (默认: $DEFAULT_TARGET_SDK)"
      echo "  --output-dir <dir>    输出目录 (默认: 当前目录)"
      echo "  --keep-temp           保留临时文件（调试用）"
      echo "  -h, --help            显示帮助"
      exit 0
      ;;
    *)
      if [[ -z "$INPUT_APK" ]]; then
        INPUT_APK="$1"
      else
        error "未知参数: $1"
      fi
      shift
      ;;
  esac
done

[[ -z "$INPUT_APK" ]] && error "请提供输入 APK 文件\n用法: $0 <your.apk>"
[[ ! -f "$INPUT_APK" ]] && error "文件不存在: $INPUT_APK"

# 检查依赖
check_deps() {
  local missing=()
  for cmd in apktool aapt zipalign apksigner keytool java; do
    if ! command -v "$cmd" &>/dev/null; then
      missing+=("$cmd")
    fi
  done
  if [[ ${#missing[@]} -gt 0 ]]; then
    error "缺少依赖工具: ${missing[*]}\n\n请安装:\n  Ubuntu/Debian: sudo apt install apktool zipalign apksigner android-sdk-build-tools openjdk-17-jdk\n  macOS: brew install apktool"
  fi
}

check_deps

# ====================== 准备工作 ======================
BASENAME=$(basename "$INPUT_APK" .apk)
WORK_DIR=$(mktemp -d)
DECOMPILED="$WORK_DIR/decompiled"
UNSIGNED="$WORK_DIR/${BASENAME}_unsigned.apk"
ALIGNED="$WORK_DIR/${BASENAME}_aligned.apk"
KEYSTORE="$WORK_DIR/temp.keystore"
FINAL_APK="${OUTPUT_DIR}/${BASENAME}_optimized.apk"

mkdir -p "$OUTPUT_DIR"
info "工作目录: $WORK_DIR"
info "输入文件: $INPUT_APK"
info "输出文件: $FINAL_APK"
info "minSdkVersion → $MIN_SDK | targetSdkVersion → $TARGET_SDK"
echo

# ====================== 1. 反编译 ======================
info "1/6 正在反编译 APK..."
apktool d -f "$INPUT_APK" -o "$DECOMPILED" > /dev/null
ok "反编译完成"

# ====================== 2. 修改 apktool.yml ======================
info "2/6 修改 sdk 版本..."
YML="$DECOMPILED/apktool.yml"

if grep -q "minSdkVersion:" "$YML"; then
  sed -i "s/minSdkVersion: .*/minSdkVersion: '$MIN_SDK'/" "$YML"
else
  # 如果没有 sdkInfo，就插入
  sed -i "/packageInfo:/i\sdkInfo:\n  minSdkVersion: '$MIN_SDK'\n  targetSdkVersion: '$TARGET_SDK'" "$YML"
fi

if grep -q "targetSdkVersion:" "$YML"; then
  sed -i "s/targetSdkVersion: .*/targetSdkVersion: '$TARGET_SDK'/" "$YML"
fi
ok "apktool.yml 已更新"

# ====================== 3. 修改 AndroidManifest.xml ======================
info "3/6 修改 AndroidManifest.xml..."
MANIFEST="$DECOMPILED/AndroidManifest.xml"

# 备份原文件
cp "$MANIFEST" "$MANIFEST.bak"

# 使用 Python 做更可靠的 XML 修改（避免 sed 破坏结构）
python3 - << 'PYEOF'
import re
import sys

manifest_path = sys.argv[1]
min_sdk = sys.argv[2]
target_sdk = sys.argv[3]

with open(manifest_path, "r", encoding="utf-8") as f:
    content = f.read()

# 移除 installLocation（已废弃）
content = re.sub(r'\s*android:installLocation="[^"]*"', '', content)

# 在 <manifest> 标签添加 compileSdk 相关属性（可选）
if 'android:compileSdkVersion' not in content:
    content = content.replace(
        '<manifest ',
        f'<manifest android:compileSdkVersion="{target_sdk}" android:compileSdkVersionCodename="13" ',
        1
    )

# 处理 <application> 标签
app_attrs = [
    'android:extractNativeLibs="true"',
    'android:usesCleartextTraffic="true"',
    'android:requestLegacyExternalStorage="true"',
]

# 找到 <application ...> 
app_match = re.search(r'<application\b([^>]*)>', content, re.DOTALL)
if app_match:
    attrs = app_match.group(1)
    for attr in app_attrs:
        key = attr.split('=')[0]
        if key not in attrs:
            attrs += f' {attr}'
    content = content[:app_match.start()] + f'<application{attrs}>' + content[app_match.end():]

# 给有 MAIN/LAUNCHER 的 activity 添加 android:exported="true"
def add_exported(match):
    tag = match.group(0)
    if 'android:exported' not in tag:
        # 在 > 前插入
        return tag[:-1] + ' android:exported="true">'
    return tag

# 简单处理：给所有 activity 加上 exported（老游戏通常只有一个主 Activity）
content = re.sub(
    r'<activity\b[^>]*>',
    add_exported,
    content
)

with open(manifest_path, "w", encoding="utf-8") as f:
    f.write(content)

print("Manifest 修改完成")
PYEOF
python3 - "$MANIFEST" "$MIN_SDK" "$TARGET_SDK"
ok "AndroidManifest.xml 已更新"

# ====================== 4. 重新打包 ======================
info "4/6 正在重新打包..."
apktool b "$DECOMPILED" -o "$UNSIGNED" > /dev/null
ok "打包完成"

# ====================== 5. 对齐 ======================
info "5/6 正在 zipalign..."
zipalign -v 4 "$UNSIGNED" "$ALIGNED" > /dev/null
ok "对齐完成"

# ====================== 6. 签名 ======================
info "6/6 正在签名..."

# 生成临时密钥库（仅用于本地测试）
keytool -genkey -v \
  -keystore "$KEYSTORE" \
  -alias "$KEY_ALIAS" \
  -keyalg RSA \
  -keysize 2048 \
  -validity 10000 \
  -storepass "$KEYSTORE_PASS" \
  -keypass "$KEY_PASS" \
  -dname "CN=Old APK Optimizer, OU=GitHub, O=Community, L=Unknown, S=Unknown, C=US" \
  > /dev/null 2>&1

apksigner sign \
  --ks "$KEYSTORE" \
  --ks-key-alias "$KEY_ALIAS" \
  --ks-pass "pass:$KEYSTORE_PASS" \
  --key-pass "pass:$KEY_PASS" \
  --out "$FINAL_APK" \
  "$ALIGNED"

# 验证签名
apksigner verify --verbose "$FINAL_APK" > /dev/null
ok "签名完成并验证通过"

# ====================== 清理 ======================
if [[ "$KEEP_TEMP" == false ]]; then
  rm -rf "$WORK_DIR"
else
  info "临时文件保留在: $WORK_DIR"
fi

echo
ok "========================================"
ok "优化完成！"
ok "输出文件: $FINAL_APK"
ok "========================================"
echo
info "安装建议："
echo "  1. 直接安装（推荐）"
echo "  2. 如果提示「为旧版 Android 构建」，使用："
echo "     adb install --bypass-low-target-sdk-block \"$FINAL_APK\""
echo
info "注意："
echo "  • 本工具只解决 targetSdk 过低和部分兼容问题"
echo "  • 如果手机是「纯 64 位」且游戏只有 32 位库，仍然无法安装"
echo "  • 运行时可能还有兼容问题（尤其是很老的 Unity Mono 游戏）"
echo
