#!/bin/bash
# 返答を送る前の確認。引数は、返答の下書きを書いたファイルの場所を一つ。
# 下書きに次のどれかがあれば、見つけた語と行を表示して、終了コード 1 で終わる。
#   一. .claude/hooks/no-escape.sh の pat= の行に書かれている言い回し（実行のたびにそのファイルから読む。一覧を写さない）
#   二. 太字の語のすぐ後ろに全角か半角のコロンが続く書き方
#   三. .claude/coined-terms.txt に載っている語（一行に一語。# で始まる行は読み飛ばす）
# 三つとも無ければ、下書きの文面を .claude/reply-checked.txt に写して、終了コード 0 で終わる。
# Stop の確認（.claude/hooks/reply-checked.sh）は、実際の返答をこの写しと比べる。
root="$(cd "$(dirname "$0")/.." && pwd)"
draft="$1"

notice() {
  cat <<'EOF'
このスクリプトは、新しく作った呼び名と、説明を省いた文は見つけられない。送る前に、一文ずつ自分で確かめる。
- 自分が作った呼び名、スキルの中だけの呼び名は無いか。
- 説明の文を、短い名詞に縮めていないか。理由や主語を省いていないか。
- 問われたことに先に答えているか。オーナーが話していないことを足していないか。
EOF
}

if [ -z "$draft" ] || [ ! -f "$draft" ]; then
  echo "通らなかった：下書きのファイルが無い（${draft:-引数なし}）。使い方：scripts/check-reply.sh 下書きのファイル"
  notice
  exit 1
fi

pat=$(sed -n "s/^pat='\(.*\)'[[:space:]]*$/\1/p" "$root/.claude/hooks/no-escape.sh" | head -1)
if [ -z "$pat" ]; then
  echo "通らなかった：.claude/hooks/no-escape.sh の pat= の行を読み取れない。言い回しの確認ができないので、通さない。"
  notice
  exit 1
fi

found=0

hits=$(grep -noE -- "$pat" "$draft")
if [ -n "$hits" ]; then
  found=1
  echo "言い切らない言い回しがある（行:語）："
  echo "$hits" | sed 's/^/  /'
fi

hits=$(grep -noE -- '\*\*[^*]+\*\*(：|:)' "$draft")
if [ -n "$hits" ]; then
  found=1
  echo "太字の語のすぐ後ろにコロンが続く書き方がある（行:語）："
  echo "$hits" | sed 's/^/  /'
fi

terms="$root/.claude/coined-terms.txt"
if [ -f "$terms" ]; then
  while IFS= read -r term || [ -n "$term" ]; do
    term="${term%$'\r'}"
    case "$term" in ''|'#'*) continue ;; esac
    hits=$(grep -noF -- "$term" "$draft")
    if [ -n "$hits" ]; then
      found=1
      echo "Claude が作った呼び名がある（行:語）："
      echo "$hits" | sed 's/^/  /'
    fi
  done < "$terms"
else
  found=1
  echo "通らなかった：.claude/coined-terms.txt が無い。呼び名の確認ができないので、通さない。"
fi

if [ "$found" = 1 ]; then
  echo "通らなかった。上の語を直して、もう一度通す。"
  notice
  exit 1
fi

cp -- "$draft" "$root/.claude/reply-checked.txt"
echo "通った"
notice
exit 0
