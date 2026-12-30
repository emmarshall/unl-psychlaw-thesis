# unl-psychlaw-thesis

`unl-psychlaw-thesis` is a Quarto book format for a University of Nebraska–Lincoln thesis or dissertation in APA 7th edition style. It produces matching HTML, PDF, and Word output and handles the UNL title page and front matter, page numbering, margins, landscape pages, APA captions, Notes, headings, table and figure numbering, and legal citations (through `apa-law.csl`).

## Setup

The extension needs the `apaquarto` extension beside it (`_extensions/apaquarto/`) because it uses that extension's `citeprocr.lua`, `apaandcite.lua`, and `apa-law.csl`. Keep the project's own `apa-law.csl` identical to `_extensions/apaquarto/apa-law.csl`; `render-all.sh` stops if they differ.

```yaml
project:
  type: book
  output-dir: docs

bibliography: references.bib
csl: apa-law.csl
degreetype: "Doctor of Philosophy"
major: "Your Major"
# specialization: ""        # optional
# document-type: "thesis"   # optional; default "dissertation"
# degree-abbreviation: "M.A." # optional; default "Ph.D."
advisor: "Your Advisor"
defense-date: "May, 2027"

format:
  unl-psychlaw-thesis-html: default
  unl-psychlaw-thesis-pdf: default
  unl-psychlaw-thesis-docx: default
```

The title page uses `title`, `author`, `document-type`, `degreetype`, `major`, `specialization`, `advisor`, and `defense-date`; the abstract heading also uses `degree-abbreviation`.

## Rendering

Render with `bash render-all.sh` from the project folder rather than a bare `quarto render`. The script removes Zotero's local `file` paths from `references.bib`, renders each format separately, and finishes the Word file with two steps that Lua filters cannot perform (`fix-docx-headings.R`, then `unl-docx-finish.lua`). It then writes `docs/Thesis.pdf`, `.docx`, and `SHA256.txt` (set `RELEASE_NAME` to change the name) beside the HTML.

Next, `bash finalize-word.sh` opens a copy of the Word file in Microsoft Word, which fills in the table of contents and the lists of tables and figures. To run this step automatically after rendering, use `FINALIZE_WORD=1 bash render-all.sh`. The finished Word file and Word's PDF of it are saved in `docs/word-release/`; repeat runs replace those generated files. The first run asks for two macOS permissions: allow the terminal to control Microsoft Word, and when Word asks for file access, grant the whole project folder so that it is not asked again.

Rendering requires Quarto (tested with 1.8.26 and 1.10.18), R with the `xml2` and `stringr` packages, `perl`, and XeLaTeX. `finalize-word.sh` also requires Microsoft Word on a Mac.

## De-identified copy (PDF only)

For a masked submission, `bash render-deidentified.sh` renders one more PDF with the author, advisor, and institution removed. It writes `_deidentified/Thesis_deidentified.pdf`, keeps its log beside the script as `book_render_deidentified.log`, and leaves `docs/` and the regular render alone.

The script names the Quarto profile `deidentified`, so Quarto reads `_quarto-deidentified.yml` on top of `_quarto.yml`. That file sets `mask: true` (the switch `apaquarto` uses) and the lists below. Without the profile `mask` is not set, `unl-mask.lua` passes the document through unchanged, and `title.tex` prints the usual title page.

| Option | What it does in the de-identified PDF |
|---|---|
| `mask: true` | Title page: title, "A DISSERTATION" (or your `document-type`), degree, major, and date only. Abstract: the title only above the text. No author in the PDF properties. |
| `mask-sections` | Front-matter sections left out: the heading and everything that follows it in reading order (whatever Quarto has wrapped round the heading), up to the next heading of the same or a higher level, or to raw LaTeX that lays out the document (`\tableofcontents`, `\pagenumbering`, and the like). Default: Copyright Notice, Dedication, Acknowledgments, Grant Information. |
| `masked-citations` | Citation keys shown as "Masked Citation (n.d.)" in the text and the reference list. |
| `mask-links` | A link is removed when its address contains one of these strings. An address printed in the text becomes `mask-link-text`; other link text stays, unlinked. |
| `mask-link-text` | The words that replace a printed address. Default: `[link removed for masked review]`. |
| `mask-text` | `find:` / `replace:` pairs for phrases in the text, such as the name of the university. |

The log lists what the mask did, with the number of blocks and words taken out of each section, where its heading was found and where the section ended, and (on the lines marked `outline`) the block structure of the front matter as the filter received it. It prints a `WARNING` for anything it was told to remove and did not find, for a section heading removed with no text, and for removed text or an author or advisor name that is still in the document. The script then checks the finished PDF: the author's and advisor's names, the opening words of every removed block, the table of contents (still present), and the author field of the PDF properties. If a check fails, the script exits 1 and names the file `Thesis_deidentified_FAILED-CHECKS.pdf`, so a copy called `Thesis_deidentified.pdf` has passed every check. Names inside figures (images) are not searched.

## Files

| File | What it does |
|---|---|
| `_extension.yml` | The three formats and their filters. |
| `before-title.tex`, `title.tex` | PDF template partials: the LaTeX setup for UNL and APA formatting, and the title page. |
| `reference.docx` | Word styles. |
| `unl-apa.scss`, `fonts.html`, `unl-downloads.html`, `unl-appendix-xrefs.html` | HTML theme, fonts, the PDF and Word download links, and appendix figure numbers in links. |
| `unl-text-fixes.lua` | No-break spaces after section signs and no final period in appendix figure titles. |
| `unl-chapter-headings.lua` | UNL chapter and appendix headings. |
| `unl-apa.lua` | A period after Level 4 and 5 headings; table Notes flush left (PDF, HTML). |
| `unl-appendix-figure-labels.lua`, `unl-appendix-layout.lua` | Appendix figure labels in APA form (A1 rather than A.1) for figures labeled `fig-app…`; float barriers between appendix figure groups (PDF) and list styles for the instrument lists (Word). |
| `unl-cite-order.lua` | Citations in each parenthetical group put in APA order before citeproc runs, so Quarto 1.8 and 1.10 print the same order. It warns when a prefix such as "see also" is not on the first citation alphabetically in its group. |
| `dissapa-static-table.lua` | Citations and formatted cells in static dissAPA tables. |
| `pdf-tables.lua`, `longtblr-float.lua`, `fignote.lua` | PDF table Notes, tables that break across pages, and figure Notes. |
| `tblr-font.lua` | PDF tables: merges a cell's repeated `font=` settings (tinytable 0.15 and earlier write bold and size as two, and tabularray keeps only the last; 0.16 and later write one, and the filter then changes nothing), so bold column headings stay bold. |
| `landscape-mark.lua`, `landscape.lua` | Landscape pages (PDF and Word). |
| `unl-apa-html.lua` | HTML captions and figure Notes. |
| `unl-frontmatter.lua` | Word: drops the default title block. |
| `unl-mask.lua` | PDF: the de-identified copy. Does nothing unless `mask: true`. |
| `unl-docx-tables.lua`, `unl-docx-floats.lua`, `unl-docx-apa.lua`, `unl-docx-apa-numbers.lua`, `unl-docx-pages.lua` | Word tables, captions and Notes, run-in headings, table and figure numbering, and page numbering. |
| `fix-docx-headings.R`, `unl-docx-finish.lua` | Run by `render-all.sh` on the finished Word file. |

## Landscape tables and figures

The `unl-psychlaw-thesis-pdf` and `unl-psychlaw-thesis-docx` formats turn a table or figure to landscape when you wrap it, with its caption and note, in a `.landscape` div. Content outside the wrapper stays portrait.

```markdown
::: {.landscape}

![Figure caption](figures/wide-model.png){#fig-wide-model width=100% height=5in}

*Note.* Figure note.

:::
```

For a table made by an R chunk, wrap the chunk:

````markdown
::: {.landscape}

```{r}
#| label: tbl-wide-results
#| tbl-cap: "Wide results table"
#| echo: false
knitr::kable(wide_results)
```

*Note.* Table note.

:::
````

- Keep labels on the figure or chunk, as usual.
- Use one wrapper per item for separate landscape runs. Consecutive wrappers share a section; put portrait content between them to return to portrait. A landscape section can run over several pages.
- **PDF:** the page stays portrait and the table or figure is turned on it, bottom toward the outside (right) edge, so the page number stays upright in the upper right, as UNL requires. The landscape text area is 8.54 in. wide; figure percentages refer to that width, and `height=5in` in the example leaves room for the caption.
- **Word:** landscape pages are 11 × 8.5 in. with 8.5 in. of usable width. Figures are fitted to that width and tables keep their relative column widths. After `render-all.sh`, landscape pages have UNL's margins (1.5 in. on the binding edge) and page numbers that face the same way as on the other pages and continue in sequence.
- **HTML:** unchanged.

### Limits

- Long notes, many rows, or tall figures can still need another page.
- Hard-coded widths in raw LaTeX tables, raw drawing XML, or images in table cells may need adjusting in the code that makes them.
- A landscape block at the very start or end of the document may leave an empty section in Word; check such pages in Word.

## Legal references in `apa-law.csl`: a cheat sheet

This section shows how `apa-law.csl` prints court cases and statutes from Zotero and how to fill in Zotero so that they print correctly. The style is APA 7th edition with four changes: a case's court prints from Zotero's **Court** field; a docket number always gets "No."; so does the number of a court filing or report; and court-case references omit URLs.

### Court cases (Zotero item type: Case)

A case prints in one of two forms:

- **With a Reporter:** Case Name, Volume Reporter First Page (Court Year).
- **Without a Reporter:** Case Name, No. Docket (Court Month Day, Year).

| Zotero field | What to type | Notes |
|---|---|---|
| Case Name | `Carpenter v. United States` | "v." with its period. Italic in the text and the list. |
| Reporter | `U.S.`, `S. Ct.`, `F.3d`, `F.4th`, `A.3d`, `Cal. 3d` | Bluebook abbreviation, periods included. |
| Reporter Volume | `585` | |
| First Page | `296` | Leave it empty if the page number is not yet available; the style prints `___`. |
| Court | `2d Cir.`, `5th Cir.`, `N.D. Okla.`, `Tex.`, `Pa.` | Bluebook abbreviation. **Empty** for the U.S. Supreme Court when the Reporter is `U.S.` |
| Date Decided | `2018-06-22` | Only the year prints with a Reporter. Without one, the full date prints, so give the full date. |
| Docket Number | `25-112` | **The number alone**: the style adds "No.". It prints only when there is no Reporter. |
| URL | May remain populated. | Omitted from the printed reference; the case name may still be clickable in electronic output. |

| Kind of case | Zotero | Reference list |
|---|---|---|
| U.S. Supreme Court | Reporter `U.S.`, Volume `585`, First Page `296`, Court empty, Date `2018-06-22` | Carpenter v. United States, 585 U.S. 296 (2018). |
| U.S. Supreme Court, page not yet assigned | Reporter `U.S.`, Volume `608`, First Page empty, Date `2026` | Danco Laboratories, LLC v. Louisiana, 608 U.S. ___ (2026). |
| Federal court of appeals | Reporter `F.3d`, Volume `101`, First Page `845`, Court `2d Cir.`, Date `1996-12-03` | Weyant v. Okst, 101 F.3d 845 (2d Cir. 1996). |
| Federal district court order | Docket `4:26-cr-00189-SEH, ECF No. 62`, Court `N.D. Okla.`, Date `2026-10-01` | United States v. Kyle, No. 4:26-cr-00189-SEH, ECF No. 62 (N.D. Okla. October 1, 2026). |
| State supreme court, no reporter | Docket `23-0629`, Court `Tex.`, Date `2024-05-31` | State v. Zurawski, No. 23–0629 (Tex. May 31, 2024). |
| State trial court | Docket `2025CF000671`, Court `Wis. Cir. Ct., Brown Cnty.`, Date `2025-04-28` | State v. Abrams-Phillips, No. 2025CF000671 (Wis. Cir. Ct., Brown Cnty. April 28, 2025). |

In the text: (Carpenter v. United States, 2018), or Carpenter v. United States (2018).

Pitfalls:
- "No." or "Nos." typed into Docket Number prints twice ("No. No. 6:25-cv-01491").
- Court `U.S.` with Reporter `U.S.` prints "(U.S. 2018)".
- Two or more docket numbers still get "No.", so give only the lead one (`1 EAP 2021`).
- A docket number that is only digits around a hyphen (`25-112`) prints with an en dash ("No. 25–112"), whatever you type: Better BibTeX exports such a value as a range (`25--112`), as it does your journal issues such as 5-6. A number with letters or a colon (`6:25-cv-01491`) keeps its hyphens.

### Statutes (Zotero item type: Statute)

| Zotero field | What to type | Notes |
|---|---|---|
| Name of Act | `Unborn Victims of Violence Act of 2004` | With no act name, type the citation itself: `Tex. Penal Code Ann. § 19.06`. |
| Code | `U.S.C.`, `Stat.` | Prints as typed. |
| Code Number | `18` | The title or volume before the code. It does not reach the reference (Better BibTeX does not export it), so also type it in Extra as `tex.volume: 18`. |
| Pages | `§ 1841` | The section, with "§". Zotero's Section field does not reach the reference. |
| Public Law Number | `108-212` | The style adds "Pub. L. No.". Federal public laws only. As with docket numbers, it prints with an en dash ("Pub. L. No. 108–212"). |
| Date Enacted | `2004` | Without it the text says "n.d.". |

| Kind of statute | Zotero | Reference list |
|---|---|---|
| U.S. Code section | Code `U.S.C.`, Code Number `18`, Extra `tex.volume: 18`, Pages `§ 1841`, Date `2004` | Unborn Victims of Violence Act of 2004, 18 U.S.C. § 1841 (2004). |
| Federal session law | Public Law Number `108-212`, Code `Stat.`, Code Number `118`, Extra `tex.volume: 118`, Pages `568`, Date `2004` | Unborn Victims of Violence Act of 2004, Pub. L. No. 108–212, 118 Stat. 568 (2004). |
| State statute, section with a hyphen | Code `Neb. Rev. Stat. § 28-3,100`, Date `2006` | Assault of an Unborn Child Act, Neb. Rev. Stat. § 28-3,100 (2006). |
| No act name | Name `Tex. Penal Code Ann. § 19.06`, Date `2023` | Tex. Penal Code Ann. § 19.06 (2023). |

In the text: (Unborn Victims of Violence Act of 2004, 2004).

Pitfalls:
- A section with a hyphen in **Pages** is cut at the hyphen ("§ 28"), because Pages is read as a page range. Put it at the end of **Code** instead, as in the Nebraska example.
- A state section or act number in **Public Law Number** prints "Pub. L. No. 28–390", which is federal only.
