# NeuralKE — On-Device Neural Knowledge Engine

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Status: Beta](https://img.shields.io/badge/status-beta-orange.svg)](RELEASE.md)
[![Platform](https://img.shields.io/badge/platform-macOS%2014%2B-blue.svg)](#requirements)

> **Beta software.** NeuralKE is open source and under active development. Features, on-disk format, and UI may change. Feedback and PRs welcome.

Native **macOS** Retrieval-Augmented Generation (RAG) workbench for Apple Silicon.  
All document parsing, embedding, indexing, retrieval, and (optional) LLM inference run **on-device** with **zero cloud APIs**.

## Features

| Capability | Implementation |
|---|---|
| Multiformat ingestion | PDF (PDFKit), DocX, Markdown, text, source code, ePub |
| Semantic chunking | Paragraph-aware windows with configurable overlap |
| Local embeddings | Apple **NaturalLanguage** sentence/word vectors |
| Vector + keyword search | Cosine similarity + SQLite **FTS5 / BM25** hybrid fusion |
| Storage | Local SQLite (WAL) under Application Support |
| Generative answers | Optional **Ollama** on `127.0.0.1` only |
| Offline fallback | Extractive synthesis from retrieved chunks |
| Context transparency | Inspector with scores, source links, prompt controls |
| Privacy | Loopback-only network policy; no telemetry |

## Requirements

- macOS 14+ (Apple Silicon recommended)
- Swift 5.9+ / Xcode Command Line Tools
- Optional: [Ollama](https://ollama.com) + a local model (`ollama pull llama3.2`)

## Install (beta release)

Download the latest **pre-release** from [GitHub Releases](https://github.com/LimitlessRam/NeuralKE/releases), unzip, then **right-click → Open** on first launch.

Or build from source (below).

## Build & Run

```bash
cd NeuralKE
chmod +x scripts/build_app.sh
./scripts/build_app.sh
open dist/NeuralKE.app
```

Debug run without packaging:

```bash
swift run NeuralKE
```

## Usage

1. **Import** PDFs, folders of code, contracts, or research notes (Documents tab or ⌘O).
2. Wait for local indexing (status chip → Ready).
3. **Ask** questions in Chat (⌘1). Retrieved chunks drive the answer.
4. Open **Context** (⌘3) to inspect every passage, hybrid/vector/keyword scores, and system prompt.
5. **Index** (⌘4) for audit metrics and data location.

## Data location

```
~/Library/Application Support/NeuralKE/
  neuralke.sqlite          # workspaces, docs, chunks, FTS, chats
  embeddings/*.f32         # dense vectors per chunk
  preferences.json
```

## Architecture

```
SwiftUI Workbench
      │
      ▼
Ingestion → Chunker → NL Embeddings → SQLite + FTS5
      │
      ▼
Hybrid Search (α·vector + (1−α)·BM25)
      │
      ▼
Ollama (localhost)  or  Extractive synthesis
```

## Privacy & compliance posture

- No hosted LLM vendors; no training-data leakage path.
- Ollama base URL must resolve to localhost / 127.0.0.1 / ::1.
- Suitable baseline for workflows constrained by NDA, HIPAA-style data locality, or IP isolation (validate with your counsel for regulated deployments).

## Roadmap

| Phase | Status |
|---|---|
| Phase 1 — Core engine & ingestion | ✅ SwiftUI, SQLite, PDF/MD/text/code/DocX, embeddings, local gen |
| Phase 2 — UX & hybrid search | ✅ Context inspector, hybrid BM25+vector, DnD, dark mode |
| Phase 2 — Whisper audio | ⏳ Stubbed for future WhisperKit |
| Phase 3 — Distribution | ⏳ Developer ID + Sparkle; beta builds are ad-hoc signed |

See [RELEASE.md](RELEASE.md) for version history and known beta limitations.

## Contributing

Issues and pull requests are welcome while the project is in beta. Please open an issue before large design changes.

## License

This project is open source under the [MIT License](LICENSE).

Copyright © 2026 Ramesh Alla.
