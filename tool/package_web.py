"""Package the local Flutter renderer, SQLite and bundled assets for offline use."""
import gzip
import hashlib
import mimetypes
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "app/build/web"
BOUNDARY = b"SimpleMoneyOfflineBundle"


def package():
    bootstrap = (BUILD / "flutter_bootstrap.js").read_text(encoding="utf-8")
    if '"useLocalCanvasKit":true' not in bootstrap:
        raise SystemExit("Build with --no-web-resources-cdn before packaging.")
    files = {BUILD / name for name in (
        "main.dart.wasm", "main.dart.mjs", "main.dart.js",
        "flutter_bootstrap.js", "flutter.js", "drift_worker.js",
        "sqlite3.wasm", "manifest.json", "smooth-wheel.js", "offline-loader.js",
        "favicon.png", "version.json",
    )}
    for directory in ("assets", "icons"):
        files.update(p for p in (BUILD / directory).rglob("*") if p.is_file())
    for renderer in ("canvaskit", "skwasm", "skwasm_heavy"):
        for extension in ("js", "wasm"):
            files.update((BUILD / "canvaskit").rglob(f"{renderer}.{extension}"))

    # Standard multipart files can be decoded by the browser's FormData API.
    temp = BUILD / "offline-bundle.tmp"
    with temp.open("wb") as raw, gzip.GzipFile(filename="", fileobj=raw, mode="wb",
                                               compresslevel=6, mtime=0) as archive:
        for path in sorted(files):
            name = path.relative_to(BUILD).as_posix()
            mime = {".js": "text/javascript", ".mjs": "text/javascript",
                    ".wasm": "application/wasm"}.get(
                path.suffix, mimetypes.guess_type(name)[0] or "application/octet-stream")
            data = path.read_bytes()
            if b"\r\n--" + BOUNDARY in data or any(c in name for c in '"\r\n'):
                raise ValueError(f"Invalid multipart entry: {name}")
            archive.write(b"--" + BOUNDARY + b"\r\n")
            archive.write((f'Content-Disposition: form-data; name="{name}"; filename="asset"\r\n'
                           f"Content-Type: {mime}\r\n\r\n").encode())
            archive.write(data)
            archive.write(b"\r\n")
        archive.write(b"--" + BOUNDARY + b"--\r\n")
    digest = hashlib.sha256(temp.read_bytes()).hexdigest()
    bundle = BUILD / f"offline-{digest}.gz"
    temp.replace(bundle)
    index = BUILD / "index.html"
    html = (ROOT / "app/web/index.html").read_text(encoding="utf-8")
    # Keep Flutter's generated base href, including subdirectory deployments.
    import re
    base = re.search(r'<base href="([^"]*)">', index.read_text(encoding="utf-8")).group(1)
    html = html.replace("$FLUTTER_BASE_HREF", base).replace(
        'name="simplemoney-offline" content="disabled"',
        'name="simplemoney-offline" content="enabled"')
    worker = (ROOT / "tool/offline-worker.template.js").read_text(encoding="utf-8")
    release = hashlib.sha256((digest + html + worker).encode()).hexdigest()
    html = html.replace("</head>", f'<meta name="simplemoney-release" content="{release}">\n</head>')
    index.write_text(html, encoding="utf-8")
    worker = worker.replace("__OFFLINE_RELEASE__", release)
    worker = worker.replace("__BUNDLE_SHA256__", digest).replace(
        "__BUNDLE_BYTES__", str(bundle.stat().st_size))
    (BUILD / "offline-worker.js").write_text(worker, encoding="utf-8")
    print(f"Offline bundle: {len(files)} assets, {bundle.stat().st_size / 1048576:.1f} MiB")


if __name__ == "__main__":
    package()
