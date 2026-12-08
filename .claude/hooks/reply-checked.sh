#!/bin/bash
# Stop フック：このターンの Claude の最終返答が、送る前の確認（scripts/check-reply.sh）を通した文面かを確かめる。
# scripts/check-reply.sh は、通った下書きを .claude/reply-checked.txt に写す。
# 最終返答とその写しを、空白と改行を取り除いて比べ、一致の度合いが 0.9 以上で、写しが 30 分以内に書かれていれば通す。
# 一ターンにつき一度だけ差し戻す（stop_hook_active なら通す）。差し戻しは .claude/hook.log に、通した記録は .claude/hook-allowed.log に残す。
input=$(cat)
echo "$input" | jq -e '.stop_hook_active == true' >/dev/null 2>&1 && exit 0
transcript=$(echo "$input" | jq -r '.transcript_path // empty')
[ -f "$transcript" ] || exit 0
root="$(cd "$(dirname "$0")/../.." && pwd)"
last=$(python3 - "$transcript" <<'PY'
import json,sys
last=''
for line in open(sys.argv[1],encoding='utf-8'):
    try: d=json.loads(line)
    except: continue
    t=d.get('type'); c=(d.get('message') or {}).get('content')
    if t=='user':
        if isinstance(c,str) or (isinstance(c,list) and c and c[0].get('type')=='text'): last=''
    elif t=='assistant' and isinstance(c,list):
        for b in c:
            if b.get('type')=='text' and b.get('text','').strip(): last=b['text']
print(last)
PY
)
[ -n "$last" ] || exit 0
checked="$root/.claude/reply-checked.txt"
reason=''
ratio='-'
if [ ! -f "$checked" ]; then
  reason='no-checked-file'
else
  age=$(( $(date +%s) - $(stat -c %Y "$checked") ))
  ratio=$(printf '%s' "$last" | python3 -c '
import sys,difflib
a="".join(sys.stdin.read().split())
b="".join(open(sys.argv[1],encoding="utf-8",errors="replace").read().split())
print("%.3f" % difflib.SequenceMatcher(None,a,b,autojunk=False).ratio())
' "$checked" 2>/dev/null)
  [ -n "$ratio" ] || ratio='0.000'
  if [ "$age" -ge 1800 ]; then
    reason="expired age=${age}s"
  elif ! awk -v r="$ratio" 'BEGIN{exit !(r>=0.9)}'; then
    reason='mismatch'
  fi
fi
if [ -z "$reason" ]; then
  echo "$(date -Is) reply-checked allowed :: ratio=$ratio" >> "$root/.claude/hook-allowed.log"
  exit 0
fi
echo "$(date -Is) REPLY-UNCHECKED :: $reason ratio=$ratio :: $(printf '%s' "$last" | tr '\n' ' ' | head -c 180 | iconv -c -f UTF-8 -t UTF-8)" >> "$root/.claude/hook.log"
echo "この返答は、送る前の確認（scripts/check-reply.sh）を通していない。下書きをファイルに書き、scripts/check-reply.sh に通し、通った文面で出し直す。" >&2
exit 2
