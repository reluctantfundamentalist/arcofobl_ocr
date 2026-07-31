#!/bin/bash
# setup.sh — Install OCR dependencies
#
# Two engines:
#   1. Unlimited-OCR (MIT) — multi-page PDFs via ollama, ~4 GB download (GPU)
#   2. PaddleOCR (Apache 2.0) — single images, CPU (~200 MB pip install)

set -e

echo "=== arcofobl_ocr setup ==="
echo ""

# ─── PyMuPDF (already installed globally, verify) ──────────────────────────────

echo "[1/3] Checking PyMuPDF (PDF → image rendering)..."
python3 -c "import fitz; print(f'  ✓ PyMuPDF {fitz.version[0]}')" 2>/dev/null || {
  echo "  Installing PyMuPDF..."
  pip3 install PyMuPDF
}
echo ""

# ─── PaddleOCR (CPU OCR for single images) ─────────────────────────────────────

echo "[2/3] Checking PaddleOCR..."
python3 -c "import paddleocr; print('  ✓ PaddleOCR installed')" 2>/dev/null || {
  echo "  Installing PaddleOCR (~200 MB, this may take a minute)..."
  pip3 install paddleocr
  python3 -c "import paddleocr; print('  ✓ PaddleOCR installed')"
}
echo ""

# ─── Unlimited-OCR via ollama (GPU OCR for multi-page PDFs) ─────────────────────

echo "[3/3] Checking Unlimited-OCR (ollama)..."
if command -v ollama &>/dev/null; then
  if ollama list 2>/dev/null | grep -q 'unlimited-ocr'; then
    echo "  ✓ Unlimited-OCR already pulled"
  else
    echo "  Pulling frob/unlimited-ocr:q8_0 (~4 GB, this may take several minutes)..."
    ollama pull frob/unlimited-ocr:q8_0
    echo "  ✓ Unlimited-OCR pulled"
  fi
else
  echo "  ⚠ ollama not found — skipping Unlimited-OCR"
  echo "    Install ollama: https://ollama.com"
  echo "    Then run: ollama pull frob/unlimited-ocr:q8_0"
fi

echo ""
echo "=== Setup complete ==="
echo ""
echo "Quick test:"
echo "  bash scripts/ocr.sh ~/Desktop/some-document.pdf"
echo "  bash scripts/ocr.sh ~/Desktop/screenshot.png"
