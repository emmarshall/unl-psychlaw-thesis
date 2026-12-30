#!/bin/bash
# render-deidentified.sh: renders the de-identified PDF, and only that, into _deidentified/.
# It names the "deidentified" profile (_quarto-deidentified.yml), which sets `mask: true` for the
# unl-psychlaw-thesis extension. docs/ and the ordinary render (render-all.sh) are not touched.
# usage: bash render-deidentified.sh
# After the render it checks the finished PDF (names, the text the mask removed, the PDF properties).
# If every check passes the copy is _deidentified/Thesis_deidentified.pdf; if one fails the file is
# named ..._FAILED-CHECKS.pdf instead and the script exits 1. The log is book_render_deidentified.log.
set -euo pipefail
cd "$(dirname "$0")"

PROFILE="deidentified"
OUTDIR="_deidentified"
NAME="${DEIDENTIFIED_NAME:-Thesis_deidentified}"
LOCK=".render-lock"
LOG="book_render_deidentified.log"

stop() { echo "STOP: $*" >&2; exit 1; }
command -v quarto >/dev/null 2>&1 || stop "quarto is not on the PATH."
[ -f "_quarto-$PROFILE.yml" ] || stop "_quarto-$PROFILE.yml is missing."
[ -f "_extensions/unl-psychlaw-thesis/unl-mask.lua" ] || stop "_extensions/unl-psychlaw-thesis/unl-mask.lua is missing."
grep -q '^mask:[[:space:]]*true' "_quarto-$PROFILE.yml" || stop "_quarto-$PROFILE.yml does not set mask: true."
grep -q "output-dir:[[:space:]]*$OUTDIR" "_quarto-$PROFILE.yml" || stop "_quarto-$PROFILE.yml does not set output-dir: $OUTDIR."

# One render at a time.
if ! ( set -o noclobber; printf 'owner=%s\npid=%s\nstarted=%s\nargs=%s\n' \
        "$(whoami)" "$$" "$(date '+%F %T')" "render-deidentified.sh" > "$LOCK" ) 2>/dev/null; then
  echo "REFUSED: $LOCK is held (another render is running, or an old lock was left behind):" >&2
  sed 's/^/  /' "$LOCK" >&2 || true
  exit 3
fi
trap 'rm -f "$LOCK"' EXIT

# Checksums of the regular outputs, to show afterwards that this render left them alone.
sums() {
  [ -d docs ] || return 0
  (cd docs && for f in *.pdf *.docx; do [ -e "$f" ] && shasum -a 256 "$f"; done; true)
}
BEFORE="$(sums)"

# Nothing from an earlier run may be mistaken for this run's result.
rm -f "$OUTDIR/$NAME.pdf" "$OUTDIR/${NAME}_FAILED-CHECKS.pdf" "$OUTDIR/render.log"

echo "=== Rendering the de-identified PDF (profile: $PROFILE) ==="
set +e
quarto render --profile "$PROFILE" --to unl-psychlaw-thesis-pdf 2>&1 | tee "$LOG"
RC=${PIPESTATUS[0]}
set -e
[ "$RC" -eq 0 ] || stop "quarto render failed (exit $RC). The log is $LOG."

AFTER="$(sums)"
if [ "$BEFORE" = "$AFTER" ]; then
  echo "=== docs/ is unchanged ==="
else
  echo "WARNING: the PDF or Word files in docs/ changed during this render." >&2
fi

PDF_FILE="$(find "$OUTDIR" -maxdepth 1 -name '*.pdf' ! -name "$NAME*.pdf" -print -quit)"
[ -n "$PDF_FILE" ] || stop "the render left no PDF in $OUTDIR/. The log is $LOG."

# The log stays beside this script, not in $OUTDIR: it quotes the opening words of what was removed.
RC=0
fail() { echo "FAILED CHECK: $*" >&2; RC=1; }

echo "=== What the mask did (from $LOG) ==="
if grep 'unl-mask.lua' "$LOG" | grep -v -e 'unl-mask.lua: check-absent ' -e 'unl-mask.lua: outline '; then
  if grep -q 'unl-mask.lua: WARNING' "$LOG"; then
    fail "the mask reported a problem (the WARNING lines above)."
  fi
else
  fail "unl-mask.lua left no messages, so the mask may not have run."
fi

# The finished PDF itself: its text and its properties.
echo "=== Checks on the PDF ==="
if command -v pdftotext >/dev/null 2>&1; then
  TEXT="$(pdftotext "$PDF_FILE" - 2>/dev/null | tr '\n' ' ')"
  [ -n "$TEXT" ] || fail "pdftotext returned no text for the PDF."

  # 1. The author's and the advisor's names from _quarto.yml: as written, and as first name ... last name.
  for key in author advisor; do
    VALUE="$(sed -n "s/^[[:space:]]*$key:[[:space:]]*\"\\{0,1\\}\\([^\"]*\\)\"\\{0,1\\}[[:space:]]*\$/\\1/p" _quarto.yml | head -1)"
    [ -n "$VALUE" ] || continue
    FIRST="${VALUE%% *}"; LAST="${VALUE##* }"
    if grep -qF "$VALUE" <<< "$TEXT"; then
      fail "\"$VALUE\" is in the text of the PDF."
    elif [ "$FIRST" != "$LAST" ] && grep -Eq "$FIRST([[:space:]]+[^[:space:]]+){0,2}[[:space:]]+$LAST" <<< "$TEXT"; then
      fail "\"$FIRST ... $LAST\" is in the text of the PDF: $(grep -Eo "$FIRST([[:space:]]+[^[:space:]]+){0,2}[[:space:]]+$LAST" <<< "$TEXT" | head -1)"
    else
      echo "    not in the PDF text: $VALUE (nor $FIRST ... $LAST)"
    fi
  done

  # 2. The opening words of every block the mask removed (letters and digits only, lower case).
  SQUASHED="$(LC_ALL=C sed -e $'s/\xef\xac\x80/ff/g' -e $'s/\xef\xac\x81/fi/g' -e $'s/\xef\xac\x82/fl/g' \
      -e $'s/\xef\xac\x83/ffi/g' -e $'s/\xef\xac\x84/ffl/g' <<< "$TEXT" | LC_ALL=C tr -cd '[:alnum:]' | LC_ALL=C tr '[:upper:]' '[:lower:]')"
  KEYS=0; LEFT=0
  while read -r KEY; do
    [ -n "$KEY" ] || continue
    KEYS=$((KEYS + 1))
    if grep -qF "$KEY" <<< "$SQUASHED"; then
      LEFT=$((LEFT + 1))
      fail "removed text is still in the PDF (it begins, without spaces: $KEY)."
    fi
  done <<< "$(sed -n 's/^.*unl-mask\.lua: check-absent //p' "$LOG")"
  if [ "$KEYS" -eq 0 ]; then
    fail "the mask listed no removed text to look for."
  elif [ "$LEFT" -eq 0 ]; then
    echo "    not in the PDF text: the opening words of the $KEYS removed blocks"
  fi

  # 3. The table of contents is still there: a removed section must not run on past it.
  if grep -qi 'table of contents' <<< "$TEXT"; then
    echo "    the table of contents is in the PDF"
  else
    fail "the PDF has no table of contents, so too much was removed."
  fi
else
  fail "pdftotext is not installed (it comes with poppler), so the text of the PDF was not checked."
fi

# 4. The PDF properties carry no author.
if command -v pdfinfo >/dev/null 2>&1; then
  PDF_AUTHOR="$(pdfinfo "$PDF_FILE" 2>/dev/null | sed -n 's/^Author:[[:space:]]*//p')"
  if [ -n "$PDF_AUTHOR" ]; then
    fail "the PDF properties name an author: $PDF_AUTHOR"
  else
    echo "    no author in the PDF properties"
  fi
fi

if [ "$RC" -eq 0 ]; then
  cp -p "$PDF_FILE" "$OUTDIR/$NAME.pdf"
  echo "=== All checks passed. De-identified copy: $OUTDIR/$NAME.pdf ==="
else
  mv -f "$PDF_FILE" "$OUTDIR/${NAME}_FAILED-CHECKS.pdf"
  echo "=== DO NOT USE THIS PDF. A check failed (see FAILED CHECK above); the file is $OUTDIR/${NAME}_FAILED-CHECKS.pdf ===" >&2
fi
exit "$RC"
