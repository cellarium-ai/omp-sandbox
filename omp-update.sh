#!/usr/bin/env bash
set -euo pipefail

# ---------------------------------------------------------------------------
# omp-update — update OMP in persistent sandbox home
#
# Usage:
#   omp-update
# ---------------------------------------------------------------------------

echo "=== OMP Updater ==="
echo ""

if ! command -v docker &>/dev/null; then
  echo "Error: Docker not found in PATH."
  exit 1
fi

if ! docker info &>/dev/null; then
  echo "Error: Docker daemon is not running."
  exit 1
fi

if [ -z "${SANDBOX_HOME_MOUNT_PATH:-}" ]; then
  echo "Error: SANDBOX_HOME_MOUNT_PATH is not set."
  echo "Run ./install.sh first, then reload your shell."
  exit 1
fi

mkdir -p "$SANDBOX_HOME_MOUNT_PATH"
chmod 700 "$SANDBOX_HOME_MOUNT_PATH"
SANDBOX_HOME_ABS="$(cd "$SANDBOX_HOME_MOUNT_PATH" && pwd)"

echo "Updating OMP in sandbox home $SANDBOX_HOME_ABS..."
echo ""

ENVFILE_ARGS=()
if [ -f "$SANDBOX_HOME_ABS/.sandbox.env" ]; then
  ENVFILE_ARGS=(--env-file "$SANDBOX_HOME_ABS/.sandbox.env")
fi

docker run --rm \
  ${ENVFILE_ARGS[@]+"${ENVFILE_ARGS[@]}"} \
  --mount "type=bind,src=${SANDBOX_HOME_ABS},dst=/home/bun" \
  omp-sandbox bash -c '
    mkdir -p /home/bun/.bun/install/global /home/bun/.bun/bin &&
    cd /home/bun/.bun/install/global &&
    bun add @oh-my-pi/pi-coding-agent &&
    ln -sf ../install/global/node_modules/@oh-my-pi/pi-coding-agent/dist/cli.js /home/bun/.bun/bin/omp
  '

echo ""
echo "Done. Next omp-sandbox session will use the updated version."
