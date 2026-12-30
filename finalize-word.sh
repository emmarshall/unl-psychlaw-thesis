#!/bin/bash
# finalize-word.sh: Word fills in the contents and lists in docs/Thesis.docx and exports its PDF, into docs/word-release/.
# usage: bash finalize-word.sh [OUT_DIR]   (close other Word documents first; needs Microsoft Word)
# Set FORCE=1 to replace previously generated files in OUT_DIR.

set -euo pipefail
cd "$(dirname "$0")"
here=$PWD
src="docs/${RELEASE_NAME:-Thesis}.docx"
[ -f "$src" ] || src=$(ls docs/*.docx 2>/dev/null | head -1 || true)
[ -n "$src" ] || { echo "STOP: no Word file in docs/ (render first)"; exit 1; }
[ -d "/Applications/Microsoft Word.app" ] || { echo "STOP: Microsoft Word is not in /Applications."; exit 1; }
/usr/bin/osascript -e 'tell application "/Applications/Microsoft Word.app" to get version' >/dev/null 2>&1 ||
  { echo "STOP: this terminal may not control Microsoft Word. Allow it in System Settings > Privacy & Security > Automation, then re-run."; exit 1; }
out=${1:-docs/word-release}
case "$out" in /*) ;; *) out="$here/$out" ;; esac
mkdir -p "$out"
name=$(basename "$src")
pdf="$out/${name%.docx}-Word.pdf"
for f in "$out/$name" "$pdf" "$out/release.docx" "$out/work-copy.docx"; do
  if [ -e "$f" ]; then
    if [ "${FORCE:-0}" = "1" ]; then
      rm -f "$f"
    else
      echo "STOP: $f exists; move it away first or set FORCE=1 to replace generated files"
      exit 1
    fi
  fi
done
cp "$src" "$out/work-copy.docx"
echo "Word now works on its own for about 2 minutes. Do not click in Word until this prints Done."
set +e
/usr/bin/osascript "$here/word-finalize.applescript" "$out/work-copy.docx" "$out/release.docx" "$pdf"
rc=$?
set -e
[ -f "$out/release.docx" ] || { echo "STOP: Word did not save the release file (osascript exit $rc)"; exit 1; }
sleep 3
mv "$out/release.docx" "$out/$name"
rm -f "$out/work-copy.docx"
if [ -f "$pdf" ]; then
  shasum -a 256 "$out/$name" "$pdf"
else
  shasum -a 256 "$out/$name"
  echo "NOTE: Word's PDF was not exported (osascript exit $rc). The release Word file is complete;"
  echo "      for the PDF, open it in Word and use File > Save As > PDF."
fi
echo "Done: $out/$name"
echo "If Word still shows a document from $out, close it without saving."
