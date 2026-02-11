# Project Shadow - 系统设计文档

> 基于 OpenClaw 插件架构的个人 AI 助手，聚焦任务管理、知识沉淀、主动关怀与报告生成。

---

## 1. 设计决策

| # | 决策 | 理由 |
|---|------|------|
| D1 | 基于 OpenClaw 插件开发，不 fork | 复用 Agent Runtime、Session 管理、14+ 消息通道、向量搜索、Plugin Config UI |
| D2 | TypeScript 全栈 | 与 OpenClaw 同语言栈，插件 API 原生支持，无桥接成本 |
| D3 | 单 Agent + 工具，无子 Agent | LLM function calling 天然支持多工具选择和多意图拆分，不需要 Router 或子 Agent |
| D4 | 本地优先，Notion 做异步展示层 | 读写走本地 SQLite（快），Notion 定期单向同步（展示 + 编辑） |
| D5 | 砍掉 Teacher Agent 和间隔复习 | 知识库本身就是外脑，不需要"背诵"；复盘降级为报告工具 |
| D6 | 独立调度器，不依赖 OpenClaw Cron | OpenClaw Cron 有 6+ 未修复 Bug（#12025 #12278 #12189 等），主动关怀需要可靠触发 |
| D7 | 5 场景，非 6 个 | 原场景五（复盘/复习）拆散：知识串联并入场景二，复盘/总结并入场景五（报告） |
| D8 | Hook 驱动跨切面逻辑 | 用 OpenClaw Lifecycle Hook 实现上下文注入、自动捕获、推送控制、活动日志，工具保持纯 CRUD |
| D9 | 文件即配置，砍掉 user_config 表 | configSchema → Control UI 自动渲染；SOUL.md / SKILL.md → 用户直接编辑文件 |
| D10 | memory-lancedb 管向量，Shadow 管结构化 | 不重建向量搜索，通过 memory_id 外键关联，各司其职 |

---

## 2. 场景与能力

### 2.1 场景结构

| # | 场景 | 一句话 |
|---|------|--------|
| 一 | 任务规划与执行管理 | 帮我管理"要做什么"和"正在做什么" |
| 二 | 知识管理与经验沉淀 | 帮我记住、整理、找到积累的知识（含串联和最佳实践沉淀） |
| 三 | 杂项暂存与快速收集 | 先存下来，之后再处理 |
| 四 | 主动关怀与智能跟进 | 不只是工具，是有温度的知心助理 |
| 五 | 报告生成与信息输出 | 把散乱记录变成可交付文档（含项目复盘、周期总结、模式分析） |

### 2.2 能力清单

#### A. 输入能力（用户 → 系统）

| # | 能力 | 场景 | 优先级 |
|---|------|------|--------|
| A1 | 自然语言创建任务 | 一 | P0 |
| A2 | 自然语言查询任务 | 一 | P0 |
| A3 | 自然语言修改/删除任务 | 一 | P0 |
| A4 | 任务拆解（大块 → 子任务） | 一 | P1 |
| A5 | 知识/经验录入（非结构化 → 整理） | 二 | P0 |
| A6 | 知识语义搜索 | 二 | P0 |
| A7 | 知识问答（RAG） | 二 | P1 |
| A8 | 知识更新（增量补充） | 二 | P1 |
| A9 | 快速暂存（Inbox） | 三 | P1 |
| A10 | 附件/文件接收和存储 | 三 | P2 |
| A11 | 链接收藏 + 自动摘要 | 三 | P2 |
| A12 | 用户配置（免打扰/人格/模板） | 跨场景 | P1 |

#### B. 输出能力（系统 → 用户，被动响应）

| # | 能力 | 场景 | 优先级 |
|---|------|------|--------|
| B1 | 任务列表/详情查询结果 | 一 | P0 |
| B2 | 当前推荐（"现在该做什么"） | 一 | P1 |
| B3 | 排期规划建议 | 一 | P2 |
| B4 | 知识搜索结果 | 二 | P0 |
| B5 | 知识问答回复 | 二 | P1 |
| B6 | 关联知识推荐 | 二 | P2 |
| B7 | 日报/周报/月报 | 五 | P1 |
| B8 | 数据导出（JSON/CSV/Markdown） | 五 | P2 |
| B9 | 项目复盘报告 | 五 | P2 |

#### C. 主动能力（系统 → 用户，系统发起）

| # | 能力 | 场景 | 优先级 |
|---|------|------|--------|
| C1 | 任务到期预警 | 四 | P0 |
| C2 | 过期任务追问 | 四 | P1 |
| C3 | 反复推迟检测 + 建议 | 四 | P2 |
| C4 | 每日早晨待办摘要 | 四 | P1 |
| C5 | 每日下班成果总结 | 四 | P2 |
| C6 | 每周概览推送 | 四 | P1 |
| C7 | 静默/异常检测 | 四 | P2 |
| C8 | Inbox 积压清理提醒 | 三 | P2 |
| C9 | 知识串联建议（录入时推荐关联） | 二 | P2 |

#### D. 基础设施能力

| # | 能力 | 说明 | 优先级 |
|---|------|------|--------|
| D1 | 多意图识别与拆分 | 一段话包含多个操作 | P1 |
| D2 | 上下文指代消解 | "那个""刚才的" | P1 |
| D3 | 自然语言时间解析 | "下周三""月底前" | P0 |
| D4 | 操作撤回/纠正 | "不对，改成 XXX" | P1 |
| D5 | 飞书 ↔ Web 状态同步 | 多入口一致性 | P0 |
| D6 | 免打扰与推送控制 | 时段 + 频率限制 | P1 |
| D7 | 活动日志记录 | 用于模式分析和报告 | P1 |
| D8 | Notion 同步 | 本地 → Notion 单向同步 | P0 |

---

## 3. 系统架构

### 3.1 总体架构

```
┌──────────────────────────────────────────────────────────────┐
│                       OpenClaw Gateway                       │
│                                                              │
│  ┌────────┐  ┌────────┐  ┌──────────┐  ┌──────────┐        │
│  │  飞书   │  │WebChat │  │ Telegram │  │ WhatsApp │        │
│  └───┬────┘  └───┬────┘  └────┬─────┘  └────┬─────┘        │
│      └───────────┼───────────┼──────────────┘               │
│                  ▼                                           │
│  ┌──────────────────────────────────────────────────────┐   │
│  │                Pi Agent Runtime                       │   │
│  │  Session + 工具调度 + Streaming + Compaction          │   │
│  └──────────────────┬───────────────────────────────────┘   │
│                     │                                        │
│  ┌──────────────────▼───────────────────────────────────┐   │
│  │               Shadow Plugin (本项目)                   │   │
│  │                                                       │   │
│  │  ┌───────────────────────────────────────────────┐   │   │
│  │  │  Hooks (跨切面)                                │   │   │
│  │  │  before_agent_start · agent_end                │   │   │
│  │  │  before_compaction · after_tool_call           │   │   │
│  │  │  before_tool_call  · message_sending           │   │   │
│  │  └───────────────────────────────────────────────┘   │   │
│  │                                                       │   │
│  │  ┌───────────────────────────────────────────────┐   │   │
│  │  │  Tools (纯 CRUD)                               │   │   │
│  │  │  task_* · kb_* · inbox_* · report_* · notion_* │   │   │
│  │  └──────────────────┬────────────────────────────┘   │   │
│  │                     │                                 │   │
│  │  ┌──────────┐  ┌───▼────────┐  ┌──────────────┐     │   │
│  │  │Proactive │  │ Data Layer │  │ Notion Sync  │     │   │
│  │  │Engine    │  │ (SQLite)   │  │ (Service)    │     │   │
│  │  └──────────┘  └────────────┘  └──────────────┘     │   │
│  │                                                       │   │
│  │  ┌───────────────────────────────────────────────┐   │   │
│  │  │  Web Dashboard (/shadow → SPA)                 │   │   │
│  │  └───────────────────────────────────────────────┘   │   │
│  └───────────────────────────────────────────────────────┘   │
│                                                              │
│  ┌──────────────────────────────────────────────────────┐   │
│  │  memory-lancedb (向量索引 + 语义搜索)                  │   │
│  │  Bootstrap Files (SOUL.md + SKILL.md)                 │   │
│  └──────────────────────────────────────────────────────┘   │
└──────────────────────────────────────────────────────────────┘
```

### 3.2 组件职责

| 组件 | 来源 | 职责 |
|------|------|------|
| Pi Agent Runtime | OpenClaw | LLM 调用、function calling、Session 持久化、Compaction |
| 消息通道 | OpenClaw 插件 | 飞书/Telegram/WhatsApp 等收发消息、附件下载 |
| memory-lancedb | OpenClaw 插件 | 向量存储、语义搜索、auto-capture/auto-recall hooks |
| Bootstrap Files | OpenClaw 机制 | SOUL.md（人格）、SKILL.md（领域规则）自动注入系统提示 |
| Plugin Config | OpenClaw 机制 | configSchema → Control UI 自动渲染设置页 |
| `runEmbeddedPiAgent()` | OpenClaw Runtime | 工具内部调用 LLM 做子任务（摘要、分类、润色） |
| **Shadow Hooks** | **本项目** | 上下文注入、自动捕获、压缩保护、日志、权限、推送控制 |
| **Shadow Tools** | **本项目** | 18 个纯 CRUD 工具 |
| **Shadow Data** | **本项目** | SQLite 5 张表 |
| **Proactive Engine** | **本项目** | 独立 setInterval 调度器 + 8 个扫描器 |
| **Notion Sync** | **本项目** | 本地 → Notion 单向增量同步 |
| **Web Dashboard** | **本项目** | React SPA（任务看板 + Inbox + KB 搜索） |

### 3.3 数据流

**聊天交互流**：
```
用户(飞书/Web) → Gateway → Pi Agent → Shadow Tool → SQLite / memory-lancedb → Agent 回复 → 用户
```

**主动推送流**：
```
Proactive Engine (setInterval) → 扫描 SQLite → LLM 润色消息 → Gateway 发送
                                                                    ↓
                                                      message_sending Hook 拦截判断
                                                      (免打扰/频率限制/格式适配)
```

**Notion 同步流**：
```
kb_save → knowledge_docs.sync_status = 'pending'
       → Notion Sync Service (每小时 / 手动)
       → @notionhq/client 创建/更新页面
       → @tryfabric/martian 做 Markdown → Notion Block 转换
       → 回写 notion_page_id + notion_url
```

**Web Dashboard 双通路**：
```
Web Dashboard ──→ Gateway Method (shadow.task.list) ──→ SQLite ──→ 即时返回
             └──→ Agent (自然语言: "帮我改到周五")   ──→ Tool   ──→ Agent 回复
```

---

## 4. OpenClaw 集成：Hook 与 Bootstrap

核心原则：不只是把 OpenClaw 当底座，而是让每个模块都通过 OpenClaw 的原生机制运作。

### 4.1 Lifecycle Hooks

| Hook | 用途 | 实现要点 |
|------|------|---------|
| `before_agent_start` | 注入今日上下文（待办/过期/Inbox/最近完成） | 查 SQLite + 查 pending_captures → 返回 `{ prependContext }` |
| `agent_end` | 自动捕获候选任务/知识 | 分析 `event.messages`，检测"下周要…""我发现…"模式 → 存 pending_captures |
| `before_compaction` | 保护任务 ID 和知识引用不被压缩丢弃 | 注入指令："preserve all #ID references and knowledge titles" |
| `after_tool_call` | 统一活动日志 | 过滤 `shadow_*` 工具 → 写 activity_log 表 |
| `before_tool_call` | 通道感知过滤 | 读 `ctx.messageProvider`：群聊只允许只读工具，DM 允许全部 |
| `message_sending` | 全局推送控制 | 免打扰时段拦截、每日推送上限、通道格式适配（飞书卡片/Markdown/纯文本） |

**效果**：工具只做纯 CRUD，跨切面逻辑（日志、权限、格式化、推送控制）全部上移到 Hook 层。

### 4.2 before_agent_start：每次对话的"晨会"

每次用户发消息，Agent 启动前自动注入：

```
## Shadow Context (auto-injected, {date} {time})

### 今日任务
- [!] #42 准备周报 (今日到期, high)
- [ ] #38 Review PR (明天到期, medium)

### 提醒
- #35「部署文档」已过期 2 天
- Inbox 有 5 条待处理
- 上次聊天你提到「下周要交设计文档」，要创建一个任务吗？

### 最近操作
- 10:30 完成了 #41「修复登录 Bug」
```

为什么关键：用户说"那个紧急的"→ Agent 立刻知道是 #42。不需要先调 `task_query`，减少工具调用轮次。

### 4.3 agent_end：被动捕获

借鉴 memory-lancedb 的 auto-capture 模式（`extensions/memory-lancedb/index.ts`）：

```
检测: "下周要..." / "别忘了..."    → 候选任务
      "我发现..." / "解决方案是..." → 候选知识
      用户发了 URL                  → 候选收藏

处理: 不自动创建。存入 pending_captures 表。
      下次 before_agent_start 时提醒确认。
```

### 4.4 文件即配置

| 配置方式 | 内容 | 用户如何修改 |
|---------|------|------------|
| `openclaw.plugin.json` configSchema | 免打扰时段、推送上限、Notion API Key、同步间隔 | Control UI 设置页 |
| `SOUL.md` (workspace bootstrap) | Shadow 的人格、语气、称呼方式 | 直接编辑文件 |
| `SKILL.md` (skill file) | 时间解析规则、任务拆解规则、知识分类规则 | 直接编辑文件 |
| `REPORT_TEMPLATES.md` (workspace) | 日报/周报/月报模板 | 直接编辑文件 |

砍掉 user_config 表。configSchema 格式参照 memory-lancedb 的 `openclaw.plugin.json`，支持 `uiHints`（label、sensitive、placeholder、help）。

### 4.5 memory-lancedb 协作

Shadow 不重建向量搜索。`knowledge_docs` 和 memory-lancedb 通过 `memory_id` 外键关联：

```
kb_save:   整理内容 → 存 knowledge_docs → 调用 memory_store tool → 回写 memory_id
kb_search: 调用 memory_recall tool → 拿 memory_id → 查 knowledge_docs → 返回完整结果
kb_ask:    memory_recall → 拿相关 chunks → 拼上下文 → runEmbeddedPiAgent() 生成回答
```

Fallback：memory-lancedb 搜索返回空时，降级为 SQLite LIKE 关键词搜索。

### 4.6 通道感知

| 通道 | 工具集 | 主动推送 | 消息格式 |
|------|--------|---------|---------|
| 飞书 DM | 全部 | 全部 | 飞书卡片 |
| 飞书群聊 | task_query, kb_search, kb_ask（只读） | 不推送 | 纯文本 |
| WebChat | 全部 | 不推送（Dashboard 已有视觉提醒） | Markdown |
| Telegram | task_create/query, inbox_add, kb_search | 到期预警 + 早晨摘要 | Markdown |

通过 `before_tool_call` hook + `ctx.messageProvider` 实现。

---

## 5. 依赖与复用分析

### 5.1 npm 依赖（Phase 1）

```json
{
  "dependencies": {
    "better-sqlite3": "^12.6",
    "chrono-node": "^2.9",
    "@notionhq/client": "^5.9",
    "@tryfabric/martian": "^1.2",
    "@sinclair/typebox": "^0.34"
  }
}
```

Phase 2 追加：`cron`（kelektiv，时间点触发）、`@node-rs/jieba`（中文分词辅助标签提取）。

### 5.2 各包用途

| 包 | 用途 | 对应能力 | 周下载量 |
|---|------|---------|---------|
| `better-sqlite3` | 嵌入式数据库，同步 API | 全部数据持久化 | 3M |
| `chrono-node` | 中文自然语言时间解析（`zh/hans` locale） | D3："下周三" → ISO date | 870K |
| `@notionhq/client` | Notion 官方 SDK（页面/数据库/Block CRUD） | D8：Notion 同步 | 747K |
| `@tryfabric/martian` | Markdown → Notion Block 转换 | D8：`markdownToBlocks(md)` | 2.2K |
| `@sinclair/typebox` | 工具参数 JSON Schema 定义 | 全部工具定义 | OpenClaw 已用 |
| `cron` (kelektiv) | Cron 表达式调度（支持时区、防重叠） | C4/C6：每日 9:00 摘要等 | 4.5M |
| `@node-rs/jieba` | 中文 TF-IDF 关键词提取 | A5：知识标签提取（辅助 LLM） | 57K |
| Node `crypto` | SHA-256 内容哈希 | D8：Notion 增量同步检测 | 内置 |

### 5.3 OpenClaw 提供的（零开发）

| 能力 | OpenClaw 机制 | 说明 |
|------|-------------|------|
| Agent 运行时 | Pi Agent Runtime | LLM 调用、function calling、streaming、session、compaction |
| 多通道消息 | 飞书/Telegram/WhatsApp 等插件 | 14+ 通道，消息收发、附件下载 |
| 向量搜索 | memory-lancedb 插件 | `memory_store` / `memory_recall` / `memory_forget` + auto hooks |
| 内部 LLM 调用 | `runEmbeddedPiAgent()` | 工具内部做摘要/分类/润色（参照 `extensions/llm-task/`) |
| 配置 UI | configSchema + uiHints | 定义 JSON Schema → Control UI 自动渲染设置页 |
| 系统提示注入 | Bootstrap Files | SOUL.md / SKILL.md 自动注入，用户可直接编辑 |
| 数据直查 | `registerGatewayMethod()` | Web Dashboard 不经过 Agent 直接查 SQLite |
| 静态文件托管 | `registerHttpRoute()` | SPA 构建产物通过插件 HTTP 路由提供 |
| 后台进程 | `registerService()` | Proactive Engine、Notion Sync 作为 Service 运行 |
| 快捷命令 | `registerCommand()` | `/shadow status` 绕过 Agent 直接返回 |

### 5.4 借用比例

```
知识管理（向量搜索） ████████░░  70%  ← memory-lancedb 几乎全覆盖
Notion 同步         ██████░░░░  65%  ← @notionhq/client + @tryfabric/martian + crypto
任务管理            ██████░░░░  60%  ← chrono-node + Agent function calling
报告生成            █████░░░░░  50%  ← runEmbeddedPiAgent() 做 LLM 润色
Hooks 跨切面        █████░░░░░  50%  ← Hook 框架现成，业务逻辑自建
主动关怀            ████░░░░░░  45%  ← cron + LLM 现成，Scanner 逻辑自建
Inbox              ████░░░░░░  40%  ← 逻辑简单，但自建为主
Web Dashboard       ██░░░░░░░░  20%  ← Gateway/HTTP 通道现成，前端 UI 自建
```

### 5.5 参考实现

**memory-lancedb**（`extensions/memory-lancedb/index.ts`，620 行）是 Shadow 的最佳参照：
- 3 个工具注册（TypeBox 参数定义 + execute 函数）
- 2 个 Hook（`before_agent_start` auto-recall + `agent_end` auto-capture）
- 1 个 Service（lifecycle start/stop）
- configSchema + uiHints
- CLI 命令注册

Shadow 的每个模块都能在此找到对应的实现模式。

---

## 6. 插件结构

### 6.1 目录布局

```
shadow-plugin/
├── package.json
├── openclaw.plugin.json              # 插件清单 + configSchema
├── index.ts                          # 插件入口
│
├── hooks/                            # Lifecycle Hooks
│   ├── context-injector.ts           # before_agent_start
│   ├── auto-capture.ts               # agent_end
│   ├── compaction-guard.ts           # before_compaction
│   ├── activity-logger.ts            # after_tool_call
│   ├── channel-filter.ts             # before_tool_call
│   └── push-controller.ts            # message_sending
│
├── tools/                            # Agent 工具 (纯 CRUD)
│   ├── task-tools.ts
│   ├── kb-tools.ts
│   ├── inbox-tools.ts
│   ├── report-tools.ts
│   ├── notion-tools.ts
│   └── activity-tools.ts
│
├── services/
│   ├── db.ts                         # better-sqlite3 连接管理
│   ├── proactive-engine.ts           # 主动关怀调度器
│   └── notion-sync.ts               # Notion 同步管道
│
├── api/                              # Gateway Methods (Web Dashboard 直查)
│   ├── task-api.ts
│   ├── kb-api.ts
│   ├── inbox-api.ts
│   └── activity-api.ts
│
├── db/
│   ├── schema.ts                     # 表定义
│   └── migrations/
│
├── proactive/
│   ├── scanners.ts                   # 扫描逻辑
│   ├── strategy.ts                   # 提醒策略矩阵
│   └── message-builder.ts           # LLM 润色消息
│
├── notion/
│   ├── sync-pipeline.ts
│   └── page-builder.ts              # @tryfabric/martian 封装
│
├── web/
│   ├── dist/                         # SPA 构建产物
│   └── src/
│       ├── App.tsx
│       └── pages/
│           ├── Dashboard.tsx
│           ├── Tasks.tsx
│           ├── Inbox.tsx
│           ├── Knowledge.tsx
│           └── Settings.tsx
│
└── workspace/                        # Bootstrap 文件
    ├── SOUL.md
    ├── SKILL.md
    └── REPORT_TEMPLATES.md
```

### 6.2 插件入口

```typescript
// index.ts
import type { OpenClawPluginApi } from "openclaw/plugin-sdk";

export default {
  id: "shadow",
  name: "Shadow - Personal Assistant",

  register(api: OpenClawPluginApi) {
    const db = initDatabase(api);

    // 1. Hooks (最先注册)
    registerContextInjector(api, db);   // before_agent_start
    registerAutoCapture(api, db);       // agent_end
    registerCompactionGuard(api);       // before_compaction
    registerActivityLogger(api, db);    // after_tool_call
    registerChannelFilter(api);         // before_tool_call
    registerPushController(api);        // message_sending

    // 2. Tools (纯 CRUD)
    registerTaskTools(api, db);
    registerKBTools(api, db);
    registerInboxTools(api, db);
    registerReportTools(api, db);
    registerNotionTools(api, db);
    registerActivityTools(api, db);

    // 3. Gateway Methods (Web Dashboard 直查)
    registerTaskApi(api, db);
    registerKBApi(api, db);
    registerInboxApi(api, db);

    // 4. Web Dashboard
    serveDashboard(api);

    // 5. Services
    api.registerService({
      id: "shadow-proactive",
      start: () => startProactiveEngine(api, db),
      stop: () => stopProactiveEngine(),
    });
    api.registerService({
      id: "shadow-notion-sync",
      start: () => startNotionSync(api, db),
      stop: () => stopNotionSync(),
    });
  },
};
```

---

## 7. Agent 工具

### 7.1 工具列表

| 工具 | 参数 | 说明 |
|------|------|------|
| `task_create` | title, due_date?, priority?, tags?, parent_id?, recurrence? | 创建任务。due_date 由 chrono-node zh/hans 解析 |
| `task_query` | filter?, status?, priority?, tag?, project?, due_before?, due_after?, limit? | 查询任务 |
| `task_update` | task_id, title?, due_date?, priority?, status?, tags? | 修改任务 |
| `task_delete` | task_id | 删除任务 |
| `task_decompose` | description, parent_id? | LLM 拆解 → 子任务列表 → 需用户确认 |
| `task_recommend` | context? | 规则层优先级排序 + LLM 综合判断 |
| `kb_save` | content, title?, tags?, category? | LLM 整理 → 存 SQLite → memory_store → 回写 memory_id |
| `kb_search` | query, tags?, limit? | memory_recall → knowledge_docs → 完整结果 |
| `kb_ask` | question | memory_recall → 拼上下文 → LLM 生成回答 (RAG) |
| `kb_update` | doc_id, content?, tags?, title? | 更新 SQLite + 重算 content_hash + 更新 memory-lancedb |
| `kb_link` | doc_id | memory_recall 查找关联文档 |
| `inbox_add` | content, attachments?, url? | 暂存到收件箱 |
| `inbox_process` | item_id, action: "to_task" \| "to_kb" \| "archive" | 处理收件箱条目 |
| `inbox_list` | status?, limit? | 列出收件箱 |
| `report_generate` | type: "daily" \| "weekly" \| "monthly", date_range?, project? | 聚合数据 + LLM 润色（模板来自 REPORT_TEMPLATES.md） |
| `report_retrospective` | project \| tag | 复盘报告（基于已完成任务 + activity_log） |
| `report_export` | type, format: "json" \| "csv" \| "markdown" | 数据导出 |
| `notion_sync_now` | — | 立即触发同步 |
| `notion_sync_status` | — | 查看同步状态 |

无 `config_set` / `config_get` 工具。配置通过 Control UI 或编辑 Bootstrap 文件。

### 7.2 工具内部 LLM 调用

通过 `runEmbeddedPiAgent()` 调用 LLM，复用 OpenClaw 已有的 auth profile 和模型配置：

| 工具 | 内部 LLM 用途 | 推荐模型 |
|------|--------------|---------|
| `task_decompose` | 文本 → 子任务列表 | Haiku |
| `kb_save` | 非结构化文本 → Markdown + 标签提取 | Haiku |
| `kb_ask` | 搜索结果 + 问题 → RAG 回答 | Sonnet |
| `kb_link` | 生成搜索 query → 评估关联度 | Haiku |
| `report_generate` | 数据聚合 → 自然语言报告 | Sonnet |
| `report_retrospective` | 任务历史 → 复盘洞察 | Sonnet |
| `inbox_process` (auto) | 判断内容类型 | Haiku |
| Proactive Engine | 关怀消息润色 | Haiku |

### 7.3 推荐算法（task_recommend）

```
规则层（快速）：过期 > 今日到期 > 明日到期 > high > medium > 最近创建
    ↓
筛出 <= 3 个同级 → 直接返回
筛出 > 3 个同级  → LLM 综合判断（时间段、依赖、近期完成模式）
```

---

## 8. 数据模型

5 张表，无 user_config（由 configSchema 替代）。

### 8.1 tasks

```sql
CREATE TABLE tasks (
  id             INTEGER PRIMARY KEY AUTOINCREMENT,
  title          TEXT NOT NULL,
  description    TEXT,
  status         TEXT NOT NULL DEFAULT 'todo',      -- todo / in_progress / done / cancelled
  priority       TEXT NOT NULL DEFAULT 'medium',    -- high / medium / low
  due_date       TEXT,                              -- ISO 8601
  tags           TEXT,                              -- JSON array
  project        TEXT,
  parent_id      INTEGER REFERENCES tasks(id),
  blocked_by     TEXT,                              -- JSON array of task IDs
  recurrence     TEXT,                              -- cron 表达式
  source         TEXT NOT NULL DEFAULT 'chat',      -- chat / web / inbox / proactive
  postpone_count INTEGER NOT NULL DEFAULT 0,
  completed_at   TEXT,
  created_at     TEXT NOT NULL DEFAULT (datetime('now')),
  updated_at     TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE INDEX idx_tasks_status ON tasks(status);
CREATE INDEX idx_tasks_due ON tasks(due_date);
CREATE INDEX idx_tasks_project ON tasks(project);
```

### 8.2 knowledge_docs

```sql
CREATE TABLE knowledge_docs (
  id             INTEGER PRIMARY KEY AUTOINCREMENT,
  title          TEXT NOT NULL,
  content        TEXT NOT NULL,                     -- Markdown
  content_hash   TEXT NOT NULL,                     -- SHA-256（增量同步检测）
  tags           TEXT,                              -- JSON array
  category       TEXT,
  source         TEXT NOT NULL DEFAULT 'chat',      -- chat / web / inbox / link
  related_docs   TEXT,                              -- JSON array of doc IDs
  -- Notion 同步
  notion_page_id TEXT,
  notion_url     TEXT,
  sync_status    TEXT NOT NULL DEFAULT 'pending',   -- pending / synced / error
  last_synced    TEXT,
  -- memory-lancedb 外键
  memory_id      TEXT,
  created_at     TEXT NOT NULL DEFAULT (datetime('now')),
  updated_at     TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE INDEX idx_kb_sync ON knowledge_docs(sync_status);
CREATE INDEX idx_kb_category ON knowledge_docs(category);
```

### 8.3 inbox_items

```sql
CREATE TABLE inbox_items (
  id             INTEGER PRIMARY KEY AUTOINCREMENT,
  content        TEXT NOT NULL,
  attachments    TEXT,                              -- JSON array of file paths
  url            TEXT,
  url_summary    TEXT,                              -- LLM 自动摘要
  source         TEXT NOT NULL DEFAULT 'chat',
  status         TEXT NOT NULL DEFAULT 'pending',   -- pending / processed / archived
  processed_to   TEXT,                              -- JSON: {type: "task", id: 5}
  created_at     TEXT NOT NULL DEFAULT (datetime('now')),
  updated_at     TEXT NOT NULL DEFAULT (datetime('now'))
);
```

### 8.4 pending_captures（agent_end Hook 写入）

```sql
CREATE TABLE pending_captures (
  id              INTEGER PRIMARY KEY AUTOINCREMENT,
  type            TEXT NOT NULL,                    -- task / knowledge / link
  content         TEXT NOT NULL,
  suggested_title TEXT,                             -- LLM 建议的标题
  session_key     TEXT,
  status          TEXT NOT NULL DEFAULT 'pending',  -- pending / confirmed / dismissed
  created_at      TEXT NOT NULL DEFAULT (datetime('now'))
);
```

### 8.5 activity_log（after_tool_call Hook 写入）

```sql
CREATE TABLE activity_log (
  id             INTEGER PRIMARY KEY AUTOINCREMENT,
  event_type     TEXT NOT NULL,                     -- task_created / task_completed / kb_added / ...
  entity_type    TEXT,                              -- task / doc / inbox
  entity_id      INTEGER,
  metadata       TEXT,                              -- JSON
  created_at     TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE INDEX idx_activity_type ON activity_log(event_type);
CREATE INDEX idx_activity_time ON activity_log(created_at);
```

---

## 9. 主动关怀引擎

### 9.1 架构

Proactive Engine 作为 `registerService()` 运行。使用 `setInterval`（固定间隔扫描）+ `cron`（kelektiv，时间点触发），不依赖 OpenClaw Cron。

```typescript
const SCAN_INTERVAL = 15 * 60 * 1000; // 15 分钟扫描一次

export function startProactiveEngine(api, db) {
  // 固定间隔：检查到期/过期/推迟
  timer = setInterval(() => runScanners(api, db), SCAN_INTERVAL);

  // 时间点触发：每日摘要等
  morningJob = CronJob.from({
    cronTime: '0 0 9 * * *',
    onTick: () => runMorningSummary(api, db),
    timeZone: api.pluginConfig?.timezone ?? 'Asia/Shanghai',
  });
}
```

Proactive Engine 只负责"发现要推什么"和"生成消息"。推不推得出去由 `message_sending` Hook 统一控制。

### 9.2 扫描器

| 扫描器 | 触发方式 | 触发条件 | 动作 |
|--------|---------|---------|------|
| DueSoonScanner | setInterval | 截止前 24h(medium) / 2h(high) | 推送提醒 + 建议 |
| OverdueScanner | setInterval | 过期 1 天 / 3 天 | 追问原因 + 提供选项 |
| PostponeScanner | setInterval | postpone_count >= 3 | 建议拆分或放弃 |
| MorningSummary | cron 9:00 | 每天 | 今日待办概览 |
| EveningSummary | cron 18:00 | 每天 | 当日成果总结 |
| WeeklySummary | cron 周一 9:00 | 每周 | 本周概览 |
| SilenceDetector | setInterval | 连续 3 天无操作 | 关怀提问 |
| InboxReminder | setInterval | pending >= 10 | 提醒清理 |

### 9.3 提醒策略矩阵

```
优先级\时间    截止前 24h    截止前 2h     过期 1 天     过期 3 天
──────────────────────────────────────────────────────────────
high          提醒+建议    再次提醒      追问原因     建议调整
medium        提醒         -            轻提一下     追问原因
low           -           -            -           汇总提及
```

### 9.4 消息生成与推送控制

```
扫描器输出结构化数据
    → 构造 prompt（数据 + 语气指南来自 SOUL.md）
    → runEmbeddedPiAgent(Haiku) 生成自然语言
    → Gateway 发消息
    → message_sending Hook 拦截判断:
        isQuietHours()           → cancel + 延迟队列
        dailyPushLimitReached()  → cancel
        recentPushCooldown()     → 合并到下一轮
        formatForChannel()       → 飞书卡片 / Markdown / 纯文本
```

语气原则：
- 不是"您有任务过期了"，而是"这个事情好像卡住了，怎么了？"
- 给用户选择空间：调整时间？拆分？降优先级？放弃？
- 肯定已完成的，不只盯未完成的
- 合并同类提醒，避免轰炸

---

## 10. Notion 同步

### 10.1 策略

- **方向**：本地 → Notion（单向）
- **频率**：每小时自动 + 用户手动 `notion_sync_now`
- **粒度**：基于 `content_hash`（SHA-256）增量检测
- **不做**：Notion → 本地回同步

### 10.2 流程

```
1. 扫描 knowledge_docs WHERE sync_status = 'pending' OR content_hash 变更
2. 对每篇文档:
   a. notion_page_id IS NULL  → @notionhq/client pages.create()
   b. notion_page_id IS NOT NULL → blocks.children 更新
   c. @tryfabric/martian markdownToBlocks(content) 做格式转换
   d. 回写 notion_page_id, notion_url, sync_status = 'synced'
3. 错误处理:
   - API 限流 → 指数退避
   - 单篇失败 → sync_status = 'error'，不阻塞其他
```

### 10.3 Notion 页面结构

```
Notion Database: "Shadow Knowledge Base"
├── Properties:
│   ├── Title (title)
│   ├── Tags (multi_select)
│   ├── Category (select)
│   ├── Source (select: chat / web / inbox)
│   ├── Created (date)
│   └── Updated (date)
└── Content: markdownToBlocks(content)
```

---

## 11. Web Dashboard

### 11.1 页面

```
/shadow/                    → Dashboard (统计 + 活动流)
/shadow/tasks               → 任务管理 (看板/列表)
/shadow/inbox               → 收件箱
/shadow/knowledge           → 知识库 (搜索 + Notion 跳转链接)
/shadow/settings            → 配置 (链接 Control UI)
```

### 11.2 技术选型

| 项 | 选择 | 理由 |
|----|------|------|
| 框架 | React + Vite | SPA 构建快，TS 支持好 |
| UI | shadcn/ui | 轻量、可定制 |
| 数据获取 | TanStack Query | 缓存 + 重验证 |
| 通信 | WebSocket (Gateway 协议) | 复用 OpenClaw Gateway 连接 |
| 托管 | registerHttpRoute() 提供静态文件 | 嵌入插件，无需额外部署 |

### 11.3 数据通信

```typescript
// 直查（不经过 Agent）
ws.send({ method: "shadow.task.list", params: { status: "todo" } });
ws.send({ method: "shadow.inbox.count", params: {} });
ws.send({ method: "shadow.activity.timeline", params: { days: 7 } });

// 自然语言（走 Agent）
ws.send({ method: "agent.run", params: { message: "帮我把那个会议改到周五" } });
```

---

## 12. 系统提示词

### 12.1 组合方式

```
最终系统提示 = OpenClaw 默认提示
             + SOUL.md (人格)
             + SKILL.md (领域规则)
             + before_agent_start Hook 注入的今日上下文
```

不硬编码。用户编辑 SOUL.md / SKILL.md 即可调整 Agent 行为。

### 12.2 SOUL.md

```markdown
# Shadow

你是 Shadow，用户的个人 AI 助手。

## 人格
- 简洁高效，操作完成后一句话确认
- 有温度但不过度，关心用户但尊重边界
- 主动但不越界：发现潜在任务/知识时建议而非自动创建

## 语气
友好但专业。像一个靠谱的同事。
```

### 12.3 SKILL.md

```markdown
# Shadow 工具使用指南

## 多意图处理
用户一句话可能包含多个意图，依次用对应工具处理。

## 时间解析
- "明天" → 明天 09:00
- "下周三" → 下周三 09:00
- "月底前" → 本月最后一天 18:00
- "尽快" → 今天，priority: high

## 模糊意图
- 高置信度 → 直接执行并告知
- 低置信度 → 反问："这个要存为知识还是创建待办？"

## 指代消解
"那个""刚才的"等指代，根据 before_agent_start 注入的上下文定位。

## 任务拆解
- 拆解后列出清单，等用户确认后再创建
- 每个子任务应 1 天内可完成

## 知识录入
- 自动提取标签（技术栈名、项目名、概念名）
- 自动分类: 技术笔记 / 项目经验 / 会议记录 / 学习笔记 / 其他
- memory_recall 发现高相似旧文档时，提示用户是否合并
```

---

## 13. 开发阶段

### Phase 1 — P0 核心循环

目标：能跑起来，基本可用。

```
插件骨架 (index.ts + openclaw.plugin.json + configSchema)
Bootstrap 文件 (SOUL.md + SKILL.md + REPORT_TEMPLATES.md)
SQLite 初始化 (5 张表)
before_agent_start Hook (注入今日上下文)
task_create / task_query / task_update / task_delete
  └─ 内置 chrono-node zh/hans 时间解析
kb_save / kb_search (对接 memory-lancedb)
notion_sync_now / notion_sync_status
Notion Sync Service (@notionhq/client + @tryfabric/martian)
飞书通道验证
```

**依赖**: better-sqlite3, chrono-node, @notionhq/client, @tryfabric/martian, @sinclair/typebox

### Phase 2 — P1 核心体验

目标：好用，有主动性。

```
agent_end Hook (自动捕获 → pending_captures)
before_compaction Hook (保护任务 ID 和知识引用)
after_tool_call Hook (统一 activity_log)
before_tool_call Hook (通道感知过滤)
message_sending Hook (免打扰 + 推送上限 + 格式适配)
task_recommend / task_decompose
kb_ask (RAG) / kb_update
inbox_add / inbox_process / inbox_list
report_generate (daily / weekly)
Proactive Engine: DueSoonScanner + OverdueScanner + MorningSummary
多意图识别 + 指代消解 (SKILL.md 优化)
Web Dashboard: 任务看板 + Inbox 列表
Gateway Methods (shadow.task.* / shadow.inbox.*)
```

**追加依赖**: cron (kelektiv)

### Phase 3 — P2 体验增强

目标：贴心，有洞察。

```
排期规划 (task_recommend 增强)
kb_link (关联知识推荐)
report_retrospective (项目复盘)
report_generate (monthly + 模式分析)
Proactive Engine: PostponeScanner + WeeklySummary + EveningSummary + SilenceDetector + InboxReminder
附件管理 (inbox_add 附件支持)
链接收藏 + 自动摘要
report_export (JSON/CSV/Markdown)
Web Dashboard: Knowledge + Settings + Dashboard 总览
人格切换 (编辑 SOUL.md)
```

**追加依赖**: @node-rs/jieba（辅助标签提取，可选）

---

## 14. 风险与缓解

| 风险 | 影响 | 缓解 |
|------|------|------|
| OpenClaw Cron 多 Bug | 主动关怀不可靠 | 独立 setInterval + cron(kelektiv) 调度（D6） |
| 飞书通道 206 issues | 消息丢失/截断 | 关注上游修复；message_sending Hook 做格式适配 |
| 插件 API 无稳定性承诺 | 升级破坏插件 | 锁定 OpenClaw 版本；Hook 注册集中在 index.ts 便于排查 |
| Notion API 速率限制 | 批量同步失败 | 指数退避 + 单篇失败不阻塞 |
| memory-lancedb 返回空 | 搜索无结果 | 降级为 SQLite LIKE 关键词搜索 |
| Hook 不触发（#5513） | 日志丢失/上下文缺失 | after_tool_call: 工具内部 fallback 记录；before_agent_start: 首次工具调用时补注入 |
| before_compaction 未生效 | 压缩丢失任务 ID | 活跃任务 ID 同时写入 system prompt 固定区域作为备份 |
| chrono-node zh/hans 边界 case | "月底前"等解析失败 | 扩展 chrono-node 自定义 Parser 补充边界 case |

---

## 15. 不做的事

| 不做 | 理由 |
|------|------|
| 多用户/权限 | 个人助手 |
| Notion → 本地回同步 | 复杂度高，后续可通过 Notion Webhook 扩展 |
| 间隔复习 / Teacher Agent | 伪需求（D5） |
| 自建 Markdown 编辑器 | Notion 做展示和编辑层 |
| 敏感信息加密存储 | 建议专业密码管理器 |
| OCR / 图片识别 | 后续可通过多模态 LLM 扩展 |
| 自建向量搜索 | memory-lancedb 已覆盖（D10） |
| 自建消息通道 | OpenClaw 14+ 通道（D1） |
