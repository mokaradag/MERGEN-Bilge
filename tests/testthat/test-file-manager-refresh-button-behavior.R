# ==============================================================================
# Dosya Yolu: tests/testthat/test-file-manager-refresh-button-behavior.R
# Açıklama: Dosya Yönetimi sayfasındaki "Yenile" butonunun UI sözleşmesini
#           doğrular. Buton, "Tümünü Temizle" ile aynı araç grubunda yer alır,
#           refresh_files girişine bağlıdır ve adını erişilebilir etikette taşır.
#           Gerçek Shiny oturumu/DB GEREKMEZ; yalnızca UI HTML'i incelenir.
# ==============================================================================

testthat::local_edition(3)
if (requireNamespace("shiny", quietly = TRUE)) suppressMessages(library(shiny))

.source_fm_ui <- function() {
  env <- new.env(parent = globalenv())
  source(
    file.path(resolve_repo_root_for_tests(), "R", "module_file_manager_ui.R"),
    encoding = "UTF-8", local = env
  )
  env
}

.fm_ui_html <- function() {
  env <- .source_fm_ui()
  paste(as.character(env$fileManagerUI("fm")), collapse = "\n")
}

testthat::test_that("Dosya Yönetimi UI'sinde Yenile butonu refresh_files girişine bağlı", {
  html <- .fm_ui_html()
  testthat::expect_true(grepl('id="fm-refresh_files"', html, fixed = TRUE))
})

testthat::test_that("Yenile simge düğmesi ikonunu ve erişilebilir adını taşır", {
  html <- .fm_ui_html()
  dugme <- regmatches(html, regexpr('<button[^>]*id="fm-refresh_files"[^>]*>', html, perl = TRUE))
  testthat::expect_match(dugme, "mb-ikon-btn", fixed = TRUE)
  testthat::expect_match(dugme, 'aria-label="Yenile"', fixed = TRUE)
  # FontAwesome sürümüne göre sync-alt -> fa-rotate / fa-sync olabilir; toleranslı doğrula.
  testthat::expect_true(
    grepl("fa-arrows-rotate", html, fixed = TRUE) ||
      grepl("fa-rotate", html, fixed = TRUE) ||
      grepl("fa-sync", html, fixed = TRUE) ||
      grepl("sync-alt", html, fixed = TRUE)
  )
  testthat::expect_true(grepl("Yenile", html, fixed = TRUE))
})

testthat::test_that("Yenile ve Tümünü Temizle aynı buton grubunda yer alır", {
  html <- .fm_ui_html()
  testthat::expect_true(grepl("mb-liste-araclar-son", html, fixed = TRUE))
  testthat::expect_true(grepl('id="fm-clear_files"', html, fixed = TRUE))
})

testthat::test_that("Yenile butonu Tümünü Temizle butonundan ÖNCE gelir", {
  html <- .fm_ui_html()
  poz_refresh <- regexpr('id="fm-refresh_files"', html, fixed = TRUE)
  poz_clear <- regexpr('id="fm-clear_files"', html, fixed = TRUE)
  testthat::expect_true(poz_refresh > 0 && poz_clear > 0)
  testthat::expect_lt(poz_refresh, poz_clear)
})

testthat::test_that("Tümünü temizle düğmesi sessiz ama yıkıcı kimliğini korur", {
  html <- .fm_ui_html()
  testthat::expect_true(grepl("mb-sessiz-btn-tehlike", html, fixed = TRUE))
  testthat::expect_true(grepl("Tümünü temizle", html, fixed = TRUE))
})
