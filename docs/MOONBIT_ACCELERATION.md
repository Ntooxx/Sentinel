# MoonBit Acceleration & Zero-Pyodide Web App

Sentinel 2.0 keeps its core philosophy — **local-only, zero runtime dependencies, full JSON contract compatibility** — while solving its two real-world performance bottlenecks using a single shared **MoonBit** core (`moonbit/core/`) compiled to both **native** and **WebAssembly**.

---

## 1. The Two Bottlenecks Solved

1. **Large-repository cold scan (CLI)**
   - Before: `~7.60 s` on 10,007 files and `~16.20 s` on 25,007 files in pure Python (`tools/gen_repo.py` + `tools/benchmark.py` on Windows 11, Python 3.12).
   - Phase 1 profiling showed **64.6%** of cold-scan time went into `inspect_candidate` (Python GIL contention on `ast.parse`/`ast.walk` + regex + double `open()` per file) and **21.9%** into `discover()` (redundant `Path.stat()` syscalls after `os.scandir`).
2. **In-browser Web Demo (`web/index.html`)**
   - Before: required downloading **Pyodide v0.26.4** + Python stdlib + `sqlite3` (**~20+ MB** download, **3–6 seconds** cold boot).

---

## 2. Architecture: One MoonBit Core, Two Targets

```text
moonbit/
├── core/                  # Pure, zero-I/O, deterministic analysis & scoring
│   ├── sha256.mbt         # Pure MoonBit SHA-256
│   ├── patterns.mbt       # Secret, dangerous-call, debug, TODO & line scanners
│   ├── python_analyzer.mbt# Single-pass Python symbols, complexity & imports (+ AST fallback flag)
│   ├── brace_analyzer.mbt # JS / TS / Go / Rust function & cyclomatic complexity analyzer
│   ├── json_out.mbt       # Compact JSON serializer
│   └── scorer.mbt         # In-memory repo scorer (vendor exclusion, cycles, broken MD links, Top-5 actions)
├── cli/                   # Native accelerator (--target native -> 238 KB binary)
│   ├── fs_native.c        # Single-syscall fopen/fread/fclose reader
│   └── main.mbt           # Batch stdin -> JSONL stdout worker
└── wasm/                  # Browser engine (--target wasm -> 48 KB .wasm)
    └── main.mbt           # Linear-memory JS bridge (alloc_buf / run_analyze / result_byte)
```

- **CLI integration (`src/sentinel2/_moonbit.py`)**: transparently offloads eligible Python files to parallel MoonBit native workers, with **automatic fallback to pure Python** if the native binary is absent or `SENTINEL_DISABLE_MOONBIT=1` is set.
- **Discovery optimization (`src/sentinel2/discover.py`)**: reuses `DirEntry.stat(follow_symlinks=False)` captured during `os.scandir`, eliminating 10k–25k redundant `stat()` syscalls on Windows.
- **Standalone local Web App (`dist/sentinel-app.html`)**: embeds `web/pkg/sentinel.wasm` (48.0 KB) as base64 into a single **287 KB** HTML file that runs directly from `file://` with zero server, zero Python, and zero Pyodide.

---

## 3. Verified Benchmarks (Before vs After)

### CLI Cold Scan (Windows 11, Python 3.12, `tools/benchmark.py`)

| Workload | Pure Python | MoonBit Native + Optimized `discover()` | Speedup |
| --- | ---: | ---: | ---: |
| **10,007 files — Cold (`wall_ms`)** | `7,597.3 ms` (`7.60 s`) | **`1,442.2 ms` (`1.44 s`)** | **5.27×** |
| **10,007 files — Cold (`scan_ms`)** | `7,370 ms` (`7.37 s`) | **`1,239 ms` (`1.24 s`)** | **5.95×** |
| **25,007 files — Cold (`wall_ms`)** | `16,202.1 ms` (`16.20 s`) | **`3,499.8 ms` (`3.50 s`)** | **4.63×** |
| **25,007 files — Cold (`scan_ms`)** | `15,949 ms` (`15.95 s`) | **`3,237 ms` (`3.24 s`)** | **4.93×** |
| **25,007 files — Warm (incremental)** | — | **`1,374.5 ms`** (`1,132 ms` scan, 25,007 cached) | — |
| **25,007 files — Report-only** | — | **`122.6 ms`** | — |

### Browser Web App (Pyodide vs MoonBit WASM)

| Metric | Pyodide v0.26.4 | MoonBit WASM (`sentinel.wasm`) | Improvement |
| --- | ---: | ---: | ---: |
| **Runtime payload** | `~20+ MB` (+ `282.7 KB` bundle) | **`48.0 KB`** (`287 KB` standalone HTML) | **>400× smaller** |
| **Cold boot time** | `3,000–6,000 ms` | **`1–2 ms`** | **>1,500× faster** |
| **Real repo: `Ntooxx/Arkhim` (91 files, 48.5k lines)** | — | **`84 ms`** scan | — |
| **Real repo: `torvalds/linux` (7,662 files, 920.3k lines)** | — | **`804 ms`** scan (~1.14M lines/sec) | — |

### Accuracy & Parity
- **JSON parity (`repo_10k` & `Sentinel`)**: **diff = 0** on `summary`, `dimensions`, `metrics`, `architecture`, and `actions` between pure Python and MoonBit native.
- **Test suite**: `111 passed, 1 skipped` on `python -m pytest -q -m "not perf"`.

---

## 4. Screenshots

### Standalone Local Web App (`dist/sentinel-app.html`)
![Sentinel MoonBit WASM Web App](demo/sentinel-webapp.png)

### Interactive HTML Report (Language Breakdown, Top 5 Fix First, Live Filters, JSON/Markdown Export)
![Sentinel MoonBit WASM Rich HTML Report](demo/sentinel-wasm-report.png)

---

## 5. Rebuild Commands

```bash
# 1. Build MoonBit native CLI accelerator (238 KB)
cd moonbit
moon build --target native --release --package sentinel/core/cli

# 2. Build MoonBit WASM module (48 KB)
moon build --target wasm --release --package sentinel/core/wasm
cp _build/wasm/release/build/wasm/wasm.wasm ../web/pkg/sentinel.wasm

# 3. Build standalone local HTML app (dist/sentinel-app.html, works from file://)
cd ..
python tools/build_web_bundle.py --standalone
```
