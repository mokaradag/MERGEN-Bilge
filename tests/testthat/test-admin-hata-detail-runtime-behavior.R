# ==============================================================================
# Dosya Yolu: tests/testthat/test-admin-hata-detail-runtime-behavior.R
# Açıklama: R/helpers_admin_hata_detail_runtime.R ek dosya/DT inşa yardımcılarının
#           davranışsal testleri. Public yol türetme, indirme butonu, dosya türüne
#           göre önizleme (görsel/video/diğer) ve detay DT tablosu doğrulanır.
# ==============================================================================

testthat::local_edition(3)

if (requireNamespace("shiny", quietly = TRUE)) {
  suppressMessages(library(shiny))
}

.dhr_env <- new.env(parent = globalenv())
# Boş tablo notu ve durum renkleri yönetici grafik dili yardımcılarından gelir;
# üretim sırasıyla önce yüklenir.
.dhr_env$JS <- htmlwidgets::JS
source(
  file.path(resolve_repo_root_for_tests(), "R", "helpers_admin_analytics.R"),
  encoding = "UTF-8", local = .dhr_env
)
source(
  file.path(resolve_repo_root_for_tests(), "R", "helpers_admin_hata_detail_runtime.R"),
  encoding = "UTF-8", local = .dhr_env
)
.dhr_env$admin_turkish_dt_language <- list(emptyTable = "Kayıt yok")
.dhr_env$admin_dt_header_callback <- htmlwidgets::JS("function(thead) {}")

.dhr_html <- function(ui) paste(as.character(ui), collapse = "")

# -----------------------------------------------------------------------------
# admin_ha_attachment_public_path
# -----------------------------------------------------------------------------

test_that("admin_ha_attachment_public_path destek_uploads önekini akıllı uygular", {
  expect_true(is.na(.dhr_env$admin_ha_attachment_public_path("destek_uploads/x.png")))
  urls <- c("destek_uploads/x.png" = "/session/attachment?token=test")
  expect_identical(.dhr_env$admin_ha_attachment_public_path("destek_uploads/x.png", urls),
                   "/session/attachment?token=test")
})

# -----------------------------------------------------------------------------
# admin_ha_attachment_download_button
# -----------------------------------------------------------------------------

test_that("admin_ha_attachment_download_button href, download ve dosya adı içeren bağlantı üretir", {
  skip_if_not_installed("shiny")
  btn <- .dhr_html(.dhr_env$admin_ha_attachment_download_button("/destek_uploads/x.png", "x.png"))
  expect_true(grepl('href="/destek_uploads/x.png"', btn, fixed = TRUE))
  expect_true(grepl('download="x.png"', btn, fixed = TRUE))
  expect_true(grepl("fa-download", btn, fixed = TRUE))
  expect_true(grepl("x.png", btn, fixed = TRUE))
})

# -----------------------------------------------------------------------------
# admin_ha_attachment_item (dosya türüne göre önizleme)
# -----------------------------------------------------------------------------

test_that("admin_ha_attachment_item görsel uzantıda img + zoom kapsayıcı üretir", {
  skip_if_not_installed("shiny")
  html <- .dhr_html(.dhr_env$admin_ha_attachment_item("destek_uploads/foto.png", c("destek_uploads/foto.png" = "/session/photo")))
  expect_true(grepl("<img", html, fixed = TRUE))
  expect_true(grepl("admin-attachment-zoom-container", html, fixed = TRUE))
})

test_that("admin_ha_attachment_item mp4 uzantıda video etiketi üretir", {
  skip_if_not_installed("shiny")
  html <- .dhr_html(.dhr_env$admin_ha_attachment_item("destek_uploads/film.mp4", c("destek_uploads/film.mp4" = "/session/video")))
  expect_true(grepl("<video", html, fixed = TRUE))
  expect_false(grepl("<img", html, fixed = TRUE))
})

test_that("admin_ha_attachment_item önizlenemeyen türde uyarı metni gösterir", {
  skip_if_not_installed("shiny")
  html <- .dhr_html(.dhr_env$admin_ha_attachment_item("destek_uploads/belge.pdf", c("destek_uploads/belge.pdf" = "/session/file")))
  expect_true(grepl("önizlenemez", html, fixed = TRUE))
  expect_false(grepl("<img", html, fixed = TRUE))
})

# -----------------------------------------------------------------------------
# admin_ha_attachment_content
# -----------------------------------------------------------------------------

test_that("admin_ha_attachment_content birden çok dosya için tüm önizlemeleri birleştirir", {
  skip_if_not_installed("shiny")
  html <- .dhr_html(.dhr_env$admin_ha_attachment_content(
    c("destek_uploads/a.png", "destek_uploads/b.mp4"),
    c("destek_uploads/a.png" = "/session/photo", "destek_uploads/b.mp4" = "/session/video")
  ))
  expect_true(grepl("<img", html, fixed = TRUE))
  expect_true(grepl("<video", html, fixed = TRUE))
})

# -----------------------------------------------------------------------------
# admin_ha_detail_datatable
# -----------------------------------------------------------------------------

test_that("admin_ha_detail_datatable boş/NULL veride boş tablo döner", {
  skip_if_not_installed("DT")
  expect_error(.dhr_env$admin_ha_detail_datatable(NULL), NA)
  expect_error(.dhr_env$admin_ha_detail_datatable(data.frame()), NA)
  # Boş kart yerine sessiz "Henüz veri yok" notu görünür.
  html <- .dhr_html(.dhr_env$admin_ha_detail_datatable(data.frame()))
  expect_true(grepl("admin-bos-tablo", html, fixed = TRUE))
  expect_true(grepl("Henüz veri yok", html, fixed = TRUE))
})

test_that("admin_ha_detail_datatable veriyle admin-datatable sınıflı DT üretir", {
  skip_if_not_installed("DT")
  html <- .dhr_html(.dhr_env$admin_ha_detail_datatable(
    data.frame(A = 1, B = "x", stringsAsFactors = FALSE)
  ))
  expect_true(grepl("admin-datatable", html, fixed = TRUE))
})
