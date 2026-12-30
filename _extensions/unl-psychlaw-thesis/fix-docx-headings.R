#!/usr/bin/env Rscript
# fix-docx-headings.R: Word CHAPTER/APPENDIX headings and table spacers (render-all.sh runs it).
# usage: Rscript fix-docx-headings.R IN.docx [OUT.docx]

suppressWarnings({
  if (!requireNamespace("xml2", quietly = TRUE)) {
    stop("fix-docx-headings.R requires the 'xml2' package.", call. = FALSE)
  }
})

args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 1L) {
  stop("Usage: Rscript fix-docx-headings.R <input.docx> [output.docx]",
       call. = FALSE)
}
in_path  <- normalizePath(args[[1]], mustWork = TRUE)
out_path <- if (length(args) >= 2L) args[[2]] else in_path

exdir <- tempfile("fix-docx-headings-")
dir.create(exdir)
on.exit(unlink(exdir, recursive = TRUE), add = TRUE)
utils::unzip(in_path, exdir = exdir)

doc_path <- file.path(exdir, "word", "document.xml")
if (!file.exists(doc_path)) {
  stop("Not a DOCX file (word/document.xml missing): ", in_path, call. = FALSE)
}
doc <- xml2::read_xml(doc_path)
ns  <- xml2::xml_ns(doc)

xml_escape <- function(x) {
  x <- stringr::str_replace_all(x, stringr::fixed("&"), "&amp;")
  x <- stringr::str_replace_all(x, stringr::fixed("<"), "&lt;")
  stringr::str_replace_all(x, stringr::fixed(">"), "&gt;")
}

ws <- "[ \\t\\n\\r\\f\\x{0B}]"

w_uri <- "http://schemas.openxmlformats.org/wordprocessingml/2006/main"

rewrite_heading <- function(p, prefix_line, title_line) {
  rpr <- xml2::xml_find_first(p, "./w:r/w:rPr", ns)
  rpr_xml <- if (inherits(rpr, "xml_missing")) "" else as.character(rpr)

  xml2::xml_remove(xml2::xml_find_all(p, "./w:r", ns))

  run_xml <- sprintf(
    paste0(
      '<w:r xmlns:w="%s">%s',
      '<w:t xml:space="preserve">%s</w:t>',
      '<w:br/>',
      '<w:t xml:space="preserve">%s</w:t>',
      '</w:r>'
    ),
    w_uri, rpr_xml, xml_escape(prefix_line), xml_escape(title_line)
  )
  xml2::xml_add_child(p, xml2::read_xml(run_xml))
  invisible(TRUE)
}

fix_heading <- function(p) {
  text <- xml2::xml_find_all(p, ".//w:t", ns) |>
    xml2::xml_text() |>
    paste(collapse = "") |>
    trimws()
  if (!nzchar(text)) return(FALSE)

  nbsp <- "\u00a0"

  hit <- stringr::str_match(
    text, stringr::regex(paste0("^([0-9]+)\\.?", ws, "+(.+)$"), dotall = TRUE))
  if (!is.na(hit[1, 1])) {
    rewrite_heading(p, paste0("CHAPTER", nbsp, hit[1, 2]),
                    stringr::str_to_upper(trimws(hit[1, 3])))
    return(TRUE)
  }

  hit <- stringr::str_match(text, stringr::regex(
    paste0("^Appendix", ws, "+([A-Z]+)", ws, "*[\\x{2014}\\x{2013}-]", ws, "*(.+)$"),
    dotall = TRUE))
  if (!is.na(hit[1, 1])) {
    rewrite_heading(p, paste0("APPENDIX", nbsp, hit[1, 2]),
                    stringr::str_to_upper(trimws(hit[1, 3])))
    return(TRUE)
  }

  FALSE
}

headings <- xml2::xml_find_all(
  doc, "//w:p[w:pPr/w:pStyle[@w:val = 'Heading1']]", ns
)
changes <- sum(vapply(headings, fix_heading, logical(1)))

spacer_xml <- sprintf(
  paste0(
    '<w:p xmlns:w="%s"><w:pPr>',
    '<w:spacing w:before="0" w:after="0" w:line="240" w:lineRule="auto"/>',
    '<w:rPr><w:sz w:val="2"/><w:szCs w:val="2"/></w:rPr>',
    '</w:pPr></w:p>'
  ),
  w_uri
)
not_marker <- "not(self::w:bookmarkStart or self::w:bookmarkEnd)"
cell_end <- xml2::xml_find_all(
  doc, sprintf("//w:tc/w:tbl[not(following-sibling::*[%s])]", not_marker), ns
)
touching <- xml2::xml_find_all(
  doc, sprintf("//w:tbl[following-sibling::*[%s][1][self::w:tbl]]", not_marker), ns
)
for (tbl in cell_end) {
  xml2::xml_add_sibling(tbl, xml2::read_xml(spacer_xml), .where = "after")
}
for (tbl in touching) {
  xml2::xml_add_sibling(tbl, xml2::read_xml(spacer_xml), .where = "after")
}
spacers <- length(cell_end) + length(touching)

xml2::write_xml(doc, doc_path, options = "as_xml")

repack <- function(dir, zipfile) {
  entries <- list.files(dir, all.files = TRUE, no.. = TRUE)
  entries <- c(intersect("[Content_Types].xml", entries),
               setdiff(entries, "[Content_Types].xml"))
  zip_cmd <- Sys.getenv("R_ZIPCMD", "zip")
  if (nzchar(Sys.which(zip_cmd))) {
    old <- setwd(dir)
    on.exit(setwd(old), add = TRUE)
    status <- utils::zip(zipfile, files = entries, flags = "-r -q -X -D",
                         zip = zip_cmd)
    if (!identical(as.integer(status), 0L)) {
      stop("zip failed with status ", status, call. = FALSE)
    }
  } else if (requireNamespace("zip", quietly = TRUE)) {
    zip::zipr(zipfile, files = entries, root = dir, recurse = TRUE,
              include_directories = FALSE)
  } else {
    stop("fix-docx-headings.R needs the zip command or the 'zip' package.",
         call. = FALSE)
  }
  invisible(zipfile)
}

zip_tmp <- tempfile(fileext = ".docx")
repack(exdir, zip_tmp)

if (!file.copy(zip_tmp, out_path, overwrite = TRUE)) {
  stop("Failed to write output to ", out_path, call. = FALSE)
}

cat(sprintf("fix-docx-headings: %d heading(s) reformatted in %s\n",
            changes, basename(out_path)))
if (spacers > 0L) {
  cat(sprintf("fix-docx-headings: %d paragraph(s) put after tables\n", spacers))
}
