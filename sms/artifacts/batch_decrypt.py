"""Sequential numbered exports; receipts deduplicate by encrypted archive SHA-256."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def batch(input_dir, output_dir, decrypt):
    input_dir.mkdir(parents=True, exist_ok=True)
    output_dir.mkdir(parents=True, exist_ok=True)
    # OS lock releases on crash; prevents two batches choosing the same number.
    with (output_dir / ".batch.lock").open("a+b") as lock:
        lock.seek(0)
        lock.write(b"0")
        lock.flush()
        lock.seek(0)
        if os.name == "nt":
            import msvcrt

            msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
        else:
            import fcntl

            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        known = set()
        numbers = []
        for folder in output_dir.iterdir():
            if folder.is_dir() and folder.name.isdecimal():
                numbers.append(int(folder.name))
                receipt = folder / "metadata.json"
                if receipt.exists():
                    info = json.loads(receipt.read_text(encoding="utf-8"))
                    target = folder / "inbox.jsonl"
                    if target.exists() and digest(target) == info.get("plaintext_sha256"):
                        known.add(info["archive_sha256"])
        next_id = max(numbers, default=0) + 1
        success = skipped = failed = 0
        for archive in sorted(input_dir.iterdir(), key=lambda path: path.name.lower()):
            if not archive.is_file() or archive.suffix.lower() != ".zip":
                continue
            try:
                archive_hash = digest(archive)
                if archive_hash in known:
                    skipped += 1
                    print("SKIP", archive.name)
                    continue
                # Stage under output so final directory rename is on the same filesystem.
                with tempfile.TemporaryDirectory(prefix=".pending-", dir=output_dir) as temporary:
                    stage = Path(temporary)
                    source = stage / "input"
                    source.mkdir()
                    copied = source / "archive.zip"
                    shutil.copyfile(archive, copied)
                    if digest(copied) != archive_hash:
                        raise RuntimeError("Archive changed during copy; retry later")
                    result = stage / "result"
                    result.mkdir()
                    decrypt(source, result)
                    plain = result / "archive.jsonl"
                    if not plain.is_file():
                        raise RuntimeError("No decrypted output")
                    plain.rename(result / "inbox.jsonl")
                    info = {
                        "id": next_id,
                        "source_filename": archive.name,
                        "archive_sha256": archive_hash,
                        "plaintext_sha256": digest(result / "inbox.jsonl"),
                    }
                    (result / "metadata.json").write_text(
                        json.dumps(info, indent=2), encoding="utf-8"
                    )
                    result.rename(output_dir / str(next_id))
                known.add(archive_hash)
                print("OK", archive.name, "->", str(next_id) + "/inbox.jsonl")
                next_id += 1
                success += 1
            except Exception as error:
                failed += 1
                print("FAILED", archive.name, str(error))
        print(f"{success} decrypted; {skipped} skipped; {failed} failed.")
        return failed


def main():
    parser = argparse.ArgumentParser()
    for name in ["runner", "key", "input", "output"]:
        parser.add_argument("--" + name, required=True)
    args = parser.parse_args()

    def decrypt(source, output):
        result = subprocess.run(
            [args.runner, "decrypt", args.key, str(source), str(output)],
            capture_output=True,
            text=True,
        )
        if result.returncode:
            raise RuntimeError("Decryption failed (wrong key or invalid archive)")

    raise SystemExit(bool(batch(Path(args.input), Path(args.output), decrypt)))


if __name__ == "__main__":
    main()
