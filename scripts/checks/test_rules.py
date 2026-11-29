import tempfile
import unittest
from pathlib import Path

from comment_scanner import find_comment_lines
from rules import find_json_violations, find_length_violations, find_link_violations, find_namespace_violations


class CommentScannerTest(unittest.TestCase):
    def test_finds_line_and_block_comments_in_cpp(self):
        self.assertEqual(find_comment_lines("int a;\n// note\nint b; /* more */\n", ".cpp"), [2, 3])

    def test_finds_javadoc(self):
        self.assertEqual(find_comment_lines("/**\n * doc\n */\nclass A {}\n", ".java"), [1])

    def test_ignores_markers_inside_literals(self):
        source = 'auto url = "http://example.pl/*x*/";\nchar q = \'"\';\nauto s = "a\\"//b";\n'
        self.assertEqual(find_comment_lines(source, ".cpp"), [])

    def test_ignores_raw_strings_and_text_blocks(self):
        self.assertEqual(find_comment_lines('auto r = R"x(// no " here)x";\n', ".cpp"), [])
        self.assertEqual(find_comment_lines('var t = """\n// no\n""";\n', ".java"), [])

    def test_digit_separator_does_not_hide_a_comment(self):
        self.assertEqual(find_comment_lines("int n = 1'000'000; // big\n", ".cpp"), [1])

    def test_finds_sql_comments_even_inside_function_bodies(self):
        source = "SELECT 1;\n-- a\nCREATE FUNCTION f() RETURNS INT AS $$\n/* b */ SELECT 1;\n$$ LANGUAGE sql;\n"
        self.assertEqual(find_comment_lines(source, ".sql"), [2, 4])

    def test_ignores_dashes_inside_sql_strings(self):
        self.assertEqual(find_comment_lines("\\echo '--- step'\nSELECT 'it''s -- fine';\n", ".sql"), [])


class RuleTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.root = Path(self.directory.name)

    def tearDown(self):
        self.directory.cleanup()

    def write(self, name, content):
        path = self.root / name
        path.write_text(content, encoding="utf-8")
        return path

    def test_file_must_stay_under_350_lines(self):
        allowed = self.write("allowed.cpp", "x\n" * 349)
        rejected = self.write("rejected.cpp", "x\n" * 350)
        self.assertEqual(find_length_violations([allowed]), [])
        self.assertEqual(len(find_length_violations([rejected])), 1)

    def test_namespace_directive_is_rejected_only_in_headers(self):
        header = self.write("a.hpp", "using namespace std;\n")
        source = self.write("a.cpp", "using namespace std;\n")
        self.assertEqual(len(find_namespace_violations([header, source])), 1)

    def test_invalid_json_is_reported(self):
        self.assertEqual(len(find_json_violations([self.write("a.json", "{,}")])), 1)

    def test_only_broken_relative_links_are_reported(self):
        self.write("there.md", "")
        page = self.write("page.md", "[a](there.md#part) [b](missing.md) [c](https://example.pl) [d](#local)")
        violations = find_link_violations([page], self.root)
        self.assertEqual(len(violations), 1)
        self.assertIn("missing.md", violations[0])


if __name__ == "__main__":
    unittest.main()
