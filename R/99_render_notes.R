# 99_render_notes.R - turn the markdown notes into stand-alone HTML pages (charts embedded)
# Open the .html files by double-clicking: they look right in any browser, with tables and charts.
# Uses the pandoc that ships with RStudio. Run from the project folder: Rscript R/99_render_notes.R
pandoc <- Sys.which("pandoc")
if (pandoc == "") pandoc <- "C:/Program Files/RStudio/resources/app/bin/quarto/bin/tools/pandoc.exe"
for (f in c("Explained.md", "EDA_notes.md", "GLM_notes.md")) {
  out <- sub("\\.md$", ".html", f)
  meta <- if (f == "Explained.md") character(0) else c("--metadata", paste0("pagetitle=", sub("\\.md$", "", f)))
  status <- system2(pandoc, c(shQuote(f), "-o", shQuote(out), "--standalone", "--embed-resources", "--toc", "--toc-depth=2",
                              "--css", "docs/notes.css", meta))
  cat(f, "->", out, if (status == 0) "done" else "FAILED", "\n")
}
