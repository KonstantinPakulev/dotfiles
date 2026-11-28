#!/usr/bin/env bash
# install/openclaw-config.sh — apply repo-managed OpenClaw provider settings.
#
# The private layer (~/dotfiles-private) owns provider wiring in:
#   openclaw/providers.patch.json5      — Kimi / GigaChat / DeepSeek providers
#   openclaw/gateway-token.patch.json5  — gateway auth token as a file SecretRef
# Both are applied with `openclaw config patch --file ...`: a deep merge that
# never replaces the whole local config and never writes credentials into the
# repo. The default model is deliberately local and is not touched by the patch.
#
# The token patch is applied only after the token file exists: the plaintext
# token already in the local config is migrated into it once. A fresh machine
# with no token keeps the inline/absent token instead of a dangling SecretRef.
#
# Skips cleanly when OpenClaw or the private patch is absent. Safe to re-run:
#   ./install/openclaw-config.sh [--proxy=<url>] [--dry-run] [--yes]

set -euo pipefail
# shellcheck source-path=SCRIPTDIR
# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

PATCH_FILE="$PRIVATE_DIR/openclaw/providers.patch.json5"
TOKEN_PATCH_FILE="$PRIVATE_DIR/openclaw/gateway-token.patch.json5"
GATEWAY_TOKEN_FILE="$HOME/.openclaw/secrets/gateway_auth_token"

find_openclaw() {
    if command -v openclaw >/dev/null 2>&1; then
        command -v openclaw
    elif [ -x "$HOME/.openclaw/bin/openclaw" ]; then
        printf '%s\n' "$HOME/.openclaw/bin/openclaw"
    fi
}

# Make sure the token file the SecretRef points at exists. Returns 1 when there
# is nothing to migrate (no token configured, or it is already a SecretRef), so
# the caller can skip the patch instead of leaving a dangling reference.
ensure_gateway_token_file() {
    local bin="$1" token

    if [ -f "$GATEWAY_TOKEN_FILE" ]; then
        return 0
    fi

    token="$("$bin" config get gateway.auth.token 2>/dev/null || true)"
    if [ -z "$token" ] || [ "${token:0:1}" = "{" ]; then
        return 1
    fi

    mkdir -p "$(dirname "$GATEWAY_TOKEN_FILE")"
    (umask 077 && printf '%s' "$token" >"$GATEWAY_TOKEN_FILE")
    chmod 600 "$GATEWAY_TOKEN_FILE"
    log "migrated the gateway auth token into $GATEWAY_TOKEN_FILE"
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
        echo "[dry-run] '$bin' config patch --file '$TOKEN_PATCH_FILE' (once $GATEWAY_TOKEN_FILE exists)"
        return 0
    fi

    "$bin" config patch --file "$PATCH_FILE" --dry-run \
        || die "OpenClaw provider patch failed validation; local config unchanged"
    "$bin" config patch --file "$PATCH_FILE"
    log "applied OpenClaw provider patch: $PATCH_FILE"

    if [ ! -f "$TOKEN_PATCH_FILE" ]; then
        warn "missing $TOKEN_PATCH_FILE — gateway token stays inline"
    elif ! ensure_gateway_token_file "$bin"; then
        warn "no plaintext gateway token to migrate — token SecretRef not applied"
    else
        "$bin" config patch --file "$TOKEN_PATCH_FILE" --dry-run \
            || die "OpenClaw gateway token patch failed validation; local config unchanged"
        "$bin" config patch --file "$TOKEN_PATCH_FILE"
        log "applied OpenClaw gateway token patch: $TOKEN_PATCH_FILE"
    fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    parse_common_args "$@"
    openclaw_config_main
fi
