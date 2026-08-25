# OMP Sandbox

A shareable Docker sandbox for [Oh My Pi](https://ohmypi.ai). Clone and run one command to get an isolated OMP environment with persistent state and a named volume for the OMP binary.

## Usage

```bash
# Single project — mounts myproject at /workspace/project
omp-sandbox /path/to/myproject

# Projects root + subdir — mounts projects at /workspace/projects, opens in myproject
omp-sandbox ~/dev/projects myproject
```

OMP opens immediately. For a bash shell instead (e.g. to debug):

```bash
docker run --rm -it \
  --mount type=volume,src=omp-sandbox-bun,dst=/home/bun/.bun \
  --mount type=bind,src="$OMP_HOME_MOUNT_PATH",dst=/home/bun/.omp \
  omp-sandbox bash
```

---

## Installation

```bash
git clone <repo-url> ~/omp-sandbox-repo
cd ~/omp-sandbox-repo
./install.sh
```

The installer checks Docker is installed and running, prompts for your OMP home directory (the persistent data store; defaults to `~/.omp-sandbox-home`), builds the image, and writes both `OMP_HOME_MOUNT_PATH` and the `omp-sandbox` alias directly into your shell config.

Reload: `source ~/.zshrc`.

---

## What `OMP_HOME_MOUNT_PATH` is

This directory is mounted as `/home/bun/.omp` inside every container. OMP stores memory, session history, API login state, and MCP config here. It persists across container restarts. Do **not** point it at your real `~/.omp` — keep it separate so the sandbox agent does not share state with your host OMP.

Full example `.zshrc` block written by `install.sh` (paths are expanded at install time; re-running updates the block in place):

```bash
# >>> OMP Sandbox >>>
export OMP_HOME_MOUNT_PATH="/Users/you/.omp-sandbox-home"
alias omp-sandbox="/Users/you/omp-sandbox-repo/omp-sandbox.sh"
# <<< OMP Sandbox <<<
```

---

## Copying existing MCP keys

If you already have MCP keys in `~/.omp/mcp-keys/` on the host:

```bash
mkdir -p "$OMP_HOME_MOUNT_PATH/mcp-keys"
rsync -av --delete ~/.omp/mcp-keys/ "$OMP_HOME_MOUNT_PATH/mcp-keys/"
chmod -R go-rwx "$OMP_HOME_MOUNT_PATH"
```

If `mcp.json` references absolute host paths (e.g. `~/.omp/mcp-keys/...`), change them to `/home/bun/.omp/mcp-keys/...` in the sandbox copy.

---


## Updating OMP

```bash
./omp-update.sh
```

To reset to the version baked into the image (e.g. after a rebuild):
```bash
docker volume rm omp-sandbox-bun
# Next omp-sandbox run re-initializes the volume from the image
```


## Installing plugins

Plugins installed with `bun install -g` go into `/home/bun/.bun`, which is the `omp-sandbox-bun` named volume — they persist across container restarts.

Spin up a shell with just the volume mounted (no project dir needed):

```bash
docker run --rm -it \
  --mount type=volume,src=omp-sandbox-bun,dst=/home/bun/.bun \
  --mount type=bind,src="$OMP_HOME_MOUNT_PATH",dst=/home/bun/.omp \
  omp-sandbox bash
```

Then inside:

```bash
bun install -g @some/omp-plugin
```

Exit the shell. The plugin is available in every subsequent `omp-sandbox` session.

---

## Using locally hosted Ollama models

`omp` treats a locally running Ollama server as a keyless model provider — no `/login` needed;
models just appear once Ollama answers. The connection runs in the **opposite direction** from
the OAuth bridging below: the container dials *out* to Ollama on the host, so no `-p` /
`--publish` is involved and nothing new is exposed by default.

**How it works:** every `omp-sandbox` container runs with
`--add-host=host.docker.internal:host-gateway`, so `host.docker.internal` always resolves to the
host machine (Docker Desktop on macOS/Windows already provides that name; the flag is what makes
it resolve on native Linux Docker too). That only gives the container a *route* to the host —
Ollama still binds `127.0.0.1:11434` by default, which no container can ever reach, on any OS,
because loopback means "myself" inside every network namespace. Rebind Ollama to listen beyond
loopback and restart it:

```bash
# macOS — quit Ollama from the menu bar first, then:
launchctl setenv OLLAMA_HOST "0.0.0.0:11434"
open -a Ollama

# Linux (systemd)
sudo systemctl edit ollama
#   [Service]
#   Environment="OLLAMA_HOST=0.0.0.0:11434"
sudo systemctl daemon-reload && sudo systemctl restart ollama
```

Then launch as usual — no new flags to remember:

```bash
omp-sandbox ~/dev/myproject
```

Inside OMP, Ollama's discovered models are selectable right away with `/model`.

**Overriding the endpoint.** `omp-sandbox.sh` forwards `OLLAMA_BASE_URL` the same way it forwards
`OPENAI_API_KEY` and friends: left unset, it defaults to `http://host.docker.internal:11434`
inside the container. Export it on the host to point elsewhere instead — a non-default port, a
remote machine, an Ollama container on a shared Docker network:

```bash
export OLLAMA_BASE_URL="http://192.168.1.50:11434"
omp-sandbox ~/dev/myproject
```

**Security note.** `OLLAMA_HOST=0.0.0.0` binds every interface on the host, not just the Docker
bridge — Ollama's API has no auth by default, so anything on your LAN can reach it too. To scope
it down instead of trusting the network:

- Linux: bind Ollama to the bridge gateway IP instead of `0.0.0.0` (check it with
  `docker network inspect bridge`, usually `172.17.0.1`) so only containers and the host itself
  can reach it, not the LAN. Or firewall it: `sudo ufw allow in on docker0 to any port 11434
  proto tcp`.
- macOS: Docker Desktop's networking has no equivalent bridge-only bind — `0.0.0.0` here really
  does mean LAN-reachable. Fine on a trusted home network; don't do it on shared Wi-Fi.

---

## Security model

Mounted into the container:
- Project dir(s) — read/write
- `OMP_HOME_MOUNT_PATH` → `/home/bun/.omp` — read/write, persistent
- Docker volume `omp-sandbox-bun` → `/home/bun/.bun` — OMP binary, updateable

Not mounted: real `~/.omp`, `~/.ssh`, `~/.config/gcloud`, `~/.aws`, Docker socket, full home directory.

Caps dropped (`--cap-drop=ALL`), `--security-opt=no-new-privileges`, pids/memory/CPU limited.

Every container also gets `--add-host=host.docker.internal:host-gateway`, a route *out* to the
host machine (used for reaching locally hosted Ollama — see "Using locally hosted Ollama
models"). No inbound ports are published by default; that route grants no access by itself,
since what's reachable there depends entirely on what the host binds beyond loopback.

---

## Browser OAuth login (Claude Pro/Max, ChatGPT, etc.)

Use `omp-login.sh` instead of `omp-sandbox` when you need to authenticate a subscription provider. It bridges the OAuth callback port so the browser redirect reaches OMP directly — no second terminal, no paste needed.

```bash
# Default: Anthropic
omp-login

# Other providers
omp-login openai-codex
omp-login gemini-cli
```

Inside OMP, run `/login <provider>`. Approve in your browser — the callback hits OMP and login completes automatically. Credentials are saved to `/home/bun/.omp` and persist across sessions.

**How it works:** OMP's callback server binds to `127.0.0.1:<port>` (loopback). Docker's `-p` can only reach `0.0.0.0`. `omp-login.sh` runs `socat` inside the container to bridge `0.0.0.0:<port+1> → 127.0.0.1:<port>`, then publishes `<port>:<port+1>` so the host browser's redirect flows through cleanly.

Supported providers and their ports:

| Provider | Port |
|---|---|
| `anthropic` | 54545 |
| `openai-codex` | 1455 |
| `gemini-cli` | 8085 |
| `antigravity` | 51121 |
| `gitlab` | 8080 |
| `devin` | 59653 |

After logging in, exit and start your normal session with `omp-sandbox`.
