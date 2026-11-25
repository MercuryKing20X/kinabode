#!/usr/bin/env python3
"""Read a Kinabode memory box without opening the game."""

import argparse
import json
from pathlib import Path
import re
import sys
from zipfile import ZipFile

BOX_BYTES = 64 * 1024 * 1024
ROW_BYTES = 128 * 1024
MONTH = re.compile(r"experiences/[0-9]{4}-(0[1-9]|1[0-2])\.jsonl")


def read_box(path):
    if path.is_dir():
        paths = [path / "identity.json", *sorted((path / "experiences").glob("*.jsonl"))]
        total = 0
        for item in paths:
            if item.is_symlink() or not item.resolve().is_relative_to(path.resolve()):
                raise ValueError("linked member")
            if item.parent != path and not MONTH.fullmatch(item.relative_to(path).as_posix()):
                continue
            total += item.stat().st_size
            if total > BOX_BYTES or item.name == "identity.json" and item.stat().st_size > ROW_BYTES:
                raise ValueError("size limit exceeded")
            yield item.relative_to(path).as_posix(), item.read_bytes()
        return
    with ZipFile(path) as archive:
        infos = archive.infolist()
        if len(infos) > 4096 or sum(info.file_size for info in infos) > BOX_BYTES:
            raise ValueError("archive limit exceeded")
        names = set()
        for info in infos:
            name = info.filename
            if name in names:
                raise ValueError("duplicate member")
            names.add(name)
            if name == "identity.json" or MONTH.fullmatch(name):
                if name == "identity.json" and info.file_size > ROW_BYTES:
                    raise ValueError("identity too large")
                yield name, archive.read(info)


def entries(path):
    identity = None
    rows = []
    ids = set()
    for name, data in read_box(path):
        if name == "identity.json":
            identity = json.loads(data)
            continue
        for line in data.splitlines():
            if len(line) > ROW_BYTES:
                raise ValueError("oversized row")
            row = json.loads(line)
            if not isinstance(row, dict) or row.get("version") != 1:
                raise ValueError("unsupported experience version")
            if not isinstance(row.get("id"), str) or row["id"] in ids:
                raise ValueError("duplicate or invalid experience ID")
            ids.add(row["id"])
            rows.append(row)
    if not isinstance(identity, dict) or identity.get("version") != 1:
        raise ValueError("missing or unsupported identity")
    if not isinstance(identity.get("resident_id"), str) or any(
        row.get("resident_id") != identity["resident_id"] for row in rows
    ):
        raise ValueError("resident mismatch")
    return rows


def text(row):
    entry = row["entry"]
    return str(entry["params"].get("localized", {}).get("en", entry["text"]))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("box", type=Path, help="resident folder or ZIP with identity.json at its root")
    parser.add_argument("command", choices=("list", "search", "card"))
    parser.add_argument("query", nargs="?", default="")
    args = parser.parse_args()
    try:
        rows = entries(args.box)
        query = args.query.casefold()
        if args.command == "search":
            rows = [row for row in rows if query in json.dumps(row, ensure_ascii=False).casefold()]
        if args.command == "card":
            rows = [row for row in rows if row["entry"]["layer"] in ("facts", "about_you")]
            rows.sort(key=lambda row: (
                query in text(row).casefold(), row["importance"], row["occurred_at"], row["id"]
            ), reverse=True)
            card = {"experiences": []}
            for row in rows[:8]:
                item = {"id": row["id"], "text": text(row)[:240], "activity": row["activity"]}
                card["experiences"].append(item)
                if len(json.dumps(card, ensure_ascii=False, separators=(",", ":"))) > 2400:
                    card["experiences"].pop()
            print(json.dumps(card, ensure_ascii=False, separators=(",", ":")))
        else:
            for row in sorted(rows, key=lambda row: (row["occurred_at"], row["id"])):
                print(json.dumps(row, ensure_ascii=False))
    except (KeyError, TypeError, ValueError, OSError) as exc:
        parser.exit(1, f"{exc}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
