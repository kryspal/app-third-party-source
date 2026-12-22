#!/usr/bin/env bash
# Usage: scripts/check-private.sh <release-dir> <notes-file>
# Fails loudly when a file we write ourselves would publish an address or a name that must stay private.
#   Scanned: every file of the Release except the upstream archives, the files inside an Apple archive except its source/
#   directory and inside a Windows libmpv archive except its sources/ and recipe/ffbuilds/ directories (upstream code, whose
#   authors' addresses are theirs), and the Release notes.
#   E-mail addresses: only noreply@kryspal.invalid and addresses at kryspal.net are allowed, plus noreply@anthropic.com inside a whole
#   "Co-Authored-By: Claude ... <noreply@anthropic.com>" line.
#   Private strings (optional): one per line in the environment variable PRIVATE_STRINGS (a repository secret). The owner chose
#   2026-12-17 to check e-mail addresses only, so without the secret this part is skipped and says so.
# Nothing found is printed: only the file name and how many lines matched.
set -euo pipefail
rel="${1:?release dir}"; notes="${2:?notes file}"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
printf '%s\n' "${PRIVATE_STRINGS:-}" | sed '/^[[:space:]]*$/d' > "$work/private"
if [ -s "$work/private" ]; then echo "private strings: checked"; else echo "private strings: none set, e-mail check only"; fi

# Our own files: the Release's plain files, what an Apple or libmpv archive holds outside its upstream directories, and the notes.
: > "$work/list"
find "$rel" -maxdepth 1 -type f ! -name '*.tar.gz' ! -name '*.tar.xz' ! -name '*.tgz' ! -name '*.zip' ! -name 'libmpv-*-source.tar' -print >> "$work/list"
for t in "$rel"/kryspal-apple-source-*.tar.gz; do
  [ -e "$t" ] || continue
  mkdir -p "$work/x"; tar -C "$work/x" -xzf "$t"
  find "$work/x" -type f ! -path '*/source/*' -print >> "$work/list"
done
for t in "$rel"/libmpv-*-source.tar; do
  [ -e "$t" ] || continue
  mkdir -p "$work/x"; tar -C "$work/x" -xf "$t"
  find "$work/x" -path "$work/x/libmpv-*" -type f ! -path "$work/x/*/sources/*" ! -path "$work/x/*/recipe/ffbuilds/*" -print >> "$work/list"
  # Upstream files may name their own authors, never a private string.
  if [ -s "$work/private" ]; then
    # Counted, not grep -q: under pipefail an early exit of grep would turn a match into "nothing found".
    n="$(find "$work/x" -type f \( -path "$work/x/*/sources/*" -o -path "$work/x/*/recipe/ffbuilds/*" \) -exec cat {} + | grep -aciF -f "$work/private" || true)"
    if [ "${n:-0}" != "0" ]; then echo "::error::$(basename "$t"): $n line(s) with a private string in the upstream files" >&2; exit 1; fi
  fi
done
echo "$notes" >> "$work/list"

bad=0
while IFS= read -r f; do
  name="${f#"$work/x/"}"; name="${name#"$rel/"}"
  # A whole "Co-Authored-By: Claude ... <noreply@anthropic.com>" trailer line is allowed (as in A12's tf-go); that address anywhere
  # else counts as outside the list.
  emails="$(grep -avE '^[[:space:]]*Co-Authored-By: Claude [^<]*<noreply@anthropic\.com>[[:space:]]*$' "$f" \
    | grep -aoE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' | grep -viE '^noreply@kryspal\.invalid$|@kryspal\.net$' | wc -l || true)"
  priv=0; if [ -s "$work/private" ]; then priv="$(grep -aciF -f "$work/private" "$f" || true)"; fi
  if [ "${emails:-0}" != "0" ] || [ "${priv:-0}" != "0" ]; then
    echo "::error::$name: ${emails:-0} address(es) outside noreply@kryspal.invalid and kryspal.net, ${priv:-0} line(s) with a private string"
    bad=1
  fi
done < "$work/list"
n="$(wc -l < "$work/list")"
if [ "$bad" = 1 ]; then echo "private scan FAILED over $n files: nothing is published" >&2; exit 1; fi
echo "private scan passed over $n files (patches, manifests, notes; upstream source/ left out)"
