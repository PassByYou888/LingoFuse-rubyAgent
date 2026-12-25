# LingoFuse-rubyAgent — Z-AgentHub 官方 Ruby 客户端

> **Z 系开源项目导航**：本项目属于 Z 系开源生态。项目入口 [github.com/PassByYou888/Z-AgentHub](https://github.com/PassByYou888/Z-AgentHub) · 能力与下载总览 [zpascal.net](https://zpascal.net/) · 桌面工作台 [Z-Studio](https://zpascal.net/zstudio.html) · 开源主页 [GitHub @PassByYou888](https://github.com/PassByYou888) · 问题反馈 [Issues](https://github.com/PassByYou888/LingoFuse-rubyAgent/issues)

> 中文版：[readme_zh.md](readme_zh.md) | English version: [readme.md](readme.md)

**Z-AgentHub 官方 Ruby 客户端。** 通过统一的 LingoFuse JSON 协议接入，不包含自建 LLM 或本地智能体服务。

模型调用、多模态输入、结构化输出、会话、任务编排、MCP 与鉴权全部由 Z-AgentHub 提供；本仓库只提供类型化 Ruby 客户端、可替换的 Transport 边界和互通探针。

---

<!-- z-agenthub-language-fit-start -->

## Ruby：给小团队一个可靠的“第二双手”

小团队能把一个 Rails 产品维护很多年，却永远缺时间处理迁移、失败测试和支持工单。Agent 在这里有价值的前提是：它能看真实代码、跑真实测试，并留下可评审的改动。

### Rails 维护为什么这么累

- 动态类型和 monkey patch 让大范围重构风险很高；代码表面能跑，调用路径可能藏得很深。
- 后台任务一多就撞上性能与并发上限，测试覆盖往往没有团队记忆里那么厚。
- gem 漂移和人员流动，意味着同一个升级或修 bug 每几个月要重新解释一遍。

### 一个失败用例怎样走成受控闭环

```mermaid
flowchart LR
    Ticket["失败用例或工单"] --> Tool["Ruby 工具提供者"]
    Tool --> Hub["Z-AgentHub 规划"]
    Hub --> Inspect["读取代码与日志"]
    Inspect --> Patch["起草迁移或修复"]
    Patch --> Test["运行 Ruby 测试"]
    Test --> Check{"通过？"}
    Check -- "否" --> Hub
    Check -- "是" --> Review["人工评审改动"]
```

### Ruby 客户端与 Hub 能替团队接走什么

- 把选定的 Rails 模型、任务和测试命令包成 LingoFuse 工具，让 Agent 查状态、复现失败，而不是猜。
- 由 Z-AgentHub 规划迁移或修复失败测试，驱动 Ruby 工具循环，返回带执行命令的改动。
- 合并前保留人工评审点，会话里保留完整证据，下一位维护者能直接接手。

### Rails 杂务：人工成本与 Agent 闭环

| Rails 杂务 | 人工成本 | 接入后的 Agent 闭环 |
| --- | --- | --- |
| 数据迁移 | 手写、手跑、手回滚 | 工具跑迁移与测试 |
| 失败测试 | 跨服务翻日志 | 会话保留失败证据 |
| 支持工单 | 翻代码和管理页 | 受限查询后起草修复 |

规划、会话和模型访问归 Z-AgentHub；Ruby 守住应用、测试和数据库规则。本仓库提供类型化客户端、可替换传输和探针。

---

## 架构

```mermaid
flowchart LR
    subgraph CLIENT["Ruby 侧（本仓库）"]
        APP["Ruby 应用"]
        SDK["ZAgentHub::Client<br/>lib/z_agenthub/client.rb"]
        PROBE["互通探针<br/>bin/z_agenthub_probe.rb"]
        BIND["内置 LingoFuse 绑定<br/>lib/lingofuse"]
    end
    subgraph LF["LingoFuse"]
        EP["ipc:z_agenthub"]
        NAME["ZAgentHub"]
    end
    subgraph HUB["Z-AgentHub 服务端"]
        RT["HubRuntime"]
        CAP["模型 / 会话 / 编排 / MCP"]
    end
    APP --> SDK --> BIND --> EP --> NAME --> RT
    PROBE --> SDK
    RT --> CAP
```

| 层级 | 职责 |
| --- | --- |
| Z-AgentHub | 智能体循环、模型、会话、任务、MCP、鉴权 |
| LingoFuse | IPC 传输、JSON Call 与错误信封 |
| 内置绑定 | LingoFuse 原生库的 Ruby 绑定 |
| 本库 | Z-AgentHub 协议客户端与探针 |

---

## 统一协议

- 默认端点：`ipc:z_agenthub`
- 目标应用：`ZAgentHub`
- 传输方式：LingoFuse JSON Call
- 成功信封：`{"ok":true,"status":200,"data":{...}}`
- 错误信封：`{"ok":false,"status":<code>,"error":"...","data":{...}}`
- 鉴权：服务端启用鉴权时在载荷中携带 `token`
- 能力面：22 个 JSON API，覆盖发现、会话、任务与编排

`service_info` 直接返回服务信息，其余业务 API 使用统一信封。

### 客户端 API

```ruby
require 'z_agenthub'

client = ZAgentHub::Client.new(
  ZAgentHub::Options.new(
    endpoint: 'ipc:z_agenthub',
    app_name: 'ZAgentHub',
    timeout_ms: 10_000,
    token: ''
  )
)
client.connect

info = client.service_info
session = client.create_session('ruby-demo', 'default')
reply = client.chat(
  '总结当前任务',
  ZAgentHub::ChatOptions.new(session_id: session.id)
)
puts "#{info['version']} #{reply.answer}"
client.delete_session(session.id)
client.close
```

方法：

- `connect` / `close`：管理 LingoFuse IPC 连接
- `call_raw(api, payload)`：通用原始调用，返回完整 JSON 对象
- `service_info` / `health` / `manifest` / `tools`：能力发现
- `create_session(title, agent)`：创建会话
- `list_sessions(limit)` / `get_session(id)` / `delete_session(id)`：会话管理
- `chat(message, options)`：发送消息，返回任务 ID、任务与答案

22 个 API 都可以通过 `call_raw` 调用；测试或自定义 IPC 层可向 `Client.new(..., transport: ...)` 注入 Transport 对象。

---

## 快速开始

### 1. 启动 Z-AgentHub LingoFuse 服务端

按 [Z-AgentHub 客户端接入指南](https://github.com/PassByYou888/Z-AgentHub/blob/main/docs/CLIENT_INTEGRATION.md) 启动监听 `ipc:z_agenthub` 的服务端。

### 2. 环境要求

- Windows 10/11 x64 上的 Ruby 4.0+ x64-mingw-ucrt（已实测）
- `LingoFuse64.dll`、`z_ipc_64.dll`、`mimalloc64.dll` 位于 `PATH` 中
- 客户端不需要 Ruby gem，只用标准库 `json`、`fiddle`、`optparse`
- 可选：原生回调扩展用于接收远端回调；普通调用方工作流不依赖它

LingoFuse Ruby 绑定已内置在 `lib/lingofuse`，不依赖本机 LingoFuse 源码目录。

### 3. 运行单元测试

```powershell
ruby -Ilib test/protocol_self_test.rb
```

9 项 Minitest 测试覆盖选项归一化、token 注入、错误信封、会话生命周期、chat 归一化与清理，不加载原生库。

### 4. 构建可选原生扩展

```powershell
.\build.ps1
```

脚本会从当前 Ruby 安装根目录定位工具链，编译 `lib/lingofuse_ext.so`。即使不编译，远端调用也能使用；编译后可以接收远端回调，并消除上游绑定在 stderr 上的提示。

### 5. 运行互通探针

```powershell
ruby -Ilib bin/z_agenthub_probe.rb
ruby -Ilib bin/z_agenthub_probe.rb --endpoint ipc:z_agenthub --app ZAgentHub --timeout 10000
```

`--session <id>` 加入已有会话，`--keep-session` 保留新建会话，`--delete-session` 退出前删除会话。环境变量：`Z_AGENTHUB_ENDPOINT`、`Z_AGENTHUB_APP`、`Z_AGENTHUB_TOKEN`、`Z_AGENTHUB_SESSION`。

探针在 stdout 最后一行输出一个 JSON 对象（LingoFuse 原生库可能先打印 `Quiet = True`）。JSON 包含 `service`、`version`、`apis_count`、`health_ok`、`tools_count`、`session_ok`、`list_contains_session`、`roundtrip` 与 `session_deleted`。

---

## 仓库结构

| 路径 | 说明 |
| --- | --- |
| `lib/z_agenthub/` | 协议客户端、类型与传输层 |
| `lib/lingofuse/` | 内置 LingoFuse Ruby 绑定 |
| `bin/z_agenthub_probe.rb` | 统一协议探针 |
| `test/protocol_self_test.rb` | Minitest 自测 |
| `ext/lingofuse_ext/` | 可选原生回调扩展 |
| `build.ps1` | 可选扩展构建脚本 |
| `README.md` | 英文文档 |

---

## 跨语言互通

Pascal、C++、C#、TypeScript、Go、Rust、Java、Python 与 Ruby 客户端共用同一端点、应用名与 JSON 契约：

- [LingoFuse-pasAgent](https://github.com/PassByYou888/LingoFuse-pasAgent)（Pascal v1）
- [LingoFuse-pasAgent-v3](https://github.com/PassByYou888/LingoFuse-pasAgent-v3)（Pascal v3）
- [LingoFuse-cppAgent](https://github.com/PassByYou888/LingoFuse-cppAgent)（C++）
- [LingoFuse-csharpAgent](https://github.com/PassByYou888/LingoFuse-csharpAgent)（C#）
- [LingoFuse-tsAgent](https://github.com/PassByYou888/LingoFuse-tsAgent)（TypeScript）
- [LingoFuse-goAgent](https://github.com/PassByYou888/LingoFuse-goAgent)（Go）
- [LingoFuse-rustAgent](https://github.com/PassByYou888/LingoFuse-rustAgent)（Rust）
- [LingoFuse-javaAgent](https://github.com/PassByYou888/LingoFuse-javaAgent)（Java）
- [LingoFuse-pythonAgent](https://github.com/PassByYou888/LingoFuse-pythonAgent)（Python）
- [LingoFuse-rubyAgent](https://github.com/PassByYou888/LingoFuse-rubyAgent)（Ruby，本仓库）

任一语言客户端创建的会话与任务都保存在同一个 Z-AgentHub 实例中，可被其他语言客户端读取或继续。

---

## 边界

- 本库不包含模型推理、智能体循环、Provider 网关、会话存储、任务编排或 MCP 服务端；这些都归 Z-AgentHub。
- 服务端能力以在线 `manifest` 返回为准。
- 内置 `lingofuse` 库是底层 LingoFuse 绑定；`z_agenthub` 在其上提供 Z-AgentHub 协议客户端。

## 许可证

MIT。见 [LICENSE](LICENSE) 与 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
