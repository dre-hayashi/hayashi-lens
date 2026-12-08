#!/bin/bash
# PreToolUse フック（Write / Edit / Bash）：スキルの版（保存してあるスキルと、作業中の版）への書き込みを、
# 書き込む文をオーナーに見せ、オーナーの言葉を受けた後だけ通す。
# 受けた言葉を .claude/skill-text-approved に書いてから実行する。20分で失効。
# Write と Edit は、書き込む先の場所で見る。Bash は、命令文にその場所が入っていて、かつ、ファイルを書き換える命令が入っているときだけ見る。
# 読むだけの命令（git diff、diff、grep、cat）と、git add、git commit は止めない。
# 止めた試みは .claude/hook.log に、通した記録は追跡外の .claude/hook-allowed.log に残す。
input=$(cat)
tool=$(echo "$input" | jq -r '.tool_name')
root="$(git rev-parse --show-toplevel 2>/dev/null)"
places='(\.claude/skills/hayashi-lens/|experiments/hayashi-lens-next/)'
need=0
what=''
case "$tool" in
  Write|Edit)
    what=$(echo "$input" | jq -r '.tool_input.file_path // empty')
    echo "$what" | grep -qE "$places" && need=1
    ;;
  Bash)
    what=$(echo "$input" | jq -r '.tool_input.command // empty')
    if echo "$what" | grep -qE "$places"; then
      printf '%s' "$what" | python3 -c '
import re,shlex,sys
cmd=sys.stdin.read()
places=(".claude/skills/hayashi-lens/","experiments/hayashi-lens-next/")
writers={"cp","mv","rm","tee","rsync"}
gitsubs={"checkout","restore","mv","rm"}
skip={"sudo","env","command","time","nohup","xargs","exec","builtin"}
def fallback():
    # 命令文を語に分けられないとき（引用符が閉じていない等）は、語の並びだけで見る。止める側に倒す。
    if re.search(r"(^|[\s;&|(])(cp|mv|rm|tee|rsync)(\s|$)",cmd): return True
    if re.search(r"(^|[\s;&|(])sed\s[^;&|]*(\s-[A-Za-z]*i|--in-place)",cmd): return True
    if re.search(r"(^|[\s;&|(])git\s[^;&|]*\b(checkout|restore|mv|rm)\b",cmd): return True
    if re.search(r">>?\s*[\"\x27]?[^\s;&|]*(\.claude/skills/hayashi-lens/|experiments/hayashi-lens-next/)",cmd): return True
    return False
def check():
    lex=shlex.shlex(cmd.replace("\n"," ; "),posix=True,punctuation_chars=True)
    lex.whitespace_split=True
    toks=list(lex)
    # 書き出し先（> と >>）がその場所か
    for i,t in enumerate(toks[:-1]):
        if t and set(t)<=set(">|&") and ">" in t and any(p in toks[i+1] for p in places): return True
    segs=[[]]
    for t in toks:
        if t and set(t)<=set(";&|()"): segs.append([])
        elif t and set(t)<=set("<>"): segs[-1].append(t)
        else: segs[-1].append(t)
    for seg in segs:
        # 命令の位置にある語を集める：先頭（sudo や変数の代入は飛ばす）と、-exec / xargs の後ろ
        heads=[]
        i=0
        while i<len(seg) and (seg[i] in skip or re.match(r"^[A-Za-z_][A-Za-z0-9_]*=",seg[i]) or (heads==[] and i>0 and seg[i-1]=="xargs" and seg[i].startswith("-"))): i+=1
        if i<len(seg): heads.append(i)
        for j,t in enumerate(seg):
            if t in ("-exec","-execdir","-ok","xargs"):
                k=j+1
                while k<len(seg) and seg[k].startswith("-"): k+=1
                if k<len(seg): heads.append(k)
        for h in heads:
            name=seg[h].rsplit("/",1)[-1]
            rest=seg[h+1:]
            if name in writers: return True
            if name=="sed" and any(r.startswith("--in-place") or (not r.startswith("--") and re.match(r"^-[A-Za-z]*i",r)) for r in rest): return True
            if name=="git":
                k=0
                while k<len(rest) and rest[k].startswith("-"):
                    k+=2 if rest[k] in ("-C","-c","--git-dir","--work-tree") else 1
                if k<len(rest) and rest[k] in gitsubs: return True
    return False
try: hit=check()
except Exception: hit=fallback()
sys.exit(0 if hit else 1)
' && need=1
    fi
    ;;
  *) exit 0 ;;
esac
[ "$need" = 1 ] || exit 0
ok="$root/.claude/skill-text-approved"
if [ -f "$ok" ] && [ $(( $(date +%s) - $(stat -c %Y "$ok") )) -lt 1200 ]; then
  echo "$(date -Is) skill-text-allowed $tool :: $(printf '%s' "$what" | tr '\n' ' ' | head -c 240 | iconv -c -f UTF-8 -t UTF-8) :: $(head -c 120 "$ok" | tr '\n' ' ')" >> "$root/.claude/hook-allowed.log"
  exit 0
fi
echo "$(date -Is) SKILL-TEXT-BLOCKED $tool :: $(printf '%s' "$what" | tr '\n' ' ' | head -c 240 | iconv -c -f UTF-8 -t UTF-8)" >> "$root/.claude/hook.log"
echo "スキルの版への書き込みは、書き込む文をオーナーに見せ、オーナーの言葉を受けた後だけ。受けた言葉を .claude/skill-text-approved に書いてから実行する（20分で失効）。オーナーが言っていない言葉を、この控えに書かない。この試みは .claude/hook.log に記録した。" >&2
exit 2
