# ==============================================================================
# Dosya Yolu: tests/testthat/test-kuresel-kaynak-yalitimi-behavior.R
# Açıklama: Test dosyaları arası küresel ortam sızıntısı regresyon testleri.
#
#           Langflow yardımcıları küresel ortamda kaldığında kayıtlı söyleşi
#           yükleme yolu `exists()` kancasıyla onları bulup `api_config`
#           olmadan çağırıyor ve test sonucu dosya sırasına bağlı kalıyordu.
#           - local_kuresel_kaynak() kapsam bitince yalnızca eklediği adları
#             kaldırır; önceden var olan adlara dokunmaz.
#           - Hiçbir test dosyası Langflow yardımcılarını doğrudan küresel
#             ortama yüklemez.
#           Ağ/DB GEREKMEZ.
# ==============================================================================

testthat::test_that("geçici küresel yükleme kapsam bitince yalnızca eklediği adları kaldırır", {
  # Tam koşumda uygulama önyüklemesi aynı adları önceden yüklemiş olabilir;
  # test kendi başlangıç durumunu kurar ve bitince eski hâli geri koyar.
  gecici <- new.env(parent = globalenv())
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_langflow_runtime.R"),
         encoding = "UTF-8", local = gecici)
  onceden <- intersect(ls(gecici, all.names = TRUE), ls(globalenv(), all.names = TRUE))
  saklanan <- mget(onceden, envir = globalenv())
  rm(list = onceden, envir = globalenv())
  withr::defer(list2env(saklanan, envir = globalenv()))

  # Önceden var olan ad kaynakta yeniden tanımlansa da kaldırılmaz.
  onceki_ad <- "normalize_langflow_base_url"
  assign(onceki_ad, function(...) "önceden", envir = globalenv())
  withr::defer(suppressWarnings(rm(list = onceki_ad, envir = globalenv())))

  kapsam <- function() {
    eklenen <- local_kuresel_kaynak("helpers_langflow_runtime.R")
    list(
      eklenen = eklenen,
      gorunur = exists("mergen_langflow_setting_flags", envir = globalenv(), inherits = FALSE)
    )
  }
  sonuc <- kapsam()

  testthat::expect_true(sonuc$gorunur)
  testthat::expect_true("mergen_langflow_setting_flags" %in% sonuc$eklenen)
  testthat::expect_length(intersect(sonuc$eklenen, ls(globalenv(), all.names = TRUE)), 0L)
  testthat::expect_false(exists("mergen_langflow_setting_flags", envir = globalenv(), inherits = FALSE))
  testthat::expect_false(onceki_ad %in% sonuc$eklenen)
  testthat::expect_true(exists(onceki_ad, envir = globalenv(), inherits = FALSE))
})

testthat::test_that("hiçbir test dosyası Langflow yardımcılarını doğrudan küresel ortama yüklemez", {
  test_dizini <- file.path(resolve_repo_root_for_tests(), "tests", "testthat")
  dosyalar <- list.files(test_dizini, pattern = "^test-.*\\.R$", full.names = TRUE)
  desen <- 'helpers_langflow_(runtime|sources)\\.R"\\) *, *encoding = "UTF-8", *local = globalenv\\(\\)'
  ihlaller <- character(0)
  for (dosya in dosyalar) {
    metin <- paste(readLines(dosya, encoding = "UTF-8", warn = FALSE), collapse = " ")
    metin <- gsub("[[:space:]]+", " ", metin)
    if (grepl(desen, metin)) ihlaller <- c(ihlaller, basename(dosya))
  }
  testthat::expect_identical(ihlaller, character(0))
})
