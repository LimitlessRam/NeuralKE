# NeuralKE — On-Device Neural Knowledge Engine

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Status: Beta](https://img.shields.io/badge/status-beta-orange.svg)](RELEASE.md)
[![Platform](https://img.shields.io/badge/platform-macOS%2014%2B-blue.svg)](#requirements)
[![Release](https://img.shields.io/github/v/release/LimitlessRam/NeuralKE?include_prereleases)](https://github.com/LimitlessRam/NeuralKE/releases)

> **Beta software.** NeuralKE is open source and under active development. Features, on-disk format, and UI may change. Feedback and PRs welcome.

Native **macOS 14+** Retrieval-Augmented Generation (RAG) workbench.  
Document parsing, semantic chunking, embeddings, hybrid search, and (optional) LLM inference all run **on this Mac**. There are **no cloud APIs and no telemetry**.

## What it does

Import PDFs, Word files, Markdown, source code, or ePub into isolated workspaces. NeuralKE chunks and embeds them locally, then answers questions from your index — either with a **local Ollama** model on `127.0.0.1`, or with an **extractive** synthesis that never leaves the machine.

## Features

### Ingestion

- **Formats:** PDF (PDFKit), Word (`.docx` / `.doc` via OOXML), Markdown, plain text (`.txt`, `.rtf`, `.csv`, `.tsv`, `.log`), ePub, and source / config files
- **Code & config:** Swift, Python, JS/TS, Go, Rust, Java/Kotlin, C/C++/Obj-C, Ruby, PHP, C#, SQL, HTML/CSS, JSON, YAML, TOML, XML, plist, shell, Gradle, CMake, Makefile, and more
- **Folders:** recursive import from the file picker or drag-and-drop; hidden files skipped
- **Security-scoped** access so files dropped from Finder stay readable
- Per-document status: pending → indexing → **Ready** / **Failed**, with re-index, remove, and Reveal in Finder

### Chunking & embeddings

- Paragraph-aware windows with configurable size (256–2048 tokens) and overlap
- Markdown heading paths stored on chunks; oversized paragraphs hard-split at whitespace
- Dense vectors via Apple **NaturalLanguage** sentence embeddings (word vectors if sentence embeddings are unavailable)
- Long-text window averaging; hashing-trick bag-of-words as a last-resort fallback
- L2-normalized `.f32` files per chunk under Application Support

### Hybrid retrieval

- **Vector:** brute-force cosine over the workspace
- **Keyword:** SQLite **FTS5** with Porter tokenizer and **BM25** ranking
- Lexical-overlap fallback if FTS returns nothing
- Fusion: `score = α · vector + (1 − α) · keyword` (default α = 0.65, adjustable)
- Configurable top-K (1–20)

### Chat & generation

- Isolated chat history per workspace (persisted in SQLite)
- Three backends: **Auto** (Ollama if reachable), **Ollama (localhost)**, **Extractive (no LLM)**
- Ollama only on `127.0.0.1` / `localhost` / `::1` — non-local hosts are blocked
- `/api/chat` with `/api/generate` fallback; `think: false` so thinking models (Gemma 4, Qwen 3, …) return content instead of an empty body
- Fuzzy model match (`gemma4` → `gemma4:e4b`); default model `gemma4:e4b`, else first installed model
- Extractive synthesis from retrieved passages if Ollama is down or unused
- Native Markdown rendering: headings, lists, fenced code (copy), GFM tables, blockquotes, bold/italic/strike/links
- Per-answer **sources** with hybrid score, preview, and Reveal in Finder
- Copy, copy as Markdown, raw/rendered toggle, regenerate, edit & resend
- Suggestion chips, on-device thinking indicator, ⌘↵ to send

### Workspaces & UI

- Multiple workspaces — each has its own documents, embeddings, FTS index, and chat
- Create, rename, delete; a default workspace is created on first launch
- Four panes: **Chat**, **Documents**, **Context Inspector**, **Index Audit**
- Context Inspector: system prompt, temperature, top-K, hybrid α, plus every retrieved chunk with hybrid / vector / keyword scores
- Index Audit: document/chunk counts, ready/failed/pending, storage size, embedding dimension, backend (NL vs hashing), database path, installed Ollama models
- Glass SwiftUI workbench, hidden title bar, system light/dark, Reduce Motion

### Privacy

- No hosted LLM vendors, no accounts, no analytics
- Embeddings and the SQLite index never leave the Mac
- Optional LLM traffic is loopback-only
- Suitable baseline for NDA / data-locality workflows (validate with counsel for regulated deployments)

## Requirements

- macOS 14 Sonoma or later (Apple Silicon recommended)
- Swift 5.9+ / Xcode Command Line Tools
- Optional: [Ollama](https://ollama.com) and a local model

```bash
# Recommended default (matches NeuralKE settings)
ollama pull gemma4:e4b

# Also works — NeuralKE will pick the first installed model if the configured name is missing
ollama pull llama3.2
```

## Install (beta)

Download the latest **pre-release** from [GitHub Releases](https://github.com/LimitlessRam/NeuralKE/releases), unzip, then **right-click → Open** on first launch (ad-hoc signed; Gatekeeper may warn).

Or build from source below.

## Build & run

```bash
git clone https://github.com/LimitlessRam/NeuralKE.git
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

1. **Import** files or folders (Documents pane, drag-and-drop, or ⌘O).
2. Wait until each card shows **Ready**.
3. **Ask** in Chat (⌘1). Retrieved chunks drive the answer.
4. Open **Context** (⌘3) to inspect scores, sources, and the system prompt.
5. Open **Index** (⌘4) for audit metrics and the on-disk data location.

### Keyboard shortcuts

| Shortcut | Action |
|---|---|
| ⌘O | Import documents or folders |
| ⌘⇧N | New workspace |
| ⌘⇧K | Clear chat in the current workspace |
| ⌘1 / ⌘2 / ⌘3 / ⌘4 | Chat / Documents / Context / Index |
| ⌘↵ | Send message |

Settings (Ollama URL, model picker, chunk size, overlap, top-K, hybrid α, temperature, system prompt) live in **NeuralKE → Settings**.

## Data location

```
~/Library/Application Support/NeuralKE/
  neuralke.sqlite          # workspaces, documents, chunks, FTS5, chats
  embeddings/*.f32         # dense vectors, one file per chunk
  preferences.json         # chunking, retrieval, prompt, backend
```

Deleting a document or workspace also removes its embedding files.

## Architecture

```
SwiftUI workbench (Chat · Documents · Context · Index)
        │
        ▼
Parse (PDFKit / unzip DocX+ePub / UTF-8 text)
        │
        ▼
Semantic chunker  →  Apple NL embeddings  →  SQLite WAL + FTS5
        │
        ▼
Hybrid search   score = α·cosine + (1−α)·BM25
        │
        ▼
Ollama on 127.0.0.1   or   extractive synthesis
```

## Roadmap

| Phase | Status |
|---|---|
| Phase 1 — Core engine & ingestion | ✅ SwiftUI, SQLite, PDF/MD/text/code/DocX/ePub, embeddings, local gen |
| Phase 2 — UX & hybrid search | ✅ Context inspector, hybrid BM25+vector, drag-and-drop, Markdown chat, workspaces |
| Phase 2 — Whisper audio | ⏳ Planned (WhisperKit) — not in this beta |
| Phase 3 — Distribution | ⏳ Developer ID + Sparkle; current builds are ad-hoc signed |

See [RELEASE.md](RELEASE.md) for version history and known beta limitations.

## Contributing

Issues and pull requests are welcome while the project is in beta. Please open an issue before large design changes.

## License

This project is open source under the [MIT License](LICENSE).

Copyright © 2026 Ramesh Alla.
