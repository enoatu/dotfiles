#!/bin/sh
# agents の欄に、何を待っているか (判断待ち、送信直前) と、待たせている時間を出す
# start は待ち始めた時刻と種類を入れ、stop は消し、tick は全部のペインの待たせている時間を入れ直す
# start で種類 (判断待ち、送信直前) を入れるときは、prefix+d で隠していても agents の欄に戻す
# start は、並べる順 (rank) がないと agents の欄の一番下に出るので、すぐに tick を動かす
# tick は、agents の欄を並べる順 (rank) も入れ直す。一番上を押せば、ユーザーが答えるものが出るようにする
#   ユーザーが答えるものを上に、回答作成、実行待ち、相手待ちを下に分ける
#   その中は優先度が高、中、なし、低の順で、同じ中は送信直前、判断待ち、実行待ち、ほか、相手待ちの順
# tick は、agents の欄に出す名前 (title) も入れ直す。タブの名前が番号のときは herdr が出さないので、claude の会話の名前にする
#   名前の前には、優先度と、ワークスペースの名前を10文字までにして付ける
#   herdr は値と値の間に · を入れるので、1つの値にまとめる
# tick は、agents の欄の2行目に出す種類 (state_label) も入れ直す。種類がないときは回答作成かそのほかにして、いつも2行目を出す
#   どれも4文字にして、後ろに付ける待たせている時間の頭をそろえる
# stop は、2行目をすぐに回答作成にするため、裏で tick を動かす
# tick は、claude の画面に still running と出ていれば、裏で動かしているスクリプトを待っているので実行待ちにし、出なくなったら消す
#   ほかの種類が入っているときは、そちらを残す
# tick は、優先度を prefix+p で決めたもの (agent-priority.json)、なければ自動で決めたもの (agent-auto-priority.json) にする
#   agent-auto-priority.json は、ほかのスクリプトが会話の ID ごとに優先度を書く。なければ使わない
# tick は、優先度が高で止まって 10 分たったものと、そのあと 30 分ごとに知らせる
#   相手待ちと、裏で動かしているスクリプトの実行待ちは、止まっていないので知らせない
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
        "$herdr_bin" pane report-metadata "$pane_id" --source agent-waiting --token kind="$2" --clear-token background >/dev/null
        "$(dirname "$0")/agent-done.sh" clear "$pane_id" >/dev/null
    fi
    "$0" tick
    ;;
stop)
    [ -n "$pane_id" ] || exit 0
    "$herdr_bin" pane report-metadata "$pane_id" --source agent-waiting --clear-token since --clear-token waited --clear-token kind --clear-token background >/dev/null
    "$0" tick >/dev/null 2>&1 &
    ;;
tick)
    now=$(date +%s)
    saved_priority_json=$(cat "$HOME/.local/state/agent-priority.json" 2>/dev/null || echo '{}')
    auto_priority_json=$(cat "$HOME/.local/state/agent-auto-priority.json" 2>/dev/null || echo '{}')
    "$herdr_bin" api snapshot | jq -r --argjson saved_priority "$saved_priority_json" --argjson auto_priority "$auto_priority_json" '(.result.snapshot.tabs | map({key: .tab_id, value: .label}) | from_entries) as $tab_labels | (.result.snapshot.workspaces | map({key: .workspace_id, value: .label}) | from_entries) as $workspace_labels |[.. | objects | select(has("agent_status") and has("pane_id") and .agent != null)] | unique_by(.pane_id)[] | . as $pane | [.pane_id, .tab_id, .agent, .agent_status, (.tokens.since // "-"), (.tokens.kind // "-"), (.tokens.background // "-"), (.tokens.rank // "-"), ($saved_priority[.agent_session.value // ""] // $auto_priority[.agent_session.value // ""] // "-"), (.tokens.priority // "-"), ($tab_labels[.tab_id] as $tab_label | if ($tab_label // "" | test("^[0-9]*$")) then .terminal_title_stripped else $tab_label end | if . == null or . == "" then "-" else . end | if . == "-" then . else ($workspace_labels[$pane.workspace_id] // "")[0:10] + " | " + . end),(.tokens.title // "-"), (.tokens.state_label // "-")] | @tsv' |
      while IFS="$(printf '\t')" read -r agent_pane_id agent_tab_id agent_name agent_status since kind background rank priority shown_priority title shown_title shown_state_label; do
        if [ "$priority" = - ] && [ "$shown_priority" != - ]; then
            "$herdr_bin" pane report-metadata "$agent_pane_id" --source agent-priority --clear-token priority >/dev/null
        elif [ "$priority" != "$shown_priority" ]; then
            "$herdr_bin" pane report-metadata "$agent_pane_id" --source agent-priority --token priority="$priority" >/dev/null
        fi
        if [ "$title" != - ] && [ "$priority" != - ]; then
            title="$priority $title"
        fi
        if [ "$title" != - ] && [ "$title" != "$shown_title" ]; then
            "$herdr_bin" pane report-metadata "$agent_pane_id" --source agent-waiting --token title="$title" >/dev/null
        fi
        if [ "$agent_name" = claude ] && [ "$agent_status" != working ]; then
            if "$herdr_bin" pane read "$agent_pane_id" --source visible --lines 15 2>/dev/null | grep -q 'still running'; then
                if [ "$kind" = - ]; then
                    "$herdr_bin" pane report-metadata "$agent_pane_id" --source agent-waiting --token kind=実行待ち --token background=1 >/dev/null
                    kind=実行待ち
                    background=1
                fi
            elif [ "$background" != - ]; then
                "$herdr_bin" pane report-metadata "$agent_pane_id" --source agent-waiting --clear-token kind --clear-token background >/dev/null
                kind=-
                background=-
            fi
        fi
        if [ "$since" != - ] && [ "$agent_status" = working ]; then
            "$herdr_bin" pane report-metadata "$agent_pane_id" --source agent-waiting --clear-token since --clear-token waited >/dev/null
            since=-
        fi
        if [ "$since" != - ]; then
            waited_minutes=$(( (now - since) / 60 ))
            if [ "$waited_minutes" -lt 60 ]; then
                waited="${waited_minutes}分"
            else
                waited="$(( waited_minutes / 60 ))時間"
            fi
            "$herdr_bin" pane report-metadata "$agent_pane_id" --source agent-waiting --token waited="$waited" >/dev/null
            if [ "$priority" = 🔴高 ] && [ "$kind" != 相手待ち ] && [ "$background" = - ] && [ "$waited_minutes" -ge 10 ] && [ $(( (waited_minutes - 10) % 30 )) -eq 0 ]; then
                tab_label=$("$herdr_bin" tab get "$agent_tab_id" | jq -r '.result.tab.label')
                "$herdr_bin" notification show "優先度が高のタスクが${waited}止まっている" --body "$tab_label" >/dev/null
            fi
        fi
        case "$priority" in
        🔴高) rank_priority=1 ;;
        🟡中) rank_priority=2 ;;
        ⚪低) rank_priority=4 ;;
        *) rank_priority=3 ;;
        esac
        case "$kind" in
        送信直前) rank_kind=1 ;;
        判断待ち) rank_kind=2 ;;
        実行待ち) rank_kind=3 ;;
        相手待ち) rank_kind=5 ;;
        *) rank_kind=4 ;;
        esac
        if [ "$agent_status" = working ] || [ "$kind" = 実行待ち ] || [ "$kind" = 相手待ち ]; then
            rank_turn=2
        else
            rank_turn=1
        fi
        if [ "$rank" != "$rank_turn$rank_priority$rank_kind" ]; then
            "$herdr_bin" pane report-metadata "$agent_pane_id" --source agent-waiting --token rank="$rank_turn$rank_priority$rank_kind" >/dev/null
        fi
        if [ "$kind" != - ]; then
            state_label=$kind
        elif [ "$agent_status" = working ]; then
            state_label=回答作成
        else
            state_label=そのほか
        fi
        if [ "$since" != - ]; then
            state_label="$state_label $waited"
        fi
        if [ "$state_label" != "$shown_state_label" ]; then
            "$herdr_bin" pane report-metadata "$agent_pane_id" --source agent-waiting --token state_label="$state_label" >/dev/null
        fi
    done
    ;;
esac
