"""Count how many places record fitness gate 1 with the owner ruling's exact wording.

The revision rules of 2026-09-13 require every decision that reports gate 1 to record it
as `inapplicable - owner ruling 2026-09-12 (Q7.B): licence compatibility is not evaluated
for any dependency or tool` rather than deleting the row. A decision wraps that sentence
across source lines for readability, so the comparison normalises whitespace first.
"""

import pathlib
import re
import sys

WANT = (
    "inapplicable — owner ruling 2026-09-12 (Q7.B): licence compatibility "
    "is not evaluated for any dependency or tool"
)

text = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
print(re.sub(r"\s+", " ", text).count(WANT))
