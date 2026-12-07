# Claude Code Stop hook: name the zellij tab after the session title.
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

name=$(jq -r --arg marker "$marker" --argjson max "$max_len" '
  select(.title != "")
  | select(.tab_name | test("^(Agent|AI|Tab #[0-9]+)$") or startswith($marker))
  | .tab_name as $current
  | $marker + .title[0:$max]
  | select(. != $current)
' <<<"$pane")
[ -n "$name" ] || exit 0

timeout 2 zellij action rename-tab --tab-id "$(jq -r '.tab_id' <<<"$pane")" "$name"
