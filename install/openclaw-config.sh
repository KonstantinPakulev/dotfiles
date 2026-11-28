#!/usr/bin/env bash
# install/openclaw-config.sh — apply repo-managed OpenClaw provider settings.
#
# The private layer (~/dotfiles-private) owns provider wiring in:
#   openclaw/providers.patch.json5
# It is applied with `openclaw config patch --file ...`: a deep merge that never
# replaces the whole local config and never writes credentials into the repo.
# The default model is deliberately local and is not touched by the patch.
#
# Skips cleanly when OpenClaw or the private patch is absent. Safe to re-run:
#   ./install/openclaw-config.sh [--proxy=<url>] [--dry-run] [--yes]

set -euo pipefail
# shellcheck source-path=SCRIPTDIR
# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

PATCH_FILE="$PRIVATE_DIR/openclaw/providers.patch.json5"

find_openclaw() {
    if command -v openclaw >/dev/null 2>&1; then
        command -v openclaw
    elif [ -x "$HOME/.openclaw/bin/openclaw" ]; then
        printf '%s\n' "$HOME/.openclaw/bin/openclaw"
    fi
}

openclaw_config_main() {
    local bin
    bin="$(find_openclaw || true)"
    if [ -z "$bin" ]; then
        warn "openclaw not found — skipping provider config"
        return 0
    fi

    if ! sync_private_repo; then
        warn "no private layer detected — OpenClaw provider patch not applied"
        return 0
    fi

    if [ ! -f "$PATCH_FILE" ]; then
        warn "missing $PATCH_FILE — skipping OpenClaw provider config"
        return 0
    fi

    if $DRY_RUN; then
        echo "[dry-run] '$bin' config patch --file '$PATCH_FILE' --dry-run"
        echo "[dry-run] '$bin' config patch --file '$PATCH_FILE'"
        return 0
    fi

    "$bin" config patch --file "$PATCH_FILE" --dry-run \
        || die "OpenClaw provider patch failed validation; local config unchanged"
    "$bin" config patch --file "$PATCH_FILE"
    log "applied OpenClaw provider patch: $PATCH_FILE"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    parse_common_args "$@"
    openclaw_config_main
fi
