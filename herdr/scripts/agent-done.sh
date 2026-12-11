#!/bin/sh
# agents の欄を、自分を待っている agent だけにして、待たせている順 (agent-waiting.sh の since) に並べる
# mark は今のペインに片付けたしるしを付けて agents の欄から隠し、clear はしるしを消して戻す
# view は絞りこみと並べ方だけを入れ直す。herdr を起動し直すと外れるので、cron で1分ごとに動かす
# 使い方 agent-done.sh mark|clear|view [ペインの ID]

pane_id=${2:-${HERDR_ACTIVE_PANE_ID:-$HERDR_PANE_ID}}

if [ "$1" = mark ]; then
    [ -n "$pane_id" ] || exit 0
    "${HERDR_BIN_PATH:-herdr}" pane report-metadata "$pane_id" --source agent-done --token done=1 >/dev/null
elif [ "$1" = clear ]; then
    [ -n "$pane_id" ] || exit 0
    "${HERDR_BIN_PATH:-herdr}" pane report-metadata "$pane_id" --source agent-done --clear-token done >/dev/null
fi

# 許可待ちと、答え終わってまだ見ていないものは、しるしがあっても出す
# 答え終わってもう見たものは、しるしがないときだけ出す
printf '%s\n' '{"id":"agent-done","method":"agent.view.set","params":{"source":"agent-done","label":"waiting","filter":{"op":"any","filters":[{"op":"in","field":"status","values":["blocked","done"]},{"op":"all","filters":[{"op":"eq","field":"status","value":"idle"},{"op":"not","filter":{"op":"exists","field":{"token":"done"}}}]}]},"sort":[{"field":"attention","order":"desc"},{"field":{"token":"since"},"order":"asc"},{"field":"state_change_seq","order":"asc"}]}}' |
  python3 -c 'import socket, sys; herdr_socket = socket.socket(socket.AF_UNIX); herdr_socket.settimeout(2); herdr_socket.connect(sys.argv[1]); herdr_socket.sendall(sys.stdin.buffer.read()); print(herdr_socket.recv(65536).decode())' "${HERDR_SOCKET_PATH:-$HOME/.config/herdr/herdr.sock}"
