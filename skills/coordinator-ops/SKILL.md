---
name: coordinator-ops
description: Host-only lifecycle operations for the coordinator pipeline: rebuild/restart the host hub bridge, pull and recreate the hub container, and verify bridge/CLI health. Use on the host when coordinator bridge/runner/config or hub images change; never use inside hub or worker containers.
---

# Coordinator host operations

This skill is **host-only**. The coordinator hub and worker containers have no Docker
socket or host authority. Run these commands from the host with OpenCode or a terminal.

The helper lives in the coordinator checkout (default
`~/src/infrastructure/coordinator`, override with `COORDINATOR_CHECKOUT`):

```bash
coord="${COORDINATOR_CHECKOUT:-$HOME/src/infrastructure/coordinator}"
"$coord/host/coordinator-host.sh" status
```

The helper never reads or prints secrets; bridge/manager/GitHub configs, state and logs
stay under `~/.local/state/coordinator/`. Mutating Docker or process commands may prompt
for OpenCode shell approval; review the command before approving.

## Commands

| Command | Effect |
|---|---|
| `coordinator-host.sh status` | Show bridge pid/socket, hub container/mount and a `coordinator-github repos` health check. Safe/read-only. |
| `coordinator-host.sh bridge build` | Build `coordinator-hub-bridge` from this checkout's `broker/` via Docker Go into `~/.local/state/coordinator/bridge/bin/`. |
| `coordinator-host.sh bridge start` | Start the host bridge detached using `~/.local/state/coordinator/bridge/config.json`; writes `bridge.pid`/`bridge.log` (`0600`). |
| `coordinator-host.sh bridge stop` | Stop the host bridge using the verified pid file (refuses non-bridge pids). |
| `coordinator-host.sh bridge restart` | Stop then start the existing bridge binary (no rebuild). |
| `coordinator-host.sh hub pull` | Pull `ghcr.io/konstantinpakulev/coordinator:latest`. |
| `coordinator-host.sh hub recreate` | Recreate `coordinator` with `compose.yaml` plus host model/bridge overrides detected from repo `.env`. |
| `coordinator-host.sh deploy` | Bridge build → bridge restart → hub pull → hub recreate. |

## Pick the right operation

- **Host bridge / manager / runner Go code changed in the local checkout:** run
  `"$coord/host/coordinator-host.sh" bridge build` then `bridge restart` (or `deploy`).
- **Only bridge/manager/runner config changed** (including after re-running
  `coordinator-bootstrap render` to update `runner/config.json`): `bridge restart`. The host
  bridge loads manager/runner config at startup.
- **New coordinator hub image published by CI:** `hub pull` then `hub recreate` (or `deploy`
  to do everything).
- **Hub or worker container changed:** only `hub recreate` is handled by this helper;
  workers are launched per task by the host bridge/manager.

## Verify

```bash
"$coord/host/coordinator-host.sh" status
docker exec coordinator coordinator-github repos
docker exec coordinator coordinator-dispatch status \
  --repo KonstantinPakulev/coordinator --issue 57
```

Expected: bridge running with a `0600` socket, hub container running with the bridge run
directory mounted read-only at `/run/coordinator/bridge`, and the hub CLI can list the repo
allowlist/status. If the bridge fails to start, inspect
`~/.local/state/coordinator/bridge/bridge.log` and confirm the bridge config is `0600` in a
`0700` directory, the socket directory is `0700`, and manager/runner configs are valid. Do
not kill pids that the helper does not verify as `coordinator-hub-bridge`.

Boundaries: keep this skill and the script on the host; never copy them or Docker access
into the hub/worker containers. `hub recreate` mounts only the bridge socket run directory
read-only into the hub; bridge config, GitHub App key, gateway admin socket and manager
state remain unmounted.
