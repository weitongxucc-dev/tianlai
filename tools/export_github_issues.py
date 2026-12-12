"""Export a small, user-selected GitHub Issues list for Android text preview."""

import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys


def export(repository: str, output: Path) -> int:
    if (not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9_.-]{1,100}", repository)
            or repository.split("/")[1] in {".", ".."}):
        raise ValueError("Invalid repository")
    if output.suffix.lower() != ".txt":
        raise ValueError("Use a new .txt file")
    rows = json.loads(subprocess.run(
        ["gh", "issue", "list", "--repo", "github.com/" + repository,
         "--state", "open", "--limit", "20", "--json", "number,title,updatedAt"],
        check=True, capture_output=True, timeout=25,
        env={**os.environ, "GH_PROMPT_DISABLED": "1"},
    ).stdout)
    if not isinstance(rows, list) or len(rows) > 20:
        raise ValueError("Unexpected issue list")
    lines = [f"GitHub · {repository} · OPEN"]
    for row in rows:
        number = row["number"]
        if type(number) is not int or number < 1 or not isinstance(row["title"], str):
            raise ValueError("Invalid issue")
        title = " ".join(row["title"].split())
        lines.append(f"\n#{number} {title}\n{row['updatedAt']}  https://github.com/{repository}/issues/{number}")
    data = ("\n".join(lines) + "\n").encode("utf-8")
    if len(data) > 65536:
        raise ValueError("Export too large")
    with output.open("xb") as target:
        target.write(data)
    return len(rows)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("repository", help="owner/repo")
    parser.add_argument("output", type=Path, help="new .txt path")
    args = parser.parse_args()
    try:
        print(f"Exported {export(args.repository, args.output)} issues.")
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError):
        sys.exit("Export failed. Check gh access, owner/repo and a new .txt path.")
