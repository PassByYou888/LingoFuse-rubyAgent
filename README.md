# LingoFuse-rubyAgent — Ruby Client for Z-AgentHub

> **Z-series open-source navigation**: this project is part of the Z-series open-source ecosystem. Project entry [github.com/PassByYou888/Z-AgentHub](https://github.com/PassByYou888/Z-AgentHub) · Capability and download overview [zpascal.net](https://zpascal.net/) · Desktop workbench [Z-Studio](https://zpascal.net/zstudio.html) · GitHub [@PassByYou888](https://github.com/PassByYou888) · Feedback [Issues](https://github.com/PassByYou888/LingoFuse-rubyAgent/issues)

> Chinese version: [readme_zh.md](readme_zh.md) | English version: [readme.md](readme.md)

**Official Ruby client for [Z-AgentHub](https://github.com/PassByYou888/Z-AgentHub).** It connects to the unified LingoFuse JSON protocol and contains no self-hosted LLM or agent service.

All agent capabilities — models, multimodal input, structured output, sessions, task orchestration, MCP and authentication — belong to Z-AgentHub. This repository supplies the typed Ruby client, a mockable transport boundary and an interoperability probe.

---

<!-- z-agenthub-language-fit-start -->

## Ruby: a reliable second pair of hands for small Rails teams

A small team can keep a Rails product alive for years, but there is never enough time for migrations, failing specs and support tickets. An Agent is valuable here only if it can look at the real code, run the real tests and leave a reviewable diff.

### What makes Rails maintenance exhausting

- Dynamic typing and monkey patches make broad refactors risky; the codebase may work while hiding surprising call paths.
- Performance and concurrency limits show up under background jobs, and test coverage is often thinner than the team remembers.
- Gem drift and maintainer turnover mean the same upgrade or bug fix is explained again every few months.

### A failing spec handled as a bounded loop

```mermaid
flowchart LR
    Ticket["Failing spec or ticket"] --> Tool["Ruby tool provider"]
    Tool --> Hub["Z-AgentHub plan"]
    Hub --> Inspect["Read code and logs"]
    Inspect --> Patch["Draft migration or fix"]
    Patch --> Test["Run Ruby tests"]
    Test --> Check{"Green?"}
    Check -- "no" --> Hub
    Check -- "yes" --> Review["Human reviews diff"]
```

### What the Ruby client and Hub can take off the team's plate

- Wrap selected Rails models, jobs and test commands as LingoFuse tools so an Agent can inspect state and reproduce failures instead of guessing.
- Let Z-AgentHub plan a migration or failing-test fix, run the Ruby tool loop and return a diff with the commands that produced it.
- Keep a human review point before merge while the session retains the full evidence for the next maintainer.

### Rails chore: manual cost vs. Agent loop

| Rails chore | Manual cost | Agent loop with this client |
| --- | --- | --- |
| Data migration | Write, run, rollback by hand | Tool runs migration and specs |
| Failing test | Trace logs across services | Session keeps failing evidence |
| Support ticket | Search code and admin pages | Bounded lookup then draft fix |

Z-AgentHub handles planning, sessions and model access; Ruby keeps the application, tests and database rules. This repository supplies the typed client, mockable transport and probe.

---

## Architecture

```mermaid
flowchart LR
    subgraph CLIENT["Ruby side (this repository)"]
        APP["Ruby application"]
        SDK["ZAgentHub::Client<br/>lib/z_agenthub/client.rb"]
        PROBE["Interoperability probe<br/>bin/z_agenthub_probe.rb"]
        BIND["Vendored LingoFuse binding<br/>lib/lingofuse"]
    end
    subgraph LF["LingoFuse"]
        EP["ipc:z_agenthub"]
        NAME["ZAgentHub"]
    end
    subgraph HUB["Z-AgentHub server"]
        RT["HubRuntime"]
        CAP["Models / sessions / orchestration / MCP"]
    end
    APP --> SDK --> BIND --> EP --> NAME --> RT
    PROBE --> SDK
    RT --> CAP
```

| Layer | Responsibility |
| --- | --- |
| Z-AgentHub | Agent loop, models, sessions, tasks, MCP, auth |
| LingoFuse | IPC transport, JSON Call and error envelope |
| Vendored binding | Ruby binding over LingoFuse native library |
| This library | Z-AgentHub protocol client and probe |

---

## Unified protocol

- Default endpoint: `ipc:z_agenthub`
- Target application: `ZAgentHub`
- Transport: LingoFuse JSON Call
- Success envelope: `{"ok":true,"status":200,"data":{...}}`
- Error envelope: `{"ok":false,"status":<code>,"error":"...","data":{...}}`
- Authentication: add a `token` field when the server enables auth
- Capabilities: 22 JSON APIs for discovery, sessions, tasks and orchestration

`service_info` returns service information directly; every other business API uses the envelope.

### Client API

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
  'Summarize the current task',
  ZAgentHub::ChatOptions.new(session_id: session.id)
)
puts "#{info['version']} #{reply.answer}"
client.delete_session(session.id)
client.close
```

Methods:

- `connect` / `close`: manage the LingoFuse IPC connection
- `call_raw(api, payload)`: generic raw call returning the full JSON object
- `service_info` / `health` / `manifest` / `tools`: discovery
- `create_session(title, agent)`: create a session
- `list_sessions(limit)` / `get_session(id)` / `delete_session(id)`: sessions
- `chat(message, options)`: send a message, return task id, task and answer

Any of the 22 APIs can be called through `call_raw`. Pass `transport:` to `Client.new` for tests or custom IPC layers.

---

## Quick start

### 1. Start the Z-AgentHub LingoFuse server

Follow the [Z-AgentHub client integration guide](https://github.com/PassByYou888/Z-AgentHub/blob/main/docs/CLIENT_INTEGRATION.md) and start the server on `ipc:z_agenthub`.

### 2. Requirements

- Ruby 4.0+ x64-mingw-ucrt on Windows 10/11 x64 (tested)
- `LingoFuse64.dll`, `z_ipc_64.dll` and `mimalloc64.dll` on `PATH`
- No Ruby gems are required for the client; only standard library modules (`json`, `fiddle`, `optparse`)
- Optional: build the native callback extension for remote callbacks; plain caller workflows do not require it

The LingoFuse Ruby binding is vendored under `lib/lingofuse`, so this repository does not depend on a local LingoFuse checkout.

### 3. Run unit tests

```powershell
ruby -Ilib test/protocol_self_test.rb
```

Nine Minitest cases cover option normalization, token injection, error envelopes, session lifecycle, chat normalization and cleanup without loading the native library.

### 4. Build optional native extension

```powershell
.\build.ps1
```

The script locates the installed Ruby toolchain under the same root and builds `lib/lingofuse_ext.so`. Remote calls work without it; the extension enables remote callback receipt and removes the upstream binding warning on stderr.

### 5. Run the interoperability probe

```powershell
ruby -Ilib bin/z_agenthub_probe.rb
ruby -Ilib bin/z_agenthub_probe.rb --endpoint ipc:z_agenthub --app ZAgentHub --timeout 10000
```

Use `--session <id>` to join an existing session, `--keep-session` to keep a created session, and `--delete-session` to delete the target session before exit. Environment variables: `Z_AGENTHUB_ENDPOINT`, `Z_AGENTHUB_APP`, `Z_AGENTHUB_TOKEN`, `Z_AGENTHUB_SESSION`.

The probe prints one JSON object on the final stdout line (the native LingoFuse library may print `Quiet = True` before it). The JSON includes `service`, `version`, `apis_count`, `health_ok`, `tools_count`, `session_ok`, `list_contains_session`, `roundtrip` and `session_deleted`.

---

## Repository layout

| Path | Description |
| --- | --- |
| `lib/z_agenthub/` | Protocol client, types and transport |
| `lib/lingofuse/` | Vendored LingoFuse Ruby binding |
| `bin/z_agenthub_probe.rb` | Unified-protocol probe |
| `test/protocol_self_test.rb` | Minitest self-test |
| `ext/lingofuse_ext/` | Optional native callback extension |
| `build.ps1` | Optional extension build script |
| `README_zh.md` | Chinese documentation |

---

## Cross-language interoperability

The Pascal, C++, C#, TypeScript, Go, Rust, Java, Python and Ruby clients share the same endpoint, application name and JSON contract:

- [LingoFuse-pasAgent](https://github.com/PassByYou888/LingoFuse-pasAgent) (Pascal v1)
- [LingoFuse-pasAgent-v3](https://github.com/PassByYou888/LingoFuse-pasAgent-v3) (Pascal v3)
- [LingoFuse-cppAgent](https://github.com/PassByYou888/LingoFuse-cppAgent) (C++)
- [LingoFuse-csharpAgent](https://github.com/PassByYou888/LingoFuse-csharpAgent) (C#)
- [LingoFuse-tsAgent](https://github.com/PassByYou888/LingoFuse-tsAgent) (TypeScript)
- [LingoFuse-goAgent](https://github.com/PassByYou888/LingoFuse-goAgent) (Go)
- [LingoFuse-rustAgent](https://github.com/PassByYou888/LingoFuse-rustAgent) (Rust)
- [LingoFuse-javaAgent](https://github.com/PassByYou888/LingoFuse-javaAgent) (Java)
- [LingoFuse-pythonAgent](https://github.com/PassByYou888/LingoFuse-pythonAgent) (Python)
- [LingoFuse-rubyAgent](https://github.com/PassByYou888/LingoFuse-rubyAgent) (Ruby, this repository)

Sessions and tasks created by one language client are stored in the same Z-AgentHub instance and can be inspected or continued by any other client.

---

## Boundaries

- This library does not contain model inference, the agent loop, provider gateway, session storage, task orchestration or an MCP server. Those belong to Z-AgentHub.
- Server capabilities are defined by the live `manifest` response.
- The vendored `lingofuse` library is the low-level LingoFuse binding; `z_agenthub` adds the Z-AgentHub protocol client on top of it.

## License

MIT. See [LICENSE](LICENSE) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Licensing and legal risk self-assessment checklist

> This checklist is an engineering self-assessment. It is not legal advice and does not warrant clean title; read the root `LICENSE`, `THIRD_PARTY_NOTICES.md` and `LICENSES/` before use or distribution.

- **Root license**: MIT (see the root `LICENSE`); third-party components (if any) retain their own licenses.
- **Source redistribution**: keep the root `LICENSE`, copyright notices, source-file headers and third-party license notices; when modifying third-party files, keep the original notices and state the changes.
- **Binary and model distribution**: ship this repository's license and third-party notices with the package; if Release assets contain third-party libraries or models, attach their full license texts and attribution as required upstream.
- **Commercial / closed-source distribution**: you may use the original parts after retaining the copyright and license notices; if GPL/LGPL/proprietary third-party files are included, check their obligations item by item and replace them or obtain a license first.
- **Patents and standards**: where codecs, algorithms, models or industry standards are involved, the repository license grants no patent license; perform your own FTO / patent assessment before commercial distribution.
- **No warranty**: the software is provided "as is", without warranties of merchantability, fitness for a particular purpose or non-infringement; use at your own risk.
- **Conclusion**: if you cannot accept any residual risk above, replace the relevant components, obtain a license, or stop using or distributing the project.
