#!/usr/bin/env bash
# ==============================================================================
# 浪理财Lite for macOS - Android Runtime 环境检测与自动化初始化脚本
#
# 功能:
# 1. 检测 Apple Silicon (arm64) 与 Homebrew 环境
# 2. 检查 adb / emulator / scrcpy / sdkmanager / avdmanager 工具链
# 3. 支持 --auto-install 自动通过 Homebrew 与 sdkmanager 补齐缺失依赖
# 4. 检查并创建 ARM64 Android 14 (API 34) AVD: LangLiCaiRuntime
#    (2 cores, 2048MB RAM, hw.gpu.enabled=yes, hw.gpu.mode=host, hw.keyboard=yes)
# 5. 从 GitHub Releases (latest.json) 拉取最新官方 APK 到本地缓存目录
# ==============================================================================

set -euo pipefail

AVD_NAME="LangLiCaiRuntime"
SYSTEM_IMAGE="system-images;android-34;google_apis;arm64-v8a"
APK_CACHE_DIR="${HOME}/Library/Application Support/LangLiCaiLite/apk"
LATEST_JSON_URL="https://github.com/Longwishine/langlicai-lite-releases/releases/latest/download/latest.json"
FALLBACK_VERSION="1.3.13"
FALLBACK_APK_URL="https://github.com/Longwishine/langlicai-lite-releases/releases/latest/download/langlicai-lite-${FALLBACK_VERSION}.apk"

AUTO_INSTALL=0
SKIP_APK=0
FORCE_APK=0
PROXY_URL=""
PROXY_HOST=""
PROXY_PORT=""

usage() {
    cat <<EOF
Usage: $0 [options]

Options:
  --auto-install        Automatically install missing tools and system images via Homebrew / sdkmanager
  --proxy <host:port>   Specify HTTP proxy (e.g. 127.0.0.1:7890) for Homebrew, curl, and sdkmanager
  --skip-apk            Skip downloading the latest official APK
  --force-apk           Force re-download of the latest official APK
  --avd-name <name>     Override AVD name (default: LangLiCaiRuntime)
  -h, --help            Show this help message
EOF
    exit 0
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --auto-install)
            AUTO_INSTALL=1
            shift
            ;;
        --proxy)
            PROXY_URL="$2"
            shift 2
            ;;
        --skip-apk)
            SKIP_APK=1
            shift
            ;;
        --force-apk)
            FORCE_APK=1
            shift
            ;;
        --avd-name)
            AVD_NAME="$2"
            shift 2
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

# 解析代理配置（优先显式参数，其次环境变量 http_proxy / https_proxy）
RAW_PROXY="${PROXY_URL:-${https_proxy:-${HTTPS_PROXY:-${http_proxy:-${HTTP_PROXY:-}}}}}"
SDKMANAGER_PROXY_ARGS=()
if [[ -n "${RAW_PROXY}" ]]; then
    CLEAN_PROXY="${RAW_PROXY#http://}"
    CLEAN_PROXY="${CLEAN_PROXY#https://}"
    CLEAN_PROXY="${CLEAN_PROXY%%/*}"
    if [[ "${CLEAN_PROXY}" == *:* ]]; then
        PROXY_HOST="${CLEAN_PROXY%%:*}"
        PROXY_PORT="${CLEAN_PROXY##*:}"
        export http_proxy="http://${PROXY_HOST}:${PROXY_PORT}"
        export https_proxy="http://${PROXY_HOST}:${PROXY_PORT}"
        export HTTP_PROXY="${http_proxy}"
        export HTTPS_PROXY="${https_proxy}"
        SDKMANAGER_PROXY_ARGS=(--proxy=http --proxy_host="${PROXY_HOST}" --proxy_port="${PROXY_PORT}")
    fi
fi

log_info()  { echo "==> $*"; }
log_ok()    { echo "  [OK] $*"; }
log_warn()  { echo "  [WARN] $*"; }
log_err()   { echo "  [MISSING/ERR] $*" >&2; }

# ------------------------------------------------------------------------------
# 1. 检测系统架构与 Homebrew
# ------------------------------------------------------------------------------
log_info "1. 检测宿主架构与 Homebrew 环境..."

OS_NAME="$(uname -s)"
ARCH_NAME="$(uname -m)"

if [[ "${OS_NAME}" != "Darwin" ]]; then
    log_err "当前系统为 ${OS_NAME}，浪理财Lite Android Runtime 仅支持 macOS (Apple Silicon)。"
    exit 1
fi

if [[ "${ARCH_NAME}" == "arm64" || "${ARCH_NAME}" == "aarch64" ]]; then
    log_ok "Apple Silicon (${ARCH_NAME}) 已就绪，支持 Hypervisor.framework 硬件虚拟化"
else
    log_warn "当前架构为 ${ARCH_NAME}，推荐使用 Apple Silicon (arm64) 设备以获得零转译原生性能。"
fi

# 探测 Homebrew
if ! command -v brew >/dev/null 2>&1; then
    if [[ -x "/opt/homebrew/bin/brew" ]]; then
        eval "$(/opt/homebrew/bin/brew shellenv)"
    elif [[ -x "/usr/local/bin/brew" ]]; then
        eval "$(/usr/local/bin/brew shellenv)"
    fi
fi

if command -v brew >/dev/null 2>&1; then
    log_ok "Homebrew: $(command -v brew)"
else
    log_err "未检测到 Homebrew。"
    echo "请先安装 Homebrew:"
    echo '  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"'
    exit 1
fi

# ------------------------------------------------------------------------------
# 2. 配置 Android SDK 路径并检测工具链
# ------------------------------------------------------------------------------
export ANDROID_SDK_ROOT="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-${HOME}/Library/Android/sdk}}"
export ANDROID_HOME="${ANDROID_SDK_ROOT}"

refresh_path() {
    local brew_prefix=""
    if command -v brew >/dev/null 2>&1; then
        brew_prefix="$(brew --prefix 2>/dev/null || true)"
    fi
    local candidates=(
        "${brew_prefix:+${brew_prefix}/opt/openjdk@17/bin}"
        "${brew_prefix:+${brew_prefix}/bin}"
        "${brew_prefix:+${brew_prefix}/share/android-commandlinetools/cmdline-tools/latest/bin}"
        "/opt/homebrew/opt/openjdk@17/bin"
        "/opt/homebrew/bin"
        "/opt/homebrew/share/android-commandlinetools/cmdline-tools/latest/bin"
        "${ANDROID_SDK_ROOT}/platform-tools"
        "${ANDROID_SDK_ROOT}/emulator"
        "${ANDROID_SDK_ROOT}/cmdline-tools/latest/bin"
        "${ANDROID_SDK_ROOT}/cmdline-tools/bin"
        "${HOME}/Library/Android/sdk/platform-tools"
        "${HOME}/Library/Android/sdk/emulator"
        "${HOME}/Library/Android/sdk/cmdline-tools/latest/bin"
    )
    for dir in "${candidates[@]}"; do
        if [[ -n "${dir}" && -d "${dir}" && ":${PATH}:" != *":${dir}:"* ]]; then
            export PATH="${dir}:${PATH}"
        fi
    done
    if [[ -z "${JAVA_HOME:-}" ]]; then
        if [[ -n "${brew_prefix}" && -d "${brew_prefix}/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home" ]]; then
            export JAVA_HOME="${brew_prefix}/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home"
        elif [[ -d "/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home" ]]; then
            export JAVA_HOME="/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home"
        fi
    fi
}

refresh_path

if [[ -n "${PROXY_HOST}" && -n "${PROXY_PORT}" ]]; then
    log_ok "已启用初始化 HTTP 代理: ${PROXY_HOST}:${PROXY_PORT}"
fi

if ! java -version >/dev/null 2>&1; then
    if [[ "${AUTO_INSTALL}" -eq 1 ]]; then
        log_info "未检测到 Java 运行时，正在通过 Homebrew 安装 OpenJDK 17（sdkmanager 依赖）..."
        brew install openjdk@17
        refresh_path
    else
        log_err "未检测到 Java 运行时，sdkmanager 需要 JDK 17+。请运行: brew install openjdk@17"
        exit 1
    fi
fi

log_info "2. 检测 Runtime 工具链 (adb, emulator, scrcpy, sdkmanager, avdmanager)..."

MISSING_TOOLS=()
check_tool() {
    local tool="$1"
    if command -v "${tool}" >/dev/null 2>&1; then
        log_ok "${tool}: $(command -v "${tool}")"
    else
        log_err "${tool}: 未安装"
        MISSING_TOOLS+=("${tool}")
    fi
}

check_tool "adb"
check_tool "scrcpy"
check_tool "sdkmanager"
check_tool "avdmanager"
check_tool "emulator"

if [[ ${#MISSING_TOOLS[@]} -gt 0 ]]; then
    if [[ "${AUTO_INSTALL}" -eq 1 ]]; then
        log_info "正在通过 Homebrew / sdkmanager 自动安装缺失工具..."
        mkdir -p "${ANDROID_SDK_ROOT}"

        if ! command -v adb >/dev/null 2>&1; then
            brew install --cask android-platform-tools
        fi
        if ! command -v scrcpy >/dev/null 2>&1; then
            brew install scrcpy
        fi
        if ! command -v sdkmanager >/dev/null 2>&1 || ! command -v avdmanager >/dev/null 2>&1; then
            brew install --cask android-commandlinetools
        fi

        refresh_path

        if ! command -v emulator >/dev/null 2>&1; then
            if command -v sdkmanager >/dev/null 2>&1; then
                yes | sdkmanager ${SDKMANAGER_PROXY_ARGS[@]+"${SDKMANAGER_PROXY_ARGS[@]}"} --sdk_root="${ANDROID_SDK_ROOT}" --licenses >/dev/null 2>&1 || true
                sdkmanager ${SDKMANAGER_PROXY_ARGS[@]+"${SDKMANAGER_PROXY_ARGS[@]}"} --sdk_root="${ANDROID_SDK_ROOT}" "platform-tools" "emulator"
                refresh_path
            else
                log_err "sdkmanager 仍不可用，无法安装 emulator。"
                exit 1
            fi
        fi
    else
        echo ""
        echo "检测到缺失工具: ${MISSING_TOOLS[*]}"
        echo "你可以运行以下命令一键自动安装，或手动执行引导命令："
        echo "  bash \"$0\" --auto-install"
        echo ""
        echo "手动安装命令参考:"
        echo "  brew install --cask android-platform-tools"
        echo "  brew install scrcpy"
        echo "  brew install --cask android-commandlinetools"
        echo "  sdkmanager --sdk_root=\"${ANDROID_SDK_ROOT}\" \"platform-tools\" \"emulator\" \"${SYSTEM_IMAGE}\""
        exit 1
    fi
fi

# 二次确认核心工具就绪
for req in adb emulator scrcpy sdkmanager avdmanager; do
    if ! command -v "${req}" >/dev/null 2>&1; then
        log_err "工具 ${req} 仍未就绪，请检查 PATH 或 ANDROID_SDK_ROOT=${ANDROID_SDK_ROOT}。"
        exit 1
    fi
done

# ------------------------------------------------------------------------------
# 3. 检查并创建 LangLiCaiRuntime AVD (ARM64 Android 14 / API 34)
# ------------------------------------------------------------------------------
log_info "3. 检查 Android 14 ARM64 AVD (${AVD_NAME})..."

AVD_DIR="${HOME}/.android/avd/${AVD_NAME}.avd"
AVD_EXISTS=0
if emulator -list-avds 2>/dev/null | grep -qx "${AVD_NAME}"; then
    AVD_EXISTS=1
elif [[ -d "${AVD_DIR}" && -f "${HOME}/.android/avd/${AVD_NAME}.ini" ]]; then
    AVD_EXISTS=1
fi

if [[ "${AVD_EXISTS}" -eq 0 ]]; then
    SYS_IMG_DIR="${ANDROID_SDK_ROOT}/system-images/android-34/google_apis/arm64-v8a"
    if [[ ! -f "${SYS_IMG_DIR}/package.xml" || ( ! -f "${SYS_IMG_DIR}/system.img" && ! -f "${SYS_IMG_DIR}/userdata.img" ) ]]; then
        if [[ "${AUTO_INSTALL}" -eq 1 ]]; then
            log_info "正在下载 ARM64 Android 14 (API 34) 系统镜像（约 1.5GB，支持实时进度显示）..."
            yes | sdkmanager ${SDKMANAGER_PROXY_ARGS[@]+"${SDKMANAGER_PROXY_ARGS[@]}"} --sdk_root="${ANDROID_SDK_ROOT}" --licenses >/dev/null 2>&1 || true
            sdkmanager ${SDKMANAGER_PROXY_ARGS[@]+"${SDKMANAGER_PROXY_ARGS[@]}"} --sdk_root="${ANDROID_SDK_ROOT}" "${SYSTEM_IMAGE}"
        else
            log_err "缺少系统镜像 ${SYSTEM_IMAGE}。"
            echo "请运行: sdkmanager --sdk_root=\"${ANDROID_SDK_ROOT}\" \"${SYSTEM_IMAGE}\""
            echo "或使用: bash \"$0\" --auto-install"
            exit 1
        fi
    fi

    # 确保 ${ANDROID_SDK_ROOT}/cmdline-tools/latest 为真实目录而非指向 Homebrew 的软链
    if [[ -L "${ANDROID_SDK_ROOT}/cmdline-tools/latest" ]]; then
        rm -f "${ANDROID_SDK_ROOT}/cmdline-tools/latest"
    fi
    if [[ ! -x "${ANDROID_SDK_ROOT}/cmdline-tools/latest/bin/avdmanager" && "${AUTO_INSTALL}" -eq 1 ]]; then
        log_info "正在将 cmdline-tools;latest 安装到 ${ANDROID_SDK_ROOT}..."
        yes | sdkmanager ${SDKMANAGER_PROXY_ARGS[@]+"${SDKMANAGER_PROXY_ARGS[@]}"} --sdk_root="${ANDROID_SDK_ROOT}" --licenses >/dev/null 2>&1 || true
        sdkmanager ${SDKMANAGER_PROXY_ARGS[@]+"${SDKMANAGER_PROXY_ARGS[@]}"} --sdk_root="${ANDROID_SDK_ROOT}" "cmdline-tools;latest"
        refresh_path
    fi

    AVDMANAGER_BIN="$(command -v avdmanager)"
    if [[ -x "${ANDROID_SDK_ROOT}/cmdline-tools/latest/bin/avdmanager" ]]; then
        AVDMANAGER_BIN="${ANDROID_SDK_ROOT}/cmdline-tools/latest/bin/avdmanager"
    fi

    log_info "已安装 SDK 组件 (${ANDROID_SDK_ROOT}):"
    sdkmanager ${SDKMANAGER_PROXY_ARGS[@]+"${SDKMANAGER_PROXY_ARGS[@]}"} --sdk_root="${ANDROID_SDK_ROOT}" --list_installed 2>&1 | grep -E "emulator|system-images|cmdline-tools|platform-tools" || true

    log_info "正在创建 AVD: ${AVD_NAME} (AVDMANAGER=${AVDMANAGER_BIN})..."
    if ! echo "no" | AVDMANAGER_OPTS="-Dcom.android.sdkmanager.toolsdir=${ANDROID_SDK_ROOT}/cmdline-tools/latest" \
        ANDROID_SDK_ROOT="${ANDROID_SDK_ROOT}" \
        ANDROID_HOME="${ANDROID_SDK_ROOT}" \
        "${AVDMANAGER_BIN}" create avd \
        -n "${AVD_NAME}" \
        -k "${SYSTEM_IMAGE}" \
        --force; then
        log_err "avdmanager 创建失败，当前 system-images/android-34 目录内容:"
        ls -la "${ANDROID_SDK_ROOT}/system-images/android-34" 2>&1 || true
        ls -la "${SYS_IMG_DIR}" 2>&1 || true
        exit 1
    fi
    log_ok "已创建 AVD: ${AVD_NAME}"
else
    log_ok "AVD ${AVD_NAME} 已存在"
fi

# 写入/校验硬件优化配置 (2核 / 2048MB / GPU host / 物理键盘)
CONFIG_INI="${AVD_DIR}/config.ini"
set_avd_prop() {
    local key="$1"
    local val="$2"
    if [[ ! -f "${CONFIG_INI}" ]]; then
        return
    fi
    if grep -q "^${key}=" "${CONFIG_INI}"; then
        sed -i.bak "s|^${key}=.*|${key}=${val}|" "${CONFIG_INI}"
        rm -f "${CONFIG_INI}.bak"
    else
        echo "${key}=${val}" >> "${CONFIG_INI}"
    fi
}

if [[ -f "${CONFIG_INI}" ]]; then
    set_avd_prop "hw.cpu.ncore" "4"
    set_avd_prop "hw.ramSize" "4096"
    set_avd_prop "vm.heapSize" "512m"
    set_avd_prop "hw.gpu.enabled" "yes"
    set_avd_prop "hw.gpu.mode" "host"
    set_avd_prop "hw.keyboard" "yes"
    set_avd_prop "hw.lcd.width" "1280"
    set_avd_prop "hw.lcd.height" "960"
    set_avd_prop "hw.lcd.density" "200"
    set_avd_prop "fastboot.forceFastBoot" "yes"
    log_ok "已同步 AVD 硬件配置 (4 cores, 4096MB RAM, 1280x960/200dpi, gpu=host)"
fi

# ------------------------------------------------------------------------------
# 4. 拉取最新官方 APK 到本地缓存目录
# ------------------------------------------------------------------------------
if [[ "${SKIP_APK}" -eq 0 ]]; then
    log_info "4. 检查并拉取最新官方 APK 到缓存目录..."
    mkdir -p "${APK_CACHE_DIR}"

    LATEST_VERSION="${FALLBACK_VERSION}"
    if JSON_DATA="$(curl -fsSL --connect-timeout 10 "${LATEST_JSON_URL}" 2>/dev/null || true)"; then
        if [[ -n "${JSON_DATA}" ]]; then
            PARSED_VER=""
            if command -v python3 >/dev/null 2>&1; then
                PARSED_VER="$(printf '%s' "${JSON_DATA}" | python3 -c 'import sys, json; print(json.load(sys.stdin).get("latest", ""))' 2>/dev/null || true)"
            else
                PARSED_VER="$(printf '%s' "${JSON_DATA}" | grep -oE '"latest"[[:space:]]*:[[:space:]]*"[^"]+"' | head -n1 | sed -E 's/.*"([^"]+)"$/\1/' || true)"
            fi
            if [[ -n "${PARSED_VER}" ]]; then
                LATEST_VERSION="${PARSED_VER}"
            fi
        fi
    fi

    APK_FILENAME="langlicai-lite-${LATEST_VERSION}.apk"
    APK_URL="https://github.com/Longwishine/langlicai-lite-releases/releases/latest/download/${APK_FILENAME}"
    APK_DEST="${APK_CACHE_DIR}/${APK_FILENAME}"
    APK_LINK="${APK_CACHE_DIR}/latest.apk"

    if [[ -s "${APK_DEST}" && "${FORCE_APK}" -eq 0 ]]; then
        log_ok "本地已缓存最新 APK: ${APK_DEST}"
    else
        log_info "正在下载 ${APK_URL}..."
        TMP_APK="${APK_DEST}.tmp"
        if curl -fL --retry 3 --connect-timeout 15 -o "${TMP_APK}" "${APK_URL}"; then
            mv "${TMP_APK}" "${APK_DEST}"
            log_ok "APK 下载完成: ${APK_DEST}"
        else
            rm -f "${TMP_APK}"
            if [[ "${APK_URL}" != "${FALLBACK_APK_URL}" ]]; then
                log_warn "尝试回退下载 ${FALLBACK_APK_URL}..."
                APK_DEST="${APK_CACHE_DIR}/langlicai-lite-${FALLBACK_VERSION}.apk"
                TMP_APK="${APK_DEST}.tmp"
                if curl -fL --retry 3 --connect-timeout 15 -o "${TMP_APK}" "${FALLBACK_APK_URL}"; then
                    mv "${TMP_APK}" "${APK_DEST}"
                    log_ok "回退 APK 下载完成: ${APK_DEST}"
                else
                    rm -f "${TMP_APK}"
                    log_err "APK 下载失败，请检查网络连接或手动指定 --apk。"
                    exit 1
                fi
            else
                log_err "APK 下载失败，请检查网络连接或手动指定 --apk。"
                exit 1
            fi
        fi
    fi

    ln -sf "${APK_DEST}" "${APK_LINK}"
    log_ok "最新 APK 软链: ${APK_LINK}"
fi

echo ""
echo "=========================================================="
echo "  浪理财Lite Runtime 初始化完成！"
echo "  下一步可执行: bash \"$(cd "$(dirname "$0")" && pwd)/launch-runtime.sh\""
echo "=========================================================="
