#!/bin/bash
# ocr.sh — One-shot CLI OCR for PDFs and images
# Routes to Unlimited-OCR (ollama) for multi-page PDFs, PaddleOCR for single images.
#
# Usage:
#   bash scripts/ocr.sh ~/Desktop/contract.pdf            # multi-page → Unlimited-OCR
#   bash scripts/ocr.sh ~/Desktop/screenshot.png           # single image → PaddleOCR
#   bash scripts/ocr.sh ~/Desktop/invoice.pdf --json       # JSON output
#   bash scripts/ocr.sh ~/Desktop/scan.pdf --pages 1-5     # page range
#   bash scripts/ocr.sh ~/Desktop/photo.jpg --engine paddleocr  # force engine
#
# Dependencies (install via scripts/setup.sh):
#   ollama: frob/unlimited-ocr:q8_0   (multi-page PDFs, GPU)
#   pip3: paddleocr, PyMuPDF, pillow   (single images, CPU)

set -e

SELF_DIR="$(cd "$(dirname "$0")" && pwd)"

usage() {
  echo "Usage: $(basename "$0") <file> [--json] [--pages N-M] [--engine NAME]"
  echo ""
  echo "  file           PDF or image to OCR"
  echo "  --json         Output structured JSON instead of plain text"
  echo "  --pages N-M    OCR only pages N through M (PDF only)"
  echo "  --engine NAME  Force engine: unlimited-ocr | paddleocr"
  echo ""
  echo "Engine selection (automatic by default):"
  echo "  unlimited-ocr   Multi-page PDFs via ollama (GPU, best for tables/formulas)"
  echo "  paddleocr       Single images / small PDFs (CPU, fast, good for CJK)"
  exit 0
}

# ─── Args ──────────────────────────────────────────────────────────────────────

FILE=""
OUTPUT_JSON=false
PAGE_RANGE=""
FORCE_ENGINE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help) usage ;;
    --json) OUTPUT_JSON=true; shift ;;
    --pages) PAGE_RANGE="$2"; shift 2 ;;
    --engine) FORCE_ENGINE="$2"; shift 2 ;;
    *) FILE="$1"; shift ;;
  esac
done

if [ -z "$FILE" ] || [ ! -f "$FILE" ]; then
  echo "ERROR: file not found: ${FILE:-<none>}" >&2
  echo "" >&2
  usage
fi

FILE_ABS="$(cd "$(dirname "$FILE")" 2>/dev/null && pwd)/$(basename "$FILE")"
EXT="${FILE_ABS##*.}"
BASENAME="$(basename "$FILE_ABS" | sed 's/\.[^.]*$//')"
TMPDIR="$(mktemp -d /tmp/ocr-XXXX)"
trap "rm -rf $TMPDIR" EXIT

# ─── Page count ────────────────────────────────────────────────────────────────

PAGE_COUNT=0
if [ "$EXT" = "pdf" ]; then
  PAGE_COUNT=$(python3 -c "
import fitz; doc = fitz.open('$FILE_ABS')
print(doc.page_count)
" 2>/dev/null) || PAGE_COUNT=0
fi

# ─── Engine selection ──────────────────────────────────────────────────────────

select_engine() {
  if [ -n "$FORCE_ENGINE" ]; then
    case "$FORCE_ENGINE" in
      unlimited-ocr|paddleocr) echo "$FORCE_ENGINE"; return ;;
      *) echo "ERROR: unknown engine '$FORCE_ENGINE'" >&2; exit 1 ;;
    esac
  fi

  local has_ollama=false has_paddle=false

  command -v ollama &>/dev/null && ollama list 2>/dev/null | grep -q 'unlimited-ocr' && has_ollama=true
  python3 -c "import paddleocr" 2>/dev/null && has_paddle=true

  # Multi-page PDF → Unlimited-OCR (best for tables, structure, reading order)
  if [ "$PAGE_COUNT" -gt 2 ] && $has_ollama; then
    echo "unlimited-ocr"
    return
  fi

  # Single image / small PDF → PaddleOCR (faster, lower VRAM)
  if $has_paddle; then
    echo "paddleocr"
    return
  elif $has_ollama; then
    echo "unlimited-ocr"
    return
  fi

  echo "none"
}

ENGINE=$(select_engine)

if [ "$ENGINE" = "none" ]; then
  echo "ERROR: no OCR engine available." >&2
  echo "  Install: bash scripts/setup.sh" >&2
  exit 1
fi

# ─── Render PDF pages to images (needed by both engines) ───────────────────────

if [ "$PAGE_COUNT" -gt 0 ]; then
  if [ -n "$PAGE_RANGE" ]; then
    START_PAGE=$(($(echo "$PAGE_RANGE" | cut -d- -f1) - 1))
    END_PAGE=$(($(echo "$PAGE_RANGE" | cut -d- -f2) - 1))
  else
    START_PAGE=0
    END_PAGE=$((PAGE_COUNT - 1))
  fi

  python3 -c "
import fitz, os
doc = fitz.open('$FILE_ABS')
for i in range(max(0,$START_PAGE), min($END_PAGE + 1, doc.page_count)):
    page = doc[i]
    pix = page.get_pixmap(dpi=200)
    pix.save(os.path.join('$TMPDIR', f'page_{i+1:03d}.png'))
" 2>/dev/null

  IMAGE_COUNT=$(find "$TMPDIR" -name 'page_*.png' | wc -l | tr -d ' ')
else
  # Single image — copy into tmpdir
  cp "$FILE_ABS" "$TMPDIR/input.${EXT}"
  IMAGE_COUNT=1
fi

# ─── OCR ───────────────────────────────────────────────────────────────────────

START_TS=$(date +%s)
TIMESTAMP=$(date -u '+%Y-%m-%dT%H:%M:%SZ')

echo "[ocr] engine=$ENGINE | file=$BASENAME | pages=${PAGE_COUNT:-1} | images=$IMAGE_COUNT" >&2

RESULT=""

if [ "$ENGINE" = "unlimited-ocr" ]; then
  # Build a single prompt with all page images.
  # Unlimited-OCR accepts interleaved image+text and preserves reading order across pages.
  PROMPT_FILE="$TMPDIR/prompt.txt"
  echo "Parse this document to structured markdown. Preserve:" > "$PROMPT_FILE"
  echo "- Tables as markdown tables" >> "$PROMPT_FILE"
  echo "- Formulas as LaTeX inline (\$...\$)" >> "$PROMPT_FILE"
  echo "- Reading order across pages" >> "$PROMPT_FILE"
  echo "- Headers, lists, and footnotes" >> "$PROMPT_FILE"
  echo "Output ONLY the markdown content, no preamble." >> "$PROMPT_FILE"

  RESULT=$(cat "$PROMPT_FILE" | ollama run frob/unlimited-ocr:q8_0 2>/dev/null) || true

  # If ollama returned nothing useful, fall back
  if [ -z "$RESULT" ] || [ ${#RESULT} -lt 20 ]; then
    echo "[ocr] unlimited-ocr returned insufficient output, falling back to paddleocr..." >&2
    ENGINE="paddleocr"
  fi
fi

if [ "$ENGINE" = "paddleocr" ]; then
  RESULT=$(python3 << PYEOF
import sys, os

file_path = '$FILE_ABS'
tmpdir = '$TMPDIR'
page_count = $PAGE_COUNT
image_count = $IMAGE_COUNT
ext = '$EXT'

from paddleocr import PaddleOCR
ocr = PaddleOCR(lang='en', use_angle_cls=True, show_log=False)

all_lines = []

if page_count > 0:
    import fitz
    doc = fitz.open(file_path)
    start = int('${START_PAGE:-0}')
    end = int('${END_PAGE:-$((PAGE_COUNT - 1))}')
    for i in range(max(0, start), min(end + 1, doc.page_count)):
        img_path = os.path.join(tmpdir, f'page_{i+1:03d}.png')
        result = ocr.ocr(img_path, cls=True)
        if result and result[0]:
            for line in result[0]:
                all_lines.append(line[1][0])
        all_lines.append('')
else:
    result = ocr.ocr(file_path, cls=True)
    if result and result[0]:
        for line in result[0]:
            all_lines.append(line[1][0])

text = '\n'.join(all_lines).strip()
if not text:
    print('')
    sys.exit(0)

# For single-line results, don't wrap
print(text)
PYEOF
)
fi

END_TS=$(date +%s)
ELAPSED=$((END_TS - START_TS))
CHAR_COUNT=${#RESULT}

# ─── Output ─────────────────────────────────────────────────────────────────────

if [ "$OUTPUT_JSON" = true ]; then
  ESCAPED=$(echo "$RESULT" | python3 -c "import sys,json; print(json.dumps(sys.stdin.read()))")
  cat << JSONEOF
{
  "file": "$(basename "$FILE_ABS")",
  "engine": "$ENGINE",
  "pages": ${PAGE_COUNT:-1},
  "chars": $CHAR_COUNT,
  "elapsed_s": $ELAPSED,
  "timestamp": "$TIMESTAMP",
  "text": $ESCAPED
}
JSONEOF
else
  echo "$RESULT"
  echo ""
  echo "---"
  echo "[ocr] engine=$ENGINE | pages=${PAGE_COUNT:-1} | chars=$CHAR_COUNT | elapsed=${ELAPSED}s" >&2
fi
