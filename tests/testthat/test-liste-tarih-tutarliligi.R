# ==============================================================================
# Dosya Yolu: tests/testthat/test-liste-tarih-tutarliligi.R
# Açıklama: Söyleşi geçmişi DB duvar saati gün hesabı, Dosya Yönetimi İstanbul
#           zaman damgası, gece yarısı yardımcısı ve NA kayıtlı söyleşi grubu
#           tutarlılığı için regresyon testleri.
# ==============================================================================

.repo_koku <- function() {
  normalizePath(file.path(testthat::test_path(), "..", ".."), winslash = "/", mustWork = TRUE)
}

test_that("UTC etiketli DB duvar saati 22:00 ertesi güne kaymadan İstanbul gününü korur", {
  kok <- .repo_koku()
  env <- new.env(parent = globalenv())
  env$`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
  sys.source(file.path(kok, "R", "helpers_chat_message_formatting.R"), envir = env)

  db_duvar_saati <- as.POSIXct("2026-12-23 22:00:00", tz = "UTC")
  sn <- env$mergen_chat_activity_seconds(db_duvar_saati, tz = "Europe/Istanbul")
  gun <- as.Date(as.POSIXct(sn, origin = "1970-01-01", tz = "Europe/Istanbul"), tz = "Europe/Istanbul")
  expect_identical(format(gun, "%Y-%m-%d"), "2026-12-23")
})

test_that("fm_format_file_timestamp UTC zamanını İstanbul saatine ve saniye hassasiyetine çevirir", {
  kok <- .repo_koku()
  env <- new.env(parent = globalenv())
  sys.source(file.path(kok, "R", "helpers_file_manager_policy.R"), envir = env)

  utc_an <- as.POSIXct("2026-12-22 21:15:00", tz = "UTC")
  expect_identical(
    env$fm_format_file_timestamp(path = NULL, fallback_time = utc_an),
    "2026-12-23 00:15:00.000000"
  )
})

test_that("mb_kisa_tarih boş saat dilimini İstanbul olarak yorumlar ve gece yarısı yardımcısı mevcuttur", {
  kok <- .repo_koku()
  env <- new.env(parent = globalenv())
  sys.source(file.path(kok, "R", "helpers_liste_sayfasi_ui.R"), envir = env)

  expect_true(is.function(env$mb_istanbul_gun_reaktif))
  zaman <- as.POSIXct("2026-12-22 21:15:00", tz = "UTC")
  attr(zaman, "tzone") <- ""
  simdi <- as.POSIXct("2026-12-22 21:20:00", tz = "UTC")
  expect_identical(env$mb_kisa_tarih(zaman, simdi = simdi), "00:15")
})

test_that("geçmişin sıralama sütunu yıl dönümünde iki yönde kronolojiyi korur", {
  env <- new.env(parent = globalenv())
  sys.source(file.path(resolve_repo_root_for_tests(), "R", "helpers_liste_sayfasi_ui.R"), envir = env)
  tarihler <- c("01.01.2027 - 00:01", "31.12.2026 - 23:59", "01.02.2027 - 00:00")
  sonuc <- env$mb_gecmis_tablosu(data.frame(Tarih = tarihler, Cevap = "Yanıt"))
  expect_identical(sonuc$Tarih, tarihler)
  expect_identical(order(sonuc$Zaman), c(2L, 1L, 3L))
  expect_identical(order(sonuc$Zaman, decreasing = TRUE), c(3L, 1L, 2L))
})
