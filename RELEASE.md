# NeuralKE Releases

> **Status: Beta** — NeuralKE is under active development. APIs, storage format, and UI may change between releases. Use for evaluation and early adoption; back up your Application Support data before upgrading.

## v0.1.0-beta (2026-08-11)

First public open-source beta under the **MIT License**.

### Highlights

- On-device RAG workbench for macOS 14+ (Apple Silicon recommended)
- Multiformat ingestion: PDF, DocX, Markdown, plain text, source code, ePub
- Local embeddings via Apple NaturalLanguage
- Hybrid search: cosine similarity + SQLite FTS5 / BM25
- Optional generative answers through local Ollama (loopback only)
- Extractive synthesis fallback when no LLM is configured
- Context inspector with scores, sources, and prompt controls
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

- Whisper / audio ingestion not yet implemented
- Not Developer ID signed or notarized (Gatekeeper may warn)
- Schema and preference keys may change before 1.0
- Hybrid ranking and chunking defaults are still being tuned

### Data location

```
~/Library/Application Support/NeuralKE/
```

### License

MIT — see [LICENSE](LICENSE).
