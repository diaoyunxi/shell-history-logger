#!/usr/bin/env bash
# shell-history-logger 自测脚本：在临时 HOME 里模拟安装并验证追加行为。
# 用法: bash test.sh [bash|zsh|fish]

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
TARGET="${1:-bash}"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

case "$TARGET" in
  bash) SHELL_BIN="$(command -v bash || echo /bin/bash)"
        SNIPPET="bash/append-history.bash";;
  zsh)  SHELL_BIN="$(command -v zsh  || true)"
        SNIPPET="zsh/append-history.zsh";;
  fish) SHELL_BIN="$(command -v fish || true)"
        SNIPPET="fish/append-history.fish";;
  *) echo "不支持: $TARGET" >&2; exit 1;;
esac

[ -n "$SHELL_BIN" ] || { echo "未找到 $TARGET，跳过" >&2; exit 0; }

export HOME="$TMP"
HIST="$TMP/.history"
[ -f "$SNIPPET" ] || { echo "缺少 $SNIPPET" >&2; exit 1; }

case "$TARGET" in
  bash) "$SHELL_BIN" -ic 'source ./'"$SNIPPET"'; ls; echo hello; pwd' >/dev/null ;;
  zsh)  "$SHELL_BIN" -i -c 'source ./'"$SNIPPET"'; ls; echo hello; pwd' >/dev/null ;;
  fish) "$SHELL_BIN" -i -c 'source ./'"$SNIPPET"'; ls; echo hello; pwd' >/dev/null ;;
esac

# bash 5.x 也支持数组形式的 PROMPT_COMMAND；source 后不能把它降为标量，
# 否则用户原有的其它钩子会被丢掉。
if [ "$TARGET" = "bash" ]; then
  echo "=== PROMPT_COMMAND 数组不应被降级 ==="
  "$SHELL_BIN" -c '
    PROMPT_COMMAND=("echo hook-one" "echo hook-two")
    source ./'"$SNIPPET"'
    [[ "$(declare -p PROMPT_COMMAND)" == declare\ -a* ]] || { echo "FAIL: PROMPT_COMMAND 不再是数组" >&2; exit 1; }
    [[ "${#PROMPT_COMMAND[@]}" -eq 3 ]] || { echo "FAIL: 钩子未以独立元素追加" >&2; exit 1; }
    [[ "${PROMPT_COMMAND[0]}" == "echo hook-one" ]] || { echo "FAIL: 原钩子被改写" >&2; exit 1; }
    [[ "${PROMPT_COMMAND[1]}" == "echo hook-two" ]] || { echo "FAIL: 原钩子丢失" >&2; exit 1; }
    [[ "${PROMPT_COMMAND[2]}" == "__append_history_bash_log" ]] || { echo "FAIL: 日志钩子未追加" >&2; exit 1; }
  ' || exit 1
  echo "PASS: 数组钩子保留"
fi

echo "=== 日志内容（$HIST）==="
[ -f "$HIST" ] || { echo "FAIL: 日志文件未生成" >&2; exit 1; }
cat "$HIST"
echo "======================="

# 自定义 APPEND_HIST_FILE 指向不存在的目录时，应自动创建目录并记录
echo "=== 自定义日志路径（目录不存在）==="
CUSTOM="$TMP/custom/nested/history.log"
export APPEND_HIST_FILE="$CUSTOM"
case "$TARGET" in
  bash) "$SHELL_BIN" -ic 'source ./'"$SNIPPET"'; echo custom-ok' >/dev/null ;;
  zsh)  "$SHELL_BIN" -i -c 'source ./'"$SNIPPET"'; echo custom-ok' >/dev/null ;;
  fish) "$SHELL_BIN" -i -c 'source ./'"$SNIPPET"'; echo custom-ok' >/dev/null ;;
esac
if [ ! -f "$CUSTOM" ]; then
  echo "FAIL: 自定义日志目录未自动创建（$CUSTOM）" >&2; exit 1
fi
if ! grep -q 'session-start' "$CUSTOM"; then
  echo "FAIL: 自定义日志路径未写入会话标记" >&2; exit 1
fi
echo "PASS: 自定义日志路径目录自动创建"

# 验证：追加且包含命令记录
if grep -q 'session-start' "$HIST"; then echo "PASS: 含 session-start"; else echo "FAIL: 缺 session-start" >&2; exit 1; fi
if grep -q 'ls' "$HIST" && grep -q 'hello' "$HIST" && grep -q 'pwd' "$HIST"; then
  echo "PASS: 各条命令均已记录"
else
  echo "FAIL: 部分命令未被记录" >&2; exit 1
fi
# 验证：PROMPT_COMMAND 被重复调用（如空回车）时不应重复写入同一条命令
if [ "$TARGET" = "bash" ]; then
  echo "=== 重复提示符不应重复记录 ==="
  DEDUP="$TMP/dedup.log"
  APPEND_HIST_FILE="$DEDUP" "$SHELL_BIN" -c '
    source ./'"$SNIPPET"'
    history -s "echo dedup-check"
    __append_history_bash_log
    __append_history_bash_log
  '
  COUNT="$(grep -c 'echo dedup-check' "$DEDUP" || true)"
  if [ "$COUNT" -eq 1 ]; then
    echo "PASS: 重复提示符未重复记录"
  else
    echo "FAIL: 同一命令被记录 ${COUNT} 次" >&2; exit 1
  fi
fi

echo "ALL PASS ($TARGET)"
