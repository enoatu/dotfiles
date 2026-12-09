#!/bin/sh
# 今のペインのプロジェクトのルートで新しいタブを開く
# claude のペインなら claude が作業している worktree のルートで開き、git の外なら今のディレクトリで開く

cwd=$(cat "/tmp/claude_cwds/$HERDR_ACTIVE_PANE_ID" 2>/dev/null)
[ -d "$cwd" ] || cwd=$PWD
project_root=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null) || project_root=$cwd

"$HERDR_BIN_PATH" tab create --workspace "$HERDR_ACTIVE_WORKSPACE_ID" --cwd "$project_root" --focus
