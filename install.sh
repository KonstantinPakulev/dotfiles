#!/usr/bin/env bash
# dotfiles installer — orchestrator.
# Bootstraps tools, GitHub auth, SSH keys and links configs. Idempotent: safe to re-run.
#
# Usage: ./install.sh [--proxy=<url>] [--dry-run] [--yes]
# Stages live in install/*.sh and are individually re-runnable, e.g.:
#   ./install/tools.sh             # (re)install binaries only
#   ./install/opencode-config.sh   # regenerate merged opencode config
#   ./install/openclaw-config.sh   # apply repo-managed OpenClaw provider patch
#   ./install/link.sh              # (re)link configs after pulling

set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/install/lib.sh"
parse_common_args "$@"
detect_platform

# Installer-internal PATH: tool probes must not depend on which rc files ran.
export PATH="$HOME/.local/bin:$HOME/.opencode/bin:$PATH"

command -v git >/dev/null 2>&1 \
    || die "git is required but not installed. See README.md prerequisites."

log "dotfiles installer — $OS ($ARCH), from $DOTFILES_ROOT"

# ---------------------------------------------------------------------------
# Stage 1: tools
# ---------------------------------------------------------------------------
# shellcheck source=install/tools.sh
source "$INSTALL_DIR/tools.sh"
tools_main

# ---------------------------------------------------------------------------
# Stage 2: GitHub authentication
# ---------------------------------------------------------------------------
if ! gh auth status >/dev/null 2>&1; then
    cat <<EOF

$(printf '\033[1;33mAction required:\033[0m this machine is not authenticated with GitHub.')
Run the following single-shot login, then re-run ./install.sh:

    gh auth logout --hostname github.com 2>/dev/null; \\
      BROWSER=true gh auth login --hostname github.com --git-protocol ssh --web \\
         --insecure-storage --scopes "repo,gist,read:org,admin:public_key"

(--insecure-storage stores the token in ~/.config/gh/hosts.yml with 0600 perms
 instead of the macOS Keychain, whose ACLs break across terminal apps and tmux.
 BROWSER=true suppresses the useless local-browser launch on headless hosts:
 open https://github.com/login/device on ANY device and enter the one-time
 code; this session finishes polling on its own.)
EOF
    exit 1
fi
log "GitHub auth OK: $(gh api user -q .login)"

# ---------------------------------------------------------------------------
# Stage 3: SSH key lifecycle
# ---------------------------------------------------------------------------
mkdir -p "$HOME/.ssh"
chmod 700 "$HOME/.ssh"

KEY="$HOME/.ssh/id_ed25519"
if [ ! -f "$KEY" ]; then
    log "Generating ed25519 key pair..."
    run ssh-keygen -t ed25519 -N "" -f "$KEY" -C "$USER@$(hostname -s)"
else
    log "SSH key already present: $KEY"
fi

# Pin GitHub's published host keys BEFORE first contact (no trust-on-first-use).
# api.github.com/meta publishes SHA256 fingerprints (not raw keys) for
# github.com; we scan the host once and keep only keys whose fingerprint the
# API vouches for, so a network MITM cannot slip a key past the pin.
KH="$HOME/.ssh/known_hosts"
touch "$KH"
pin_host_keys() {
    local meta fp_ed fp_ec fp_rs host key alg got want added=0
    meta="$(curl "${CURL_ARGS[@]+${CURL_ARGS[@]}}" -fsSL -H 'User-Agent: curl' \
        https://api.github.com/meta 2>/dev/null)" || true
    fp_ed="$(printf '%s' "$meta" | sed -n 's/.*"SHA256_ED25519":"\([^"]*\)".*/\1/p')"
    fp_ec="$(printf '%s' "$meta" | sed -n 's/.*"SHA256_ECDSA":"\([^"]*\)".*/\1/p')"
    fp_rs="$(printf '%s' "$meta" | sed -n 's/.*"SHA256_RSA":"\([^"]*\)".*/\1/p')"

    # Drop any stale/garbage github.com lines so the pin is always authoritative.
    if [ -f "$KH" ]; then
        grep -vE '^github\.com([[:space:]]|$)' "$KH" > "$KH.tmp" 2>/dev/null || true
        mv "$KH.tmp" "$KH"
    fi

    if [ -z "$fp_ed$fp_ec$fp_rs" ]; then
        warn "could not fetch GitHub fingerprints from api.github.com/meta; pinning published fallback keys"
        fp_ed="+DiY3wvvV6TuJJhbpZisF/zLDA0zPMSvHdkr4UvCOqU="
        fp_ec="p2QAMXNIC1TJYWeIOttrVc98/R1BUFWu3/LiyKgUfQM="
        fp_rs="uNiVztksCsDhcc0u9e8BujQXVUpKZIDTMczCvj3tD2s="
    fi

    while read -r host alg key; do
        [ -n "$key" ] || continue
        case "$alg" in
            ssh-ed25519)          want="$fp_ed" ;;
            ecdsa-sha2-nistp256)  want="$fp_ec" ;;
            ssh-rsa)              want="$fp_rs" ;;
            *) continue ;;
        esac
        got="$(printf '%s' "$key" | base64 -d 2>/dev/null | openssl dgst -sha256 -binary | openssl base64 | tr -d '=')"
        want="${want%=}"
        if [ "$got" = "$want" ]; then
            echo "$host $alg $key" >> "$KH"
            added=$((added + 1))
        else
            warn "github.com $alg fingerprint mismatch (expected $want, got $got) — not pinned"
        fi
    done < <(ssh-keyscan -t ed25519,ecdsa,rsa github.com 2>/dev/null)
    [ "$added" -gt 0 ] || die "no github.com host keys verified — refusing to continue"
}
log "Pinning github.com host keys..."
if $DRY_RUN; then echo "[dry-run] would update $KH"; else pin_host_keys; fi

SC="$HOME/.ssh/config"
touch "$SC"
chmod 600 "$SC"
if ! grep -qE '^Host github\.com$' "$SC"; then
    log "Adding github.com block to ~/.ssh/config..."
    run tee -a "$SC" > /dev/null <<'EOF'

Host github.com
    HostName github.com
    User git
    IdentityFile ~/.ssh/id_ed25519
    IdentitiesOnly yes
EOF
fi

ssh_ok() {
    { ssh -T -o BatchMode=yes -o ConnectTimeout=10 git@github.com 2>&1 || true; } | grep -q '^Hi '
}

if ssh_ok; then
    log "SSH authentication with GitHub OK"
else
    log "Registering public key with GitHub..."
    if $DRY_RUN; then
        echo "[dry-run] gh ssh-key add '$KEY.pub' --title '$(hostname -s)-ed25519'"
    else
        gh ssh-key add "$KEY.pub" --title "$(hostname -s)-ed25519"
        ssh_ok || die "SSH auth still failing after key registration"
    fi
    log "SSH authentication with GitHub OK"
fi

# ---------------------------------------------------------------------------
# Stage 4: private layer (ssh fragments + provider config live here)
# ---------------------------------------------------------------------------
# Needs Stage 3 done: the clone goes over SSH. Failure is non-fatal —
# machines without access to the private repo continue public-only.
if ! sync_private_repo; then
    warn "continuing without private layer"
fi

# ---------------------------------------------------------------------------
# Stage 4b: record where the checkouts live (machine-local, not committed)
# ---------------------------------------------------------------------------
# shellcheck source=install/locations.sh
source "$INSTALL_DIR/locations.sh"
locations_main

# ---------------------------------------------------------------------------
# Stage 5: link configs + tpm + ssh fragments
# ---------------------------------------------------------------------------
# shellcheck source=install/link.sh
source "$INSTALL_DIR/link.sh"
link_main

# ---------------------------------------------------------------------------
# Stage 6: install Yazi packages
# ---------------------------------------------------------------------------
# shellcheck source=install/yazi-packages.sh
source "$INSTALL_DIR/yazi-packages.sh"
yazi_packages_main

# ---------------------------------------------------------------------------
# Stage 7: deploy opencode config (merge private layer when present)
# ---------------------------------------------------------------------------
# shellcheck source=install/opencode-config.sh
source "$INSTALL_DIR/opencode-config.sh"
opencode_config_main

# ---------------------------------------------------------------------------
# Stage 8: deploy Claude Code config (merge private layer when present)
# ---------------------------------------------------------------------------
# shellcheck source=install/claude-config.sh
source "$INSTALL_DIR/claude-config.sh"
claude_config_main

# ---------------------------------------------------------------------------
# Stage 9: apply OpenClaw provider patch (private layer, no credentials)
# ---------------------------------------------------------------------------
# shellcheck source=install/openclaw-config.sh
source "$INSTALL_DIR/openclaw-config.sh"
openclaw_config_main

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
cat <<EOF

$(printf '\033[1;32mDone.\033[0m')
Checklist:
  - opencode: $(command -v opencode || echo "$HOME/.opencode/bin added after new shell")
  - tmux:     $(command -v tmux || echo 'MISSING')
  - zellij:   $(command -v zellij || echo 'MISSING')
  - nvim:     $(command -v nvim || echo 'MISSING')
  - gh:       $(command -v gh || echo 'MISSING')
Start a new shell (or: source ~/.bashrc) to pick up PATH changes.
EOF
