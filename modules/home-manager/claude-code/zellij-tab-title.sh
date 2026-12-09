# Claude Code Stop hook: name the zellij tab after the session title.
# Called with "reset" (SessionStart after /clear), drop that name again.
#
# Zellij already shows the title Claude Code sets on the pane; tabs have no
# such auto-naming. Only tabs still carrying a default/agent name, or one this
# hook set earlier (recognised by the marker prefix), are renamed, so a tab
# named for something else (Nvim, CLI) keeps its name when Claude runs in it.

marker="✦ "
max_len=25

[ -n "${ZELLIJ:-}" ] && [ -n "${ZELLIJ_PANE_ID:-}" ] || exit 0

# zellij action never returns when ZELLIJ_SESSION_NAME names a session that no
# longer exists (0.46.0), which is the case in every process started before a
# session rename. Without the timeouts the Stop hook blocks Claude Code forever.
pane=$(timeout 2 zellij action list-panes -t -j |
  jq -c --argjson id "$ZELLIJ_PANE_ID" \
    'first(.[] | select(.is_plugin == false and .id == $id))')
[ -n "$pane" ] || exit 0

if [ "${1:-}" = reset ]; then
  # Not undo-rename-tab: it restores the name before the last rename, which is
  # the title of the conversation before this one (0.46.0).
  default=$(jq -r --arg marker "$marker" \
    'select(.tab_name | startswith($marker)) | "Tab #\(.tab_position + 1)"' <<<"$pane")
  if [ -n "$default" ]; then
    timeout 2 zellij action rename-tab --tab-id "$(jq -r '.tab_id' <<<"$pane")" "$default"
  fi
  # /clear leaves the old conversation's title on the pane, and the next Stop
  # would copy it straight back onto the tab. A hook has no tty, so Claude
  # Code emits the sequence for us.
  jq -nc '{terminalSequence: "\u001b]2;\u0007"}'
  exit 0
fi

name=$(jq -r --arg marker "$marker" --argjson max "$max_len" '
  select(.title != "")
  | select(.tab_name | test("^(Agent|AI|Tab #[0-9]+)$") or startswith($marker))
  | .tab_name as $current
  | $marker + .title[0:$max]
  | select(. != $current)
' <<<"$pane")
[ -n "$name" ] || exit 0

timeout 2 zellij action rename-tab --tab-id "$(jq -r '.tab_id' <<<"$pane")" "$name"
