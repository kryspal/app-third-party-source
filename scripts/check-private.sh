#!/usr/bin/env bash
# Usage: scripts/check-private.sh <release-dir> <notes-file>
# Fails loudly when a file we write ourselves would publish an address or a name that must stay private.
#   Scanned: every file of the Release except the upstream archives, the files inside an Apple archive except its source/
#   directory (upstream code, whose authors' addresses are theirs), and the Release notes.
#   E-mail addresses: only noreply@kryspal.invalid and addresses at kryspal.net are allowed, plus noreply@anthropic.com inside a whole
#   "Co-Authored-By: Claude ... <noreply@anthropic.com>" line.
#   Private strings: one per line in the environment variable PRIVATE_STRINGS (a repository secret: the owner's own domain and
#   port and similar). It must be set; an empty value fails, so the check can never pass by being switched off.
# Nothing found is printed: only the file name and how many lines matched.
set -euo pipefail
rel="${1:?release dir}"; notes="${2:?notes file}"
[ -n "${PRIVATE_STRINGS:-}" ] || { echo "error: PRIVATE_STRINGS is not set; the private-string scan cannot run" >&2; exit 1; }
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
printf '%s\n' "$PRIVATE_STRINGS" | sed '/^[[:space:]]*$/d' > "$work/private"
[ -s "$work/private" ] || { echo "error: PRIVATE_STRINGS holds no strings" >&2; exit 1; }

# Our own files: the Release's plain files, what an Apple archive holds outside source/, and the notes.
: > "$work/list"
find "$rel" -maxdepth 1 -type f ! -name '*.tar.gz' ! -name '*.tar.xz' ! -name '*.tgz' ! -name '*.zip' -print >> "$work/list"
for t in "$rel"/kryspal-apple-source-*.tar.gz; do
  [ -e "$t" ] || continue
  mkdir -p "$work/x"; tar -C "$work/x" -xzf "$t"
  find "$work/x" -type f ! -path '*/source/*' -print >> "$work/list"
done
echo "$notes" >> "$work/list"

bad=0
while IFS= read -r f; do
  name="${f#"$work/x/"}"; name="${name#"$rel/"}"
  # A whole "Co-Authored-By: Claude ... <noreply@anthropic.com>" trailer line is allowed (as in A12's tf-go); that address anywhere
  # else counts as outside the list.
  emails="$(grep -avE '^[[:space:]]*Co-Authored-By: Claude [^<]*<noreply@anthropic\.com>[[:space:]]*$' "$f" \
    | grep -aoE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' | grep -viE '^noreply@kryspal\.invalid$|@kryspal\.net$' | wc -l || true)"
  priv="$(grep -aciF -f "$work/private" "$f" || true)"
  if [ "${emails:-0}" != "0" ] || [ "${priv:-0}" != "0" ]; then
    echo "::error::$name: ${emails:-0} address(es) outside noreply@kryspal.invalid and kryspal.net, ${priv:-0} line(s) with a private string"
    bad=1
  fi
done < "$work/list"
n="$(wc -l < "$work/list")"
if [ "$bad" = 1 ]; then echo "private scan FAILED over $n files: nothing is published" >&2; exit 1; fi
echo "private scan passed over $n files (patches, manifests, notes; upstream source/ left out)"
