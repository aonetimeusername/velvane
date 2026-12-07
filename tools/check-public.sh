#!/bin/bash
# check-public.sh — fails if tracked files carry things that must not be published:
#   * brand names, characters and image sources we must not ship (see the list below);
#   * personal strings from Local/deny.txt (one per line; the file itself is not in git), searched in every
#     tracked file including pictures and videos, whose metadata can carry names and paths;
#   * files over 20 MB.
# Run from anywhere inside the repository.
set -u
cd "$(git rev-parse --show-toplevel)" || exit 2
status=0
brands='Margiela|Jack Daniel|Mercedes|Chrome Hearts|Pinterest|pinimg|Silver Surfer|Marvel|Hello Kitty'
files=$(git ls-files | grep -v -E '^(tools/check-public\.sh|THIRD_PARTY_NOTICES\.md)$')
hits=$(echo "$files" | tr '\n' '\0' | xargs -0 grep -I -l -i -E "$brands" 2>/dev/null)
if [ -n "$hits" ]; then echo "brand or third-party names in:"; echo "$hits" | sed 's/^/  /'; status=1; fi
if [ -f Local/deny.txt ]; then
  while IFS= read -r word; do
    [ -z "$word" ] && continue
    found=$(echo "$files" | tr '\n' '\0' | xargs -0 grep -a -l -F -- "$word" 2>/dev/null)
    if [ -n "$found" ]; then echo "personal string found (see Local/deny.txt) in:"; echo "$found" | sed 's/^/  /'; status=1; fi
  done < Local/deny.txt
else
  echo "note: no Local/deny.txt, personal strings not checked"
fi
big=$(echo "$files" | while read -r f; do [ -f "$f" ] && [ "$(stat -f %z "$f")" -gt 20000000 ] && echo "$f"; done)
if [ -n "$big" ]; then echo "files over 20 MB:"; echo "$big" | sed 's/^/  /'; status=1; fi
[ $status -eq 0 ] && echo "check-public: clean"
exit $status
