"""Checks that every text in the app has a Swedish translation.

Usage: check_strings.py <folder with the build's .stringsdata files>
The Swift compiler lists the texts it finds in those files.
"""

import json
import re
import sys
from pathlib import Path

APP = Path(__file__).parent.parent / "ios" / "App"
ENTRY = re.compile(r'^"((?:[^"\\]|\\.)*)" = "((?:[^"\\]|\\.)*)";$')
PLACEHOLDER = re.compile(r"%(?:\d+\$)?(lld|@)")


def unescape(text):
    """Turns backslash codes in a .strings file into the characters they mean."""
    return re.sub(r"\\(.)", lambda match: {"n": "\n"}.get(match[1], match[1]), text)


def read_strings(path):
    """Returns the texts of a .strings file, with one entry on each line."""
    texts = {}
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not line or line.startswith("/*"):
            continue
        entry = ENTRY.match(line)
        if not entry:
            sys.exit(f"{path}:{number}: cannot be read")
        key, value = map(unescape, entry.groups())
        if key in texts:
            sys.exit(f"{path}:{number}: written twice")
        texts[key] = value
    return texts


def main():
    """Compares the texts in the build with the translations."""
    swedish = read_strings(APP / "sv.lproj" / "Localizable.strings")
    notifications = read_strings(APP / "en.lproj" / "Localizable.strings")
    used = set()
    for path in Path(sys.argv[1]).rglob("*.stringsdata"):
        if any(part.startswith("RoughlyThereCore") for part in path.parts):
            continue  # Has its own texts and tests.
        tables = json.loads(path.read_text(encoding="utf-8")).get("tables", {})
        used |= {text["key"] for text in tables.get("Localizable", [])}
    # Texts without letters, such as "%@", are the same in every language.
    used = {key for key in used if re.search(r"[^\W\d_]", PLACEHOLDER.sub("", key))}
    if not used:
        sys.exit("No texts found. Is SWIFT_EMIT_LOC_STRINGS on?")

    used |= set(notifications)
    problems = [f"No Swedish: {key}" for key in used - set(swedish)]
    problems += [f"Not used: {key}" for key in set(swedish) - used]
    for key, value in swedish.items():
        if sorted(PLACEHOLDER.findall(key)) != sorted(PLACEHOLDER.findall(value)):
            problems.append(f"Different placeholders: {key}")
    print("\n".join(sorted(problems)))
    print(f"{len(used)} texts, {len(problems)} problems")
    sys.exit(bool(problems))


if __name__ == "__main__":
    main()
