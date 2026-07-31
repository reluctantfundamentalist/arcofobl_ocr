# Baidu Unlimited-OCR — Research Notes

## Overview

Released June 22, 2026 under MIT license. 3B-parameter vision-language model for
one-shot long-horizon document parsing. Built on DeepSeek-OCR baseline.

**GitHub stars:** 20.8k (July 29, 2026)

## Architecture

- DeepEncoder + Mixture-of-Experts decoder (inherited from DeepSeek-OCR)
- 3B total params, only 500M active per token (MoE routing)
- 32,768 token context window
- **R-SWA (Reference Sliding Window Attention):** replaces every attention layer
  in the decoder. Keeps KV cache constant throughout decoding — solves the
  ballooning-cache problem that makes other VLM-OCR models choke on long docs.

## Benchmarks

| Benchmark | Score | Notes |
|---|---|---|
| OmniDocBench v1.5 | 93.23% | +6.22 over DeepSeek-OCR |
| OmniDocBench v1.6 | 93.92% | State-of-the-art |
| Long-doc consistency (40+ pp) | Edit distance < 0.11, 97% Distinct-35 | Flat throughput |
| Speed vs DeepSeek-OCR | ~35% faster on long docs | R-SWA advantage |

## Weaknesses

- **Vertical text:** 11.83% WER on vertical Japanese (PaddleOCR: 4.98% CER)
- **Historical docs:** 0.2987 CER on historical Latin, hallucinates characters
- **VRAM:** 7.2–10.1 GB GPU memory (q8_0 quant is 4.0 GB on disk)
- **Latency:** 35-40s per document, not suitable for real-time

## Output

Structured Markdown preserving:
- Tables (as markdown tables)
- Formulas (as LaTeX)
- Reading order across page boundaries
- Headers, lists, footnotes

## Deployment Options

| Platform | Command/Source |
|---|---|
| Ollama | `ollama pull frob/unlimited-ocr:q8_0` (4.0 GB) or `:f16` (6.7 GB) |
| Hugging Face GGUF | `ollama run hf.co/DevQuasar/baidu.Unlimited-OCR-GGUF:Q4_K_M` |
| vLLM | Hugging Face `baidu/Unlimited-OCR` |
| SGLang | Hugging Face `baidu/Unlimited-OCR` |
| llama.cpp | GGUF from DevQuasar or sahilchachra repos |

## vs PaddleOCR

| | Unlimited-OCR | PaddleOCR |
|---|---|---|
| Approach | End-to-end VLM | Detection → Recognition pipeline |
| Best for | Complex layouts, multi-page, tables/formulas | High-throughput, CJK, batch processing |
| Memory | 7-10 GB VRAM | 0 GB VRAM (CPU mode) |
| Speed | 35-40s/doc (constant) | Fast per-page (linear scaling) |
| Output | Markdown with structure | Plain text + bbox coordinates |
| License | MIT | Apache 2.0 |

## Key Insight

The two are complementary. Unlimited-OCR is the right tool for understanding a
document (structure, tables, reading order across pages). PaddleOCR is the right
tool for extracting text from many documents quickly (batch processing, CPU-only,
stronger CJK support).

## Sources

- Baidu Unlimited-OCR GitHub (PaddlePaddle org)
- OmniDocBench leaderboard (OpenDataLab)
- frob/unlimited-ocr on Ollama
- DevQuasar/baidu.Unlimited-OCR-GGUF on Hugging Face
