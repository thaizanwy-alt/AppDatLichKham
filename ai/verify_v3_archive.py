"""Offline V3 archive preflight. Never imports Torch or executes archive content."""
import argparse
import hashlib
import json
import ntpath
from pathlib import Path
import stat
import tempfile
import zipfile

BACKUP = "bf41018d81fa38a0b018a5fc3e2ab7a87a9d9f863303288608afaf25b0dc44db"
BUNDLE = "164e9016f848dad19d03895409f49e71392393804fadec83fe7c64b66ac1ec14"
BEST = "0cc3ace906f6b02f0b4ad363928d4540fe702ef3485e719be24f0c7fea778cdc"
MEMBER = "runs/finetune-v3/best.pt"


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def safe_members(z):
    seen = set()
    entries = z.infolist()
    require(0 < len(entries) <= 500 and sum(i.file_size for i in entries) <= 512 << 20,
            "SIZE_OR_COUNT")
    for info in entries:
        name = info.filename
        parts = name.removesuffix("/").split("/")
        require(info.orig_filename == name and "\\" not in name and
                all(p and not p.endswith((" ", ".")) and ":" not in p and
                    not ntpath.isreserved(p) for p in parts), "UNSAFE_PATH")
        require(stat.S_IFMT(info.external_attr >> 16) in
                (0, stat.S_IFREG, stat.S_IFDIR) and not info.flag_bits & 1, "SPECIAL_ENTRY")
        key = name.removesuffix("/").casefold()
        require(key not in seen, "DUPLICATE")
        seen.add(key)
    return entries


def verify(stream, expected):
    stream.seek(0)
    digest = hashlib.file_digest(stream, "sha256").hexdigest()
    require(digest == expected, "ARCHIVE_SHA256")
    with zipfile.ZipFile(stream) as z:
        entries = safe_members(z)
        if expected == BACKUP:
            require(len(entries) == 27 and MEMBER in z.namelist(), "INVENTORY")
        require(z.testzip() is None, "CRC")
        hashes = {}
        for entry in entries:
            if not entry.is_dir():
                with z.open(entry) as src:
                    hashes[entry.filename] = hashlib.file_digest(src, "sha256").hexdigest()
        if expected == BACKUP:
            require(hashes[MEMBER] == BEST, "BEST_SHA256")
        return {"archive_sha256": digest, "entries": len(entries), "sha256": hashes}


def extract(stream, report, parent):
    parent = parent.resolve(strict=True)
    require(not parent.is_relative_to(Path(__file__).resolve().parents[1]), "OUTSIDE_REPO_REQUIRED")
    target = Path(tempfile.mkdtemp(prefix="verified-", dir=parent))
    with zipfile.ZipFile(stream) as z:
        for entry in safe_members(z):
            if entry.is_dir():
                continue
            dest = target / entry.filename
            dest.parent.mkdir(parents=True, exist_ok=True)
            require(dest.resolve().is_relative_to(target), "UNSAFE_PATH")
            data = z.read(entry)
            require(hashlib.sha256(data).hexdigest() == report["sha256"][entry.filename],
                    "CONTENT_CHANGED")
            with dest.open("xb") as f:
                f.write(data)
    return str(target)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("kind", choices=["backup", "bundle"])
    parser.add_argument("archive", type=Path)
    parser.add_argument("--extract-under", type=Path)
    args = parser.parse_args()
    with args.archive.open("rb") as stream:
        report = verify(stream, BACKUP if args.kind == "backup" else BUNDLE)
        if args.extract_under:
            report["directory"] = extract(stream, report, args.extract_under)
    print(json.dumps(report, indent=2))
