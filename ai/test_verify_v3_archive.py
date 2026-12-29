import hashlib
import io
import stat
import unittest
import zipfile
from verify_v3_archive import BACKUP, MEMBER, verify, safe_members


def pack(names):
    blob = io.BytesIO()
    with zipfile.ZipFile(blob, "w") as z:
        for name in names:
            z.writestr(name, b"unit-test-only")
    blob.seek(0)
    return blob


class ArchiveTests(unittest.TestCase):
    def test_wrong_hash_precedes_zip_parser(self):
        with self.assertRaisesRegex(ValueError, "ARCHIVE_SHA256"):
            verify(io.BytesIO(b"not an archive"), BACKUP)

    def test_nested_entries(self):
        blob = pack(["runs/", "runs/v3/config.json"])
        with zipfile.ZipFile(blob) as z:
            self.assertEqual(len(safe_members(z)), 2)

    def test_unsafe_paths(self):
        for name in ["../outside", "runs/./config", "/etc/file", "C:/path",
                     "runs\\bad", "runs/file:stream", "a/NUL.txt", "a/trailing."]:
            with self.subTest(name=name), zipfile.ZipFile(io.BytesIO(pack([name]).getvalue().replace(
                    b"runs/bad", b"runs\\bad"))) as z:
                with self.assertRaisesRegex(ValueError, "UNSAFE_PATH"):
                    safe_members(z)

    def test_case_collision(self):
        with zipfile.ZipFile(pack([MEMBER, MEMBER.upper()])) as z:
            with self.assertRaisesRegex(ValueError, "DUPLICATE"):
                safe_members(z)

    def test_link(self):
        link = zipfile.ZipInfo("nested/link")
        link.external_attr = stat.S_IFLNK << 16
        with zipfile.ZipFile(pack([link])) as z:
            with self.assertRaisesRegex(ValueError, "SPECIAL_ENTRY"):
                safe_members(z)

    def test_corrupt_member(self):
        raw = pack(["test"]).getvalue().replace(b"unit-test-only", b"Unit-test-only")
        with self.assertRaisesRegex(ValueError, "CRC"):
            verify(io.BytesIO(raw), hashlib.sha256(raw).hexdigest())

    def test_inventory_hashes(self):
        raw = pack(["test"]).getvalue()
        result = verify(io.BytesIO(raw), hashlib.sha256(raw).hexdigest())
        self.assertEqual(result["sha256"]["test"], hashlib.sha256(b"unit-test-only").hexdigest())
