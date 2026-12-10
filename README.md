# OMP Sandbox

A shareable Docker sandbox for [Oh My Pi](https://ohmypi.ai). Clone and run one command to get isolated OMP environment with one persistent sandbox home.

## Usage

```bash
# Single project — mounts myproject at /workspace/project
omp-sandbox /path/to/myproject

# Projects root + subdir — mounts projects at /workspace/projects, opens in myproject
omp-sandbox ~/dev/projects myproject
```

OMP opens immediately. For a bash shell instead:

```bash
docker run --rm -it \
  --mount "type=bind,src=$SANDBOX_HOME_MOUNT_PATH,dst=/home/bun" \
  omp-sandbox bash
```

---

## Installation

```bash
git clone <repo-url> ~/omp-sandbox-repo
cd ~/omp-sandbox-repo
./install.sh
```

The installer checks Docker is installed and running, prompts for persistent sandbox home directory (defaults to `~/.omp-sandbox-home`), builds image, writes `SANDBOX_HOME_MOUNT_PATH` and `omp-sandbox` alias into shell config.

Reload: `source ~/.zshrc`.

---

## What `SANDBOX_HOME_MOUNT_PATH` is

This host directory is mounted at `/home/bun` in every container. It contains all sandbox-user state:

```text
.omp/          OMP memory, sessions, login state, MCP config
.bun/          Bun package cache, global installs, plugins
.agents/       Ponytail, Caveman, and other installed agent skills
.sandbox.env   Persistent environment variables (see below)
.config/, .ssh/, ...  Tool state (gcloud, ssh keys) the sandbox user creates
```

Do not point it at real laptop home. Use separate directory such as `~/dev/omp_container_mounts`.

Full example `.zshrc` block written by `install.sh`:

```bash
# >>> OMP Sandbox >>>
export SANDBOX_HOME_MOUNT_PATH="/Users/you/dev/omp_container_mounts"
alias omp-sandbox="/Users/you/omp-sandbox-repo/omp-sandbox.sh"
# <<< OMP Sandbox <<<
```

### Move from separate OMP and Bun mounts

Stop running sandboxes first. New mount expects OMP state at `$SANDBOX_HOME_MOUNT_PATH/.omp` and Bun data at `$SANDBOX_HOME_MOUNT_PATH/.bun`.

If current OMP home already is `~/dev/omp_container_mounts/.omp`, no OMP copy is needed. Otherwise:

```bash
OLD_OMP_HOME="$HOME/.omp-sandbox-home"
SANDBOX_HOME="$HOME/dev/omp_container_mounts"
mkdir -p "$SANDBOX_HOME/.omp"
rsync -a "$OLD_OMP_HOME/" "$SANDBOX_HOME/.omp/"
```

If current Bun path already is `~/dev/omp_container_mounts/.bun`, no Bun copy is needed. If Bun still uses `omp-sandbox-bun` Docker volume:

```bash
SANDBOX_HOME="$HOME/dev/omp_container_mounts"
mkdir -p "$SANDBOX_HOME/.bun"
docker run --rm \
  --mount type=volume,src=omp-sandbox-bun,dst=/from,readonly \
  --mount "type=bind,src=$SANDBOX_HOME/.bun,dst=/to" \
  omp-sandbox bash -c 'cp -a /from/. /to/'
```

Run `./install.sh`, enter `$SANDBOX_HOME`, reload shell, restart sandbox. On native Linux, sandbox-home directory must be writable by container's `bun` user.

---

## Copying existing MCP keys

If you already have MCP keys in `~/.omp/mcp-keys/` on the host:

```bash
mkdir -p "$SANDBOX_HOME_MOUNT_PATH/.omp/mcp-keys"
rsync -av --delete ~/.omp/mcp-keys/ "$SANDBOX_HOME_MOUNT_PATH/.omp/mcp-keys/"
chmod -R go-rwx "$SANDBOX_HOME_MOUNT_PATH/.omp"
```

If `mcp.json` references absolute host paths (e.g. `~/.omp/mcp-keys/...`), change them to `/home/bun/.omp/mcp-keys/...` in the sandbox copy.

---


## Updating OMP

OMP updates persist in `$SANDBOX_HOME_MOUNT_PATH/.bun`:

```bash
./omp-update.sh
```


## Installing plugins

Plugins installed with `bun install -g` go into `/home/bun/.bun` and persist in sandbox home.

Spin up shell:

```bash
docker run --rm -it \
  --mount "type=bind,src=$SANDBOX_HOME_MOUNT_PATH,dst=/home/bun" \
  omp-sandbox bash
```

Then inside:

```bash
bun install -g @some/omp-plugin
```

Exit shell. Plugin is available in every subsequent `omp-sandbox` session.


---

## Persistent env vars (`.sandbox.env`)

`$SANDBOX_HOME_MOUNT_PATH/.sandbox.env` is the **only** source of environment variables for the
container. `omp-sandbox`, `omp-login` and `omp-update` pass it to `docker run --env-file` at
launch. Host-exported variables (`ANTHROPIC_API_KEY`, `OLLAMA_BASE_URL`, ...) are **not**
forwarded, and nothing is set if the file is missing.

Format is Docker's, not shell: plain `KEY=value` lines, `#` comment lines, no quotes, no
`export`, no `$VAR` expansion. Edits apply on the next launch, not to a running session. Create
it with `chmod 600`. Values must be container paths, e.g. gcloud:

```bash
cat > "$SANDBOX_HOME_MOUNT_PATH/.sandbox.env" <<'EOF'
ANTHROPIC_API_KEY=sk-ant-...
GOOGLE_CLOUD_PROJECT=my-project
CLOUDSDK_CORE_PROJECT=my-project
GOOGLE_APPLICATION_CREDENTIALS=/home/bun/.omp/tools/config/gcloud/service-account-key.json
EOF
chmod 600 "$SANDBOX_HOME_MOUNT_PATH/.sandbox.env"
```

Verify inside a session: `env | grep -E 'GOOGLE|CLOUDSDK'`. Shell startup files such as
`/home/bun/.bashrc` are not sourced by OMP, so exports there do not reach it.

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

**Opting in.** Nothing is set unless `OLLAMA_BASE_URL` is in `.sandbox.env`, so users
without Ollama never get a failed-discovery warning. Add it to point at your server — the
default host address, a non-default port, a remote machine, or an Ollama container on a shared
Docker network:

```bash
# Ollama on this machine (after rebinding it past loopback, above):
OLLAMA_BASE_URL=http://host.docker.internal:11434

# Or a remote server / non-default port:
OLLAMA_BASE_URL=http://192.168.1.50:11434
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
- `SANDBOX_HOME_MOUNT_PATH` → `/home/bun` — read/write, persistent sandbox-only home

Not mounted: real laptop home, `~/.ssh`, `~/.config/gcloud`, `~/.aws`, Docker socket. The laptop's
copies are never visible; the sandbox home has its own `~/.ssh`, `~/.config/gcloud`, etc., which
persist across sessions. Put credentials there (or in `.sandbox.env`) deliberately.

Anything in the sandbox home — including `.sandbox.env` and key files — is readable by the agent
and by anything it runs. Use scoped, revocable credentials (e.g. a least-privilege service
account), never your personal ones. Host shell env vars are not forwarded.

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
