# Claude Code Stop/Notification hook: desktop notification when the agent is
# done or waiting, unless its zellij tab is the one on screen.

input=$(cat)
# A Stop hook that sends Claude back to work (wiki-stop-capture) yields a
# second Stop for the same turn.
[ "$(jq -r '.stop_hook_active // false' <<<"$input")" = false ] || exit 0
title=$(jq -r '.cwd | split("/") | last' <<<"$input")
where=""

if [ -n "${ZELLIJ:-}" ] && [ -n "${ZELLIJ_PANE_ID:-}" ]; then
  # The timeouts: see zellij-tab-title.sh.
  pane=$(timeout 2 zellij action list-panes -t -j |
    jq -c --argjson id "$ZELLIJ_PANE_ID" \
      'first(.[] | select(.is_plugin == false and .id == $id))')
  if [ -n "$pane" ]; then
    title=$(jq -r --arg fallback "$title" 'if .title != "" then .title else $fallback end' <<<"$pane")
    where=$ZELLIJ_SESSION_NAME

    tab_active=$(timeout 2 zellij action list-tabs -s -j |
      jq --argjson tab "$(jq '.tab_id' <<<"$pane")" 'any(.[]; .tab_id == $tab and .active)')
    # zellij titles its terminal window "<session> | <pane title>", which is
    # the only link from a pane to the Hyprland window showing it. A session
    # renamed since this process started no longer matches and always notifies.
    if [ "$tab_active" = true ] &&
      hyprctl activewindow -j | jq -e --arg prefix "$where | " '.title | startswith($prefix)' >/dev/null; then
      exit 0
    fi
  fi
fi

if [ "$(jq -r '.hook_event_name' <<<"$input")" = Notification ]; then
  body=$(jq -r '.message' <<<"$input")
else
  body="Terminé"
fi

notify-send -a "Claude Code" -i claude-desktop "$title" "$body${where:+ · $where}"
