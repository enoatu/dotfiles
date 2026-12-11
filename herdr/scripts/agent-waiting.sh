#!/bin/sh
# agents の欄に、何を待っているか (判断待ち、送信直前) と、待たせている時間を出す
# start は待ち始めた時刻と種類を入れ、stop は消し、tick は全部のペインの待たせている時間を入れ直す
# 使い方 agent-waiting.sh start [種類] | stop | tick

herdr_bin=${HERDR_BIN_PATH:-herdr}
pane_id=${HERDR_PANE_ID:-}

case "$1" in
start)
    [ -n "$pane_id" ] || exit 0
    since=$("$herdr_bin" pane get "$pane_id" | jq -r '.result.pane.tokens.since // empty')
    if [ -z "$since" ]; then
        "$herdr_bin" pane report-metadata "$pane_id" --source agent-waiting --token since="$(date +%s)" --token waited=0分 >/dev/null
    fi
    if [ -n "$2" ]; then
        "$herdr_bin" pane report-metadata "$pane_id" --source agent-waiting --token kind="$2" >/dev/null
    fi
    ;;
stop)
    [ -n "$pane_id" ] || exit 0
    "$herdr_bin" pane report-metadata "$pane_id" --source agent-waiting --clear-token since --clear-token waited --clear-token kind >/dev/null
    ;;
tick)
    now=$(date +%s)
    "$herdr_bin" agent list | jq -r '.result.agents[] | "\(.pane_id) \(.agent_status)"' | while read -r agent_pane_id agent_status; do
        since=$("$herdr_bin" pane get "$agent_pane_id" | jq -r '.result.pane.tokens.since // empty')
        [ -n "$since" ] || continue
        if [ "$agent_status" = working ]; then
            "$herdr_bin" pane report-metadata "$agent_pane_id" --source agent-waiting --clear-token since --clear-token waited >/dev/null
            continue
        fi
        waited_minutes=$(( (now - since) / 60 ))
        if [ "$waited_minutes" -lt 60 ]; then
            waited="${waited_minutes}分"
        else
            waited="$(( waited_minutes / 60 ))時間"
        fi
        "$herdr_bin" pane report-metadata "$agent_pane_id" --source agent-waiting --token waited="$waited" >/dev/null
    done
    ;;
esac
