# İzole test ve VM kanıt koşucularının ürettiği alt süreç koruması.

testthat::test_that("izole koşucular Windows alt süreçlerinde yerel kodlamayı zorlamaz", {
  kok <- resolve_repo_root_for_tests()
  for (dosya in c("tests/scripts/run_full_testthat_isolated.R",
                  "tools/run_full_testthat_isolated.R",
                  "tests/scripts/run_vm_evidence_gate.R")) {
    metin <- read_source_text_utf8(file.path(kok, dosya))
    satirlar <- trimws(strsplit(metin, "\n", fixed = TRUE)[[1L]])
    koruma <- which(satirlar == "\"if (.Platform$OS.type != 'windows') {\",")
    testthat::expect_length(koruma, 1L)
    if (length(koruma) != 1L) next

    cagrilar <- grep("Sys.setlocale(", satirlar, fixed = TRUE)
    testthat::expect_identical(cagrilar, koruma + 2L, info = dosya)
    testthat::expect_identical(satirlar[koruma + c(4L, 5L)], c("\"  }\",", "\"}\","), info = dosya)

    alt_kod <- eval(parse(text = paste0(
      "c(", paste(satirlar[koruma + 0:5], collapse = "\n"), "NULL)"
    )), envir = baseenv())
    ortam <- new.env(parent = baseenv())
    ortam$Sys.setlocale <- function(...) stop("Windows alt sürecinde yerel ayar denendi")
    ortam$.Platform <- list(OS.type = "windows")
    testthat::expect_invisible(eval(parse(text = alt_kod), envir = ortam))
    testthat::expect_false(exists("ok", envir = ortam, inherits = FALSE))

    ortam$.Platform <- list(OS.type = "unix")
    ortam$Sys.setlocale <- function(kategori, yerel) {
      testthat::expect_identical(kategori, "LC_CTYPE")
      testthat::expect_identical(yerel, "C.UTF-8")
      yerel
    }
    eval(parse(text = alt_kod), envir = ortam)
    testthat::expect_true(ortam$ok)
  }
})
