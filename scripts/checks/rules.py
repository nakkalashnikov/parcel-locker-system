import json
import re
from pathlib import Path

from comment_scanner import find_comment_lines

COMMENT_FREE_SUFFIXES = {".cpp", ".hpp", ".h", ".inl", ".java", ".sql"}
LENGTH_LIMITED_SUFFIXES = COMMENT_FREE_SUFFIXES | {".py", ".sh", ".yml", ".yaml", ".ts", ".tsx", ".js", ".css"}
HEADER_SUFFIXES = {".hpp", ".h", ".inl"}
MAXIMUM_LINES_EXCLUSIVE = 350
NAMESPACE_DIRECTIVE = re.compile(r"^\s*using\s+namespace\s+std\s*;")
MARKDOWN_LINK = re.compile(r"\]\(\s*<?([^)\s>]+)>?(?:\s+\"[^\"]*\")?\s*\)")
EXTERNAL_PREFIXES = ("http://", "https://", "mailto:", "#")


def _read(path):
    return path.read_text(encoding="utf-8")


def find_comment_violations(files):
    return [
        f"{path}:{line}: comments are not allowed in source code"
        for path in files
        if path.suffix in COMMENT_FREE_SUFFIXES
        for line in find_comment_lines(_read(path), path.suffix)
    ]


def find_length_violations(files):
    violations = []
    for path in files:
        if path.suffix in LENGTH_LIMITED_SUFFIXES:
            line_count = len(_read(path).splitlines())
            if line_count >= MAXIMUM_LINES_EXCLUSIVE:
                violations.append(f"{path}: {line_count} lines, a file must stay under {MAXIMUM_LINES_EXCLUSIVE}")
    return violations


def find_namespace_violations(files):
    return [
        f"{path}:{number}: 'using namespace std' is not allowed in a header"
        for path in files
        if path.suffix in HEADER_SUFFIXES
        for number, line in enumerate(_read(path).splitlines(), start=1)
        if NAMESPACE_DIRECTIVE.match(line)
    ]


def find_json_violations(files):
    violations = []
    for path in files:
        if path.suffix == ".json":
            try:
                json.loads(_read(path))
            except json.JSONDecodeError as error:
                violations.append(f"{path}:{error.lineno}: invalid JSON, {error.msg}")
    return violations


def find_link_violations(files, root):
    violations = []
    for path in files:
        if path.suffix != ".md":
            continue
        for target in MARKDOWN_LINK.findall(_read(path)):
            if target.startswith(EXTERNAL_PREFIXES):
                continue
            file_part = target.split("#", 1)[0]
            base = Path(root) if file_part.startswith("/") else path.parent
            if not (base / file_part.lstrip("/")).exists():
                violations.append(f"{path}: broken link to {target}")
    return violations


def find_all_violations(files, root):
    return (
        find_comment_violations(files)
        + find_length_violations(files)
        + find_namespace_violations(files)
        + find_json_violations(files)
        + find_link_violations(files, root)
    )
