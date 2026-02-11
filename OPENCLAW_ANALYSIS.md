# OpenClaw 仓库分析报告

## 1. 项目概述

**OpenClaw** 是一个自托管的个人 AI 助手平台。它充当一个中心网关（Gateway），将用户与多个 AI 模型（Claude、GPT、Gemini 等）连接，并统一管理来自 14+ 即时通讯平台的消息（WhatsApp、Telegram、Slack、Discord、Signal、iMessage 等）。

- **版本**: 2026.2.9
- **许可证**: MIT
- **语言**: TypeScript（Node.js >= 22）
- **包管理**: pnpm monorepo

---

## 2. 核心功能

| 功能领域 | 具体能力 |
|----------|---------|
| **多通道消息网关** | 14+ 平台统一接入（WhatsApp、Telegram、Slack、Discord、Signal、iMessage、Google Chat、WebChat 等） |
| **AI Agent 运行时** | 内嵌 Pi Agent，支持扩展思维（Reasoning）、模型故障转移、Auth 轮转 |
| **多 Agent / 工作区** | 独立 Agent 隔离，子 Agent 派生（`sessions_spawn`），Agent 间通信 |
| **Session 持久化** | JSONL 格式存储，支持分支、压缩、修复 |
| **工具系统** | 浏览器控制（Playwright）、Canvas/A2UI、Cron 定时任务、Webhook |
| **语音** | Voice Wake（常驻语音唤醒）、Talk Mode、TTS（ElevenLabs） |
| **Skills 平台** | 内置 + 用户自定义 + 注册中心（ClawHub） |
| **设备节点** | macOS/iOS/Android 原生 App，摄像头、录屏、位置 |
| **安全** | DM 配对码、Token 鉴权、权限门控（TCC） |
| **Web 界面** | Control UI 仪表盘 + WebChat 界面 |
| **自动化** | Cron 定时任务（带时区）、Webhook 入站/出站事件触发 |
| **媒体管道** | 图像理解（Vision）、音频转录、视频帧提取分析 |

---

## 3. 技术栈

### 核心
- **语言**: TypeScript (ES2023, strict mode)
- **运行时**: Node.js >= 22（可选 Bun）
- **构建**: tsdown + Rolldown
- **测试**: Vitest + V8 coverage（70% 覆盖率阈值）
- **代码风格**: Oxfmt（格式化）+ Oxlint（检查）

### 关键依赖
- **AI/LLM**: `@mariozechner/pi-*`（Agent 运行时）、`@aws-sdk/client-bedrock`
- **消息通道**: `grammy`（Telegram）、`@slack/bolt`（Slack）、`discord.js`（Discord）、`@whiskeysockets/baileys`（WhatsApp）
- **Web**: `express`（HTTP）、`ws`（WebSocket）、`playwright-core`（浏览器控制）
- **工具**: `zod`（Schema 验证）、`sharp`（图像处理）、`commander`（CLI）

---

## 4. 代码结构

```
openclaw/
├── src/
│   ├── agents/              # Agent 运行时：Pi Agent 内嵌、工具注入、Session 生命周期
│   │   ├── tools/           # 工具实现（browser、canvas、cron、message、sessions 等）
│   │   ├── skills/          # Skills 加载与提示注入
│   │   ├── pi-embedded-*/   # Pi Agent 嵌入式运行器
│   │   ├── pi-tools.ts      # 工具创建与组合
│   │   ├── tool-policy.ts   # 工具策略过滤
│   │   ├── subagent-*.ts    # 子 Agent 派生与注册
│   │   └── agent-scope.ts   # 多 Agent 配置
│   ├── gateway/             # WebSocket 网关服务器：协议、Session 管理、通道编排
│   │   ├── server.impl.ts   # 网关启动与运行时状态
│   │   ├── server-chat.ts   # 聊天运行状态管理
│   │   └── call.ts          # Gateway RPC 调用
│   ├── channels/            # 通道适配器（15+ 平台）
│   ├── routing/             # 消息路由（DM/群组、mention 门控、允许列表）
│   ├── sessions/            # Session 持久化（JSONL、修复、锁定）
│   ├── config/              # 配置 Schema（Zod）、验证、加载
│   ├── providers/           # LLM 提供者集成（20+ 提供者）
│   ├── plugins/             # 插件系统（注册、验证、加载）
│   ├── cron/                # 定时任务管理
│   ├── media/               # 媒体管道（图像/音频/视频处理）
│   ├── hooks/               # 生命周期钩子
│   ├── infra/               # 基础设施工具（环境、路径、二进制、Bonjour 发现）
│   │   └── outbound/        # 出站消息投递管道
│   ├── cli/                 # CLI 命令行接口
│   ├── commands/            # 命令实现
│   ├── web/                 # Web 通道（WebChat 服务）
│   └── tui/                 # 终端 UI
├── ui/                      # Web 前端（Control UI + WebChat）
├── apps/
│   ├── macos/               # macOS App (Swift)
│   ├── ios/                 # iOS App (Swift)
│   ├── android/             # Android App (Kotlin)
│   └── shared/              # 共享代码 (OpenClawKit)
├── extensions/              # 34+ 插件（Teams、Matrix、Zalo、LINE 等）
├── docs/                    # 文档（Mintlify 托管）
├── packages/                # 共享包
└── scripts/                 # 构建脚本
```

---

## 5. 设计哲学

### 5.1 Local-First / 自托管
所有数据和服务运行在用户自己的基础设施上。隐私和数据所有权是第一优先级。没有中心化的云服务依赖。

### 5.2 单用户个人助手
不是多租户 SaaS，专为一个人设计。这消除了共享用户的复杂性，最大化了简洁性和个性化空间。

### 5.3 Gateway 中心控制面
一个 WebSocket 服务（默认 `127.0.0.1:18789`）作为中心控制面，管理所有交互：会话、通道、工具、定时任务、Webhook、Presence。

### 5.4 策略驱动的工具组合
工具不是硬编码的，而是通过**多层策略动态过滤和注入**。每个工具经过 6 层策略过滤：

```
Profile Policy → Provider Policy → Global Policy → Agent Policy → Group/Channel Policy → Sandbox Policy
```

### 5.5 插件化可扩展
通道、工具、Hooks 都可以通过插件扩展。核心与扩展通过 `peerDependencies` 解耦，避免膨胀。

### 5.6 多通道平等对待
所有消息平台都是一等公民，不是二级集成。每个通道都有完整的 DM 安全策略、群组路由、mention 门控和回复管理。

### 5.7 失败安全
Auth Profile 轮转、模型回退策略、Session 修复、上下文溢出检测与压缩重试 —— 防止静默失败。

---

## 6. Agent 使用哲学

### 6.1 Agent 是工具编排者
Agent 不直接操作底层系统，而是从可用工具集中选择合适的工具来完成任务。工具是 Agent 的"手"。

### 6.2 工具是纯异步函数
每个工具的定义：

```typescript
interface AgentTool {
  name: string                    // 工具名称
  description?: string            // 描述（供 Agent 理解用途）
  parameters: JSONSchema          // 参数的 JSON Schema
  execute(
    toolCallId: string,
    params: unknown,
    signal?: AbortSignal,         // 取消信号
    onUpdate?: UpdateCallback     // 进度回调
  ): Promise<AgentToolResult>
}
```

### 6.3 分层权限过滤
工具经过多层策略过滤后才暴露给 Agent。不同 Profile 暴露不同工具集：

| Profile | 可用工具 |
|---------|---------|
| `minimal` | 仅 `session_status` |
| `coding` | 文件系统、运行时、Session、Memory、Image |
| `messaging` | 消息发送、Session 管理 |
| `full` | 所有工具 |

### 6.4 Session 即上下文
对话历史作为 JSONL 持久化，支持分支和压缩。Agent 的"记忆"由 Session 系统管理。当上下文超出 Token 窗口时自动压缩摘要。

### 6.5 子 Agent 为隔离单元
复杂任务通过 `sessions_spawn` 派生子 Agent，有独立 Session 和工具集，完成后向主会话公告结果：

```
[Main Agent] → sessions_spawn → [Subagent Session（隔离）] → 完成 → Announce 回主会话
```

### 6.6 Skills 是提示增强
Skills 注入到系统提示中，而非作为可调用的运行时工具。Agent 读取 Skills 描述后通过 `exec` 调用它们。

---

## 7. 关键架构模式

### 7.1 工具注入模式（Tool Injection）

工具在创建时接收上下文，而非执行时。这使得：
- 每个 Session 可以有定制化的工具集
- 沙箱隔离成为可能
- 策略在创建时就已生效

```typescript
// 工具工厂模式
type ToolFactory = (ctx: ToolContext) => AgentTool[]

function createOpenClawCodingTools(options): AgentTool[] {
  return [
    ...coreTools,        // 基础工具（读写文件等）
    ...nativeTools,      // OpenClaw 原生工具（browser、canvas、cron 等）
    ...pluginTools,      // 插件贡献的工具
  ]
}
```

### 7.2 注册中心模式（Registry Pattern）

各子系统使用注册中心进行动态发现：
- 插件注册中心 — 工具、Hooks、命令
- 通道注册中心 — 协议处理器
- Session 注册中心 — 活跃 Session
- Agent 注册中心 — 多 Agent 配置

### 7.3 消息投递管道

```
Tool Call (message_tool)
    ↓
[Message Action Runner] → 分发动作
    ↓
[Channel Adapter] → 适配目标通道格式
    ↓
[Target Resolver] → 查找接收者
    ↓
[Cross-context Decorator] → 添加元数据
    ↓
[Send Service] → 执行发送
    ↓
[Channel Plugin Handler] → 实际投递
```

### 7.4 A2UI 协议（Agent-to-UI）

Agent 通过 JSONL 指令动态构建 UI：

```json
{"action": "set_button", "id": "btn1", "label": "Click Me"}
{"action": "set_input", "id": "input1", "placeholder": "Enter text"}
{"action": "navigate", "url": "https://..."}
```

### 7.5 插件扩展点

```typescript
interface Plugin {
  tools?: ToolFactory[]          // 贡献工具
  hooks?: {
    before_agent_start           // 修改系统提示
    before_tool_call             // 工具执行前拦截
    after_tool_call              // 工具执行后处理
    message_received             // 消息接收
    message_sending              // 消息发送前
    session_start / session_end  // Session 生命周期
    gateway_start / gateway_stop // 网关生命周期
  }
  commands?: QuickCommands       // 快捷命令（绕过 Agent）
  services?: BackgroundServices  // 后台服务
}
```

---

## 8. 对 "聊天 Agent + Web Calendar/知识库" 系统的借鉴

### 8.1 Gateway 中心架构

用一个 WebSocket Gateway 作为中心控制面，统一管理聊天消息、Agent 调用、以及对 Calendar/知识库的操作。Chat UI 和 Calendar/KB UI 共享同一套协议。

```
┌────────────────────────────────────────┐
│              Web Frontend              │
│  (Chat UI + Calendar View + KB View)   │
└──────────────┬─────────────────────────┘
               │ WebSocket
┌──────────────▼─────────────────────────┐
│           Gateway Server               │
│  (消息路由 + Session 管理 + Auth)       │
└──────────────┬─────────────────────────┘
               │
┌──────────────▼─────────────────────────┐
│          Agent Runtime                 │
│  (LLM 调用 + Tool Dispatch)           │
│                                        │
│  Tools:                                │
│  ├── calendar_create / update / delete │
│  ├── calendar_query                    │
│  ├── kb_search / create / update       │
│  ├── cron_add / remove (提醒)          │
│  └── ui_push (动态 UI 指令)            │
└──────────────┬─────────────────────────┘
               │
┌──────────────▼─────────────────────────┐
│          Data Layer                    │
│  (Calendar DB + KB Store + Sessions)   │
└────────────────────────────────────────┘
```

### 8.2 工具注入模式

将 Calendar 和知识库操作定义为 Agent 工具，通过 function calling 调用：

```typescript
function createCalendarTools(ctx: ToolContext): AgentTool[] {
  return [
    {
      name: "calendar_create_event",
      description: "创建日历事件",
      parameters: {
        type: "object",
        properties: {
          title: { type: "string" },
          start: { type: "string", format: "date-time" },
          end: { type: "string", format: "date-time" },
          description: { type: "string" },
          recurrence: { type: "string" }  // cron 表达式
        },
        required: ["title", "start"]
      },
      execute: async (id, params) => {
        const event = await db.calendar.create(params);
        return { content: [{ type: "text", text: JSON.stringify(event) }] };
      }
    },
    // calendar_list_events, calendar_update_event, calendar_delete_event ...
  ];
}

function createKBTools(ctx: ToolContext): AgentTool[] {
  return [
    {
      name: "kb_search",
      description: "搜索知识库",
      parameters: {
        type: "object",
        properties: {
          query: { type: "string" },
          tags: { type: "array", items: { type: "string" } }
        },
        required: ["query"]
      },
      execute: async (id, params) => {
        const results = await kb.search(params.query, params.tags);
        return { content: [{ type: "text", text: JSON.stringify(results) }] };
      }
    },
    // kb_create_page, kb_update_page, kb_delete_page ...
  ];
}
```

### 8.3 多层策略过滤

针对不同角色暴露不同工具集：

```typescript
const TOOL_POLICIES = {
  admin: {
    allow: ["calendar_*", "kb_*", "cron_*", "ui_push"]  // 全部权限
  },
  member: {
    allow: ["calendar_create_event", "calendar_list_events", "kb_search", "kb_create_page"],
    deny: ["calendar_delete_event", "kb_delete_page"]    // 不能删除
  },
  viewer: {
    allow: ["calendar_list_events", "kb_search"]          // 只读
  }
};
```

### 8.4 Session 持久化与压缩

- 每个用户的对话是独立 Session，JSONL 格式简单可靠
- 当上下文过长时自动摘要压缩，保持 Agent 记忆在 Token 窗口内
- 支持从历史某个点分叉出新对话

### 8.5 Cron 集成（Agent 自主创建提醒）

Agent 可以自己设置定时任务。用户说"每周一上午9点提醒我开会"，Agent 调用 cron 工具自动完成：

```typescript
// Agent 通过 cron_tool 创建提醒
{
  action: "add",
  schedule: "0 9 * * 1",      // 每周一 9:00
  task: "提醒用户周一例会",
  delivery: "agent"             // 通过 Agent 发送提醒消息
}
```

### 8.6 A2UI 协议（Agent 驱动前端 UI）

Agent 不仅能回复文字，还能通过 A2UI 协议动态推送 UI 组件到前端：

```json
// Agent 说"我帮你创建一个事件"的同时，推送可交互的日历卡片
{"action": "push_component", "type": "calendar_card", "data": {
  "title": "周一例会",
  "time": "2026-02-16 09:00",
  "actions": ["confirm", "edit", "cancel"]
}}

// 推送知识库搜索结果卡片
{"action": "push_component", "type": "kb_results", "data": {
  "query": "项目架构",
  "results": [{"title": "...", "snippet": "...", "link": "..."}]
}}
```

### 8.7 插件系统

如果知识库需要支持多种数据源（Notion、本地文件、数据库），用插件模式让每种数据源实现统一的工具接口：

```typescript
// Notion 插件
const notionKBPlugin: Plugin = {
  tools: [(ctx) => createNotionKBTools(ctx)],
  hooks: {
    message_received: async (msg) => { /* 自动索引新消息到 Notion */ }
  }
};

// 本地文件插件
const localKBPlugin: Plugin = {
  tools: [(ctx) => createLocalFileKBTools(ctx)],
};
```

### 8.8 消息路由

根据消息内容路由到不同处理逻辑：

```
用户消息 → [意图识别]
    ├── 日历相关 → Calendar Agent（calendar_* 工具集）
    ├── 知识库查询 → KB Agent（kb_* 工具集）
    └── 通用聊天 → Chat Agent（完整工具集）
```

---

## 9. 三个最值得重点借鉴的核心模式

1. **工具注入 + 策略过滤** — Agent 通过 function calling 操作系统，策略层控制权限。工具是纯异步函数，参数用 JSON Schema 描述，Agent 运行时动态选择和调用。

2. **A2UI 协议** — Agent 不只回复文字，还能推送交互式 UI 组件到前端。这使得聊天 Agent 能直接操控 Calendar/知识库的可视化展示，用户体验从"纯文字对话"升级为"对话 + 交互式卡片"。

3. **Session 持久化 + 压缩** — JSONL 格式存储对话历史，支持分支和自动压缩。确保长对话不会溢出 Token 窗口，同时保持上下文连贯。这对知识库场景尤其重要，因为用户可能在很长的对话中反复查询和编辑内容。

---

## 10. 基于 OpenClaw 插件开发 Calendar/知识库的可行性分析

### 10.1 核心思路

将 Calendar/知识库作为 OpenClaw 的插件，而非 fork 或独立项目。复用 OpenClaw 的 Agent 运行时、Session 管理、Cron、WebSocket 协议等基础设施，只专注开发业务逻辑。

### 10.2 两种场景对比

#### 场景 A：Agent 操作现有第三方服务

```
用户 → 聊天 → Agent → 调用 Google Calendar API / Notion API
```

- 不需要自建 Calendar/知识库，直接用 Google Calendar 和 Notion
- Agent 作为中间层，通过自然语言操作这些服务
- OpenClaw 适合此场景，写两个插件即可
- 更简单的路径：OpenClaw 支持 MCP Server 集成，社区已有 Google Calendar MCP Server 和 Notion MCP Server，可直接接入

#### 场景 B：自建 Web Calendar + 知识库系统

```
用户 → 自建 Web UI (Calendar + KB + Chat) → Agent 操作自建数据库和后端
```

- 需要自己的 Calendar UI、知识库 UI、数据库
- Agent 操作的是自建系统，不是第三方服务
- 如果完全从零自建，OpenClaw 的定位（消息网关）不完全匹配
- **但可以作为插件挂载到 OpenClaw 上**（见下文）

### 10.3 场景 B 的插件方案：为什么可行

OpenClaw 的插件 API 比预期更完整，支持：

| 插件能力 | API | 用途 |
|----------|-----|------|
| 注册 Agent 工具 | `registerTool()` | calendar_* / kb_* 工具供 Agent 调用 |
| 挂载 HTTP 路由 | `registerHttpRoute({path, handler})` | 在 Gateway 同端口上提供自定义 Web UI |
| 注册 WebSocket 方法 | `registerGatewayMethod()` | 前端通过 WebSocket 直接调用自定义 API（不经过 Agent） |
| 运行后台服务 | `registerService({start, stop})` | 管理数据库连接、定时同步等 |
| 生命周期钩子 | `registerHook()` | 拦截消息、Session 事件等 |

关键发现：插件的 HTTP 路由**直接挂在 Gateway 的 HTTP 服务器上**，请求处理顺序：

```
Hooks → Plugin Routes → OpenResponses → Canvas → Control UI
```

自定义 Web UI 可以和 OpenClaw 的 Control UI / WebChat **共用同一个端口和域名**，无需额外部署。

### 10.4 插件架构设计

```
┌─────────────────────────────────────────────────┐
│                  OpenClaw Gateway                │
│              (不需要改动的部分)                    │
│                                                  │
│  ✅ Agent 运行时 (LLM 调用, function calling)     │
│  ✅ Session 持久化 + 压缩                         │
│  ✅ Cron 定时任务 (日历提醒)                       │
│  ✅ WebSocket 协议                                │
│  ✅ 多通道消息 (Telegram/WhatsApp/... 成为赠品)    │
│  ✅ Auth / 安全基础设施                            │
└──────────────────┬──────────────────────────────┘
                   │
        ┌──────────┴──────────┐
        │   自建插件 (全部自建)  │
        │                      │
        │  1. Calendar Tools   │  ← registerTool()
        │  2. KB Tools         │  ← registerTool()
        │  3. Web UI 服务      │  ← registerHttpRoute() / registerService()
        │  4. Gateway 自定义API │  ← registerGatewayMethod()
        │  5. 数据层 (SQLite)  │  ← 插件 Service 内管理
        └──────────────────────┘
```

### 10.5 插件目录结构

```
my-calendar-kb-plugin/
├── package.json
├── openclaw.plugin.json          # 插件清单 + 配置 Schema
├── index.ts                      # 插件入口
├── tools/
│   ├── calendar-tools.ts         # calendar_create / query / update / delete
│   └── kb-tools.ts               # kb_search / create / update / delete
├── services/
│   └── data-service.ts           # SQLite 数据库连接管理
├── api/
│   └── gateway-methods.ts        # 自定义 WebSocket API (供前端直接调用)
├── web/
│   ├── index.html                # 主页面 (SPA)
│   ├── calendar.js               # Calendar 视图
│   ├── kb.js                     # 知识库视图
│   └── chat.js                   # 集成 WebChat
└── db/
    └── schema.sql                # Calendar + KB 表结构
```

### 10.6 插件入口示例

```typescript
// index.ts
export default {
  id: "calendar-kb",
  name: "Calendar & Knowledge Base",

  register(api) {
    // 1. 启动数据层
    api.registerService({
      id: "calendar-kb-db",
      start: async () => { /* 初始化 SQLite */ },
      stop: async () => { /* 关闭连接 */ },
    });

    // 2. 注册 Agent 工具 (聊天中可用)
    api.registerTool({ name: "calendar_create_event", ... });
    api.registerTool({ name: "calendar_list_events", ... });
    api.registerTool({ name: "kb_search", ... });
    api.registerTool({ name: "kb_create_page", ... });

    // 3. 注册 Web UI 路由 (和 Gateway 共端口)
    api.registerHttpRoute({
      path: "/calendar-kb",
      handler: async (req, res) => {
        // 提供 SPA 静态文件
      },
    });

    // 4. 注册自定义 Gateway 方法 (前端直接调用，绕过 Agent)
    api.registerGatewayMethod("calendar.listEvents", async ({ params, respond }) => {
      const events = await db.query("SELECT * FROM events WHERE ...");
      respond(true, { events });
    });

    api.registerGatewayMethod("kb.getPage", async ({ params, respond }) => {
      const page = await db.query("SELECT * FROM pages WHERE id = ?", params.id);
      respond(true, { page });
    });
  },
};
```

### 10.7 前端双通路数据访问

插件架构的精妙之处 —— 前端有两条路访问数据：

```
┌─────────────────────────────────┐
│         自建 Web 前端            │
│  (Calendar View + KB View + Chat)│
└──────┬───────────────┬──────────┘
       │               │
   直接调用          通过 Agent
       │               │
       ▼               ▼
  Gateway Method    Agent Tool
  "calendar.list"   "calendar_create_event"
       │               │
       ▼               ▼
    即时返回数据      自然语言 → function call → 返回结果
  (渲染日历视图)     ("帮我下周三加个会议" → 创建事件)
```

- **直接调用**：前端渲染 Calendar 视图时，通过 WebSocket 调用 `calendar.listEvents`，快速拿数据，不经过 LLM
- **通过 Agent**：用户在聊天框说"帮我把周三的会议改到周四"，Agent 理解意图后调用 `calendar_update_event` 工具
- 两条路共享同一个数据层，数据始终一致

### 10.8 免费获得的能力 vs 需要自建的部分

**从 OpenClaw 免费获得：**

| 能力 | 说明 |
|------|------|
| Agent 运行时 | LLM 调用 + streaming + function calling |
| Session 持久化 | 对话历史 + 上下文压缩 |
| 模型故障转移 | Auth 轮转 + Provider 回退 |
| Cron 定时任务 | 日历提醒的基础设施 |
| WebSocket 协议 | 客户端管理 + 实时通信 |
| 多通道消息 | Telegram/WhatsApp 操作日历（赠品功能） |
| CLI 管理工具 | 插件安装、配置、调试 |

**需要自建的部分：**

| 部分 | 说明 |
|------|------|
| Calendar 数据模型 | 事件表、重复规则、提醒 |
| KB 数据模型 | 页面、标签、全文索引 |
| Calendar Web UI | 日历视图组件（日/周/月视图） |
| KB Web UI | 知识库编辑器、搜索界面 |
| Calendar Agent 工具 | calendar_create / query / update / delete |
| KB Agent 工具 | kb_search / create / update / delete |
| Chat UI 集成 | 将聊天与 Calendar/KB 视图整合 |

### 10.9 风险与注意事项

**1. 版本耦合**
OpenClaw 的插件 API 可能随版本变化。插件需要跟着 OpenClaw 升级。目前没有明确的插件 API 稳定性承诺（SemVer 语义化版本使用日期格式 vYYYY.M.D，不是传统 major.minor.patch）。

**2. 单用户限制**
OpenClaw 设计为单用户。如果未来需要多人协作（团队共享日历），需要在插件层自行实现用户管理，Gateway 层不提供支持。

**3. 调试复杂度**
出问题时需要理解 OpenClaw 内部机制才能排查。Gateway 是 100+ 文件的系统。

**4. Web UI 完全自建**
`registerHttpRoute()` 只提供挂载点。UI 框架、日历组件、知识库编辑器都需要自行选型开发。OpenClaw 不提供 UI 组件库。

**5. 插件 HTTP 路由限制**
`registerHttpRoute()` 是原生 Node.js `req/res`，没有 Express/Hono 等框架便利。复杂路由需要在 handler 内部自行分发，或通过 `registerService()` 启动独立的 Express 服务。

### 10.10 结论与建议

**这条路可行，且是合理的架构选择，** 适用条件：

- 接受对 OpenClaw 的版本依赖
- 系统为单用户或少量用户场景
- 愿意投入时间学习插件 API（文档在 `docs/tools/plugin.md`，约 665 行）

**对比完全自建的优势：**
- 省去 Agent 运行时、Session 管理、Cron、WebSocket 协议等基础设施开发
- 多通道消息支持作为赠品（通过 Telegram/WhatsApp 操作日历）
- 可以专注在日历和知识库的业务逻辑上

**对比直接用第三方服务（场景 A）的区别：**
- 场景 A 更简单（MCP Server 接入 Google Calendar + Notion），但数据在第三方
- 插件方案数据完全自控，UI 完全可定制，但开发量更大

**推荐的开发参考：**
- 插件系统文档：`docs/tools/plugin.md`
- 插件类型定义：`src/plugins/types.ts`
- 参考插件实现：`extensions/voice-call/`（Service 模式）、`extensions/slack/`（Channel + Tools 模式）
- 工具实现参考：`src/agents/tools/web-search.ts`（复杂工具）、`src/agents/tools/cron-tool.ts`（CRUD 工具）
