#!/usr/bin/env bash
# 사용법: scripts/build_pdf.sh Ch1
# ChN/notes.md (+ ChN/images/) -> ChN/ChN.pdf
set -euo pipefail

CH="${1:?사용법: scripts/build_pdf.sh ChN}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIR="$ROOT/$CH"
MD="$DIR/notes.md"
HTML="$DIR/.notes.html"
PDF="$DIR/$CH.pdf"
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

[ -f "$MD" ] || { echo "없음: $MD" >&2; exit 1; }

BODY="$(npx -y marked@12 --gfm -i "$MD")"

cat > "$HTML" <<HTML
<!doctype html>
<html lang="ko"><head><meta charset="utf-8">
<style>
  @page { size: A4; margin: 18mm 16mm; }
  body { font-family: "Apple SD Gothic Neo", "Noto Sans KR", sans-serif;
         font-size: 10.5pt; line-height: 1.65; color: #222; }
  h1 { font-size: 20pt; border-bottom: 2px solid #333; padding-bottom: 6px; }
  h2 { font-size: 15pt; margin-top: 28px; border-bottom: 1px solid #ccc; padding-bottom: 4px; page-break-after: avoid; }
  h3 { font-size: 12pt; margin-top: 18px; page-break-after: avoid; }
  img { max-width: 100%; display: block; margin: 12px auto; page-break-inside: avoid; }
  table { border-collapse: collapse; width: 100%; margin: 10px 0; page-break-inside: avoid; }
  th, td { border: 1px solid #bbb; padding: 5px 8px; text-align: left; vertical-align: top; }
  th { background: #f2f2f2; }
  code { background: #f4f4f4; padding: 1px 4px; border-radius: 3px; font-size: 9.5pt; }
  pre { background: #f4f4f4; padding: 10px; border-radius: 4px; overflow-x: auto; }
  blockquote { border-left: 4px solid #999; margin: 10px 0; padding: 4px 12px; color: #555; background: #fafafa; }
</style></head>
<body>
$BODY
</body></html>
HTML

"$CHROME" --headless=new --disable-gpu --no-pdf-header-footer \
  --allow-file-access-from-files --print-to-pdf="$PDF" "file://$HTML" >/dev/null 2>&1
rm -f "$HTML"
echo "생성됨: $PDF"
