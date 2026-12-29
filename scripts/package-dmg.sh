#!/usr/bin/env bash
# ==============================================================================
# 浪理财Lite for macOS - 纯云端/本地智能打包与 DMG 构建工具
#
# 规格:
# - 构建 Universal Binary (arm64 + x86_64) 双架构可执行文件
# - 组装 macOS 14+ 原生标准 Application Bundle (浪理财Lite.app)
# - 从 LiteWave.png 自动生成多分辨率 AppIcon.icns
# - 封装高压缩率只读 DMG (带 /Applications 快捷安装软链)
# - 输出 SHA-256 校验和清单
# ==============================================================================

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="${REPO_ROOT}/dist"
APP_NAME="浪理财Lite"
VERSION=""
SKIP_BUILD=0

usage() {
    echo "Usage: $0 [options]"
    echo "Options:"
    echo "  -v, --version <ver>   Specify release version (default: read from Info.plist)"
    echo "  --skip-build          Skip swift build and package existing binary"
    echo "  -h, --help            Show this help"
    exit 0
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -v|--version)
            VERSION="$2"
            shift 2
            ;;
        --skip-build)
            SKIP_BUILD=1
            shift
            ;;
        -h|--help)
            usage
            ;;
        *)
            echo "Unknown option: $1"
            usage
            ;;
    esac
done

# 提取或验证版本号
if [ -z "${VERSION}" ]; then
    if [ -f "${REPO_ROOT}/Config/Info.plist" ]; then
        VERSION="$(grep -A1 'CFBundleShortVersionString' "${REPO_ROOT}/Config/Info.plist" | tail -n1 | sed -E 's/.*<string>(.*)<\/string>.*/\1/' | tr -d '[:space:]')"
    fi
fi
if [ -z "${VERSION}" ]; then
    VERSION="1.3.13"
fi

echo "=========================================================="
echo "  构建 ${APP_NAME} macOS 客户端 DMG 发布包"
echo "  目标版本: v${VERSION}"
echo "  仓库根目录: ${REPO_ROOT}"
echo "=========================================================="

mkdir -p "${DIST_DIR}"

if [ "${SKIP_BUILD}" -eq 0 ]; then
    echo "==> 1. 构建 Release Universal Binary (arm64 + x86_64)..."
    cd "${REPO_ROOT}"
    swift build -c release --arch arm64 --arch x86_64
fi

# 定位编译生成的输出目录
BIN_DIR=""
if [ -d "${REPO_ROOT}/.build/apple/Products/Release" ]; then
    BIN_DIR="${REPO_ROOT}/.build/apple/Products/Release"
else
    # 尝试查询 swift build 路径
    BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path 2>/dev/null || true)"
fi

if [ -z "${BIN_DIR}" ] || [ ! -f "${BIN_DIR}/LangLiCai" ]; then
    # 回退遍历查找
    BIN_PATH="$(find "${REPO_ROOT}/.build" -type f -name "LangLiCai" -perm +111 2>/dev/null | grep -E "Release|release" | head -n1 || true)"
    if [ -n "${BIN_PATH}" ]; then
        BIN_DIR="$(dirname "${BIN_PATH}")"
    fi
fi

if [ -z "${BIN_DIR}" ] || [ ! -f "${BIN_DIR}/LangLiCai" ]; then
    echo "错误: 未找到可执行文件 LangLiCai！"
    exit 1
fi

echo "==> 发现二进制文件: ${BIN_DIR}/LangLiCai"
if command -v file >/dev/null 2>&1; then
    file "${BIN_DIR}/LangLiCai"
fi

APP_DIR="${DIST_DIR}/${APP_NAME}.app"
echo "==> 2. 组装 ${APP_NAME}.app 包结构..."
rm -rf "${APP_DIR}"
mkdir -p "${APP_DIR}/Contents/MacOS"
mkdir -p "${APP_DIR}/Contents/Resources"

# 拷贝主二进制
cp -p "${BIN_DIR}/LangLiCai" "${APP_DIR}/Contents/MacOS/LangLiCai"
chmod +x "${APP_DIR}/Contents/MacOS/LangLiCai"

# 拷贝 Info.plist 与 PkgInfo
cp -p "${REPO_ROOT}/Config/Info.plist" "${APP_DIR}/Contents/Info.plist"
echo -n "APPL????" > "${APP_DIR}/Contents/PkgInfo"

# 拷贝 SPM 编译生成的 Resource Bundles
find "${BIN_DIR}" -maxdepth 2 -name "*.bundle" -exec cp -R {} "${APP_DIR}/Contents/Resources/" \; 2>/dev/null || true

# 拷贝源资源到 Resources（作为直接访问回退）
if [ -d "${REPO_ROOT}/Sources/LangLiCai/Resources" ]; then
    cp -R "${REPO_ROOT}/Sources/LangLiCai/Resources/"* "${APP_DIR}/Contents/Resources/" 2>/dev/null || true
fi

# 从 LiteWave.png 生成原生 AppIcon.icns
SRC_ICON="${REPO_ROOT}/Sources/LangLiCai/Resources/LiteWave.png"
if [ -f "${SRC_ICON}" ] && command -v sips >/dev/null 2>&1 && command -v iconutil >/dev/null 2>&1; then
    echo "==> 3. 生成高清原生应用图标 (AppIcon.icns)..."
    ICONSET_DIR="${DIST_DIR}/AppIcon.iconset"
    rm -rf "${ICONSET_DIR}"
    mkdir -p "${ICONSET_DIR}"

    sips -z 16 16     "${SRC_ICON}" --out "${ICONSET_DIR}/icon_16x16.png" >/dev/null
    sips -z 32 32     "${SRC_ICON}" --out "${ICONSET_DIR}/icon_16x16@2x.png" >/dev/null
    sips -z 32 32     "${SRC_ICON}" --out "${ICONSET_DIR}/icon_32x32.png" >/dev/null
    sips -z 64 64     "${SRC_ICON}" --out "${ICONSET_DIR}/icon_32x32@2x.png" >/dev/null
    sips -z 128 128   "${SRC_ICON}" --out "${ICONSET_DIR}/icon_128x128.png" >/dev/null
    sips -z 256 256   "${SRC_ICON}" --out "${ICONSET_DIR}/icon_128x128@2x.png" >/dev/null
    sips -z 256 256   "${SRC_ICON}" --out "${ICONSET_DIR}/icon_256x256.png" >/dev/null
    sips -z 512 512   "${SRC_ICON}" --out "${ICONSET_DIR}/icon_256x256@2x.png" >/dev/null
    sips -z 512 512   "${SRC_ICON}" --out "${ICONSET_DIR}/icon_512x512.png" >/dev/null

    iconutil -c icns "${ICONSET_DIR}" -o "${APP_DIR}/Contents/Resources/AppIcon.icns"
    rm -rf "${ICONSET_DIR}"
    echo "    已生成: ${APP_DIR}/Contents/Resources/AppIcon.icns"
fi

# Ad-hoc 代码签名，满足本地与 macOS 运行环境
if command -v codesign >/dev/null 2>&1; then
    echo "==> 4. 执行 Ad-hoc 代码签名..."
    codesign --force --deep --sign - "${APP_DIR}"
    codesign -v "${APP_DIR}" || true
fi

# 构建 DMG
DMG_NAME="${APP_NAME}-${VERSION}-macOS.dmg"
DMG_PATH="${DIST_DIR}/${DMG_NAME}"
DMG_STAGING="${DIST_DIR}/dmg_staging"

echo "==> 5. 封装发布镜像 ${DMG_NAME}..."
rm -rf "${DMG_STAGING}" "${DMG_PATH}"
mkdir -p "${DMG_STAGING}"

cp -R "${APP_DIR}" "${DMG_STAGING}/"
ln -s /Applications "${DMG_STAGING}/Applications"

if command -v hdiutil >/dev/null 2>&1; then
    hdiutil create \
        -volname "${APP_NAME}" \
        -srcfolder "${DMG_STAGING}" \
        -ov -format UDZO \
        "${DMG_PATH}"
    rm -rf "${DMG_STAGING}"

    echo "==> 6. 验证 DMG 镜像并生成 SHA-256 校验和..."
    cd "${DIST_DIR}"
    shasum -a 256 "${DMG_NAME}" > "${DMG_NAME}.sha256"

    # 生成 ASCII 镜像副本，确保任何网络环境与下载器均可无乱码直连
    ASCII_DMG_NAME="LangLiCai-Lite-${VERSION}-macOS.dmg"
    cp -p "${DMG_PATH}" "${DIST_DIR}/${ASCII_DMG_NAME}"
    shasum -a 256 "${ASCII_DMG_NAME}" > "${ASCII_DMG_NAME}.sha256"

    echo "----------------------------------------------------------"
    echo "打包成功！产物清单:"
    ls -lh "${DMG_PATH}" "${DIST_DIR}/${ASCII_DMG_NAME}"
    echo "SHA256 (${DMG_NAME}):"
    cat "${DMG_NAME}.sha256"
    echo "----------------------------------------------------------"
else
    echo "警告: hdiutil 仅在 macOS 系统可用。已保留 .app 结构在 ${APP_DIR}。"
fi
