import subprocess
from pathlib import Path


def list_repository_files(root):
    output = subprocess.check_output(
        ["git", "-C", str(root), "ls-files", "-z", "--cached", "--others", "--exclude-standard"]
    )
    relative_paths = [entry for entry in output.decode("utf-8").split("\0") if entry]
    return [Path(root) / relative for relative in relative_paths if (Path(root) / relative).is_file()]
