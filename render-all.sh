#!/bin/bash
# render-all.sh: renders the book to docs/ (HTML, PDF, Word), finishes the Word file, and writes
# docs/Thesis.pdf, .docx and SHA256.txt.
# Set FINALIZE_WORD=1 to populate Word's contents/lists and export Word's PDF.
set -euo pipefail
cd "$(dirname "$0")"

OUTDIR="docs"
EXT="_extensions/unl-psychlaw-thesis"
BIB="references.bib"
RELEASE_NAME="${RELEASE_NAME:-Thesis}"

stop() { echo "STOP: $*" >&2; exit 1; }
command -v quarto  >/dev/null 2>&1 || stop "quarto is not on the PATH."
command -v Rscript >/dev/null 2>&1 || stop "Rscript is not on the PATH."
command -v perl    >/dev/null 2>&1 || stop "perl is not on the PATH."
for f in "$EXT/fix-docx-headings.R" "$EXT/unl-docx-finish.lua" apa-law.csl _extensions/apaquarto/apa-law.csl "$BIB"; do
  [ -f "$f" ] || stop "$f is missing."
done
cmp -s apa-law.csl _extensions/apaquarto/apa-law.csl ||
  stop "apa-law.csl and _extensions/apaquarto/apa-law.csl differ. Copy the one you edited over the other, then re-run."
Rscript -e 'for (p in c("xml2", "stringr")) if (!requireNamespace(p, quietly = TRUE)) { message("missing R package: ", p); quit(status = 1) }' ||
  stop "fix-docx-headings.R needs the R packages xml2 and stringr."
Rscript -e 'for (p in c("dissAPA", "psych350data")) if (!requireNamespace(p, quietly = TRUE)) { message("missing R package: ", p); quit(status = 1) }' ||
  stop "The sample empirical chapter needs the R packages dissAPA and psych350data."

# Zotero's file fields are local file paths; the render does not use them.
n=$(grep -cE '^[[:space:]]*file[[:space:]]*=' "$BIB" || true)
if [ "$n" -gt 0 ]; then
  perl -0777 -i -pe 's/^[ \t]*file[ \t]*=[ \t]*(\{(?:[^{}]++|(?1))*\}),[ \t]*\n//mg; s/,([ \t]*\n)[ \t]*file[ \t]*=[ \t]*(\{(?:[^{}]++|(?2))*\})[ \t]*\n/$1/g' "$BIB"
  left=$(grep -cE '^[[:space:]]*file[[:space:]]*=' "$BIB" || true)
  echo "=== Removed $((n - left)) file fields from $BIB ==="
  [ "$left" -eq 0 ] || echo "WARNING: $left file fields are still in $BIB." >&2
fi

STASH="$(mktemp -d)"
trap 'rm -rf "$STASH"' EXIT

stash_format() {
  local f found=0
  for f in "$OUTDIR"/*."$1"; do
    [ -e "$f" ] || continue
    cp -p "$f" "$STASH/"
    found=1
  done
  [ "$found" -eq 1 ] || echo "WARNING: the $1 render left no .$1 file in $OUTDIR/." >&2
}

echo "=== Rendering HTML ==="
quarto render --to unl-psychlaw-thesis-html
cp -a "$OUTDIR/." "$STASH/"

echo "=== Rendering PDF ==="
quarto render --to unl-psychlaw-thesis-pdf
stash_format pdf

echo "=== Rendering DOCX ==="
quarto render --to unl-psychlaw-thesis-docx
stash_format docx

WORD_OK=0
DOCX_FILE="$(find "$STASH" -maxdepth 1 -name '*.docx' -print -quit)"
if [ -n "$DOCX_FILE" ]; then
  echo "=== Finishing the DOCX: headings (fix-docx-headings.R) ==="
  if Rscript "$EXT/fix-docx-headings.R" "$DOCX_FILE"; then
    echo "=== Finishing the DOCX: last fixes (unl-docx-finish.lua) ==="
    if quarto pandoc lua "$EXT/unl-docx-finish.lua" "$DOCX_FILE" "$DOCX_FILE" _quarto.yml; then
      WORD_OK=1
    else
      echo "WARNING: unl-docx-finish.lua failed; the Word file is NOT finished (see above)." >&2
    fi
  else
    echo "WARNING: fix-docx-headings.R failed; the Word file is NOT finished (see above)." >&2
  fi
else
  echo "WARNING: no DOCX file to finish." >&2
fi

echo "=== Combining outputs in $OUTDIR/ ==="
rm -rf "$OUTDIR"
mkdir -p "$OUTDIR"
cp -a "$STASH/." "$OUTDIR/"
touch "$OUTDIR/.nojekyll"

PDF_FILE="$(find "$OUTDIR" -maxdepth 1 -name '*.pdf' ! -name "$RELEASE_NAME.pdf" -print -quit)"
DOCX_FILE="$(find "$OUTDIR" -maxdepth 1 -name '*.docx' ! -name "$RELEASE_NAME.docx" -print -quit)"
RC=0
if [ "$WORD_OK" -eq 1 ] && [ -n "$PDF_FILE" ] && [ -n "$DOCX_FILE" ]; then
  cp -p "$PDF_FILE"  "$OUTDIR/$RELEASE_NAME.pdf"
  cp -p "$DOCX_FILE" "$OUTDIR/$RELEASE_NAME.docx"
  (cd "$OUTDIR" && shasum -a 256 "$RELEASE_NAME.pdf" "$RELEASE_NAME.docx" > SHA256.txt)
  echo "=== Release copies: $OUTDIR/$RELEASE_NAME.pdf, $OUTDIR/$RELEASE_NAME.docx, $OUTDIR/SHA256.txt ==="
else
  echo "WARNING: no release copies written (the PDF is missing or the Word file is not finished)." >&2
  RC=1
fi

if [ "$RC" -eq 0 ] && [ "${FINALIZE_WORD:-0}" = "1" ]; then
  echo "=== Populating the Word contents and lists ==="
  if RELEASE_NAME="$RELEASE_NAME" FORCE=1 bash ./finalize-word.sh; then
    echo "=== Final Word files: $OUTDIR/word-release/ ==="
  else
    echo "WARNING: Word finalization failed; the other rendered formats are still available." >&2
    RC=1
  fi
fi

echo "=== All formats rendered to $OUTDIR/ ==="
ls -lh "$OUTDIR"/*.pdf "$OUTDIR"/*.docx 2>/dev/null || true
echo "HTML: $OUTDIR/index.html"
exit "$RC"
