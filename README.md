# arcofobl_ocr

OCR wiring harness for Khameini Bridge — Baidu Unlimited-OCR + PaddleOCR integration.  
Automated document parsing pipeline for email attachments, Feishu screenshots, and on-demand CLI OCR.

## Overview

Two complementary OCR engines, auto-routed by document type:

| | Unlimited-OCR | PaddleOCR |
|---|---|---|
| **License** | MIT | Apache 2.0 |
| **Architecture** | VLM (3B params, 500M active) | Detection → Recognition pipeline |
| **Best for** | Multi-page PDFs, tables, formulas, mixed layouts | Single images, receipts, CJK text, batch processing |
| **Runtime** | GPU (ollama, ~8 GB VRAM) | CPU (pip install) |
| **Output** | Structured Markdown with reading order | Plain text with bbox coordinates |
| **Speed** | 35-40s per multi-page doc (flat throughput) | Fast per-page, scales linearly |
| **OmniDocBench** | 93.92% (SOTA) | Competitive, stronger on CJK + vertical text |

## Quick Start

```bash
# 1. Install dependencies
bash scripts/setup.sh

# 2. Run OCR on any document
bash scripts/ocr.sh ~/Desktop/contract.pdf
bash scripts/ocr.sh ~/Desktop/screenshot.png
bash scripts/ocr.sh ~/Desktop/report.pdf --json --pages 1-10
```

## Engines

### Unlimited-OCR (MIT)

Baidu's June 2026 release. 3B-parameter VLM built on DeepSeek-OCR with **Reference Sliding Window Attention (R-SWA)** — constant KV cache throughout decoding means 40-page PDFs parse in one pass with no throughput degradation.

- [Research report](docs/unlimited-ocr-research.md) — benchmarks, architecture, trade-offs
- Pulled via ollama: `ollama run frob/unlimited-ocr:q8_0`

### PaddleOCR (Apache 2.0)

Baidu's mature pipeline-based OCR toolkit. PP-OCRv6 (June 2026) handles 50 languages without model switching. PP-StructureV3 outputs structured Markdown/JSON with fine-grained table cell coordinates.

- Install: `pip3 install paddleocr`

## Wiring Plan

The full integration (not in this repo — implemented in khameini-bridge `cron/jobs/`):

```
┌─────────────────────────────────────────┐
│  INPUT CHANNELS                         │
│  Email attachments / Feishu images / CLI│
└──────────────────┬──────────────────────┘
                   │
    ┌──────────────┴──────────────┐
    │                             │
┌───┴────────┐          ┌─────────┴──────┐
│ Multi-page │          │ Single image / │
│ PDF (>2pp) │          │ Screenshot     │
└───┬────────┘          └─────────┬──────┘
    │                             │
    ▼                             ▼
┌────────────┐          ┌───────────────┐
│ Unlimited  │          │ PaddleOCR     │
│ OCR        │          │ (CPU)         │
│ (ollama)   │          │               │
└─────┬──────┘          └───────┬───────┘
      │                         │
      └──────────┬──────────────┘
                 │
          Structured text
          (Markdown / JSON)
                 │
    ┌────────────┼────────────┐
    │            │            │
    ▼            ▼            ▼
  Engram      Appendix     Feishu
  brain       generator    digest
```

### Integration points (in khameini-bridge)

1. **`cron/jobs/engram-extract-emails.sh`** — add OCR pass for image-based email attachments  
2. **`cron/jobs/feishu-digest.sh`** — OCR screenshots shared in group chats before LLM extraction  
3. **`scripts/ocr.sh`** (this repo) — on-demand CLI, symlink into `~/bin/`  

## Files

```
arcofobl_ocr/
├── README.md                    # This file
├── scripts/
│   ├── ocr.sh                   # One-shot CLI OCR with auto-engine routing
│   └── setup.sh                 # Dependency installer
└── docs/
    └── unlimited-ocr-research.md # Deep-dive on Unlimited-OCR
```

## License

MIT — same as Unlimited-OCR. PaddleOCR is Apache 2.0 (compatible, permissive).
