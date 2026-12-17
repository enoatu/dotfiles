#!/bin/sh
# agents の欄を、自分を待っている agent だけにして、並べる順 (agent-waiting.sh の rank) と待たせている順 (since) に並べる
# mark は今のペインに片付けたしるしを付けて agents の欄から隠し、clear はしるしを消して戻す
# priority は今のペインの仕事の優先度を、なし、高、中の順に切りかえる
#   Claude の会話の ID ごとに ~/.local/state/agent-priority.json に残し、herdr を起動し直しても agent-waiting.sh が戻す
# view は絞りこみと並べ方だけを入れ直す。herdr を起動し直すと外れるので、cron で1分ごとに動かす
#   herdr の socket が前に入れたときより新しいときだけ入れ直し、ユーザーが切りかえた表示を戻さない
# 使い方 agent-done.sh mark|clear|priority|view [ペインの ID]

herdr_bin=${HERDR_BIN_PATH:-herdr}
pane_id=${2:-${HERDR_ACTIVE_PANE_ID:-$HERDR_PANE_ID}}
priority_path="$HOME/.local/state/agent-priority.json"
socket_path=${HERDR_SOCKET_PATH:-$HOME/.config/herdr/herdr.sock}
view_set_path="$HOME/.local/state/agent-view-set"

if [ "$1" = view ] && [ -f "$view_set_path" ] && [ -z "$(find "$socket_path" -newer "$view_set_path")" ]; then
    exit 0
fi

if [ "$1" = mark ]; then
    [ -n "$pane_id" ] || exit 0
    "$herdr_bin" pane report-metadata "$pane_id" --source agent-done --token done=1 >/dev/null
elif [ "$1" = clear ]; then
    [ -n "$pane_id" ] || exit 0
    "$herdr_bin" pane report-metadata "$pane_id" --source agent-done --clear-token done >/dev/null
elif [ "$1" = priority ]; then
    [ -n "$pane_id" ] || exit 0
    pane_json=$("$herdr_bin" pane get "$pane_id")
    session_id=$(printf '%s' "$pane_json" | jq -r '.result.pane.agent_session.value // empty')
    [ -n "$session_id" ] || exit 0
    case $(printf '%s' "$pane_json" | jq -r '.result.pane.tokens.priority // empty') in
    "") next_priority=🔴高 ;;
    🔴高) next_priority=🟡中 ;;
    *) next_priority= ;;
    esac
    mkdir -p "$(dirname "$priority_path")"
    [ -f "$priority_path" ] || echo '{}' > "$priority_path"
    jq --arg session_id "$session_id" --arg priority "$next_priority" 'if $priority == "" then del(.[$session_id]) else .[$session_id] = $priority end' "$priority_path" > "$priority_path.tmp" && mv "$priority_path.tmp" "$priority_path"
    if [ -n "$next_priority" ]; then
        "$herdr_bin" pane report-metadata "$pane_id" --source agent-priority --token priority="$next_priority" >/dev/null
    else
        "$herdr_bin" pane report-metadata "$pane_id" --source agent-priority --clear-token priority >/dev/null
    fi
    "$(dirname "$0")/agent-waiting.sh" tick
fi

# 優先度が高のものは、いつも出す
# 相手待ちは出さない
# 許可待ちと、答え終わってまだ見ていないものは、しるしがあっても出す
# 答え終わってもう見たものは、しるしがないときだけ出す
printf '%s\n' '{"id":"agent-done","method":"agent.view.set","params":{"source":"agent-done","label":"waiting","filter":{"op":"any","filters":[{"op":"eq","field":{"token":"priority"},"value":"🔴高"},{"op":"all","filters":[{"op":"not","filter":{"op":"eq","field":{"token":"kind"},"value":"相手待ち"}},{"op":"any","filters":[{"op":"in","field":"status","values":["blocked","done"]},{"op":"all","filters":[{"op":"eq","field":"status","value":"idle"},{"op":"not","filter":{"op":"exists","field":{"token":"done"}}}]}]}]}]},"sort":[{"field":{"token":"rank"},"order":"asc"},{"field":{"token":"since"},"order":"asc"},{"field":"attention","order":"desc"},{"field":"state_change_seq","order":"asc"}]}}' |
  python3 -c 'import socket, sys; herdr_socket = socket.socket(socket.AF_UNIX); herdr_socket.settimeout(2); herdr_socket.connect(sys.argv[1]); herdr_socket.sendall(sys.stdin.buffer.read()); print(herdr_socket.recv(65536).decode())' "$socket_path"
mkdir -p "$(dirname "$view_set_path")"
touch "$view_set_path"
