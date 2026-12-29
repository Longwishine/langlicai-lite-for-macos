#!/usr/bin/env bash
# ==============================================================================
# 浪理财Lite for macOS - V0.1 一键启动与验证脚本
#
# 功能:
# 1. 支持直连 (--direct) 与 Clash 代理 (--clash [port], 默认 7890)
# 2. 启动无窗口 ARM64 Android 14 模拟器 (2 cores, 2048MB RAM, -gpu host)
# 3. 等待 adb wait-for-device 与 sys.boot_completed == 1
# 4. 自动保留数据更新安装 APK (adb install -r) 并预授权 .llpatch 热升级权限
# 5. 启动 scrcpy 虚拟屏幕投屏，支持任意无极窗口尺寸调节
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

AVD_NAME="LangLiCaiRuntime"
TARGET_PACKAGE="com.langlicai.portfolio"
NETWORK_MODE="direct"
CLASH_PORT="7890"
APK_PATH=""
WINDOW_SIZE=""
SKIP_INSTALL=0

usage() {
    cat <<EOF
Usage: $0 [options]

Options:
  --direct              Use direct NAT network (default)
  --clash [port]        Route emulator HTTP traffic via Clash on host (default port: 7890)
  --apk <path>          Specify local APK path to install/update
  --size <WxH>          Initial scrcpy window size, e.g. 450x800 (freeform resize remains enabled)
  --avd <name>          Override AVD name (default: LangLiCaiRuntime)
  --no-install          Skip APK installation step
  -h, --help            Show this help message
EOF
    exit 0
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --direct)
            NETWORK_MODE="direct"
            shift
            ;;
        --clash)
            NETWORK_MODE="clash"
            if [[ $# -ge 2 && "$2" =~ ^[0-9]+$ ]]; then
                CLASH_PORT="$2"
                shift 2
            else
                shift
            fi
            ;;
        --apk)
            if [[ $# -lt 2 ]]; then
                echo "错误: --apk 需要提供文件路径"
                exit 1
            fi
            APK_PATH="$2"
            shift 2
            ;;
        --size)
            if [[ $# -lt 2 || ! "$2" =~ ^[0-9]+x[0-9]+$ ]]; then
                echo "错误: --size 格式必须为 <宽>x<高>，例如 450x800"
                exit 1
            fi
            WINDOW_SIZE="$2"
            shift 2
            ;;
        --avd)
            AVD_NAME="$2"
            shift 2
            ;;
        --no-install)
            SKIP_INSTALL=1
            shift
            ;;
        -h|--help)
            usage
            ;;
        *)
            echo "未知参数: $1"
            usage
            ;;
    esac
done

# 补全常用工具路径
export ANDROID_SDK_ROOT="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-${HOME}/Library/Android/sdk}}"
for dir in \
    "/opt/homebrew/bin" \
    "${ANDROID_SDK_ROOT}/platform-tools" \
    "${ANDROID_SDK_ROOT}/emulator" \
    "${HOME}/Library/Android/sdk/platform-tools" \
    "${HOME}/Library/Android/sdk/emulator"; do
    if [[ -d "${dir}" && ":${PATH}:" != *":${dir}:"* ]]; then
        export PATH="${dir}:${PATH}"
    fi
done

for tool in adb emulator scrcpy; do
    if ! command -v "${tool}" >/dev/null 2>&1; then
        echo "错误: 未找到 ${tool}。请先运行 bash \"${SCRIPT_DIR}/setup-runtime.sh --auto-install\""
        exit 1
    fi
done

# 解析自动缓存或仓库内的 APK
if [[ -z "${APK_PATH}" && "${SKIP_INSTALL}" -eq 0 ]]; then
    CACHE_DIR="${HOME}/Library/Application Support/LangLiCaiLite/apk"
    if [[ -f "${CACHE_DIR}/latest.apk" ]]; then
        APK_PATH="${CACHE_DIR}/latest.apk"
    else
        APK_PATH="$(find "${CACHE_DIR}" -maxdepth 1 -name "langlicai-lite-*.apk" 2>/dev/null | sort -V | tail -n1 || true)"
    fi
    if [[ -z "${APK_PATH}" ]]; then
        APK_PATH="$(find "${REPO_ROOT}/Sources/LangLiCai/Resources" -maxdepth 1 -name "langlicai-lite-*.apk" 2>/dev/null | sort -V | tail -n1 || true)"
    fi
fi

# ------------------------------------------------------------------------------
# 1. 启动无窗口 ARM64 模拟器
# ------------------------------------------------------------------------------
STARTED_EMU=0
EMU_PID=""

cleanup() {
    if [[ "${STARTED_EMU}" -eq 1 && -n "${EMU_PID}" ]]; then
        echo ""
        echo "==> 正在关闭本次启动的无窗口模拟器..."
        adb emu kill >/dev/null 2>&1 || true
        kill "${EMU_PID}" >/dev/null 2>&1 || true
    fi
}
trap cleanup EXIT INT TERM

if adb devices 2>/dev/null | grep -qE '^emulator-[0-9]+[[:space:]]+device'; then
    echo "==> 检测到运行中的 Android 模拟器，直接复用。"
else
    EMU_ARGS=(
        -avd "${AVD_NAME}"
        -no-window
        -no-audio
        -gpu host
        -cores 3
        -memory 3072
        -no-boot-anim
    )

    if [[ "${NETWORK_MODE}" == "clash" ]]; then
        EMU_ARGS+=(-http-proxy "http://10.0.2.2:${CLASH_PORT}")
        echo "==> 网络模式: Clash 代理 (http://10.0.2.2:${CLASH_PORT})"
    else
        echo "==> 网络模式: 直连 NAT"
    fi

    echo "==> 启动无窗口模拟器 (${AVD_NAME}, 3 cores, 3072MB, gpu=host)..."
    emulator "${EMU_ARGS[@]}" >/tmp/langlicai-emulator.log 2>&1 &
    EMU_PID=$!
    STARTED_EMU=1
fi

# ------------------------------------------------------------------------------
# 2. 等待 ADB 设备与系统启动完成
# ------------------------------------------------------------------------------
echo "==> 等待设备连接 (adb wait-for-device)..."
adb wait-for-device

echo "==> 等待 Android 系统就绪 (sys.boot_completed == 1)..."
BOOT_TIMEOUT=120
ELAPSED=0
while true; do
    BOOT_COMPLETED="$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r\n' || true)"
    if [[ "${BOOT_COMPLETED}" == "1" ]]; then
        break
    fi
    if [[ "${ELAPSED}" -ge "${BOOT_TIMEOUT}" ]]; then
        echo "错误: 等待模拟器启动超时 (${BOOT_TIMEOUT}s)。请查看日志 /tmp/langlicai-emulator.log"
        exit 1
    fi
    sleep 2
    ELAPSED=$((ELAPSED + 2))
done
echo "  [OK] Android 系统已就绪 (${ELAPSED}s)"

# ------------------------------------------------------------------------------
# 3. 安装/保留数据更新 APK 并预授权应用内 .llpatch 热升级
# ------------------------------------------------------------------------------
if [[ "${SKIP_INSTALL}" -eq 0 && -n "${APK_PATH}" ]]; then
    if [[ -f "${APK_PATH}" ]]; then
        echo "==> 保留数据安装/更新 APK: ${APK_PATH}"
        adb install -r -d "${APK_PATH}" || adb install -r "${APK_PATH}"
    else
        echo "警告: 指定的 APK 不存在: ${APK_PATH}，跳过安装。"
    fi
elif [[ "${SKIP_INSTALL}" -eq 0 ]]; then
    echo "提示: 未找到本地缓存 APK，跳过安装步骤（假设沙箱内已安装 ${TARGET_PACKAGE}）。"
fi

echo "==> 预授权应用内 .llpatch 热升级权限 (REQUEST_INSTALL_PACKAGES)..."
adb shell appops set "${TARGET_PACKAGE}" REQUEST_INSTALL_PACKAGES allow || true

# ------------------------------------------------------------------------------
# 4. 启动 scrcpy 投屏 (允许无极自由缩放窗口)
# ------------------------------------------------------------------------------
SCRCPY_ARGS=(
    --new-display=1600x1200/300
    --start-app="${TARGET_PACKAGE}"
    --no-vd-system-decorations
    --video-codec=h264
    --max-fps=30
    --video-bit-rate=8M
    --no-audio
    --window-title="浪理财Lite"
)

if [[ -n "${WINDOW_SIZE}" ]]; then
    WIN_W="${WINDOW_SIZE%x*}"
    WIN_H="${WINDOW_SIZE#*x}"
    SCRCPY_ARGS+=(--window-width="${WIN_W}" --window-height="${WIN_H}")
    echo "==> 初始窗口尺寸: ${WIN_W}x${WIN_H} (支持自由无极拖拽缩放)"
fi

echo "==> 启动 scrcpy 渲染窗口..."
scrcpy "${SCRCPY_ARGS[@]}"
