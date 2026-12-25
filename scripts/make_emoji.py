#!/usr/bin/env python3
"""Make assets/emoji.tsv: every emoji by category, with English and Polish words.

Each line is GROUP, EMOJI, ENGLISH and POLISH, split by tabs; words are split by
`|` and start with the name. Skin tones are left out. Version 15.1, so that
phones a few years old can draw them all.
"""

import json
import urllib.request
from pathlib import Path

EMOJI = "https://unicode.org/Public/emoji/15.1/emoji-test.txt"
CLDR = "https://raw.githubusercontent.com/unicode-org/cldr-json/48.0.0/cldr-json"
TARGET = Path(__file__).parent.parent / "assets" / "emoji.tsv"
SKIN_TONES = {chr(code) for code in range(0x1F3FB, 0x1F400)}


def fetch(url: str) -> str:
    """Read a text from the web."""
    with urllib.request.urlopen(url, timeout=60) as answer:  # noqa: S310
        return answer.read().decode()


def words(language: str) -> dict[str, list[str]]:
    """Give the name and the keywords of each emoji, without U+FE0F in the keys."""
    result = {}
    for package, key in (
        ("cldr-annotations-full/annotations", "annotations"),
        ("cldr-annotations-derived-full/annotationsDerived", "annotationsDerived"),
    ):
        file = json.loads(fetch(f"{CLDR}/{package}/{language}/annotations.json"))
        for emoji, entry in file[key]["annotations"].items():
            names = entry.get("tts", []) + entry.get("default", [])
            result[emoji.replace("\ufe0f", "")] = list(dict.fromkeys(names))
    return result


def main() -> None:
    """Write the file."""
    english, polish = words("en"), words("pl")
    lines = []
    group = -1
    for line in fetch(EMOJI).splitlines():
        if line.startswith("# group:"):
            group += "Component" not in line
        if "; fully-qualified" not in line:
            continue
        emoji = "".join(chr(int(c, 16)) for c in line.split(";")[0].split())
        if SKIN_TONES & set(emoji):
            continue
        key = emoji.replace("\ufe0f", "")
        lines.append(
            "\t".join(
                [str(group), emoji, "|".join(english[key]), "|".join(polish[key])],
            ),
        )
    TARGET.write_text("\n".join(lines) + "\n")
    print(f"{len(lines)} emoji in {group + 1} groups")


if __name__ == "__main__":
    main()
