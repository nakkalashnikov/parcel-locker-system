import sys
from pathlib import Path

from repository_files import list_repository_files
from rules import find_all_violations


def main():
    root = Path(__file__).resolve().parents[2]
    files = list_repository_files(root)
    violations = find_all_violations(files, root)
    for violation in violations:
        print(violation.replace(str(root) + "/", ""))
    print(f"Checked {len(files)} files, found {len(violations)} violations")
    return 1 if violations else 0


if __name__ == "__main__":
    sys.exit(main())
