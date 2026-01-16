#!/bin/bash
# CLIProxyAPI 手动更新脚本
# 用于从源码编译并替换 Homebrew 安装的版本
# 依赖: macOS, Homebrew, Go, Git, curl

set -e

# 检查依赖
check_dependencies() {
    local missing=()
    command -v brew >/dev/null 2>&1 || missing+=("brew")
    command -v go >/dev/null 2>&1 || missing+=("go")
    command -v git >/dev/null 2>&1 || missing+=("git")
    command -v curl >/dev/null 2>&1 || missing+=("curl")
    
    if [[ ${#missing[@]} -gt 0 ]]; then
        echo "错误: 缺少依赖: ${missing[*]}" >&2
        echo "请先安装: brew install ${missing[*]}" >&2
        exit 1
    fi
}

check_dependencies

# 配置
REPO_URL="https://github.com/router-for-me/CLIProxyAPI.git"
WORK_DIR="/tmp/CLIProxyAPI"
BACKUP_FILE="/tmp/.cliproxyapi_usage_backup.json"

# 自动检测 Homebrew 路径 (Apple Silicon: /opt/homebrew, Intel: /usr/local)
BREW_PREFIX=$(brew --prefix 2>/dev/null || echo "/opt/homebrew")
BREW_BIN="$BREW_PREFIX/opt/cliproxyapi/bin/cliproxyapi"
CONFIG_FILE="$BREW_PREFIX/etc/cliproxyapi.conf"
CPA_PORT=$(grep -E "^port:" "$CONFIG_FILE" 2>/dev/null | awk '{print $2}' || echo "8317")

# 管理密钥（运行时输入）
CPA_MGMT_KEY=""

# 颜色输出
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

log_info() { echo -e "${BLUE}[INFO]${NC} $1" >&2; }
log_success() { echo -e "${GREEN}[OK]${NC} $1" >&2; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1" >&2; }
log_error() { echo -e "${RED}[ERROR]${NC} $1" >&2; }

# 提示输入管理密钥
prompt_mgmt_key() {
    if [[ -n "$CPA_MGMT_KEY" ]]; then
        return 0
    fi
    
    echo -n "请输入管理密钥 (留空跳过统计备份): " >&2
    read -r CPA_MGMT_KEY
}

# 显示当前版本
show_current_version() {
    if [[ -f "$BREW_BIN" ]]; then
        log_info "当前版本: $("$BREW_BIN" --version 2>&1 | head -1)"
    else
        log_warn "未找到已安装的 CLIProxyAPI"
    fi
}

# 备份使用统计（重启前调用）
backup_usage_stats() {
    if [[ -z "$CPA_MGMT_KEY" ]]; then
        log_warn "未提供管理密钥，跳过使用统计备份"
        return 1
    fi
    
    log_info "备份使用统计..."
    
    if curl -sf -H "Authorization: Bearer $CPA_MGMT_KEY" \
        "http://127.0.0.1:${CPA_PORT}/v0/management/usage/export" \
        -o "$BACKUP_FILE" 2>/dev/null; then
        log_success "使用统计已备份"
        return 0
    else
        log_warn "无法备份使用统计（服务可能未运行或密钥错误）"
        return 1
    fi
}

# 恢复使用统计（重启后调用）
restore_usage_stats() {
    if [[ ! -f "$BACKUP_FILE" ]]; then
        return 1
    fi
    
    if [[ -z "$CPA_MGMT_KEY" ]]; then
        rm -f "$BACKUP_FILE"
        return 1
    fi
    
    log_info "等待服务启动..."
    sleep 3
    
    log_info "恢复使用统计..."
    if curl -sf -X POST \
        -H "Content-Type: application/json" \
        -H "Authorization: Bearer $CPA_MGMT_KEY" \
        -d @"$BACKUP_FILE" \
        "http://127.0.0.1:${CPA_PORT}/v0/management/usage/import" >/dev/null 2>&1; then
        log_success "使用统计已恢复"
    else
        log_warn "无法恢复使用统计"
    fi
    
    # 清理临时文件
    rm -f "$BACKUP_FILE"
}

# 克隆或更新仓库
clone_or_update_repo() {
    if [[ -d "$WORK_DIR/.git" ]]; then
        log_info "更新已有仓库..."
        cd "$WORK_DIR"
        git fetch --tags
        git checkout main
        git pull origin main
    else
        log_info "克隆仓库..."
        rm -rf "$WORK_DIR"
        git clone "$REPO_URL" "$WORK_DIR"
        cd "$WORK_DIR"
        git fetch --tags
    fi
}

# 获取可用版本
list_versions() {
    cd "$WORK_DIR"
    log_info "可用版本（最近10个）:"
    git tag -l | sort -V | tail -10
}

# 选择版本
select_version() {
    local version="$1"
    cd "$WORK_DIR"
    
    if [[ -z "$version" ]]; then
        version=$(git tag -l | sort -V | tail -1)
    fi
    
    if ! git rev-parse "$version" >/dev/null 2>&1; then
        log_error "版本 $version 不存在"
        list_versions
        exit 1
    fi
    
    log_info "切换到版本: $version"
    git checkout "$version" >&2
    echo "$version"
}

# 编译
build() {
    local version="$1"
    local commit=$(git rev-parse --short HEAD)
    local build_date=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
    
    cd "$WORK_DIR"
    log_info "编译中... (version=$version, commit=$commit)"
    
    go build -ldflags "-s -w \
        -X 'main.Version=$version' \
        -X 'main.Commit=$commit' \
        -X 'main.BuildDate=$build_date'" \
        -o cliproxyapi ./cmd/server/
    
    log_success "编译完成"
    ./cliproxyapi --version 2>&1 | head -1
}

# 安装
install() {
    log_info "安装到 $BREW_BIN ..."
    
    # 备份使用统计
    backup_usage_stats || true
    
    # 停止服务
    log_info "停止服务..."
    brew services stop cliproxyapi 2>/dev/null || true
    sleep 2
    
    # 复制文件
    sudo cp "$WORK_DIR/cliproxyapi" "$BREW_BIN"
    log_success "二进制文件已替换"
    
    # 启动服务
    log_info "启动服务..."
    brew services start cliproxyapi
    
    # 恢复使用统计
    restore_usage_stats || true
    
    log_success "更新完成！"
    show_current_version
}

# 仅编译不安装
build_only() {
    local version="$1"
    clone_or_update_repo
    version=$(select_version "$version")
    build "$version"
    log_success "编译完成，二进制文件位于: $WORK_DIR/cliproxyapi"
    log_info "手动安装命令:"
    echo "  sudo cp $WORK_DIR/cliproxyapi $BREW_BIN"
    echo "  brew services restart cliproxyapi"
}

# 完整更新流程
full_update() {
    local version="$1"
    show_current_version
    prompt_mgmt_key
    clone_or_update_repo
    version=$(select_version "$version")
    build "$version"
    install
}

# 显示帮助
show_help() {
    cat << EOF
CLIProxyAPI 手动更新脚本

用法: $(basename "$0") [命令] [版本]

命令:
  update [版本]     完整更新流程（默认最新版本）
  build [版本]      仅编译不安装
  list              列出可用版本
  current           显示当前版本
  help              显示此帮助

示例:
  $(basename "$0") update           # 更新到最新版本
  $(basename "$0") update v6.7.0    # 更新到指定版本
  $(basename "$0") build v6.7.0     # 仅编译指定版本
  $(basename "$0") list             # 列出可用版本

EOF
}

# 主入口
main() {
    local cmd="${1:-update}"
    local version="${2:-}"
    
    case "$cmd" in
        update)
            full_update "$version"
            ;;
        build)
            build_only "$version"
            ;;
        list)
            clone_or_update_repo
            list_versions
            ;;
        current)
            show_current_version
            ;;
        help|--help|-h)
            show_help
            ;;
        *)
            log_error "未知命令: $cmd"
            show_help
            exit 1
            ;;
    esac
}

main "$@"
