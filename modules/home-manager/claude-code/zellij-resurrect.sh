# Claude Code SessionStart/SessionEnd hook: tell zellij how to bring this pane
# back when the session is resurrected.
#
# Left to itself zellij records the process it finds in the pane, which is the
# store path of the inner ".claude-wrapped_" binary: no wrapper (PATH prefixes,
# DIRENV_* unsets), no devShell, a blank conversation, and a path that goes
# stale at the next update. post_command_discovery_hook cannot fix that: zellij
# 0.46.0 only runs it for a command started from a shell, not for the command
# of a `pane command=` layout pane.

[ -n "${ZELLIJ:-}" ] && [ -n "${ZELLIJ_PANE_ID:-}" ] || exit 0

input=$(cat)

# zellij action never returns when ZELLIJ_SESSION_NAME names a session that no
# longer exists (0.46.0); see zellij-tab-title.sh.
if [ "$(jq -r '.hook_event_name' <<<"$input")" = SessionEnd ]; then
  # Otherwise the shell claude was started from would resurrect as claude.
  timeout 2 zellij action set-resurrect-command --clear
  exit 0
fi

sid=$(jq -r '.session_id // empty' <<<"$input")
[ -n "$sid" ] || exit 0
timeout 2 zellij action set-resurrect-command -- direnv exec . claude --resume "$sid"
