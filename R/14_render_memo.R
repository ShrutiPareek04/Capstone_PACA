# 14_render_memo.R - build the Modelling Memo PDFs from markdown
#   memo/Modelling_Memo.md -> Modelling_Memo.pdf   the current memo: Stage 1 (§1-§10) and Stage 2 (§11-§15)
#   memo/Stage1_Memo.md    -> Stage1_Memo.pdf      the Stage 1 memo as submitted, kept unchanged for the record
#   report/Pricing_Report.md -> Pricing_Report.pdf  the regulatory pricing report (Stage 2), same print style
# 1. pandoc turns the markdown into one self-contained HTML page (charts embedded, styled by memo/memo.css)
# 2. a headless Edge/Chrome browser (via chromote) prints that page to an A4 PDF with page numbers
# Run from anywhere: Rscript R/14_render_memo.R
PROJECT <- if (file.exists("memo/Modelling_Memo.md")) getwd() else "C:/Users/shrut/Documents/Capstone_PACA"
setwd(PROJECT)
PROJECT <- normalizePath(PROJECT, winslash = "/")

pandoc <- Sys.which("pandoc")
if (pandoc == "") pandoc <- "C:/Program Files/RStudio/resources/app/bin/quarto/bin/tools/pandoc.exe"
# chromote needs a Chromium browser. Edge ships with Windows, so use it if Chrome is not set.
if (Sys.getenv("CHROMOTE_CHROME") == "") {
  edge <- "C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe"
  if (file.exists(edge)) Sys.setenv(CHROMOTE_CHROME = edge)
}
library(chromote)

render_memo <- function(name, footer_title, dir = "memo") {
  html <- file.path(PROJECT, dir, paste0(name, ".html")); pdf <- file.path(PROJECT, dir, paste0(name, ".pdf"))
  status <- system2(pandoc, c(file.path(dir, paste0(name, ".md")), "-o", shQuote(html), "--standalone", "--embed-resources",
                              "--css", "memo/memo.css", "--resource-path", ".", "--columns=1000"))  # wide columns: let tables size to content
  stopifnot("pandoc failed" = status == 0)
  b <- ChromoteSession$new(); on.exit(b$close(), add = TRUE)
  loaded <- b$Page$loadEventFired(wait_ = FALSE)
  invisible(b$Page$navigate(paste0("file:///", html), wait_ = FALSE))
  invisible(b$wait_for(loaded))
  Sys.sleep(1)  # let the embedded images finish decoding
  footer <- paste0('<div style="font-family:Segoe UI,sans-serif;font-size:7.5px;color:#666;width:100%;padding:0 15mm;',
                   'display:flex;justify-content:space-between"><span>', footer_title, ": claim frequency, ",
                   "Provence-Alpes-C&ocirc;te d'Azur (R93)</span>",
                   '<span>Page <span class="pageNumber"></span> of <span class="totalPages"></span></span></div>')
  res <- b$Page$printToPDF(printBackground = TRUE, preferCSSPageSize = TRUE, displayHeaderFooter = TRUE,
                           headerTemplate = "<span></span>", footerTemplate = footer)
  writeBin(jsonlite::base64_dec(res$data), pdf)
  cat("PDF:", pdf, "\n")
}

render_memo("Modelling_Memo", "Modelling Memo, Stages 1 and 2")
render_memo("Stage1_Memo", "Modelling Memo, Stage 1")
render_memo("Pricing_Report", "Pricing Report", dir = "report")
