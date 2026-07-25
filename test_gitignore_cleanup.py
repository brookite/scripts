"""Behavior tests for gitignore_cleanup."""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

from gitignore_cleanup import find_ignored_paths


class FindIgnoredPathsTests(unittest.TestCase):
    """Verify files are selected according to the supplied .gitignore."""

    def test_honors_negated_patterns_and_collapses_ignored_directories(self) -> None:
        """A regression where negation or nested ignored entries are mishandled is caught."""
        with tempfile.TemporaryDirectory() as temporary_directory:
            root = Path(temporary_directory)
            ignore_file = root / ".gitignore"
            ignore_file.write_text("*.log\n!important.log\ncache/\n", encoding="utf-8")
            (root / "debug.log").write_text("", encoding="utf-8")
            (root / "important.log").write_text("", encoding="utf-8")
            (root / "cache").mkdir()
            (root / "cache" / "nested.txt").write_text("", encoding="utf-8")
            (root / "kept.txt").write_text("", encoding="utf-8")

            ignored_paths = find_ignored_paths(root, ignore_file)

            self.assertEqual([Path("cache"), Path("debug.log")], ignored_paths)

    def test_never_returns_git_metadata_or_the_ignore_file(self) -> None:
        """A regression that permits metadata or rules to be trashed is caught."""
        with tempfile.TemporaryDirectory() as temporary_directory:
            root = Path(temporary_directory)
            ignore_file = root / ".gitignore"
            ignore_file.write_text(".git/\n.gitignore\n*.tmp\n", encoding="utf-8")
            (root / ".git").mkdir()
            (root / ".git" / "config").write_text("", encoding="utf-8")
            (root / "removable.tmp").write_text("", encoding="utf-8")

            ignored_paths = find_ignored_paths(root, ignore_file)

            self.assertEqual([Path("removable.tmp")], ignored_paths)


if __name__ == "__main__":
    unittest.main()
