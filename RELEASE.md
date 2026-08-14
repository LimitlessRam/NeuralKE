# NeuralKE Releases

> **Status: Beta** — NeuralKE is under active development. APIs, storage format, and UI may change between releases. Use for evaluation and early adoption; back up your Application Support data before upgrading.

## v0.1.0-beta (2026-08-11)

First public open-source beta under the **MIT License**.

### Highlights

- Native SwiftUI RAG workbench for macOS 14+ (Apple Silicon recommended)
- Isolated **workspaces** — separate document indexes and chat history
- Multiformat ingestion: PDF, Word (DocX), Markdown, plain text, source/config files, ePub
- Folder import and **drag-and-drop** onto the Documents pane
- Semantic, paragraph-aware chunking with configurable size and overlap
- Local embeddings via Apple **NaturalLanguage** (sentence → word → hashing fallback)
- Hybrid retrieval: cosine similarity + SQLite **FTS5 / BM25**, tunable α
- Optional generative answers through **Ollama** on loopback only (`127.0.0.1` / `localhost` / `::1`)
- Default model `gemma4:e4b` with fuzzy tag matching and `/api/chat` + `/api/generate` fallback
- Extractive synthesis when no LLM is configured or the local call fails
- Markdown answers: headings, lists, fenced code, tables, quotes, sources
- Context Inspector with hybrid / vector / keyword scores, source Reveal in Finder, prompt and sampling controls
- Index Audit: counts, storage, embedding dimension, database path, installed Ollama models
- Zero cloud APIs / no telemetry

### Download

| Asset | Platform | Notes |
|-------|----------|--------|
| `NeuralKE-0.1.0-beta-macos-arm64.zip` | macOS 14+ (Apple Silicon) | Unzip, then **right-click → Open** on first launch (ad-hoc signed) |

### Install from release zip

```bash
unzip NeuralKE-0.1.0-beta-macos-arm64.zip
# First launch: right-click NeuralKE.app → Open
# Or:
cp -R NeuralKE.app /Applications/
```

### Build from source

```bash
git clone https://github.com/LimitlessRam/NeuralKE.git
cd NeuralKE
chmod +x scripts/build_app.sh
./scripts/build_app.sh
open dist/NeuralKE.app
```

### Known limitations (beta)

- Whisper / audio ingestion is not implemented
- Not Developer ID signed or notarized (Gatekeeper may warn)
- Schema and preference keys may change before 1.0
- Hybrid ranking and chunking defaults are still being tuned
- Vector search is brute-force over the workspace (fine for personal corpora; not a large-scale ANN index)

### Data location

```
~/Library/Application Support/NeuralKE/
  neuralke.sqlite
  embeddings/*.f32
  preferences.json
```

### License

MIT — see [LICENSE](LICENSE).
