# ==============================================================================
# Dosya Yolu: tests/testthat/test-shiny-istemci-olay-sozlesmesi.R
# Açıklama: Tarayıcı betiklerinin Shiny ile olay ve mesaj sözleşmesi.
# ==============================================================================

.istemci_betikleri <- function() {
  yollar <- list.files(file.path(resolve_repo_root_for_tests(), "www", "js"),
                       pattern = "[.]js$", full.names = TRUE)
  stats::setNames(lapply(yollar, function(y) {
    paste(readLines(y, encoding = "UTF-8", warn = FALSE), collapse = "\n")
  }), basename(yollar))
}

testthat::test_that("Shiny mesaj işleyicileri tam olarak tek parametre alır", {
  # Shiny aksi halde kaydı reddeder ve betiğin geri kalanı çalışmaz.
  desen <- paste0("addCustomMessageHandler\\(\\s*['\"]([^'\"]+)['\"]\\s*,\\s*",
                  "(?:function\\s*[\\w$]*\\s*)?\\(([^)]*)\\)")
  bulunan <- 0L
  ihlal <- character(0)
  for (ad in names(betikler <- .istemci_betikleri())) {
    kayitlar <- regmatches(betikler[[ad]], gregexpr(desen, betikler[[ad]], perl = TRUE))[[1]]
    bulunan <- bulunan + length(kayitlar)
    parametreler <- sub(".*\\(([^)]*)\\)$", "\\1", kayitlar)
    hatali <- !nzchar(trimws(parametreler)) | grepl(",", parametreler, fixed = TRUE)
    ihlal <- c(ihlal, paste(ad, kayitlar[hatali])[any(hatali)])
  }
  testthat::expect_gt(bulunan, 20L)
  testthat::expect_identical(ihlal, character(0))
})

testthat::test_that("Shiny olayları yerel addEventListener ile dinlenmez", {
  # Shiny olayları jQuery ile tetikler; yerel dinleyici hiç çağrılmaz.
  olu <- vapply(.istemci_betikleri(), grepl, logical(1),
                pattern = "addEventListener\\(\\s*['\"]shiny:", perl = TRUE)
  testthat::expect_identical(names(olu)[olu], character(0))
})
