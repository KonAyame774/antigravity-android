#!/system/bin/sh
# Cleanup module scripts, runtime locks, and the ~/.bashrc block on uninstall.
# Preserves Antigravity CLI binaries (agy / agy.va39), ~/.gemini data/credentials,
# ~/.config/antigravity, and installed Termux packages.

TERMUX_ROOT="${TERMUX_ROOT:-/data/data/com.termux/files}"
TERMUX_HOME="${TERMUX_HOME:-$TERMUX_ROOT/home}"
TERMUX_USR="${TERMUX_USR:-$TERMUX_ROOT/usr}"
TERMUX_BIN="${TERMUX_BIN:-$TERMUX_USR/bin}"
TERMUX_RUN="$TERMUX_USR/var/run"
ADB_DIR="${ADB_DIR:-/data/adb}"

LOCAL_BIN="$TERMUX_HOME/.local/bin"
BOOT_SVC="$LOCAL_BIN/agy_boot_service.sh"
PERM_SYNC="$LOCAL_BIN/sync_gemini_perms.py"
BASHRC="$TERMUX_HOME/.bashrc"

# 1. Stop running Remote Control daemon (never kills foreground interactive `agy`)
if [ -d "$TERMUX_HOME" ]; then
    if [ -f "$BOOT_SVC" ] && [ -x "$TERMUX_BIN/bash" ]; then
        HOME="$TERMUX_HOME" PREFIX="$TERMUX_USR" TMUX_TMPDIR="$TERMUX_RUN" \
            "$TERMUX_BIN/bash" "$BOOT_SVC" --stop </dev/null >/dev/null 2>&1 || true
    else
        if [ -x "$TERMUX_BIN/tmux" ]; then
            TMUX_TMPDIR="$TERMUX_RUN" "$TERMUX_BIN/tmux" kill-session -t agy 2>/dev/null || true
        fi
        _pkill=""
        if [ -x "$TERMUX_BIN/pkill" ]; then
            _pkill="$TERMUX_BIN/pkill"
        elif command -v pkill >/dev/null 2>&1; then
            _pkill=$(command -v pkill)
        fi
        if [ -n "$_pkill" ]; then
            "$_pkill" -TERM -f '[a]gy_boot_service\.sh --runner' 2>/dev/null || true
            "$_pkill" -TERM -f '[t]mux new-session -d -s agy' 2>/dev/null || true
            "$_pkill" -TERM -f '[a]gy(\.va39|-va39)? --remote-control' 2>/dev/null || true
            "$_pkill" -TERM -f '[c]leanup_offline_instances\.py' 2>/dev/null || true
            "$_pkill" -TERM -f '[c]leanup_empty_conversations\.py' 2>/dev/null || true
            "$_pkill" -TERM -f '[s]ync_gemini_perms\.py' 2>/dev/null || true
        fi
    fi

    # Ensure ~/.gemini and ~/.config/antigravity ownership/SELinux labels are restored before removing helper
    if [ "$(id -u)" -eq 0 ] && [ -f "$PERM_SYNC" ] && [ -x "$TERMUX_BIN/python3" ]; then
        HOME="$TERMUX_HOME" PREFIX="$TERMUX_USR" \
            "$TERMUX_BIN/python3" -B "$PERM_SYNC" --once >/dev/null 2>&1 || true
    fi
fi

# 2. Remove only the module block from ~/.bashrc (preserve all user content & metadata)
if [ -f "$BASHRC" ]; then
    _rc_uid=$(/system/bin/stat -c '%u' "$BASHRC" 2>/dev/null || true)
    _rc_gid=$(/system/bin/stat -c '%g' "$BASHRC" 2>/dev/null || true)
    _rc_mode=$(/system/bin/stat -c '%a' "$BASHRC" 2>/dev/null || echo 644)
    _rc_ctx=$(/system/bin/stat -c '%C' "$BASHRC" 2>/dev/null || true)
    _rc_tmp="${BASHRC}.uninst.$$"
    _rc_changed=0

    if [ -x "$TERMUX_BIN/python3" ]; then
        if "$TERMUX_BIN/python3" -B -c '
import os, re, sys
src, dst = sys.argv[1], sys.argv[2]
with open(src, "r", encoding="utf-8", errors="surrogateescape") as f:
    orig = f.read()
new_pat = re.compile(
    r"\n?# >>> antigravity-remote-control >>>.*?# <<< antigravity-remote-control <<<\n?",
    re.DOTALL,
)
old_pat = re.compile(
    r"\n?# Antigravity Remote Control helpers & auto-start safeguard.*?\nfi\n?",
    re.DOTALL,
)
updated = new_pat.sub("\n", orig)
if updated == orig:
    updated = old_pat.sub("\n", orig)
if updated != orig:
    updated = re.sub(r"^\n+", "", updated)
    updated = re.sub(r"\n{3,}", "\n\n", updated)
    updated = re.sub(r"\n+$", "\n", updated) if updated.strip("\n") else ""
    with open(dst, "w", encoding="utf-8", errors="surrogateescape") as f:
        f.write(updated)
    sys.exit(0)
sys.exit(10)
' "$BASHRC" "$_rc_tmp" 2>/dev/null; then
            _rc_changed=1
        fi
    else
        # Pure POSIX fallback when python3 is unavailable
        if grep -q "# >>> antigravity-remote-control >>>" "$BASHRC" 2>/dev/null; then
            awk '
                BEGIN { skip = 0 }
                /^# >>> antigravity-remote-control >>>/ { skip = 1; next }
                /^# <<< antigravity-remote-control <<</ { skip = 0; next }
                !skip { print }
            ' "$BASHRC" > "$_rc_tmp" 2>/dev/null && _rc_changed=1
        fi
    fi

    if [ "$_rc_changed" -eq 1 ] && [ -f "$_rc_tmp" ]; then
        chmod "$_rc_mode" "$_rc_tmp" 2>/dev/null || chmod 644 "$_rc_tmp" 2>/dev/null || true
        if [ "$(id -u)" -eq 0 ] && [ -n "$_rc_uid" ] && [ -n "$_rc_gid" ]; then
            chown "$_rc_uid:$_rc_gid" "$_rc_tmp" 2>/dev/null || true
        fi
        if [ -n "$_rc_ctx" ] && [ "$_rc_ctx" != "?" ] && [ -x /system/bin/chcon ]; then
            /system/bin/chcon "$_rc_ctx" "$_rc_tmp" 2>/dev/null || true
        fi
        mv -f "$_rc_tmp" "$BASHRC" 2>/dev/null || rm -f "$_rc_tmp" 2>/dev/null || true
    else
        rm -f "$_rc_tmp" 2>/dev/null || true
    fi
fi

# 3. Remove only the 8 module helper scripts from ~/.local/bin (keep agy and user scripts)
for _f in \
    agy_i18n.sh \
    agy_py_i18n.py \
    ensure_antigravity_env.sh \
    agy_boot_service.sh \
    cleanup_offline_instances.py \
    cleanup_empty_conversations.py \
    patch_agy_hostname.py \
    sync_gemini_perms.py; do
    rm -f "$LOCAL_BIN/$_f" 2>/dev/null || true
done

# 4. Remove module runtime locks, ephemeral CSRF token, and /data/adb module files
rm -f \
    "$TERMUX_RUN/agy_root.lock" \
    "$TERMUX_RUN/agy_start.lock" \
    "$TERMUX_RUN/agy_runner.state" \
    "$TERMUX_RUN/agy_runner.state.tmp" \
    "$TERMUX_HOME/.gemini/antigravity-cli/.ls_csrf_token" \
    "$TERMUX_HOME/.gemini/antigravity-cli/.ls_csrf_token.tmp" \
    "$ADB_DIR/agy_boot.log" \
    "$ADB_DIR/antigravity_lang" \
    "$ADB_DIR/antigravity_force_wallentx" \
    2>/dev/null || true

exit 0
