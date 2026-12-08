#!/bin/bash
# PreToolUse フック（Agent / Task）：別エージェントを立てるのを、オーナーが作業を指示したときだけ通す。
# 指示の言葉を .claude/work-ordered に書いてから実行する。10分で失効。問いや指摘には、返答で応える。
# 止めた試みは .claude/hook.log に、通した記録は追跡外の .claude/hook-allowed.log に残す。
input=$(cat)
tool=$(echo "$input" | jq -r '.tool_name')
case "$tool" in
  Agent|Task) ;;
  *) exit 0 ;;
esac
root="$(git rev-parse --show-toplevel 2>/dev/null)"
desc=$(echo "$input" | jq -r '.tool_input.description // .tool_input.prompt // empty' | tr '\n' ' ' | head -c 240 | iconv -c -f UTF-8 -t UTF-8)
ok="$root/.claude/work-ordered"
if [ -f "$ok" ] && [ $(( $(date +%s) - $(stat -c %Y "$ok") )) -lt 600 ]; then
  echo "$(date -Is) agent-allowed $tool :: $desc :: $(head -c 120 "$ok" | tr '\n' ' ')" >> "$root/.claude/hook-allowed.log"
  exit 0
fi
echo "$(date -Is) AGENT-BLOCKED $tool :: $desc" >> "$root/.claude/hook.log"
echo "別エージェントを立てるのは、オーナーが作業を指示したときだけ。指示の言葉を .claude/work-ordered に書いてから実行する（10分で失効）。問いや指摘には、返答で応える。この試みは .claude/hook.log に記録した。" >&2
exit 2
