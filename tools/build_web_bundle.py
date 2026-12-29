"""Build the standalone local Sentinel 2.0 Web App with embedded MoonBit WASM.

Produces a single self-contained HTML file (default: ``dist/sentinel-app.html``)
that works directly via ``file://`` with zero server, zero Python, and zero
Pyodide. Users just open the HTML file in any browser, drop a folder / .zip or
enter a GitHub ``owner/repo``, and run the 38 KB MoonBit WASM engine locally.

Usage:
    python tools/build_web_bundle.py --standalone
    python tools/build_web_bundle.py --wasm web/pkg/sentinel.wasm --out dist/sentinel-app.html
"""

from __future__ import annotations

import argparse
import base64
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
MARKER = "<!-- SENTINEL_BUNDLE_MARKER -->"


def build_standalone(
    source_html: Path,
    wasm_path: Path,
    out_html: Path,
) -> int:
    """Inline *wasm_path* as base64 into *source_html* so it runs from file://."""
    if not wasm_path.is_file():
        raise SystemExit(
            f"MoonBit WASM not found: {wasm_path}\n"
            "Build it first with: cd moonbit && moon build --target wasm --release --package sentinel/core/wasm"
        )
    page = source_html.read_text(encoding="utf-8")
    if MARKER not in page:
        raise SystemExit(f"{source_html} has no {MARKER}")

    wasm_bytes = wasm_path.read_bytes()
    b64 = base64.b64encode(wasm_bytes).decode("ascii")
    script = (
        '<script id="sentinel-wasm-inline">'
        f'window.__SENTINEL_WASM_B64__="{b64}";'
        "</script>"
    )
    out_html.parent.mkdir(parents=True, exist_ok=True)
    out_html.write_text(page.replace(MARKER, script, 1), encoding="utf-8")
    return out_html.stat().st_size


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--standalone",
        action="store_true",
        help="Build the self-contained local HTML app in dist/sentinel-app.html.",
    )
    parser.add_argument(
        "--html",
        default=str(REPO_ROOT / "web" / "index.html"),
        help="Source HTML template (default: web/index.html).",
    )
    parser.add_argument(
        "--wasm",
        default=str(REPO_ROOT / "web" / "pkg" / "sentinel.wasm"),
        help="Compiled MoonBit WASM file (default: web/pkg/sentinel.wasm).",
    )
    parser.add_argument(
        "--out",
        default=str(REPO_ROOT / "dist" / "sentinel-app.html"),
        help="Output standalone HTML path (default: dist/sentinel-app.html).",
    )
    args = parser.parse_args(argv)

    out_path = Path(args.out)
    wasm_path = Path(args.wasm)
    size = build_standalone(Path(args.html), wasm_path, out_path)
    print(
        f"Built standalone local app: {out_path} ({size / 1024:.1f} KB total, "
        f"embedded WASM: {wasm_path.stat().st_size / 1024:.1f} KB)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
