"""Optional MoonBit native accelerator for Sentinel 2.0 per-file analysis.

When the compiled MoonBit native binary is present, ``analyze_batch_native``
offloads file reading, SHA-256 hashing, Python symbol/import/complexity
extraction, and secret/dangerous/debug pattern scanning to native code across
multiple worker processes (bypassing Python's GIL and double-open I/O).

If the binary is absent or ``SENTINEL_DISABLE_MOONBIT=1`` is set, callers
automatically fall back to pure Python with zero behavioral difference.
"""

from __future__ import annotations

import json
import os
import subprocess
from collections.abc import Sequence
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Any

from .analyze import AnalysisError, FileAnalysis, SymbolFact

_BIN_CACHE: Path | None | bool = False


def find_native_binary() -> Path | None:
    """Return the path to the MoonBit native CLI binary if available."""
    global _BIN_CACHE
    if os.environ.get("SENTINEL_DISABLE_MOONBIT") == "1":
        return None
    if _BIN_CACHE is not False:
        return _BIN_CACHE if isinstance(_BIN_CACHE, Path) else None

    override = os.environ.get("SENTINEL_MOONBIT_BIN")
    if override:
        p = Path(override)
        _BIN_CACHE = p if p.is_file() else None
        return _BIN_CACHE

    repo_root = Path(__file__).resolve().parents[2]
    exe = "cli.exe" if os.name == "nt" else "cli"
    candidates = [
        repo_root / "moonbit" / "_build" / "native" / "release" / "build" / "cli" / exe,
        Path(__file__).resolve().parent / "bin" / exe,
    ]
    for path in candidates:
        if path.is_file():
            _BIN_CACHE = path
            return path
    _BIN_CACHE = None
    return None


def _is_eligible(candidate: Any) -> bool:
    """Only offload standard Python source/test files (non-manifest, non-doc)."""
    cls = candidate.classification
    if cls.is_doc or cls.is_config:
        return False
    name = candidate.path.rsplit("/", 1)[-1].lower()
    if name in {"setup.py", "setup.cfg", "pyproject.toml"}:
        return False
    return cls.language == "python" and (cls.is_source or cls.is_test)


def _run_chunk(binary: Path, chunk: Sequence[Any]) -> dict[str, FileAnalysis | AnalysisError]:
    lines: list[str] = []
    by_rel: dict[str, Any] = {}
    for candidate in chunk:
        cls = candidate.classification
        flags = (
            ("1" if cls.is_source else "0")
            + ("1" if cls.is_test else "0")
            + ("1" if cls.is_config else "0")
            + "0"
        )
        lines.append(
            f"{candidate.abspath}\t{candidate.path}\t{cls.language}\t{cls.role}\t"
            f"{int(candidate.size)}\t{int(candidate.mtime_ns)}\t{flags}"
        )
        by_rel[candidate.path] = candidate

    payload = "\n".join(lines) + "\n"
    proc = subprocess.run(
        [str(binary)],
        input=payload,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=False,
    )
    if proc.returncode != 0:
        return {}

    results: dict[str, FileAnalysis | AnalysisError] = {}
    for raw_line in proc.stdout.splitlines():
        if not raw_line:
            continue
        try:
            obj = json.loads(raw_line)
        except ValueError:
            continue
        rel = obj.get("path")
        cand = by_rel.get(rel)
        if cand is None:
            continue
        if obj.get("fallback"):
            continue
        if "error" in obj:
            results[rel] = AnalysisError(str(obj["error"]))
            continue
        symbols = [
            SymbolFact(
                name=s["name"],
                qualname=s["qualname"],
                kind=s["kind"],
                line=int(s["line"]),
                end_line=int(s["end_line"]),
                complexity=int(s["complexity"]),
                length=int(s["length"]),
            )
            for s in obj.get("symbols", ())
        ]
        imports = [(str(item[0]), str(item[1])) for item in obj.get("imports", ())]
        results[rel] = FileAnalysis(
            path=rel,
            language=obj["language"],
            role=obj["role"],
            size=int(obj["size"]),
            lines=int(obj["lines"]),
            mtime_ns=int(obj["mtime_ns"]),
            content_hash=obj.get("content_hash"),
            classification=cand.classification,
            parse_error=None,
            encoding_replaced=bool(obj.get("encoding_replaced", False)),
            todos=int(obj.get("todos", 0)),
            symbols=symbols,
            imports=imports,
            meta=obj.get("meta") or {},
            sampled=bool(obj.get("sampled", False)),
        )
    return results


def analyze_candidates_native(
    pending: Sequence[tuple[Any, Any, bool]],
) -> dict[str, FileAnalysis | AnalysisError]:
    """Analyze eligible candidates using parallel MoonBit native workers.

    Returns a mapping ``rel_path -> FileAnalysis | AnalysisError`` for files
    handled natively. Any file not in the returned dict falls back to Python.
    """
    binary = find_native_binary()
    if binary is None:
        return {}
    eligible = [cand for cand, _prev, _force in pending if _is_eligible(cand)]
    if len(eligible) < 50:
        # Subprocess spawn overhead isn't worth it for tiny incremental batches.
        return {}

    workers = min(8, max(1, os.cpu_count() or 4))
    chunk_size = max(1, (len(eligible) + workers - 1) // workers)
    chunks = [eligible[i : i + chunk_size] for i in range(0, len(eligible), chunk_size)]

    merged: dict[str, FileAnalysis | AnalysisError] = {}
    with ThreadPoolExecutor(max_workers=len(chunks)) as pool:
        for part in pool.map(lambda c: _run_chunk(binary, c), chunks):
            merged.update(part)
    return merged
