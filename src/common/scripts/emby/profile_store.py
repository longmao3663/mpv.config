"""Serialize profile writes across mpv processes without carrying login secrets."""

import fcntl
import json
import os
import sys
import tempfile
from pathlib import Path


def read_profiles(path):
    if not path.exists():
        return None
    with path.open(encoding="utf-8") as file:
        data = json.load(file)
    if not isinstance(data, dict) or not isinstance(data.get("accounts"), list):
        raise ValueError("invalid profile data")
    return data


def account_key(record):
    return record.get("provider", "emby"), record.get("base"), record.get("username")


def main(path, legacy):
    change = json.load(sys.stdin)
    record = change["record"]
    with path.with_suffix(".lock").open("a", encoding="utf-8") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        data = read_profiles(path) or read_profiles(legacy) or {"device": change["device"], "accounts": []}
        accounts = [entry for entry in data["accounts"]
                    if isinstance(entry, dict) and account_key(entry) != account_key(record)]
        if not change["remove"]:
            accounts.append(record)
        fd, temporary_path = tempfile.mkstemp(prefix="media-library-", dir=path.parent)
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as file:
                json.dump({"version": 1, "device": data["device"], "accounts": accounts}, file, ensure_ascii=False)
                file.flush()
                os.fsync(file.fileno())
            os.replace(temporary_path, path)
        finally:
            if os.path.exists(temporary_path):
                os.unlink(temporary_path)


if __name__ == "__main__":
    main(Path(sys.argv[1]), Path(sys.argv[2]))
