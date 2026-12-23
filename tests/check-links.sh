#!/usr/bin/env bash
# Comprueba que existen los ficheros e imágenes que enlazan las guías.
set -euo pipefail
cd "$(dirname "$0")/.."

broken=0
while IFS= read -r doc; do
    while IFS= read -r link; do
        case "$link" in http*://* | '#'* | mailto:*) continue ;; esac
        if [ ! -e "$(dirname "$doc")/${link%%#*}" ]; then
            echo "$doc: no existe $link"
            broken=$((broken + 1))
        fi
    done < <(grep -oE '(\]\(|src="|href=")[^)" ]+' "$doc" | sed -E 's/^(\]\(|src="|href=")//')
done < <(find . -name '*.md' -not -path './.git/*')

if [ "$broken" -gt 0 ]; then exit 1; fi
echo "Enlaces correctos"
