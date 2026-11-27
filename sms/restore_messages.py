"""Restore one decrypted SMS artifact to a connected Android device.

The script temporarily installs a debug-only SMS-role helper because Android
allows only the selected default SMS app to write to the system SMS provider.
Message bodies are never printed and the transferred plaintext is deleted by
the helper after import.
"""

from __future__ import annotations

import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
from typing import Any


HERE = Path(__file__).resolve().parent
DECRYPTED = HERE / "artifacts" / "decrypted"
ANDROID_PROJECT = HERE / "smscollector"
HELPER_PROJECT = HERE / "restore-helper"
PACKAGE = "com.aash591.smsrestore"
COMPONENT = f"{PACKAGE}/.MainActivity"
ROLE = "android.app.role.SMS"
INPUT_NAME = "restore.jsonl"
STATUS_NAME = "restore-status.json"


def find_adb() -> str:
    found = shutil.which("adb")
    if found:
        return found
    local = os.environ.get("LOCALAPPDATA")
    if local:
        candidate = Path(local) / "Android" / "Sdk" / "platform-tools" / "adb.exe"
        if candidate.is_file():
            return str(candidate)
    raise FileNotFoundError("adb was not found on PATH or in the default Android SDK location")


def run(command: list[str], *, data: bytes | None = None, check: bool = True) -> subprocess.CompletedProcess[bytes]:
    return subprocess.run(command, input=data, capture_output=True, check=check)


def adb(adb_path: str, serial: str, *args: str, check: bool = True) -> subprocess.CompletedProcess[bytes]:
    return run([adb_path, "-s", serial, *args], check=check)


def output(result: subprocess.CompletedProcess[bytes]) -> str:
    return result.stdout.decode("utf-8", errors="replace").strip()


def connected_devices(adb_path: str) -> list[str]:
    text = output(run([adb_path, "devices"]))
    devices = []
    for line in text.splitlines()[1:]:
        fields = line.split()
        if len(fields) >= 2 and fields[1] == "device":
            devices.append(fields[0])
    return devices


def select_device(adb_path: str, requested: str | None) -> str:
    devices = connected_devices(adb_path)
    if requested:
        if requested not in devices:
            raise RuntimeError(f"Device {requested!r} is not connected and authorized")
        return requested
    if not devices:
        raise RuntimeError("No authorized Android device is connected")
    if len(devices) > 1:
        joined = "\n  ".join(devices)
        raise RuntimeError(f"More than one device is connected; pass --serial:\n  {joined}")
    return devices[0]


def resolve_source(value: str) -> Path:
    supplied = Path(value).expanduser()
    candidates = [supplied]
    if not supplied.is_absolute():
        candidates.extend([Path.cwd() / supplied, DECRYPTED / supplied])
    target = next((item.resolve() for item in candidates if item.exists()), None)
    if target is None:
        raise FileNotFoundError(f"SMS artifact not found: {value}")
    if target.is_dir():
        for filename in ("all_sms.jsonl", "inbox.jsonl"):
            candidate = target / filename
            if candidate.is_file():
                return candidate
        raise FileNotFoundError(f"No all_sms.jsonl or inbox.jsonl in {target}")
    return target


def optional_int(row: dict[str, Any], name: str) -> int | None:
    value = row.get(name)
    if value is None:
        return None
    if isinstance(value, bool) or not isinstance(value, int):
        raise ValueError(f"{name} must be an integer or null")
    return value


def normalize(source: Path) -> tuple[bytes, int, dict[int, int]]:
    normalized: list[str] = []
    counts: dict[int, int] = {}
    with source.open("r", encoding="utf-8-sig") as stream:
        for line_number, line in enumerate(stream, 1):
            if not line.strip():
                continue
            try:
                raw = json.loads(line)
                if not isinstance(raw, dict):
                    raise ValueError("row must be a JSON object")
                address = raw.get("address", raw.get("sender"))
                body = raw.get("body")
                date_ms = raw.get("dateMs", raw.get("receivedAtMs"))
                kind = raw.get("type", 1)
                if not isinstance(address, str) or not address:
                    raise ValueError("address/sender must be a non-empty string")
                if not isinstance(body, str):
                    raise ValueError("body must be a string")
                if isinstance(date_ms, bool) or not isinstance(date_ms, int) or date_ms <= 0:
                    raise ValueError("dateMs/receivedAtMs must be a positive integer")
                if isinstance(kind, bool) or not isinstance(kind, int) or kind not in range(1, 7):
                    raise ValueError("type must be an integer from 1 through 6")
                item: dict[str, Any] = {
                    "address": address,
                    "body": body,
                    "dateMs": date_ms,
                    "type": kind,
                }
                for field in ("dateSentMs", "read", "seen"):
                    value = optional_int(raw, field)
                    if value is not None:
                        item[field] = value
                normalized.append(json.dumps(item, ensure_ascii=False, separators=(",", ":")))
                counts[kind] = counts.get(kind, 0) + 1
            except (json.JSONDecodeError, ValueError) as error:
                raise ValueError(f"Invalid {source.name} line {line_number}: {error}") from error
    if not normalized:
        raise ValueError(f"No messages found in {source}")
    return ("\n".join(normalized) + "\n").encode("utf-8"), len(normalized), counts


def verify_metadata(source: Path) -> None:
    metadata_path = source.parent / "metadata.json"
    if not metadata_path.is_file():
        return
    metadata = json.loads(metadata_path.read_text(encoding="utf-8"))
    expected = metadata.get("sha256") or metadata.get("plaintext_sha256")
    if expected and sha256(source.read_bytes()).hexdigest().lower() != str(expected).lower():
        raise ValueError(f"SHA-256 does not match {metadata_path}")


def build_helper() -> Path:
    wrapper = ANDROID_PROJECT / ("gradlew.bat" if os.name == "nt" else "gradlew")
    environment = os.environ.copy()
    if not environment.get("JAVA_HOME") and not shutil.which("java"):
        candidates = [
            Path("D:/Program Files/Android/Android Studio/jbr"),
            Path("C:/Program Files/Android/Android Studio/jbr"),
        ]
        local = os.environ.get("LOCALAPPDATA")
        if local:
            candidates.append(Path(local) / "Programs" / "Android Studio" / "jbr")
        java_home = next((path for path in candidates if (path / "bin" / "java.exe").is_file()), None)
        if java_home:
            environment["JAVA_HOME"] = str(java_home)
    if not environment.get("ANDROID_HOME") and not environment.get("ANDROID_SDK_ROOT"):
        properties = ANDROID_PROJECT / "local.properties"
        if properties.is_file():
            for line in properties.read_text(encoding="utf-8").splitlines():
                if line.startswith("sdk.dir="):
                    sdk = line.partition("=")[2].replace("\\\\", "\\")
                    environment["ANDROID_HOME"] = sdk
                    break
    subprocess.run(
        [str(wrapper), "-p", str(HELPER_PROJECT), ":restore-app:assembleDebug"],
        cwd=ANDROID_PROJECT,
        env=environment,
        check=True,
    )
    apk = ANDROID_PROJECT / "restore-app" / "build" / "outputs" / "apk" / "debug" / "restore-app-debug.apk"
    if not apk.is_file():
        raise FileNotFoundError(f"Restore helper build did not produce {apk}")
    return apk


def role_holders(adb_path: str, serial: str) -> list[str]:
    result = adb(
        adb_path, serial, "shell", "cmd", "role", "get-role-holders",
        "--user", "0", ROLE, check=False,
    )
    if result.returncode == 0:
        return [line.strip() for line in output(result).splitlines() if line.strip()]
    # Android 13's role shell command can mutate holders but cannot list them.
    state = output(adb(adb_path, serial, "shell", "dumpsys", "role"))
    match = re.search(
        rf"name={re.escape(ROLE)}\s*[\r\n]+\s*holders=([^\r\n}}]+)", state,
    )
    if not match:
        return []
    return [holder.strip() for holder in match.group(1).split(",") if holder.strip()]


def wait_for_role(adb_path: str, serial: str, package: str, seconds: int) -> bool:
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if package in role_holders(adb_path, serial):
            return True
        time.sleep(1)
    return False


def obtain_role(adb_path: str, serial: str) -> None:
    direct = adb(
        adb_path, serial, "shell", "cmd", "role", "add-role-holder",
        "--user", "0", ROLE, PACKAGE, check=False,
    )
    if direct.returncode == 0 and wait_for_role(adb_path, serial, PACKAGE, 10):
        return
    adb(adb_path, serial, "shell", "am", "start", "-n", COMPONENT)
    print("On the device, select 'Simple Money SMS Restore' as the temporary SMS app.")
    if not wait_for_role(adb_path, serial, PACKAGE, 120):
        detail = (direct.stderr or direct.stdout).decode("utf-8", errors="replace").strip()
        raise RuntimeError(f"The SMS role was not granted within 120 seconds. {detail}")


def restore_role(adb_path: str, serial: str, previous: list[str]) -> bool:
    if previous:
        for package in previous:
            result = adb(
                adb_path, serial, "shell", "cmd", "role", "add-role-holder",
                "--user", "0", ROLE, package, check=False,
            )
            if result.returncode != 0:
                return False
        return wait_for_role(adb_path, serial, previous[0], 15)
    result = adb(
        adb_path, serial, "shell", "cmd", "role", "remove-role-holder",
        "--user", "0", ROLE, PACKAGE, check=False,
    )
    return result.returncode == 0


def read_status(adb_path: str, serial: str) -> dict[str, Any] | None:
    result = adb(
        adb_path, serial, "exec-out", "run-as", PACKAGE,
        "cat", f"files/{STATUS_NAME}", check=False,
    )
    if result.returncode != 0 or not result.stdout.strip():
        return None
    try:
        return json.loads(result.stdout.decode("utf-8"))
    except json.JSONDecodeError:
        return None


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Restore one folder/file from sms/artifacts/decrypted to Android.",
    )
    parser.add_argument("source", help="artifact folder name/path or a JSONL path")
    parser.add_argument("--serial", help="adb device serial (required when several are connected)")
    parser.add_argument("--dry-run", action="store_true", help="validate and summarize without changing a device")
    parser.add_argument("--yes", action="store_true", help="skip the interactive confirmation")
    parser.add_argument("--keep-helper", action="store_true", help="do not uninstall the temporary restore helper")
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    source = resolve_source(args.source)
    verify_metadata(source)
    payload, count, counts = normalize(source)
    print(f"Source: {source}")
    print(f"Messages: {count} (types: {counts})")
    print(f"Payload SHA-256: {sha256(payload).hexdigest()}")
    if args.dry_run:
        print("Dry run complete; no device was changed.")
        return

    adb_path = find_adb()
    serial = select_device(adb_path, args.serial)
    model = output(adb(adb_path, serial, "shell", "getprop", "ro.product.model"))
    api_text = output(adb(adb_path, serial, "shell", "getprop", "ro.build.version.sdk"))
    if not api_text.isdigit() or int(api_text) < 29:
        raise RuntimeError(f"Android 10 (API 29) or newer is required; device reported {api_text!r}")
    print(f"Target: {serial} ({model}, API {api_text})")
    if not args.yes:
        answer = input(f"Restore {count} messages to this device? Type RESTORE to continue: ")
        if answer != "RESTORE":
            raise SystemExit("Cancelled; no device changes were made.")

    apk = build_helper()
    previous: list[str] = []
    helper_installed = False
    role_restored = False
    try:
        previous = [holder for holder in role_holders(adb_path, serial) if holder != PACKAGE]
        adb(adb_path, serial, "install", "-r", str(apk))
        helper_installed = True
        obtain_role(adb_path, serial)
        adb(
            adb_path, serial, "shell", "run-as", PACKAGE,
            "rm", "-f", f"files/{STATUS_NAME}", check=False,
        )
        create_files = adb(
            adb_path, serial, "shell", "run-as", PACKAGE,
            "mkdir", "-p", "files", check=False,
        )
        if create_files.returncode != 0:
            raise RuntimeError("Could not create the restore helper's private files directory")
        remote_staging = f"/data/local/tmp/simple-money-sms-restore-{os.getpid()}.jsonl"
        local_staging: Path | None = None
        try:
            with tempfile.NamedTemporaryFile(
                prefix="simple-money-sms-restore-", suffix=".jsonl", delete=False,
            ) as temporary:
                temporary.write(payload)
                local_staging = Path(temporary.name)
            os.chmod(local_staging, 0o600)
            adb(adb_path, serial, "push", str(local_staging), remote_staging)
            adb(adb_path, serial, "shell", "chmod", "644", remote_staging)
            transfer = adb(
                adb_path, serial, "shell", "run-as", PACKAGE,
                "cp", remote_staging, f"files/{INPUT_NAME}", check=False,
            )
            if transfer.returncode != 0:
                raise RuntimeError(transfer.stderr.decode("utf-8", errors="replace").strip())
        finally:
            adb(adb_path, serial, "shell", "rm", "-f", remote_staging, check=False)
            if local_staging is not None:
                local_staging.unlink(missing_ok=True)
        size_check = adb(
            adb_path, serial, "exec-out", "run-as", PACKAGE,
            "wc", "-c", f"files/{INPUT_NAME}", check=False,
        )
        transferred_size = output(size_check).split(maxsplit=1)[0] if size_check.returncode == 0 else ""
        if transferred_size != str(len(payload)):
            raise RuntimeError(
                f"Restore payload transfer was incomplete: expected {len(payload)} bytes, got {transferred_size or 'unknown'}"
            )
        adb(
            adb_path, serial, "shell", "am", "start", "-S", "-n", COMPONENT,
            "--ez", "import", "true",
        )
        deadline = time.monotonic() + max(300, count // 5)
        status = None
        while time.monotonic() < deadline:
            status = read_status(adb_path, serial)
            if status and status.get("state") in {"complete", "failed"}:
                break
            time.sleep(1)
        if not status or status.get("state") not in {"complete", "failed"}:
            raise TimeoutError("Timed out waiting for the restore helper")
        if status["state"] == "failed":
            raise RuntimeError(f"Restore failed after {status.get('inserted', 0)} inserts: {status.get('error', 'unknown error')}")
        print(f"Restore complete: {status['inserted']} inserted, {status['skipped']} already present.")
    finally:
        if helper_installed:
            role_restored = restore_role(adb_path, serial, previous)
            if role_restored:
                print("Previous default SMS app restored.")
            else:
                print("WARNING: Could not restore the previous default SMS app automatically.", file=sys.stderr)
                adb(
                    adb_path, serial, "shell", "am", "start", "-a",
                    "android.settings.MANAGE_DEFAULT_APPS_SETTINGS", check=False,
                )
            if role_restored and not args.keep_helper:
                adb(adb_path, serial, "uninstall", PACKAGE, check=False)


if __name__ == "__main__":
    main()
