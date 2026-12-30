# unl-psychlaw-thesis

A Quarto book template for a dissertation in the [Law-Psychology Program](https://lawpsychology.unl.edu/) at the University of Nebraska–Lincoln, which requires both APA 7th edition style and Bluebook citation of legal authorities. It works for any UNL thesis or dissertation in APA style. One set of Quarto files renders to three matching versions:

- a **website** (HTML) with a landing page, chapter navigation, and PDF and Word download links;
- a **PDF** with the UNL title page, front matter, margins, page numbering, and APA headings, captions, and Notes;
- a **Word** file with the same formatting, for committee review and tracked changes.

It also renders a de-identified PDF for masked review. Court cases, statutes, and constitutional provisions are formatted from ordinary Zotero entries in Bluebook form, as APA 7 directs for legal references, by `apa-law.csl`.

The template was built for Emma W. Marshall's dissertation, *What to Suspect When They're Expecting* (University of Nebraska–Lincoln, 2026). The sample chapters use placeholder text generated with [Shreksum](https://shreksum.vercel.app/), but their citations and references are real, so you can see how each kind of source is formatted.

**See the example:** [emmarshall.github.io/unl-psychlaw-thesis](https://emmarshall.github.io/unl-psychlaw-thesis/) shows the sample project rendered with this template, with the PDF and Word versions linked in the sidebar.

## Quick start

```bash
quarto use template emmarshall/unl-psychlaw-thesis
```

Quarto asks for a folder name and copies the template into it. Then:

1. Open `_quarto.yml` and fill in the title, author, degree, major, advisor, and defense date.
2. Write the abstract, dedication, acknowledgments, and grant information in the four `_frontmatter-*.qmd` files.
3. Replace the five sample chapters and the appendix with your own, and list them under `chapters` and `appendices` in `_quarto.yml`.
4. Replace `references.bib` with your own bibliography (a Zotero export with Better BibTeX works well).
5. Render with `bash render-all.sh`.

## Requirements

- [Quarto](https://quarto.org) 1.8 or later (tested with 1.8.26 and 1.10.18)
- R with the packages `knitr`, `rmarkdown`, `yaml`, `here`, `stringr`, `xml2`, `psych350data`, and `dissAPA`
- A LaTeX distribution with XeLaTeX, such as [TinyTeX](https://yihui.org/tinytex/) (`quarto install tinytex`), and the XCharter and Fira Sans fonts used in the PDF (`tlmgr install xcharter fira`)
- `perl` (included with macOS and Linux)
- Microsoft Word on a Mac, only for `finalize-word.sh` or `FINALIZE_WORD=1 bash render-all.sh`

## Rendering

| Command | What it makes |
|:---|:---|
| `bash render-all.sh` | The website, PDF, and Word versions in `docs/`, plus release copies (`docs/Thesis.pdf`, `docs/Thesis.docx`, and `docs/SHA256.txt`). Set `RELEASE_NAME` to change the file names, for example `RELEASE_NAME=Smith_Dissertation bash render-all.sh`. |
| `FINALIZE_WORD=1 bash render-all.sh` | Everything above, then opens Microsoft Word to populate the table of contents and lists of tables and figures. Saves the finished Word file and Word's PDF in `docs/word-release/`; repeat runs replace those generated files. |
| `bash finalize-word.sh` | Runs only the Word-finalization step on the current release file. Use `FORCE=1 bash finalize-word.sh` to replace previously generated files in `docs/word-release/`. |
| `bash render-deidentified.sh` | A PDF with the author, advisor, and institution removed, in `_deidentified/`. Set what it removes in `_quarto-deidentified.yml`. |
| `quarto render --to unl-psychlaw-thesis-html --no-clean` | The website only, leaving the PDF and Word files in `docs/` in place. |
| `quarto preview` | A live preview of the website while you write. |

Use `render-all.sh` rather than a bare `quarto render`: it renders each format separately and finishes the Word file with two steps that Quarto's filters cannot do.

To publish the website with GitHub Pages, push the project to GitHub and set Pages to deploy from the `docs/` folder of the main branch.

## Files

| File | What it is |
|:---|:---|
| `_quarto.yml` | Book settings: title page details, chapter order, bibliography, and formats. |
| `index.qmd` | The UNL title page, abstract, and other front matter for the PDF and Word versions, and the landing page for the website. |
| `_frontmatter-*.qmd` | Abstract, dedication, acknowledgments, and grant information. |
| `01-introduction.qmd` to `05-discussion.qmd` | Sample chapters: Introduction, Legal Background, Psychological Background, Empirical Studies, and General Discussion. Together they show citations, legal citations, a block quote, a table, a figure, every heading level, and statistics written from R. |
| `A-appendix.qmd` | Sample appendix: an item list, a response scale, and an appendix figure. |
| `refs.qmd` | The reference list. |
| `references.bib` | The sample bibliography. |
| `apa-law.csl` | The APA citation style with legal references. Keep it identical to `_extensions/apaquarto/apa-law.csl`. |
| `figures/` | Images for the sample chapters. |
| `_extensions/unl-psychlaw-thesis/` | The format. Its [README](_extensions/unl-psychlaw-thesis/README.md) covers every option, landscape tables and figures, the de-identified copy, and a cheat sheet for entering legal sources in Zotero. |
| `_extensions/apaquarto/` | The [apaquarto](https://github.com/wjschne/apaquarto) extension, which `unl-psychlaw-thesis` uses for citations. |

## Writing

- **Citations:** `[@roese_vohs12]` for parenthetical, `@roese_vohs12` for narrative, `[-@Dobbs22]` for the year only, and `[@Carpenter18, p. 303]` for a pinpoint.
- **Cross-references:** label chapters `{#sec-name}`, tables `{#tbl-name}`, and figures `{#fig-name}`, then write `@sec-name`, `@tbl-name`, or `@fig-name`.
- **Table and figure Notes:** write a paragraph that starts with `*Note.*` right after the table, or inside the figure's `:::` block before its title.
- **Appendix figures:** start the label with `fig-app` and the appendix letter, such as `#fig-appA-flow`, so the figure is numbered A1 rather than A.1.
- **Instrument lists:** add `.unl-instrument-lists` to an appendix heading, as in `A-appendix.qmd`, to keep item lists together with their labels in the Word version.
- **Landscape pages:** wrap a wide table or figure in `::: {.landscape}` and `:::`.

## Acknowledgments

This template is largely based on the work of others, including [apaquarto](https://github.com/wjschne/apaquarto) and the [Monash Quarto thesis template](https://github.com/quarto-monash/thesis).
