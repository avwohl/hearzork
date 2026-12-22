"""Run the ZWalker probe and verify three wins with local Zorkie builds."""

import os
import re
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile, is_zipfile

ROOT = Path(__file__).resolve().parents[1]
ZWALKER = ROOT.parent / "zwalker"
ZORKIE = ROOT.parent / "zorkie"
# Use the command sequence from zwalker/scripts/smoke_corpus.py.
PROBE = ["look", "inventory", "examine me", "north", "wait", "score", "quit", "y"]


def replay(runner, story, commands, win=None):
    try:
        result = subprocess.run([runner, story, *commands], timeout=5, text=True, capture_output=True)
    except subprocess.TimeoutExpired:
        print(f"{story.name} timed out")
        return False
    if result.returncode or (win and not re.search(win, result.stdout)):
        print(f"{story.name} failed ({result.returncode})")
        print(result.stderr[:400] or result.stdout[-400:])
        return False
    return True


def main(build):
    runner = build / "replay"
    sources = sorted((ROOT / "HearZork/ZMachine").glob("*.swift"))
    subprocess.run(["swiftc", "-O", *sources, ROOT / "Tools/Replay.swift", "-o", runner], check=True)
    wins = 0
    for name in ("microquest", "mazekey", "reactor"):
        story = build / f"{name}.z3"
        source = ZWALKER / f"games/zil/{name}.zil"
        route = (ZWALKER / f"walkthroughs/{name}_zorkie_win.txt").read_text().splitlines()
        win = next(line.split(": ", 1)[1] for line in route if line.startswith("#% WIN_TEXT:"))
        commands = [line.strip() for line in route if line.strip() and not line.startswith("#")]
        subprocess.run([sys.executable, "zorkie", source, "-o", story, "-v", "3"],
                       cwd=ZORKIE, env={**os.environ, "PYTHONPATH": str(ZORKIE)},
                       check=True, stdout=subprocess.DEVNULL)
        wins += replay(runner, story, commands, win)
    print(f"{wins}/3 Zorkie games reached the expected win.")

    games = ZWALKER / "games/zcode"
    stories = sorted([*games.glob("*.z[1234578]"), *games.glob("*.zblorb")])
    passed = 0
    for story in stories:
        if is_zipfile(story):
            # Two .z5 files in the set are ZIP archives. Read only the story.
            with ZipFile(story) as archive:
                members = [m for m in archive.namelist() if re.search(r"\.z([1234578]|blorb)$", m, re.I)]
                if len(members) != 1:
                    print(f"{story.name} has no unique Z-machine story.")
                    continue
                story = build / story.name
                story.write_bytes(archive.read(members[0]))
        passed += replay(runner, story, PROBE)
    total = len(stories)
    print(f"{passed}/{total} stories produced output and stopped at input or exit.")
    return 0 if wins == 3 and passed == total and total else 1


if __name__ == "__main__":
    with TemporaryDirectory() as folder:
        sys.exit(main(Path(folder)))
