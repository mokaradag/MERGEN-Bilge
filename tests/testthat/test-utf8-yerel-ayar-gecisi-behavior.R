# Windows yerel kodlama koruması ve önceden oluşturulmuş Türkçe yollar.

.yerel_yardimci_ortami <- function() {
  ortam <- new.env(parent = baseenv())
  yol <- file.path(resolve_repo_root_for_tests(), "R", "bootstrap_log_path.R")
  eval(parse_r_file_utf8(yol), envir = ortam)
  ortam
}

test_that("Windows'ta sistem ve etkin R kodlaması birlikte UTF-8 değilse geçiş yapılmaz", {
  ortam <- .yerel_yardimci_ortami()
  cagrilar <- list()
  ortam$Sys.setlocale <- function(kategori, yerel) {
    cagrilar[[length(cagrilar) + 1L]] <<- c(kategori, yerel)
    yerel
  }
  bilgiler <- list(
    cp1254 = list(system.codepage = 1254L, codepage = 1254L, `UTF-8` = FALSE),
    cp1254_etkin = list(system.codepage = 65001L, codepage = 1254L, `UTF-8` = FALSE),
    cp1254_sistem = list(system.codepage = 1254L, codepage = 65001L, `UTF-8` = TRUE),
    sistem_eksik = list(codepage = 65001L, `UTF-8` = TRUE),
    sistem_bilinmiyor = list(system.codepage = NA_integer_, codepage = 65001L, `UTF-8` = TRUE),
    sistem_gecersiz = list(system.codepage = "65001", codepage = 65001L, `UTF-8` = TRUE),
    etkin_eksik = list(system.codepage = 65001L, `UTF-8` = TRUE),
    etkin_bilinmiyor = list(system.codepage = 65001L, codepage = NA_integer_, `UTF-8` = TRUE),
    isaret_eksik = list(system.codepage = 65001L, codepage = 65001L),
    isaret_tutarsiz = list(system.codepage = 65001L, codepage = 65001L, `UTF-8` = FALSE),
    sayfa_tutarsiz = list(system.codepage = 65001L, codepage = 1254L, `UTF-8` = TRUE)
  )
  for (ad in names(bilgiler)) {
    for (kategori in c("LC_ALL", "LC_CTYPE", "LC_COLLATE")) {
      hedef <- if (kategori == "LC_ALL") "en_US.UTF-8" else "Turkish_Turkey.UTF-8"
      expect_false(ortam$mergen_utf8_yerel_ayari_dene(
        kategori, hedef, bilgi = bilgiler[[ad]], windows = TRUE
      ), info = paste(kategori, ad))
    }
  }
  expect_length(cagrilar, 0L)
})

test_that("Windows'ta iki kodlama da UTF-8 ise ve Windows dışında yerel ayar denenir", {
  ortam <- .yerel_yardimci_ortami()
  cagrilar <- list()
  ortam$Sys.setlocale <- function(kategori, yerel) {
    cagrilar[[length(cagrilar) + 1L]] <<- c(kategori, yerel)
    yerel
  }
  ortam$.Platform <- list(OS.type = "windows")
  ortam$l10n_info <- function() {
    list(system.codepage = 65001L, codepage = 65001L, `UTF-8` = TRUE)
  }
  expect_true(ortam$mergen_utf8_yerel_ayari_dene("LC_ALL", "en_US.UTF-8"))
  expect_true(ortam$mergen_utf8_yerel_ayari_dene("LC_CTYPE", "Turkish_Turkey.UTF-8"))

  ortam$.Platform <- list(OS.type = "unix")
  ortam$l10n_info <- function() stop("Windows dışında kod sayfası sorgulanmamalı")
  expect_true(ortam$mergen_utf8_yerel_ayari_dene("LC_COLLATE", "Turkish_Turkey.UTF-8"))
  expect_identical(cagrilar, list(
    c("LC_ALL", "en_US.UTF-8"),
    c("LC_CTYPE", "Turkish_Turkey.UTF-8"),
    c("LC_COLLATE", "Turkish_Turkey.UTF-8")
  ))
})

test_that("başarısız yerel ayar denemesi başarı olarak bildirilmez", {
  ortam <- .yerel_yardimci_ortami()
  ortam$Sys.setlocale <- function(...) stop("Yerel ayar kurulamadı")
  expect_silent(expect_false(ortam$mergen_utf8_yerel_ayari_dene(
    "LC_CTYPE", "Turkish_Turkey.UTF-8", windows = FALSE
  )))
  for (sonuc in list("", NA_character_, NULL, character(), 1L, c("a", "b"))) {
    ortam$Sys.setlocale <- function(...) {
      warning("Yerel ayar kurulamadı")
      sonuc
    }
    expect_silent(expect_false(ortam$mergen_utf8_yerel_ayari_dene(
      "LC_CTYPE", "Turkish_Turkey.UTF-8", windows = FALSE
    )))
  }
})

test_that("yerel ayar denemelerinden sonra Türkçe yollar, Shiny kaynakları ve _snaps kullanılabilir", {
  skip_if(!identical(.Platform$OS.type, "windows") && !isTRUE(l10n_info()[["UTF-8"]]),
          "Türkçe dosya adları için UTF-8 yerel gerekli.")

  sonuc <- callr::r(function(yardimci) {
    kok <- withr::local_tempdir(pattern = "mergen-yerel-")
    uygulama <- file.path(kok, "04 - Geliştirme", "MERGEN Bilge")
    stopifnot(dir.create(file.path(uygulama, "www", "css"), recursive = TRUE))
    stopifnot(dir.create(file.path(uygulama, "Eğitim", "Uygulama Uzmanı"), recursive = TRUE))
    withr::local_dir(uygulama)

    onceki_yol <- normalizePath(".", winslash = "/", mustWork = TRUE)
    onceki_kodlama <- l10n_info()
    onceki_ctype <- Sys.getlocale("LC_CTYPE")
    onceki_collate <- Sys.getlocale("LC_COLLATE")

    yardimci("LC_CTYPE", "Turkish_Turkey.UTF-8")
    yardimci("LC_COLLATE", "Turkish_Turkey.UTF-8")
    yardimci("LC_ALL", "en_US.UTF-8")
    yardimci("LC_CTYPE", "Turkish_Turkey.UTF-8")

    css <- normalizePath(file.path("www", "css"), winslash = "/", mustWork = TRUE)
    onek <- "mergen-yerel-ayar-test-css"
    shiny::addResourcePath(onek, file.path("www", "css"))
    egitim <- normalizePath(file.path("Eğitim", "Uygulama Uzmanı"), winslash = "/", mustWork = TRUE)
    snaps <- file.path(onceki_yol, "_snaps")

    list(
      kodlama_korundu = identical(l10n_info(), onceki_kodlama),
      cp1254 = identical(onceki_kodlama[["system.codepage"]], 1254L),
      ctype_korundu = identical(Sys.getlocale("LC_CTYPE"), onceki_ctype),
      collate_korundu = identical(Sys.getlocale("LC_COLLATE"), onceki_collate),
      css_gecerli = dir.exists(css) && grepl("Geliştirme", enc2utf8(css), fixed = TRUE),
      kaynak_kaydi = onek %in% names(shiny::resourcePaths()),
      egitim_gecerli = dir.exists(egitim),
      snaps_gecerli = dir.create(snaps) && dir.exists(snaps)
    )
  }, args = list(yardimci = .yerel_yardimci_ortami()$mergen_utf8_yerel_ayari_dene))

  expect_true(sonuc$kodlama_korundu)
  if (sonuc$cp1254) {
    expect_true(sonuc$ctype_korundu)
    expect_true(sonuc$collate_korundu)
  }
  expect_true(sonuc$css_gecerli)
  expect_true(sonuc$kaynak_kaydi)
  expect_true(sonuc$egitim_gecerli)
  expect_true(sonuc$snaps_gecerli)
})
