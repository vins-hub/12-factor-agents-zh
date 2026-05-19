#!/usr/bin/env bash
# 把 README + 14 篇 content 合併成單一 PDF 方便離線閱讀
set -euo pipefail
cd "$(dirname "$0")"

COMBINED=/tmp/12fa-zh-combined.md
OUTPUT=12-factor-agents-zh-合輯.pdf

# 合併順序：README → 00 → 01 → ... → 12 → appendix-13
{
  cat README.md
  echo -e "\n\n\\pagebreak\n\n"
  for f in content/00-brief-history-of-software.md \
           content/factor-01-natural-language-to-tool-calls.md \
           content/factor-02-own-your-prompts.md \
           content/factor-03-own-your-context-window.md \
           content/factor-04-tools-are-structured-outputs.md \
           content/factor-05-unify-execution-state.md \
           content/factor-06-launch-pause-resume.md \
           content/factor-07-contact-humans-with-tools.md \
           content/factor-08-own-your-control-flow.md \
           content/factor-09-compact-errors.md \
           content/factor-10-small-focused-agents.md \
           content/factor-11-trigger-from-anywhere.md \
           content/factor-12-stateless-reducer.md \
           content/appendix-13-pre-fetch.md; do
    cat "$f"
    echo -e "\n\n\\pagebreak\n\n"
  done
} > "$COMBINED"

# Chrome headless 渲染（CJK 友善，遵循 user's PDF rule）
TMP_HTML=/tmp/12fa-zh.html
pandoc "$COMBINED" -o "$TMP_HTML" --standalone --metadata title="12-Factor Agents 繁體中文精解版" \
  --css=<(cat <<CSS
body { font-family: -apple-system, "PingFang SC", "PingFang TC", "Helvetica Neue", sans-serif; max-width: 820px; margin: 2rem auto; padding: 0 1.5rem; line-height: 1.65; color: #222; }
h1, h2, h3, h4 { color: #1a1a1a; border-bottom: 1px solid #eee; padding-bottom: 0.3em; margin-top: 1.8em; }
h1 { font-size: 1.9em; }
h2 { font-size: 1.5em; }
h3 { font-size: 1.2em; }
code { font-family: Menlo, Consolas, monospace; background: #f5f5f5; padding: 0.1em 0.35em; border-radius: 3px; font-size: 0.92em; }
pre { background: #f5f5f5; padding: 0.9em; border-radius: 5px; overflow-x: auto; font-size: 0.88em; line-height: 1.45; }
pre code { background: transparent; padding: 0; }
blockquote { border-left: 4px solid #888; padding-left: 1em; color: #555; margin: 1em 0; }
table { border-collapse: collapse; margin: 1em 0; width: 100%; font-size: 0.92em; }
th, td { border: 1px solid #ccc; padding: 0.4em 0.7em; text-align: left; vertical-align: top; }
th { background: #f0f0f0; }
a { color: #0366d6; text-decoration: none; }
hr { border: none; border-top: 1px solid #ddd; margin: 2em 0; }
CSS
)

# Chrome PDF 輸出
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
  --headless --disable-gpu --print-to-pdf="$OUTPUT" \
  --no-pdf-header-footer --virtual-time-budget=10000 \
  "file://$TMP_HTML" 2>/dev/null || true

ls -la "$OUTPUT"
