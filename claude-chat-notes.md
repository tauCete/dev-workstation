add openclaw to the comparison and build a table

Here's the comparison. A few cells say "not confirmed" where my sources didn't cover the point.

	Claude Cowork	ChatGPT Work	Copilot Cowork	Microsoft Scout	OpenClaw
Type	Agent mode in the Claude desktop app	Agent in the ChatGPT desktop app, built on Codex	Agent inside Microsoft 365 Copilot	Always-on "Autopilot" agent	Free, open-source agent you run yourself
Where it runs	Your computer, in Claude Desktop	Web, mobile and desktop	Inside the Microsoft 365 tenant, not on your desktop	Desktop app on Windows and macOS	Your own hardware, local or self-hosted cloud
Local files and apps	Reads and writes files in place, no upload step	Yes on desktop, including Computer Use	No, apart from browser use in Edge	Not confirmed in my sources	Runs shell commands, reads files and controls a browser
How you interact	Desktop app, now also phone and web	App, with scheduled tasks that run in the cloud	Copilot app, via the Agent Store	Works in the background, scheduling meetings and flagging delays	Messaging apps such as WhatsApp, Telegram, Slack and iMessage
Models	Claude	OpenAI (GPT-5.6)	Anthropic models	Powered by OpenClaw open-source technology	Your choice: Claude, GPT, or local open-source models
Availability and cost	Paid Claude plans only	Available to every user, including unpaid	Needs an M365 Copilot license and Frontier enrollment	Experimental via Frontier and private preview; no price or GA date published	Free, MIT license (you pay for model API use)
Governance and security	Sandboxed VM, folders you choose to mount	Plugins to Slack, Teams, SharePoint and similar	Enterprise controls inside the tenant	Governed Entra identity, Purview enforcement	Limited built-in security controls; access controls must be added externally
Best fit	Individual work on local files	Individual work, with a free tier	Enterprise coordination across M365	Proactive assistant in M365 shops (preview)	Hobbyists and technical users wanting full control

Takeaways

OpenClaw is the outlier. The others are managed products from vendors. OpenClaw is a project you run and secure yourself. TechTarget notes its main enterprise concern is governance: employees deploying open-source agents with root-level permissions can leave organizations without visibility into automated actions. The practical risk is real. Acronis found a honeypot mimicking an OpenClaw gateway drew exploitation attempts within minutes of going live. 
techtarget
techradar
The products are connected. Scout is built on OpenClaw technology, and Copilot Cowork runs on Anthropic's models. OpenClaw's creator now works at OpenAI, and the project is governed by an independent foundation. 
udemy
For client work, the main split is local reach (Claude Cowork, ChatGPT Work) versus tenant-governed oversight (Copilot Cowork, eventually Scout).

I filled in a few cells from earlier findings and my own knowledge of Claude (the model row and the "best fit" row are partly my characterization, not vendor claims). Scout's preview status in particular may have changed since the sources I found.

what is the best way to host an isolated instance of openclaw on windows 11

I'll check the current setup guidance, since OpenClaw changes quickly.

The best option depends on how strong an isolation boundary you need. These are the main ones, ordered roughly by strength.

1. Dedicated Hyper-V VM (my recommendation for strong isolation)
This isn't in the guides I found, so it's my own judgment. A separate Windows or Linux VM with no shared folders, clipboard, or credentials from your host gives the cleanest boundary. It suits an agent with shell access that reads email and messages. Hyper-V needs Windows 11 Pro or higher.

2. WSL2 plus Docker
This is the most documented path. One guide says Docker is the recommended approach for production on Windows because it provides better isolation and easier management. You can use Docker Desktop with WSL2 integration, or Docker Engine inside WSL2 to avoid a Docker Desktop license. WSL2 forwards localhost ports automatically, so the dashboard on port 18789 opens in your Windows browser. One caveat from my own knowledge: WSL2 by default can see your Windows drives, so for real isolation run OpenClaw in a container with only the folders it needs mounted. 
DEV Community
 +2

3. Windows Sandbox
This is a built-in disposable environment that requires Windows 10/11 Pro, Enterprise, or Education, not Home. It's the quickest way to experiment, but everything is deleted when you close it, unless you copy the .openclaw folder to your host first. That makes it poor for a long-running agent. 
dev
dev

4. NVIDIA NemoClaw
NVIDIA's docs describe a sandboxed setup that runs inside WSL 2 with Docker Desktop, with optional local inference through Ollama. It includes network policy controls, sandbox hardening, and approval of network requests. I haven't verified how mature it is. 
docs.nvidia.com
docs.nvidia.com

5. Microsoft's native Windows app (not confirmed)
A German-language report says Microsoft announced a native Windows version of OpenClaw where agents run in a sandbox with an OS-enforced identity. I couldn't confirm that it's available yet, so check Microsoft's documentation before planning around it. 
it-administrator

Whichever you choose

Use a dedicated email account, API keys, and messaging accounts for the instance, not your main ones.
Keep the gateway bound to localhost and don't expose it to the internet. Acronis saw a honeypot imitating an OpenClaw gateway attacked within minutes of going live. 
techradar
Add approval steps for risky actions. Singapore's governance case study notes OpenClaw lacks fine-grained permissions on messaging channels, so controls must be added externally. 
imda
Treat third-party skills with suspicion. TechRadar flags skill marketplace risks and prompt injection exposure. 
techradar

For a long-running setup, I'd go with option 1 (a dedicated VM) or option 2 with tight mounts and separate credentials. If you tell me your Windows edition and whether you want it always on or just for testing, I can narrow this to one path with steps.

how does nemoclaw relate to openclaw

NemoClaw is NVIDIA's security and deployment layer that sits on top of OpenClaw. It isn't a fork or a replacement. NVIDIA describes it as an open-source reference stack that simplifies running OpenClaw always-on assistants, with policy-based privacy and security guardrails. NVIDIA announced it at GTC as a stack for the OpenClaw agent platform, installed in a single command. 
docs.nvidia.com
nvidianews.nvidia.com

What it adds

OpenClaw does the agent work. NemoClaw wraps it in controls. NVIDIA's pitch is that agents like OpenClaw can make arbitrary network requests, access the host filesystem, and call any inference endpoint, which creates risk when they run unattended. The main pieces are: 
docs.nvidia.com

Sandboxing: Every agent runs inside an OpenShell sandbox with Landlock, seccomp, and network namespace isolation, and no access is granted by default. 
docs.nvidia.com
Network policy: Egress rules are defined in YAML, and unknown hosts are blocked and surfaced to the operator for approval. 
docs.nvidia.com
Inference routing: Model calls are routed through the OpenShell gateway, transparently to the agent. Supported providers include NVIDIA endpoints, OpenAI, Anthropic, Google Gemini, and local Ollama. 
docs.nvidia.com
Lifecycle management: A hardened blueprint (a Dockerfile with capability drops and least-privilege network rules), state migration with credential stripping, and messaging bridges for Telegram, Discord and Slack. 
docs.nvidia.com

OpenShell is NVIDIA's runtime, part of the NVIDIA Agent Toolkit, a secure environment for running autonomous agents. That matches what I described earlier: it's a sandbox around OpenClaw, not an OpenClaw feature. 
docs.nvidia.com

Maturity caveat

This corrects what I said earlier, when I hadn't checked how mature NemoClaw is. NVIDIA's docs say it has been in alpha as an early preview since March 16, 2026, with breaking changes possible between releases, and should not be used in production. A later NVIDIA page still calls it early preview. The docs I found may be older than the current state, so check NVIDIA's site for any change. 
docs.nvidia.com
build.nvidia.com

NVIDIA's positioning has also broadened. The current product page describes NemoClaw as a collection of open blueprints for building autonomous agents, and it now supports agents beyond OpenClaw, such as Nous Research's Hermes. OpenClaw is still the flagship use case. 
nvidia
nvidia

For your Windows 11 question, NemoClaw is a reasonable hardened option if you're comfortable with alpha software, and a dedicated VM or a Docker setup with tight mounts is the safer baseline for anything you depend on. Per NVIDIA's Windows guide, all NemoClaw commands run inside WSL, not in PowerShell. 
docs.nvidia.com

draw me a component diagram of nemoclaw deployment include trust boundries in the diagram

Here's the component diagram with the three trust boundaries.

The diagram is built from NVIDIA's NemoClaw documentation, but the exact placement is partly my interpretation.

How I read the boundaries

Boundary 3 (sandbox): This is the strongest one. NVIDIA says every agent runs in an OpenShell sandbox with Landlock, seccomp and network namespace isolation, and no access is granted by default. The agent is the component being contained, so it sits innermost. 
docs.nvidia.com
Boundary 2 (host): This is what you control. The messaging bridges are host-side processes that connect Telegram, Discord and Slack to the sandboxed agent. Model calls are routed through the OpenShell gateway, transparently to the agent. Chat traffic and model traffic therefore cross two boundaries, and the agent never talks to either directly. 
docs.nvidia.com
docs.nvidia.com
Boundary 1 (external): Anything on the internet is outside your control. The gateway enforces egress rules here: unknown hosts are blocked and surfaced to the operator for approval. 
docs.nvidia.com

Where the diagram is my interpretation

I placed the OpenShell gateway on the host side of the sandbox boundary, based on the docs' description of it routing the agent's traffic. I didn't confirm exactly which process or container it runs in.
I left out optional local inference. NVIDIA's Windows guide says Ollama can be set up on the host for local inference. If you use it, it would be another component inside Boundary 2, with the gateway routing to it instead of to the cloud. 
docs.nvidia.com
NemoClaw is still alpha, so component names and boundaries may change. Verify against NVIDIA's current docs before using this diagram in a design review or client deliverable.

If you want a threat-model version, I can mark the data flows that carry credentials or prompt-injection risk and list controls per boundary crossing.