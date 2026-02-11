# OpenClaw 开发环境搭建指南

## 前置要求

- Node.js (推荐 v20+)
- pnpm v10.23.0 (项目通过 corepack 管理版本)

## 1. 安装 pnpm

如果系统无 root 权限，可通过 corepack 安装到用户目录：

```bash
corepack enable --install-directory="$HOME/.local/bin" pnpm
export PATH="$HOME/.local/bin:$PATH"
```

建议将 `export PATH="$HOME/.local/bin:$PATH"` 写入 `~/.bashrc` 或 `~/.zshrc`。

## 2. 安装依赖并构建

```bash
pnpm install
pnpm ui:build    # 构建 Control UI 前端
pnpm build       # 构建 TypeScript 后端
```

## 3. 配置文件

配置文件路径：`~/.openclaw/openclaw.json`

gateway 启动后会自动规范化配置文件（补充默认值、调整字段顺序），因此手动编辑后重启时内容可能会变化，这是正常行为。

### 最小开发配置示例

```json
{
  "gateway": {
    "controlUi": {
      "allowInsecureAuth": true,
      "dangerouslyDisableDeviceAuth": true
    }
  },
  "models": {
    "providers": {
      "anthropic": {
        "baseUrl": "https://api.anthropic.com",
        "apiKey": "your-api-key-here",
        "auth": "api-key",
        "api": "anthropic-messages",
        "models": [
          {
            "id": "claude-opus-4-6",
            "name": "Claude Opus 4.6",
            "contextWindow": 200000,
            "maxTokens": 16000
          }
        ]
      }
    }
  }
}
```

### 配置说明

| 字段 | 说明 |
|------|------|
| `gateway.controlUi.allowInsecureAuth` | 允许通过 HTTP（非 HTTPS）使用 token 认证连接 Control UI。开发环境必需。 |
| `gateway.controlUi.dangerouslyDisableDeviceAuth` | 禁用基于 WebCrypto 的设备身份验证。HTTP 环境下浏览器无法使用 `crypto.subtle`，需启用此项。 |
| `models.providers.<name>.baseUrl` | 模型 API 的基础 URL。可以是官方 API 或自建代理。 |
| `models.providers.<name>.apiKey` | API 密钥。 |
| `models.providers.<name>.api` | **必填**。API 协议类型。Anthropic 用 `"anthropic-messages"`，OpenAI 用 `"openai-responses"` 或 `"openai-chat"`。缺少此字段会导致模型被跳过或使用错误的协议格式，表现为 assistant 回复空白。 |
| `models.providers.<name>.models` | **必填数组**。需要显式声明可用的模型列表，每个模型需要 `id` 和 `name` 字段。 |

> **重要**：provider 名称必须与 agent 使用的 provider ID 匹配。例如 agent model 为 `anthropic/claude-opus-4-6`，provider 名称就必须是 `"anthropic"`，而不能用 `"custom-anthropic"` 之类的自定义名称。否则 agent 发送消息时会报 `No API key found for provider "anthropic"` 错误。

### 配置文件与 agent models.json 的关系

gateway 启动时会调用 `ensureOpenClawModelsJson` 将 `~/.openclaw/openclaw.json` 中的 `models.providers` 同步到 `~/.openclaw/agents/main/agent/models.json`。后者是 pi-coding-agent 库实际读取的模型注册表。两个文件中的 provider 配置需要保持一致（通常由 gateway 自动同步）。

### 模型配置也可通过环境变量

```bash
export ANTHROPIC_API_KEY="your-key"
# 或
export OPENAI_API_KEY="your-key"
```

注意：环境变量只能设置 API key，不能指定 `baseUrl` 或 `api` 协议类型。使用自定义代理时必须通过配置文件。

## 4. 启动 Gateway

### 基本启动命令（不含频道）

```bash
OPENCLAW_GATEWAY_TOKEN=dev-token \
OPENCLAW_SKIP_CHANNELS=1 \
pnpm openclaw gateway \
  --port 20262 \
  --verbose \
  --allow-unconfigured \
  --bind lan
```

### 启用频道的启动命令

去掉 `OPENCLAW_SKIP_CHANNELS=1` 即可加载所有已配置的频道（飞书、Telegram 等）：

```bash
OPENCLAW_GATEWAY_TOKEN=dev-token \
pnpm openclaw gateway \
  --port 20262 \
  --verbose \
  --allow-unconfigured \
  --bind lan
```

### 参数说明

| 参数 | 说明 |
|------|------|
| `OPENCLAW_GATEWAY_TOKEN` | Gateway 认证 token，客户端连接时需提供此 token。 |
| `OPENCLAW_SKIP_CHANNELS=1` | 跳过频道（WhatsApp/Telegram/飞书等）初始化，纯 UI 开发时使用。不设置此变量则加载所有频道。 |
| `--port 20262` | 监听端口。 |
| `--verbose` | 输出详细日志。 |
| `--allow-unconfigured` | 允许在没有完整配置（未运行 `openclaw setup`）的情况下启动。 |
| `--bind lan` | 绑定到 `0.0.0.0`，允许局域网/外网访问。默认只绑定 `127.0.0.1`。 |

### Bind 模式

| 模式 | 绑定地址 | 适用场景 |
|------|----------|----------|
| `loopback`（默认） | `127.0.0.1` | 仅本机访问 |
| `lan` | `0.0.0.0` | 局域网或外网访问 |
| `tailnet` | Tailscale IP | 通过 Tailscale 网络访问 |
| `auto` | 自动选择 | 根据环境自动决定 |

## 5. 访问 Control UI

浏览器打开：

```
http://<服务器IP>:<端口>/?token=<OPENCLAW_GATEWAY_TOKEN>
```

例如：

```
http://192.168.1.100:20262/?token=dev-token
```

### 注意事项

- Control UI 在根路径 `/` 上，**不是** `/__openclaw__/canvas/`（那是 Canvas Host，另一个子系统，有独立鉴权）。
- `?token=` 参数首次访问时传入即可，token 会保存到浏览器 localStorage，后续访问不再需要。
- 如果出现 `device identity required` 错误，确认：
  1. 配置文件中 `allowInsecureAuth` 和 `dangerouslyDisableDeviceAuth` 均为 `true`
  2. URL 中包含正确的 `?token=` 参数
  3. 重启了 gateway 使配置生效

### Control UI 认证流程（技术细节）

1. 浏览器通过 WebSocket 连接 gateway，在 connect frame 中发送 `auth.token`
2. HTTPS 环境下，浏览器可用 `crypto.subtle` 生成设备身份签名（device identity）
3. HTTP 环境下 `crypto.subtle` 不可用，回退到 token-only 认证
4. `allowInsecureAuth: true` 跳过 "requires HTTPS" 检查
5. `dangerouslyDisableDeviceAuth: true` 跳过设备签名检查
6. 但 gateway 仍需验证 token 正确：`sharedAuthOk = true` 才允许无设备身份连接
7. 因此 URL 中的 `?token=` 不可省略（首次访问时）

关键代码路径：
- 服务端认证：`src/gateway/server/ws-connection/message-handler.ts` (行 400-510)
- 客户端连接：`ui/src/ui/gateway.ts` (行 138-215)
- Token 从 URL 读取：`ui/src/ui/app-settings.ts` (行 85-106)

## 6. 配置飞书频道

飞书是 OpenClaw 内置的扩展插件，位于 `extensions/feishu/`，支持 WebSocket 和 Webhook 两种连接模式。

### 6.1 飞书开放平台配置

1. 访问 [飞书开放平台](https://open.feishu.cn/app)，创建企业自建应用
2. 记录 **App ID**（`cli_xxx`）和 **App Secret**
3. 在「应用能力」中开启 **机器人** 能力
4. 在「权限管理」中添加权限（最小权限集）：
   - `im:message` — 获取与发送消息
   - `im:message:send_as_bot` — 以机器人身份发送消息
   - `im:message.p2p_msg:readonly` — 读取私聊消息
   - `im:message.group_at_msg:readonly` — 读取群聊 @消息
   - `im:resource` — 获取消息中的资源文件
5. 在「事件与回调」中：
   - 订阅方式选择 **使用长连接接收事件**
   - 添加事件 `im.message.receive_v1`（接收消息）
6. **创建版本并发布**（需管理员审核通过后生效）

### 6.2 OpenClaw 配置

在 `~/.openclaw/openclaw.json` 中添加 `channels.feishu` 配置：

```json
{
  "channels": {
    "feishu": {
      "enabled": true,
      "appId": "cli_xxxxxxxxxxxxxxxx",
      "appSecret": "your-app-secret",
      "domain": "feishu",
      "connectionMode": "websocket",
      "dmPolicy": "open",
      "allowFrom": ["*"],
      "groupPolicy": "open",
      "requireMention": true
    }
  },
  "plugins": {
    "entries": {
      "feishu": {
        "enabled": true
      }
    }
  }
}
```

> **注意**：`channels.feishu` 和 `plugins.entries.feishu` 都需要设为 `enabled: true`。gateway 自动规范化配置时可能会将插件设为 `false`，需要手动确认。

### 6.3 配置项说明

| 字段 | 说明 |
|------|------|
| `enabled` | 启用飞书频道 |
| `appId` | 飞书应用的 App ID |
| `appSecret` | 飞书应用的 App Secret |
| `domain` | `"feishu"`（国内飞书）或 `"lark"`（海外 Lark） |
| `connectionMode` | `"websocket"`（推荐，无需公网地址）或 `"webhook"` |
| `dmPolicy` | 私聊策略：`"pairing"`（需审批）/ `"allowlist"`（白名单）/ `"open"`（开放） |
| `allowFrom` | 允许私聊的用户 open_id 列表。`["*"]` 表示所有人 |
| `groupPolicy` | 群聊策略：`"allowlist"`（白名单）/ `"open"`（开放）/ `"disabled"`（禁用） |
| `groupAllowFrom` | 允许的群聊 chat_id 列表 |
| `requireMention` | 群聊中是否需要 @机器人 才响应（默认 `true`） |

### 6.4 启动并验证

启动 gateway（不带 `OPENCLAW_SKIP_CHANNELS`）：

```bash
OPENCLAW_GATEWAY_TOKEN=dev-token \
pnpm openclaw gateway \
  --port 20262 \
  --verbose \
  --allow-unconfigured \
  --bind lan
```

看到以下日志表示飞书连接成功：

```
[feishu] starting feishu[default] (mode: websocket)
[feishu] feishu[default]: bot open_id resolved: ou_xxxx
[feishu] feishu[default]: WebSocket client started
[ws] ws client ready
```

### 6.5 高级配置

#### Webhook 模式（需要公网地址）

```json
{
  "channels": {
    "feishu": {
      "connectionMode": "webhook",
      "webhookPath": "/feishu/events",
      "webhookPort": 3000,
      "encryptKey": "your-encrypt-key",
      "verificationToken": "your-verification-token"
    }
  }
}
```

#### 多账号

```json
{
  "channels": {
    "feishu": {
      "accounts": {
        "main": {
          "appId": "cli_xxx",
          "appSecret": "xxx",
          "name": "主机器人",
          "enabled": true
        },
        "test": {
          "appId": "cli_yyy",
          "appSecret": "yyy",
          "name": "测试机器人",
          "enabled": true
        }
      }
    }
  }
}
```

#### 流式回复（卡片模式）

```json
{
  "channels": {
    "feishu": {
      "renderMode": "card",
      "blockStreamingCoalesce": {
        "enabled": true,
        "minDelayMs": 100,
        "maxDelayMs": 500
      }
    }
  }
}
```

#### 内置工具

飞书插件自带文档/知识库/云盘/多维表格工具，通过 `tools` 字段控制：

```json
{
  "channels": {
    "feishu": {
      "tools": {
        "doc": true,
        "wiki": true,
        "drive": true,
        "perm": false,
        "scopes": true
      }
    }
  }
}
```

## 7. 开发模式（Watch）

```bash
pnpm gateway:watch
```

此命令会监听文件变更并自动重建重启。如果遇到 race condition（`missing dist/entry.(m)js`），改用手动流程：

```bash
pnpm build && pnpm openclaw gateway --port 20262 --verbose --allow-unconfigured --bind lan
```

## 8. 项目结构概览

```
openclaw/
├── src/
│   ├── gateway/          # Gateway 核心（HTTP 服务、WebSocket、认证）
│   ├── agents/           # Agent 运行时（模型调用、auth、session）
│   ├── config/           # 配置加载与 Zod schema
│   ├── canvas-host/      # Canvas Host 子系统
│   └── ...
├── ui/                   # Control UI 前端（Lit + Vite）
├── extensions/           # 插件（频道、工具等）
│   ├── feishu/           # 飞书频道插件
│   ├── telegram/         # Telegram
│   ├── discord/          # Discord
│   ├── slack/            # Slack
│   └── ...
├── dist/                 # 构建输出
└── scripts/              # 构建与启动脚本
```

## 常见问题排查

### pnpm 安装报 EACCES 权限错误

使用 corepack 安装到用户目录，不要 `sudo npm install -g pnpm`：

```bash
corepack enable --install-directory="$HOME/.local/bin" pnpm
```

### "Missing config. Run `openclaw setup`"

添加 `--allow-unconfigured` 参数。

### "Gateway auth is set to token, but no token is configured"

设置环境变量 `OPENCLAW_GATEWAY_TOKEN=<任意token>`。

### 外网无法访问（连接被拒绝）

gateway 默认绑定 `127.0.0.1`（仅本机）。添加 `--bind lan` 参数绑定到 `0.0.0.0`。

### 页面返回 `{"error":{"message":"Unauthorized","type":"unauthorized"}}`

确认访问的是根路径 `/`，不是 `/__openclaw__/canvas/`。Canvas Host 路径有独立鉴权（需要已认证的 WebSocket 客户端同 IP 访问）。

### "control ui requires HTTPS or localhost (secure context)"

在配置文件中设置 `gateway.controlUi.allowInsecureAuth: true`。

### "device identity required"

HTTP 环境下浏览器无法生成设备身份。需要：
1. 配置文件中设置 `dangerouslyDisableDeviceAuth: true`
2. 通过 URL `?token=` 参数或在 Control UI 的 Gateway Token 输入框中填入 token

这两步缺一不可。`dangerouslyDisableDeviceAuth` 只是跳过 HTTPS 检查，gateway 仍然需要通过 token 验证身份。如果浏览器没有发送 token，`sharedAuthOk` 为 false，连接仍会被拒绝。

### Assistant 回复空白

最常见原因是 provider 配置缺少 `"api"` 字段。

**排查步骤**：
1. 检查 `~/.openclaw/openclaw.json` 中 provider 是否设置了 `"api": "anthropic-messages"`
2. 检查 `~/.openclaw/agents/main/agent/models.json` 是否同步（重启 gateway 会自动同步）
3. 用 curl 直接测试 API 端点是否正常：
   ```bash
   curl -s -X POST "http://your-api-base/v1/messages" \
     -H "Content-Type: application/json" \
     -H "x-api-key: your-key" \
     -H "anthropic-version: 2023-06-01" \
     -d '{"model":"claude-opus-4-6","max_tokens":100,"messages":[{"role":"user","content":"hello"}]}'
   ```

**技术原因**：pi-coding-agent 的 `ModelRegistry` 要求每个自定义模型必须指定 `api` 字段。缺少时模型被跳过或回退到 `"openai-responses"` 格式，导致用 OpenAI 协议请求 Anthropic 端点，响应无法解析。

### "No API key found for provider 'anthropic'"

provider 名称与 agent model 的 provider 部分不匹配。例如 agent model 为 `anthropic/claude-opus-4-6`，则配置中 provider 名称必须是 `"anthropic"`，不能是 `"custom-anthropic"`。

### 飞书机器人不响应消息

1. 确认飞书应用已发布并审核通过
2. 确认事件订阅包含 `im.message.receive_v1` 且选择了长连接模式
3. 确认 gateway 日志中有 `[feishu] ... WebSocket client started` 和 `ws client ready`
4. 确认 `plugins.entries.feishu.enabled` 为 `true`（gateway 自动规范化时可能重置为 false）
5. 检查权限是否完整（`im:message`, `im:message:send_as_bot` 等）
6. 群聊中确认是否需要 @机器人（`requireMention: true` 时必须 @）

### gateway:watch 启动报 "missing dist/entry.(m)js"

watch 模式有 race condition：清理 dist/ 后重启进程时构建尚未完成。解决方法：先手动 `pnpm build`，再运行 `pnpm gateway:watch`，或改用 `pnpm openclaw gateway` 直接运行。
