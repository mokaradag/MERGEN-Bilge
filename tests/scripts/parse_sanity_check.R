# ==============================================================================
# Dosya Yolu: tests/scripts/parse_sanity_check.R
# Açıklama: Repo içindeki ana R dosyalarının UTF-8 ile parse edilebildiğini
# doğrulayan basit sözdizim kontrol betiği.
#
# Kaynaklar yalnızca UTF-8 olarak okunur. R ayrıştırıcısına yerel kodlama
# verilir ki Türkçe argüman adları Windows CP1254 oturumunda da tanınsın.
# ==============================================================================

root_files <- c(
  "app.R",
  "global.R",
  "ui.R",
  "server.R",
  "welcome_screen.R"
)

root_files <- root_files[file.exists(root_files)]

list_r_files <- function(dir_path) {
  if (!dir.exists(dir_path)) return(character(0))

  list.files(
    dir_path,
    pattern = "\\.R$",
    full.names = TRUE,
    recursive = TRUE
  )
}

r_files <- list_r_files("R")
test_files <- list_r_files("tests/testthat")
script_files <- list_r_files("tests/scripts")

all_files <- unique(c(
  root_files,
  r_files,
  test_files,
  script_files,
  file.path("tests", "testthat.R")
))

all_files <- all_files[file.exists(all_files)]

manifest_ortami <- new.env(parent = baseenv())
source("R/bootstrap_source_manifest.R", encoding = "UTF-8", local = manifest_ortami)

parse_errors <- character(0)

for (f in all_files) {
  tryCatch(
    {
      metin <- manifest_ortami$source_manifest_read_file_with_encoding(f, "UTF-8")
      if (is.na(metin)) stop("Kaynak dosya ge\u00E7erli UTF-8 de\u011Fil.", call. = FALSE)
      parse(text = enc2native(metin), keep.source = FALSE)
      invisible(TRUE)
    },
    error = function(e) {
      parse_errors[[f]] <<- conditionMessage(e)
    }
  )
}

if (length(parse_errors) > 0) {
  for (f in names(parse_errors)) {
    cat(sprintf("[PARSE ERROR] %s: %s\n", f, parse_errors[[f]]))
  }
  stop(sprintf("%d dosyada parse hatas\u0131 var.", length(parse_errors)))
}

cat(sprintf("OK: %d dosya parse edildi.\n", length(all_files)))