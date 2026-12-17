#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Sync and verify the moonlit-witch Live2D assets used by Inkfly."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import sys
from pathlib import Path, PurePosixPath
from typing import Iterator

MANIFEST_NAME = "manifest.sha256.json"
DEFAULT_SOURCE = Path(r"D:\antigrativy\moonlit-witch-live2d\dist")
DEFAULT_DEST = Path(__file__).resolve().parents[2] / "app" / "assets" / "inkfly" / "live2d"

EXCLUDED_NAMES = {".ds_store", "thumbs.db", "desktop.ini"}
EXCLUDED_SUFFIXES = (".map", ".tmp", ".bak")
HEX_DIGITS = frozenset("0123456789abcdef")


def is_excluded(rel: Path) -> bool:
    name = rel.name.lower()
    return (
        name in EXCLUDED_NAMES
        or name.endswith(EXCLUDED_SUFFIXES)
        or any(part.lower() == "__pycache__" for part in rel.parts[:-1])
    )


def iter_asset_files(root: Path) -> Iterator[tuple[Path, Path]]:
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = sorted(d for d in dirnames if d.lower() != "__pycache__")
        base = Path(dirpath)
        for name in sorted(filenames):
            path = base / name
            rel = path.relative_to(root)
            if not path.is_file():
                continue
            # The manifest is generated at dest, so it is never an input asset.
            if rel.as_posix() == MANIFEST_NAME or is_excluded(rel):
                continue
            yield rel, path


def sha256_and_size(path: Path) -> tuple[str, int]:
    digest = hashlib.sha256()
    size = 0
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
            size += len(chunk)
    return digest.hexdigest(), size


def write_manifest(dest: Path, records: list[dict]) -> Path:
    manifest = {
        "version": 1,
        "totalFiles": len(records),
        "totalBytes": sum(record["bytes"] for record in records),
        "files": records,
    }
    manifest_path = dest / MANIFEST_NAME
    with manifest_path.open("w", encoding="utf-8", newline="\n") as handle:
        json.dump(manifest, handle, ensure_ascii=False, indent=2)
        handle.write("\n")
    return manifest_path


def run_sync(source: Path, dest: Path) -> int:
    if not source.is_dir():
        print(f"ERROR: 源目录不存在或不是目录: {source}", file=sys.stderr)
        return 1
    if not (source / "index.html").is_file():
        print(f"ERROR: 源目录缺少 index.html: {source}", file=sys.stderr)
        return 1

    source_resolved = source.resolve()
    dest_resolved = dest.resolve()
    if (
        source_resolved == dest_resolved
        or source_resolved in dest_resolved.parents
        or dest_resolved in source_resolved.parents
    ):
        print("ERROR: --source 与 --dest 不能相同或互相包含", file=sys.stderr)
        return 1

    if dest.is_symlink() or (dest.exists() and not dest.is_dir()):
        dest.unlink()
    elif dest.exists():
        shutil.rmtree(dest)
    dest.mkdir(parents=True)

    records = []
    for rel, source_path in iter_asset_files(source):
        dest_path = dest / rel
        dest_path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source_path, dest_path)
        digest, size = sha256_and_size(dest_path)
        records.append(
            {
                "path": rel.as_posix(),
                "sha256": digest,
                "bytes": size,
            }
        )

    records.sort(key=lambda record: record["path"])
    manifest_path = write_manifest(dest, records)
    total_bytes = sum(record["bytes"] for record in records)
    print(
        f"Synced {len(records)} files, {total_bytes} bytes "
        f"({total_bytes / (1024 * 1024):.2f} MB)"
    )
    print(f"Manifest: {manifest_path}")
    return 0


def is_valid_manifest_path(value: object) -> bool:
    if not isinstance(value, str) or not value or value == MANIFEST_NAME:
        return False
    if value.startswith("/") or "\\" in value:
        return False
    posix = PurePosixPath(value)
    return value == posix.as_posix() and ".." not in posix.parts and value != "."


def validate_manifest(data: object) -> tuple[dict[str, dict], list[str]]:
    if not isinstance(data, dict):
        return {}, ["manifest 根节点必须是 JSON 对象"]

    errors: list[str] = []
    if type(data.get("version")) is not int or data.get("version") != 1:
        errors.append("version 必须为 1")
    if type(data.get("totalFiles")) is not int or data.get("totalFiles") < 0:
        errors.append("totalFiles 必须是非负整数")
    if type(data.get("totalBytes")) is not int or data.get("totalBytes") < 0:
        errors.append("totalBytes 必须是非负整数")

    entries: dict[str, dict] = {}
    files = data.get("files")
    if not isinstance(files, list):
        errors.append("files 必须是列表")
        files = []

    for index, item in enumerate(files):
        if not isinstance(item, dict):
            errors.append(f"files[{index}] 必须是对象")
            continue

        path = item.get("path")
        digest = item.get("sha256")
        size = item.get("bytes")
        valid = True
        if not is_valid_manifest_path(path):
            errors.append(f"files[{index}].path 不是合法的相对 posix 路径")
            valid = False
        if (
            not isinstance(digest, str)
            or len(digest) != 64
            or any(ch not in HEX_DIGITS for ch in digest)
        ):
            errors.append(f"files[{index}].sha256 必须是 64 位小写十六进制")
            valid = False
        if type(size) is not int or size < 0:
            errors.append(f"files[{index}].bytes 必须是非负整数")
            valid = False

        if valid:
            if path in entries:
                errors.append(f"files 中存在重复 path: {path}")
            else:
                entries[path] = item

    return entries, errors


def run_check(dest: Path) -> int:
    if not dest.is_dir():
        print(f"ERROR: 目标目录不存在或不是目录: {dest}", file=sys.stderr)
        return 1

    failures: list[str] = []
    if not (dest / "index.html").is_file():
        failures.append("index.html 不存在")

    manifest_path = dest / MANIFEST_NAME
    entries: dict[str, dict] = {}
    manifest_ok = False
    if not manifest_path.is_file():
        failures.append(f"{MANIFEST_NAME} 不存在")
    else:
        try:
            with manifest_path.open("r", encoding="utf-8") as handle:
                data = json.load(handle)
        except (OSError, UnicodeError, json.JSONDecodeError) as exc:
            failures.append(f"{MANIFEST_NAME} 无法解析: {exc}")
        else:
            entries, errors = validate_manifest(data)
            if errors:
                failures.extend(errors)
            else:
                manifest_ok = True

    if manifest_ok:
        total_files = data["totalFiles"]
        total_bytes = data["totalBytes"]
        if total_files != len(entries):
            failures.append(
                f"totalFiles 不一致: manifest={total_files}, files={len(entries)}"
            )
        listed_bytes = sum(entry["bytes"] for entry in entries.values())
        if total_bytes != listed_bytes:
            failures.append(
                f"totalBytes 不一致: manifest={total_bytes}, files={listed_bytes}"
            )

        disk_files = {rel.as_posix(): path for rel, path in iter_asset_files(dest)}
        manifest_paths = set(entries)
        disk_paths = set(disk_files)

        for rel in sorted(manifest_paths - disk_paths):
            failures.append(f"缺失文件: {rel}")
        for rel in sorted(disk_paths - manifest_paths):
            failures.append(f"多余文件: {rel}")

        for rel in sorted(manifest_paths & disk_paths):
            digest, size = sha256_and_size(disk_files[rel])
            entry = entries[rel]
            if size != entry["bytes"]:
                failures.append(
                    f"字节数不一致: {rel} "
                    f"(manifest={entry['bytes']}, disk={size})"
                )
            if digest != entry["sha256"]:
                failures.append(
                    f"sha256 不一致: {rel} "
                    f"(manifest={entry['sha256']}, disk={digest})"
                )

    if failures:
        print("校验失败:", file=sys.stderr)
        for failure in failures:
            print(f"  - {failure}", file=sys.stderr)
        return 1

    total_bytes = data["totalBytes"]
    print(
        f"OK: {len(entries)} files, {total_bytes} bytes "
        f"({total_bytes / (1024 * 1024):.2f} MB)"
    )
    print(f"Manifest: {manifest_path}")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Sync and verify Inkfly Live2D assets.")
    parser.add_argument(
        "--source",
        type=Path,
        default=DEFAULT_SOURCE,
        help=f"Live2D dist source directory (default: {DEFAULT_SOURCE})",
    )
    parser.add_argument(
        "--dest",
        type=Path,
        default=DEFAULT_DEST,
        help=f"Inkfly Live2D destination directory (default: {DEFAULT_DEST})",
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help=f"Only verify the destination against {MANIFEST_NAME}.",
    )
    args = parser.parse_args()
    if args.check:
        return run_check(args.dest)
    return run_sync(args.source, args.dest)


if __name__ == "__main__":
    sys.exit(main())

# ~ Inkfly
