#!/usr/bin/env bash
#
# OpenClaw Gateway 管理脚本
# 用法: ./openclaw.sh {start|stop|restart|status|logs|config|gen-config|build}
#
# 所有配置集中在下方变量区，修改后执行 ./openclaw.sh gen-config 重新生成配置文件，
# 或直接 ./openclaw.sh restart 会自动重新生成。
#

set -euo pipefail

# ============================================================
#  Gateway 启动参数
# ============================================================

# 认证 token，客户端连接时需提供
GATEWAY_TOKEN="${OPENCLAW_GATEWAY_TOKEN:-dev-token}"

# 监听端口
PORT="${OPENCLAW_PORT:-20262}"

# 绑定模式: loopback | lan | tailnet | auto
BIND="${OPENCLAW_BIND:-lan}"

# 跳过频道初始化 (1=跳过, 0=加载飞书/Telegram 等)
SKIP_CHANNELS="${OPENCLAW_SKIP_CHANNELS:-0}"

# 详细日志 (1=开启, 0=关闭)
VERBOSE="${OPENCLAW_VERBOSE:-1}"

# 允许未运行 setup 直接启动 (1=允许, 0=禁止)
ALLOW_UNCONFIGURED="${OPENCLAW_ALLOW_UNCONFIGURED:-1}"

# ============================================================
#  模型 Provider 配置
# ============================================================

# --- Anthropic ---
ANTHROPIC_ENABLED="${OPENCLAW_ANTHROPIC_ENABLED:-true}"
ANTHROPIC_BASE_URL="${OPENCLAW_ANTHROPIC_BASE_URL:-https://api.anthropic.com}"
ANTHROPIC_API_KEY="${OPENCLAW_ANTHROPIC_API_KEY:-your-anthropic-api-key}"
ANTHROPIC_API_PROTOCOL="${OPENCLAW_ANTHROPIC_API_PROTOCOL:-anthropic-messages}"
ANTHROPIC_MODEL_ID="${OPENCLAW_ANTHROPIC_MODEL_ID:-claude-opus-4-6}"
ANTHROPIC_MODEL_NAME="${OPENCLAW_ANTHROPIC_MODEL_NAME:-Claude Opus 4.6}"
ANTHROPIC_CONTEXT_WINDOW="${OPENCLAW_ANTHROPIC_CONTEXT_WINDOW:-200000}"
ANTHROPIC_MAX_TOKENS="${OPENCLAW_ANTHROPIC_MAX_TOKENS:-16000}"

# --- OpenAI (默认关闭，按需启用) ---
OPENAI_ENABLED="${OPENCLAW_OPENAI_ENABLED:-false}"
OPENAI_BASE_URL="${OPENCLAW_OPENAI_BASE_URL:-https://api.openai.com/v1}"
OPENAI_API_KEY="${OPENCLAW_OPENAI_API_KEY:-}"
OPENAI_API_PROTOCOL="${OPENCLAW_OPENAI_API_PROTOCOL:-openai-chat}"
OPENAI_MODEL_ID="${OPENCLAW_OPENAI_MODEL_ID:-gpt-4o}"
OPENAI_MODEL_NAME="${OPENCLAW_OPENAI_MODEL_NAME:-GPT-4o}"
OPENAI_CONTEXT_WINDOW="${OPENCLAW_OPENAI_CONTEXT_WINDOW:-128000}"
OPENAI_MAX_TOKENS="${OPENCLAW_OPENAI_MAX_TOKENS:-16000}"

# ============================================================
#  飞书频道配置
# ============================================================

FEISHU_ENABLED="${OPENCLAW_FEISHU_ENABLED:-true}"
FEISHU_APP_ID="${OPENCLAW_FEISHU_APP_ID:-your-feishu-app-id}"
FEISHU_APP_SECRET="${OPENCLAW_FEISHU_APP_SECRET:-your-feishu-app-secret}"
FEISHU_DOMAIN="${OPENCLAW_FEISHU_DOMAIN:-feishu}"                  # feishu | lark
FEISHU_CONNECTION_MODE="${OPENCLAW_FEISHU_CONNECTION_MODE:-websocket}"  # websocket | webhook
FEISHU_DM_POLICY="${OPENCLAW_FEISHU_DM_POLICY:-open}"              # open | pairing | allowlist
FEISHU_GROUP_POLICY="${OPENCLAW_FEISHU_GROUP_POLICY:-open}"        # open | allowlist | disabled
FEISHU_REQUIRE_MENTION="${OPENCLAW_FEISHU_REQUIRE_MENTION:-true}"  # 群聊需要 @机器人

# ============================================================
#  Agent 并发配置
# ============================================================

AGENT_MAX_CONCURRENT="${OPENCLAW_AGENT_MAX_CONCURRENT:-4}"
SUBAGENT_MAX_CONCURRENT="${OPENCLAW_SUBAGENT_MAX_CONCURRENT:-8}"

# ============================================================
#  内部变量 (一般无需修改)
# ============================================================

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
PID_FILE="${PROJECT_DIR}/.gateway.pid"
LOG_FILE="${PROJECT_DIR}/.gateway.log"
CONFIG_DIR="$HOME/.openclaw"
CONFIG_FILE="${CONFIG_DIR}/openclaw.json"
PNPM="pnpm"

# 确保 pnpm 可用
if ! command -v pnpm &>/dev/null; then
    if [[ -x "$HOME/.local/bin/pnpm" ]]; then
        export PATH="$HOME/.local/bin:$PATH"
    else
        echo "错误: 找不到 pnpm，请先安装"
        exit 1
    fi
fi

# ============================================================
#  函数
# ============================================================

gen_config() {
    mkdir -p "$CONFIG_DIR"

    # 构建 providers JSON
    local providers="{"

    # Anthropic provider
    if [[ "$ANTHROPIC_ENABLED" == "true" ]]; then
        providers+='
      "anthropic": {
        "baseUrl": "'"${ANTHROPIC_BASE_URL}"'",
        "apiKey": "'"${ANTHROPIC_API_KEY}"'",
        "auth": "api-key",
        "api": "'"${ANTHROPIC_API_PROTOCOL}"'",
        "models": [
          {
            "id": "'"${ANTHROPIC_MODEL_ID}"'",
            "name": "'"${ANTHROPIC_MODEL_NAME}"'",
            "contextWindow": '"${ANTHROPIC_CONTEXT_WINDOW}"',
            "maxTokens": '"${ANTHROPIC_MAX_TOKENS}"',
            "reasoning": false,
            "input": ["text"],
            "cost": { "input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0 }
          }
        ]
      }'
    fi

    # OpenAI provider
    if [[ "$OPENAI_ENABLED" == "true" ]]; then
        if [[ "$ANTHROPIC_ENABLED" == "true" ]]; then
            providers+=","
        fi
        providers+='
      "openai": {
        "baseUrl": "'"${OPENAI_BASE_URL}"'",
        "apiKey": "'"${OPENAI_API_KEY}"'",
        "auth": "api-key",
        "api": "'"${OPENAI_API_PROTOCOL}"'",
        "models": [
          {
            "id": "'"${OPENAI_MODEL_ID}"'",
            "name": "'"${OPENAI_MODEL_NAME}"'",
            "contextWindow": '"${OPENAI_CONTEXT_WINDOW}"',
            "maxTokens": '"${OPENAI_MAX_TOKENS}"',
            "reasoning": false,
            "input": ["text"],
            "cost": { "input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0 }
          }
        ]
      }'
    fi

    providers+="
    }"

    # 构建飞书频道配置
    local feishu_block=""
    if [[ "$FEISHU_ENABLED" == "true" ]]; then
        feishu_block='"feishu": {
      "enabled": true,
      "appId": "'"${FEISHU_APP_ID}"'",
      "appSecret": "'"${FEISHU_APP_SECRET}"'",
      "domain": "'"${FEISHU_DOMAIN}"'",
      "connectionMode": "'"${FEISHU_CONNECTION_MODE}"'",
      "dmPolicy": "'"${FEISHU_DM_POLICY}"'",
      "allowFrom": ["*"],
      "groupPolicy": "'"${FEISHU_GROUP_POLICY}"'",
      "requireMention": '"${FEISHU_REQUIRE_MENTION}"'
    }'
    else
        feishu_block='"feishu": { "enabled": false }'
    fi

    # 写入完整配置
    cat > "$CONFIG_FILE" <<JSONEOF
{
  "models": {
    "providers": ${providers}
  },
  "commands": {
    "native": "auto",
    "nativeSkills": "auto"
  },
  "channels": {
    ${feishu_block}
  },
  "gateway": {
    "controlUi": {
      "allowInsecureAuth": true,
      "dangerouslyDisableDeviceAuth": true
    }
  },
  "agents": {
    "defaults": {
      "maxConcurrent": ${AGENT_MAX_CONCURRENT},
      "subagents": {
        "maxConcurrent": ${SUBAGENT_MAX_CONCURRENT}
      }
    }
  },
  "messages": {
    "ackReactionScope": "group-mentions"
  },
  "plugins": {
    "entries": {
      "feishu": {
        "enabled": ${FEISHU_ENABLED}
      }
    }
  }
}
JSONEOF

    echo "配置文件已生成: ${CONFIG_FILE}"
}

build_args() {
    local args="--port ${PORT} --bind ${BIND}"
    [[ "$VERBOSE" == "1" ]] && args+=" --verbose"
    [[ "$ALLOW_UNCONFIGURED" == "1" ]] && args+=" --allow-unconfigured"
    echo "$args"
}

do_start() {
    if [[ -f "$PID_FILE" ]]; then
        local old_pid
        old_pid=$(cat "$PID_FILE")
        if kill -0 "$old_pid" 2>/dev/null; then
            echo "Gateway 已在运行 (PID: ${old_pid})，如需重启: $0 restart"
            return 1
        fi
        rm -f "$PID_FILE"
    fi

    # 启动前自动生成配置
    gen_config

    local cmd_args
    cmd_args=$(build_args)

    echo ""
    echo "启动 OpenClaw Gateway ..."
    echo "  端口:       ${PORT}"
    echo "  绑定:       ${BIND}"
    echo "  频道:       $(if [[ "$SKIP_CHANNELS" == "1" ]]; then echo '跳过'; else echo '加载'; fi)"
    echo "  详细日志:   $(if [[ "$VERBOSE" == "1" ]]; then echo '开启'; else echo '关闭'; fi)"
    echo "  Token:      ${GATEWAY_TOKEN}"
    echo "  Anthropic:  $(if [[ "$ANTHROPIC_ENABLED" == "true" ]]; then echo "${ANTHROPIC_MODEL_ID} @ ${ANTHROPIC_BASE_URL}"; else echo '关闭'; fi)"
    echo "  OpenAI:     $(if [[ "$OPENAI_ENABLED" == "true" ]]; then echo "${OPENAI_MODEL_ID} @ ${OPENAI_BASE_URL}"; else echo '关闭'; fi)"
    echo "  飞书:       $(if [[ "$FEISHU_ENABLED" == "true" ]]; then echo "${FEISHU_APP_ID} (${FEISHU_CONNECTION_MODE})"; else echo '关闭'; fi)"
    echo "  日志文件:   ${LOG_FILE}"
    echo ""

    cd "$PROJECT_DIR"

    export OPENCLAW_GATEWAY_TOKEN="${GATEWAY_TOKEN}"
    if [[ "$SKIP_CHANNELS" == "1" ]]; then
        export OPENCLAW_SKIP_CHANNELS=1
    else
        unset OPENCLAW_SKIP_CHANNELS 2>/dev/null || true
    fi

    nohup $PNPM openclaw gateway $cmd_args > "$LOG_FILE" 2>&1 &
    local pid=$!
    echo "$pid" > "$PID_FILE"

    sleep 3
    if kill -0 "$pid" 2>/dev/null; then
        echo "Gateway 已启动 (PID: ${pid})"
        echo ""
        echo "访问 Control UI:"
        echo "  http://127.0.0.1:${PORT}/?token=${GATEWAY_TOKEN}"
    else
        echo "错误: Gateway 启动失败，最近日志:"
        tail -20 "$LOG_FILE"
        rm -f "$PID_FILE"
        return 1
    fi
}

do_stop() {
    if [[ ! -f "$PID_FILE" ]]; then
        echo "Gateway 未在运行 (无 PID 文件)"
        return 0
    fi

    local pid
    pid=$(cat "$PID_FILE")

    if ! kill -0 "$pid" 2>/dev/null; then
        echo "Gateway 进程已不存在 (PID: ${pid})，清理 PID 文件"
        rm -f "$PID_FILE"
        return 0
    fi

    echo "正在停止 Gateway (PID: ${pid}) ..."
    kill "$pid" 2>/dev/null

    local waited=0
    while kill -0 "$pid" 2>/dev/null && [[ $waited -lt 10 ]]; do
        sleep 1
        waited=$((waited + 1))
    done

    if kill -0 "$pid" 2>/dev/null; then
        echo "进程未响应 SIGTERM，发送 SIGKILL ..."
        kill -9 "$pid" 2>/dev/null
        sleep 1
    fi

    rm -f "$PID_FILE"
    echo "Gateway 已停止"
}

do_restart() {
    do_stop
    sleep 1
    do_start
}

do_status() {
    echo "=== Gateway 状态 ==="
    if [[ -f "$PID_FILE" ]]; then
        local pid
        pid=$(cat "$PID_FILE")
        if kill -0 "$pid" 2>/dev/null; then
            echo "状态: 运行中 (PID: ${pid})"
        else
            echo "状态: 已停止 (PID 文件残留，已清理)"
            rm -f "$PID_FILE"
        fi
    else
        echo "状态: 未运行"
    fi

    echo ""
    echo "=== 启动参数 ==="
    echo "  端口:       ${PORT}"
    echo "  绑定:       ${BIND}"
    echo "  频道:       $(if [[ "$SKIP_CHANNELS" == "1" ]]; then echo '跳过'; else echo '加载'; fi)"
    echo "  详细日志:   $(if [[ "$VERBOSE" == "1" ]]; then echo '开启'; else echo '关闭'; fi)"
    echo "  Token:      ${GATEWAY_TOKEN}"

    echo ""
    echo "=== 模型配置 ==="
    echo "  Anthropic:  enabled=${ANTHROPIC_ENABLED}"
    if [[ "$ANTHROPIC_ENABLED" == "true" ]]; then
        echo "    baseUrl:  ${ANTHROPIC_BASE_URL}"
        echo "    apiKey:   ${ANTHROPIC_API_KEY:0:12}..."
        echo "    model:    ${ANTHROPIC_MODEL_ID} (${ANTHROPIC_MODEL_NAME})"
    fi
    echo "  OpenAI:     enabled=${OPENAI_ENABLED}"
    if [[ "$OPENAI_ENABLED" == "true" ]]; then
        echo "    baseUrl:  ${OPENAI_BASE_URL}"
        echo "    apiKey:   ${OPENAI_API_KEY:0:12}..."
        echo "    model:    ${OPENAI_MODEL_ID} (${OPENAI_MODEL_NAME})"
    fi

    echo ""
    echo "=== 飞书配置 ==="
    echo "  enabled:    ${FEISHU_ENABLED}"
    if [[ "$FEISHU_ENABLED" == "true" ]]; then
        echo "  appId:      ${FEISHU_APP_ID}"
        echo "  appSecret:  ${FEISHU_APP_SECRET:0:8}..."
        echo "  domain:     ${FEISHU_DOMAIN}"
        echo "  连接模式:   ${FEISHU_CONNECTION_MODE}"
        echo "  私聊策略:   ${FEISHU_DM_POLICY}"
        echo "  群聊策略:   ${FEISHU_GROUP_POLICY}"
        echo "  需要@:      ${FEISHU_REQUIRE_MENTION}"
    fi

    echo ""
    echo "=== Agent 配置 ==="
    echo "  maxConcurrent:        ${AGENT_MAX_CONCURRENT}"
    echo "  subagent concurrent:  ${SUBAGENT_MAX_CONCURRENT}"

    echo ""
    echo "=== 访问地址 ==="
    echo "  http://127.0.0.1:${PORT}/?token=${GATEWAY_TOKEN}"
}

do_logs() {
    if [[ ! -f "$LOG_FILE" ]]; then
        echo "日志文件不存在: ${LOG_FILE}"
        return 1
    fi
    local lines="${1:-50}"
    echo "=== 最近 ${lines} 行日志 ==="
    tail -n "$lines" "$LOG_FILE"
}

do_logs_follow() {
    if [[ ! -f "$LOG_FILE" ]]; then
        echo "日志文件不存在: ${LOG_FILE}"
        return 1
    fi
    echo "=== 实时日志 (Ctrl+C 退出) ==="
    tail -f "$LOG_FILE"
}

do_config() {
    if [[ -f "$CONFIG_FILE" ]]; then
        echo "=== ${CONFIG_FILE} ==="
        cat "$CONFIG_FILE"
    else
        echo "配置文件不存在: ${CONFIG_FILE}"
        echo "运行 $0 gen-config 生成"
        return 1
    fi
}

do_build() {
    local scope="${1:-all}"
    cd "$PROJECT_DIR"
    case "$scope" in
        backend)
            echo -e "${C_BCYAN}[build]${C_RESET} 构建后端 (tsdown) ..."
            $PNPM exec tsdown
            ;;
        ui)
            echo -e "${C_BCYAN}[build]${C_RESET} 构建前端 UI ..."
            $PNPM ui:build
            ;;
        all)
            echo -e "${C_BCYAN}[build]${C_RESET} 构建前端 UI ..."
            $PNPM ui:build
            echo -e "${C_BCYAN}[build]${C_RESET} 构建后端 ..."
            $PNPM build
            ;;
        *)
            echo -e "${C_BYELLOW}未知构建范围:${C_RESET} $scope ${C_DIM}(可选: all | backend | ui)${C_RESET}"
            return 1
            ;;
    esac
    echo -e "${C_BGREEN}[build]${C_RESET} 构建完成"
}

do_dev_restart() {
    local scope="${1:-backend}"

    echo -e "${C_BWHITE}[dev-restart]${C_RESET} 重新构建并重启 Gateway"
    echo -e ""

    # 1. 构建
    do_build "$scope"
    echo ""

    # 2. 重启
    do_stop
    sleep 1
    do_start
}

do_dev_watch() {
    # 先停掉后台 gateway（避免端口冲突）
    if [[ -f "$PID_FILE" ]]; then
        local old_pid
        old_pid=$(cat "$PID_FILE")
        if kill -0 "$old_pid" 2>/dev/null; then
            echo -e "${C_BYELLOW}[dev-watch]${C_RESET} 停止后台 Gateway (PID: ${old_pid}) ..."
            do_stop
            sleep 1
        fi
    fi

    gen_config

    echo -e "${C_BWHITE}[dev-watch]${C_RESET} 启动 watch 模式 (文件变更自动重编译+重启)"
    echo -e "  ${C_DIM}Ctrl+C 退出${C_RESET}"
    echo ""

    cd "$PROJECT_DIR"

    export OPENCLAW_GATEWAY_TOKEN="${GATEWAY_TOKEN}"
    if [[ "$SKIP_CHANNELS" == "1" ]]; then
        export OPENCLAW_SKIP_CHANNELS=1
    else
        unset OPENCLAW_SKIP_CHANNELS 2>/dev/null || true
    fi

    $PNPM gateway:watch
}

# ============================================================
#  颜色定义
# ============================================================

if [[ -t 1 ]]; then
    C_RESET='\033[0m'
    C_BOLD='\033[1m'
    C_DIM='\033[2m'
    C_GREEN='\033[32m'
    C_YELLOW='\033[33m'
    C_CYAN='\033[36m'
    C_WHITE='\033[37m'
    C_BGREEN='\033[1;32m'
    C_BYELLOW='\033[1;33m'
    C_BCYAN='\033[1;36m'
    C_BWHITE='\033[1;37m'
else
    C_RESET='' C_BOLD='' C_DIM='' C_GREEN='' C_YELLOW='' C_CYAN='' C_WHITE=''
    C_BGREEN='' C_BYELLOW='' C_BCYAN='' C_BWHITE=''
fi

# ============================================================
#  帮助系统
# ============================================================

usage() {
    echo -e ""
    echo -e "  ${C_BWHITE}OpenClaw Gateway${C_RESET} ${C_DIM}管理脚本${C_RESET}"
    echo -e ""
    echo -e "  ${C_BYELLOW}用法:${C_RESET} ./openclaw.sh ${C_BCYAN}<命令>${C_RESET} [参数]"
    echo -e ""
    echo -e "  ${C_BYELLOW}命令:${C_RESET}"
    echo -e "    ${C_BCYAN}start${C_RESET}           启动 Gateway (自动生成配置，后台运行)"
    echo -e "    ${C_BCYAN}stop${C_RESET}            停止 Gateway"
    echo -e "    ${C_BCYAN}restart${C_RESET}         重启 Gateway (重新生成配置)"
    echo -e "    ${C_BCYAN}status${C_RESET}          查看运行状态及全部配置项"
    echo -e "    ${C_BCYAN}logs${C_RESET} [行数]     查看日志 (默认 50 行)"
    echo -e "    ${C_BCYAN}logs-follow${C_RESET}     实时跟踪日志"
    echo -e "    ${C_BCYAN}config${C_RESET}          查看当前 JSON 配置文件"
    echo -e "    ${C_BCYAN}gen-config${C_RESET}      仅生成配置文件 (不启动)"
    echo -e "    ${C_BCYAN}build${C_RESET} [范围]     构建项目 ${C_DIM}(all | backend | ui)${C_RESET}"
    echo -e ""
    echo -e "  ${C_BYELLOW}开发:${C_RESET}"
    echo -e "    ${C_BCYAN}dev-restart${C_RESET} [范围]  改完代码后: 构建 + 重启  ${C_DIM}(默认 backend)${C_RESET}"
    echo -e "    ${C_BCYAN}dev-watch${C_RESET}        watch 模式，文件变更自动重编译+重启"
    echo -e ""
    echo -e "    ${C_BCYAN}help${C_RESET} <命令>     查看某个命令的详细说明"
    echo -e ""
    echo -e "  ${C_DIM}提示: 运行${C_RESET} ./openclaw.sh help start ${C_DIM}查看启动相关的全部环境变量${C_RESET}"
    echo -e ""
}

help_start() {
    echo -e ""
    echo -e "  ${C_BWHITE}openclaw.sh start${C_RESET}"
    echo -e "  ${C_DIM}自动生成配置文件并在后台启动 Gateway${C_RESET}"
    echo -e ""
    echo -e "  ${C_BYELLOW}Gateway 启动参数:${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_GATEWAY_TOKEN${C_RESET}           认证 token              ${C_DIM}(${GATEWAY_TOKEN})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_PORT${C_RESET}                    监听端口                ${C_DIM}(${PORT})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_BIND${C_RESET}                    绑定模式                ${C_DIM}(${BIND})${C_RESET}"
    echo -e "                                     ${C_DIM}可选: loopback | lan | tailnet | auto${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_SKIP_CHANNELS${C_RESET}           跳过频道 1=跳过         ${C_DIM}(${SKIP_CHANNELS})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_VERBOSE${C_RESET}                 详细日志 1=开启          ${C_DIM}(${VERBOSE})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_ALLOW_UNCONFIGURED${C_RESET}      允许未配置启动           ${C_DIM}(${ALLOW_UNCONFIGURED})${C_RESET}"
    echo -e ""
    echo -e "  ${C_BYELLOW}Anthropic 模型:${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_ANTHROPIC_ENABLED${C_RESET}       启用 Anthropic          ${C_DIM}(${ANTHROPIC_ENABLED})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_ANTHROPIC_BASE_URL${C_RESET}      API 地址                ${C_DIM}(${ANTHROPIC_BASE_URL})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_ANTHROPIC_API_KEY${C_RESET}       API Key                 ${C_DIM}(${ANTHROPIC_API_KEY:0:12}...)${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_ANTHROPIC_API_PROTOCOL${C_RESET}  API 协议                ${C_DIM}(${ANTHROPIC_API_PROTOCOL})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_ANTHROPIC_MODEL_ID${C_RESET}      模型 ID                 ${C_DIM}(${ANTHROPIC_MODEL_ID})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_ANTHROPIC_MODEL_NAME${C_RESET}    模型显示名              ${C_DIM}(${ANTHROPIC_MODEL_NAME})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_ANTHROPIC_CONTEXT_WINDOW${C_RESET} 上下文窗口             ${C_DIM}(${ANTHROPIC_CONTEXT_WINDOW})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_ANTHROPIC_MAX_TOKENS${C_RESET}    最大输出 token           ${C_DIM}(${ANTHROPIC_MAX_TOKENS})${C_RESET}"
    echo -e ""
    echo -e "  ${C_BYELLOW}OpenAI 模型:${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_OPENAI_ENABLED${C_RESET}          启用 OpenAI             ${C_DIM}(${OPENAI_ENABLED})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_OPENAI_BASE_URL${C_RESET}         API 地址                ${C_DIM}(${OPENAI_BASE_URL})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_OPENAI_API_KEY${C_RESET}          API Key                 ${C_DIM}(${OPENAI_API_KEY:+${OPENAI_API_KEY:0:12}...}${OPENAI_API_KEY:-未设置})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_OPENAI_API_PROTOCOL${C_RESET}     API 协议                ${C_DIM}(${OPENAI_API_PROTOCOL})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_OPENAI_MODEL_ID${C_RESET}         模型 ID                 ${C_DIM}(${OPENAI_MODEL_ID})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_OPENAI_MODEL_NAME${C_RESET}       模型显示名              ${C_DIM}(${OPENAI_MODEL_NAME})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_OPENAI_CONTEXT_WINDOW${C_RESET}   上下文窗口              ${C_DIM}(${OPENAI_CONTEXT_WINDOW})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_OPENAI_MAX_TOKENS${C_RESET}       最大输出 token           ${C_DIM}(${OPENAI_MAX_TOKENS})${C_RESET}"
    echo -e ""
    echo -e "  ${C_BYELLOW}飞书频道:${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_FEISHU_ENABLED${C_RESET}          启用飞书                ${C_DIM}(${FEISHU_ENABLED})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_FEISHU_APP_ID${C_RESET}           App ID                  ${C_DIM}(${FEISHU_APP_ID})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_FEISHU_APP_SECRET${C_RESET}       App Secret              ${C_DIM}(${FEISHU_APP_SECRET:0:8}...)${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_FEISHU_DOMAIN${C_RESET}           feishu | lark           ${C_DIM}(${FEISHU_DOMAIN})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_FEISHU_CONNECTION_MODE${C_RESET}   websocket | webhook     ${C_DIM}(${FEISHU_CONNECTION_MODE})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_FEISHU_DM_POLICY${C_RESET}        私聊策略                ${C_DIM}(${FEISHU_DM_POLICY})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_FEISHU_GROUP_POLICY${C_RESET}     群聊策略                ${C_DIM}(${FEISHU_GROUP_POLICY})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_FEISHU_REQUIRE_MENTION${C_RESET}  群聊需要@               ${C_DIM}(${FEISHU_REQUIRE_MENTION})${C_RESET}"
    echo -e ""
    echo -e "  ${C_BYELLOW}Agent 并发:${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_AGENT_MAX_CONCURRENT${C_RESET}    最大并发                ${C_DIM}(${AGENT_MAX_CONCURRENT})${C_RESET}"
    echo -e "    ${C_BCYAN}OPENCLAW_SUBAGENT_MAX_CONCURRENT${C_RESET} 子agent并发             ${C_DIM}(${SUBAGENT_MAX_CONCURRENT})${C_RESET}"
    echo -e ""
    echo -e "  ${C_BYELLOW}示例:${C_RESET}"
    echo -e "    ${C_WHITE}./openclaw.sh start${C_RESET}                                              ${C_DIM}# 默认配置启动${C_RESET}"
    echo -e "    ${C_WHITE}OPENCLAW_PORT=8080 ./openclaw.sh start${C_RESET}                           ${C_DIM}# 改端口${C_RESET}"
    echo -e "    ${C_WHITE}OPENCLAW_SKIP_CHANNELS=1 ./openclaw.sh start${C_RESET}                     ${C_DIM}# 跳过频道${C_RESET}"
    echo -e "    ${C_WHITE}OPENCLAW_ANTHROPIC_BASE_URL=https://api.anthropic.com ./openclaw.sh start${C_RESET}"
    echo -e "    ${C_WHITE}OPENCLAW_OPENAI_ENABLED=true OPENCLAW_OPENAI_API_KEY=sk-xxx ./openclaw.sh start${C_RESET}"
    echo -e ""
}

help_stop() {
    echo -e ""
    echo -e "  ${C_BWHITE}openclaw.sh stop${C_RESET}"
    echo -e "  ${C_DIM}停止后台运行的 Gateway 进程${C_RESET}"
    echo -e ""
    echo -e "  先发送 ${C_CYAN}SIGTERM${C_RESET} 等待优雅退出 (最多 10 秒)，"
    echo -e "  超时后发送 ${C_CYAN}SIGKILL${C_RESET} 强制终止。"
    echo -e ""
    echo -e "  PID 文件: ${C_DIM}${PID_FILE}${C_RESET}"
    echo -e ""
}

help_restart() {
    echo -e ""
    echo -e "  ${C_BWHITE}openclaw.sh restart${C_RESET}"
    echo -e "  ${C_DIM}先 stop 再 start，会重新生成配置文件${C_RESET}"
    echo -e ""
    echo -e "  适合修改环境变量后刷新配置:"
    echo -e "    ${C_WHITE}OPENCLAW_PORT=9090 ./openclaw.sh restart${C_RESET}"
    echo -e "    ${C_WHITE}OPENCLAW_FEISHU_APP_ID=cli_xxx ./openclaw.sh restart${C_RESET}"
    echo -e ""
}

help_status() {
    echo -e ""
    echo -e "  ${C_BWHITE}openclaw.sh status${C_RESET}"
    echo -e "  ${C_DIM}显示 Gateway 运行状态和全部配置概览${C_RESET}"
    echo -e ""
    echo -e "  输出内容包括:"
    echo -e "    ${C_CYAN}*${C_RESET} 进程状态 (运行中/已停止 + PID)"
    echo -e "    ${C_CYAN}*${C_RESET} Gateway 启动参数 (端口、绑定、Token 等)"
    echo -e "    ${C_CYAN}*${C_RESET} 模型配置 (Anthropic / OpenAI)"
    echo -e "    ${C_CYAN}*${C_RESET} 飞书频道配置"
    echo -e "    ${C_CYAN}*${C_RESET} Agent 并发配置"
    echo -e "    ${C_CYAN}*${C_RESET} Control UI 访问地址"
    echo -e ""
}

help_logs() {
    echo -e ""
    echo -e "  ${C_BWHITE}openclaw.sh logs${C_RESET} ${C_DIM}[行数]${C_RESET}"
    echo -e "  ${C_DIM}查看 Gateway 日志文件尾部内容${C_RESET}"
    echo -e ""
    echo -e "  ${C_BYELLOW}参数:${C_RESET}"
    echo -e "    ${C_CYAN}行数${C_RESET}    显示最近 N 行 ${C_DIM}(默认: 50)${C_RESET}"
    echo -e ""
    echo -e "  ${C_BYELLOW}示例:${C_RESET}"
    echo -e "    ${C_WHITE}./openclaw.sh logs${C_RESET}        ${C_DIM}# 最近 50 行${C_RESET}"
    echo -e "    ${C_WHITE}./openclaw.sh logs 200${C_RESET}    ${C_DIM}# 最近 200 行${C_RESET}"
    echo -e ""
    echo -e "  ${C_BWHITE}openclaw.sh logs-follow${C_RESET}"
    echo -e "  ${C_DIM}实时跟踪日志输出 (等同 tail -f)，Ctrl+C 退出${C_RESET}"
    echo -e ""
    echo -e "  日志文件: ${C_DIM}${LOG_FILE}${C_RESET}"
    echo -e ""
}

help_config() {
    echo -e ""
    echo -e "  ${C_BWHITE}openclaw.sh config${C_RESET}"
    echo -e "  ${C_DIM}输出当前 ~/.openclaw/openclaw.json 的内容${C_RESET}"
    echo -e ""
    echo -e "  ${C_BWHITE}openclaw.sh gen-config${C_RESET}"
    echo -e "  ${C_DIM}根据脚本变量重新生成配置文件 (不启动 Gateway)${C_RESET}"
    echo -e ""
    echo -e "  配置文件: ${C_DIM}${CONFIG_FILE}${C_RESET}"
    echo -e ""
    echo -e "  ${C_DIM}注意: start 和 restart 会自动调用 gen-config，"
    echo -e "  通常不需要手动执行。${C_RESET}"
    echo -e ""
}

help_build() {
    echo -e ""
    echo -e "  ${C_BWHITE}openclaw.sh build${C_RESET} ${C_DIM}[范围]${C_RESET}"
    echo -e "  ${C_DIM}构建项目代码${C_RESET}"
    echo -e ""
    echo -e "  ${C_BYELLOW}范围:${C_RESET}"
    echo -e "    ${C_CYAN}all${C_RESET}        ${C_DIM}(默认)${C_RESET} 构建前端 UI + 后端 TypeScript"
    echo -e "    ${C_CYAN}backend${C_RESET}    仅构建后端 (tsdown，速度快)"
    echo -e "    ${C_CYAN}ui${C_RESET}         仅构建前端 Control UI (Vite)"
    echo -e ""
    echo -e "  ${C_BYELLOW}示例:${C_RESET}"
    echo -e "    ${C_WHITE}./openclaw.sh build${C_RESET}            ${C_DIM}# 全量构建${C_RESET}"
    echo -e "    ${C_WHITE}./openclaw.sh build backend${C_RESET}    ${C_DIM}# 只编译后端${C_RESET}"
    echo -e ""
}

help_dev() {
    echo -e ""
    echo -e "  ${C_BWHITE}openclaw.sh dev-restart${C_RESET} ${C_DIM}[范围]${C_RESET}"
    echo -e "  ${C_DIM}改完代码后一键: 构建 -> 停止 -> 启动${C_RESET}"
    echo -e ""
    echo -e "  ${C_BYELLOW}范围:${C_RESET}"
    echo -e "    ${C_CYAN}backend${C_RESET}    ${C_DIM}(默认)${C_RESET} 仅重编译后端 (最常用，速度快)"
    echo -e "    ${C_CYAN}ui${C_RESET}         仅重编译前端 UI"
    echo -e "    ${C_CYAN}all${C_RESET}        前端 + 后端全量重编译"
    echo -e ""
    echo -e "  ${C_BYELLOW}示例:${C_RESET}"
    echo -e "    ${C_WHITE}./openclaw.sh dev-restart${C_RESET}            ${C_DIM}# 改了 src/ 下的 TS 代码${C_RESET}"
    echo -e "    ${C_WHITE}./openclaw.sh dev-restart ui${C_RESET}        ${C_DIM}# 改了 ui/ 下的前端代码${C_RESET}"
    echo -e "    ${C_WHITE}./openclaw.sh dev-restart all${C_RESET}       ${C_DIM}# 前后端都改了${C_RESET}"
    echo -e ""
    echo -e "  ${C_BWHITE}openclaw.sh dev-watch${C_RESET}"
    echo -e "  ${C_DIM}前台 watch 模式，文件变更自动重编译+重启 (pnpm gateway:watch)${C_RESET}"
    echo -e ""
    echo -e "  ${C_DIM}注意: dev-watch 会自动停止后台 Gateway 以避免端口冲突。"
    echo -e "  进程运行在前台，Ctrl+C 退出。${C_RESET}"
    echo -e ""
}

do_help() {
    local topic="${1:-}"
    case "$topic" in
        start)                   help_start ;;
        stop)                    help_stop ;;
        restart)                 help_restart ;;
        status)                  help_status ;;
        logs|logs-follow)        help_logs ;;
        config|gen-config)       help_config ;;
        build)                   help_build ;;
        dev-restart|dev-watch|dev) help_dev ;;
        *)
            if [[ -n "$topic" ]]; then
                echo -e "  ${C_BYELLOW}未知命令:${C_RESET} $topic"
            fi
            usage
            ;;
    esac
}

# ============================================================
#  主入口
# ============================================================

case "${1:-}" in
    start)            do_start ;;
    stop)             do_stop ;;
    restart)          do_restart ;;
    status)           do_status ;;
    logs)             do_logs "${2:-50}" ;;
    logs-follow)      do_logs_follow ;;
    config)           do_config ;;
    gen-config)       gen_config ;;
    build)            do_build "${2:-all}" ;;
    dev-restart)      do_dev_restart "${2:-backend}" ;;
    dev-watch)        do_dev_watch ;;
    help)             do_help "${2:-}" ;;
    --help|-h)        usage ;;
    *)                usage ;;
esac
