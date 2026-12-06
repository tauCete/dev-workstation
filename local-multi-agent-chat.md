# Local Multi-Agent AI Discussion

## Topics Covered

### Top Multi-Agent Frameworks
- LangGraph
- Microsoft Agent Framework (MAF)
- CrewAI
- OpenAI Agents SDK
- Claude Agent SDK
- Semantic Kernel
- Copilot Studio
- AutoGen
- LlamaIndex Agents
- SmolAgents

### Key Conclusions
- LangGraph and MAF are the strongest options for a Dynamics 365 architect.
- Copilot Studio is a low-code agent platform and can integrate with MAF.
- Ollama is the preferred local model runtime for multi-agent systems.
- LangGraph is not the only local option: Microsoft Agent Framework supports local Ollama models in Python and .NET, plus local ONNX Runtime models in .NET.
- LM Studio is useful as a model testing and evaluation environment.

## LangGraph Mental Model

LangGraph can be thought of as:

```text
Power Automate for Agents
```

Core Components:

| LangGraph | Power Platform Equivalent |
|------------|--------------------------|
| State | Dataverse row + Flow variables |
| Node | Flow action |
| Edge | Flow connection |
| Agent | Copilot Studio Agent |
| Checkpoint | Flow run history |

## Recommended Hardware Assessment

System:
- MSI Raider 16 Max HX
- Intel Core Ultra 9 290HX
- RTX 5080 Laptop GPU (16 GB VRAM)
- 32 GB RAM

Recommended models:
- Qwen3 14B
- Phi-4
- DeepSeek-R1 14B
- Qwen3 32B (optional)

## Recommended Software Stack

```text
RTX 5080
    +
Ollama
    +
Qwen3 14B
    +
LangGraph
    +
VS Code
```

## PowerShell Setup Script

Run the developer-tools setup first if it has not already been run. It installs the highest available Python 3 version from Winget:

```powershell
.\dev-tools-install.ps1
```

Then run the multi-agent setup:

```powershell
.\install-local-multi-agent.ps1
```

The multi-agent script reuses the installed Python, creates a repository-local `.venv`, installs Ollama if missing, and installs LangGraph with `langchain-ollama` and Microsoft Agent Framework's native Ollama integration. It downloads `qwen3:14b` unless run with `-SkipModelDownload`. If Python is not detected, the script offers to run `dev-tools-install.ps1` and resume, or abort so you can troubleshoot an existing Python installation.

Microsoft Agent Framework's Python Ollama integration is currently installed as a prerelease package. See the [official Ollama provider documentation](https://learn.microsoft.com/en-us/agent-framework/integrations/by-component/model-providers/ollama) and the [provider overview](https://learn.microsoft.com/en-us/agent-framework/integrations/by-component/model-providers/).

## Ollama vs LM Studio

### Ollama
Used for:
- LangGraph
- CrewAI
- MAF
- Semantic Kernel
- Production workflows

### LM Studio
Used for:
- Model benchmarking
- Prompt testing
- Comparing models
- Performance evaluation

Recommended approach:

```text
Daily Operations -> Ollama
Model Laboratory -> LM Studio
```

## Suggested First Multi-Agent Solution

```text
Supervisor Agent
        |
  ------------------
  |       |        |
Sales  Service  Architect
Agent  Agent    Agent
        |
 Executive Summary
```

All agents using:

```text
qwen3:14b
```

through a local Ollama instance.
