# ==============================================================================
# Dosya Yolu: tests/testthat/test-utf8-yerel-ayar-gecisi-behavior.R
# Açıklama: Windows'ta sistem kod sayfası CP1254 iken çalışma zamanında UTF-8
#           yerel ayara geçilmediğini ve Türkçe yolların (Geliştirme, Eğitim,
#           Uygulama Uzmanı) normalizePath/addResourcePath/dir.create içinde
#           bozulmadığını doğrular. Gerileme: üretim açılışı "'<fe>tir' içinde
#           geçersiz çokbaytlı dize" ile, testthat ise "dosya ismi dönüştürme
#           sorunu" ile düşüyordu.
# ==============================================================================

# Yardımcı, app.R ve run_mergen_prod.R'de global.R'den önce yüklenen
# R/bootstrap_log_path.R içindedir; test ortamını kirletmemek için ayrı ortama yüklenir.
# CP1254 yerelde de doğru okunsun diye dosya bayt olarak alınıp UTF-8 ayrıştırılır.
.yerel_dosya_metni <- function(goreli) {
  yol <- file.path(resolve_repo_root_for_tests(), goreli)
  metin <- rawToChar(readBin(yol, what = "raw", n = file.info(yol)$size))
  Encoding(metin) <- "UTF-8"
  metin
}

.yerel_yardimci_ortami <- local({
  ortam <- new.env(parent = baseenv())
  ifadeler <- parse(text = .yerel_dosya_metni(file.path("R", "bootstrap_log_path.R")),
                    encoding = "UTF-8", keep.source = FALSE)
  for (ifade in ifadeler) eval(ifade, envir = ortam)
  ortam
})
mergen_utf8_yerel_ayari_dene <- .yerel_yardimci_ortami$mergen_utf8_yerel_ayari_dene

# Bu sistemde kurulabilen ve mevcuttan farklı bir LC_CTYPE hedefi seçer; böylece
# deneme yapılsaydı değişikliğin görüleceği kesinleşir.
.yerel_farkli_hedef <- function(eski) {
  for (aday in c("C.UTF-8", "en_US.UTF-8", "C", "English_United States.1252", "Turkish_Turkey.1254")) {
    kurulan <- suppressWarnings(Sys.setlocale("LC_CTYPE", aday))
    suppressWarnings(Sys.setlocale("LC_CTYPE", eski))
    if (nzchar(kurulan) && !identical(kurulan, eski)) return(aday)
  }
  NA_character_
}

test_that("Windows'ta CP1254 sistem kod sayfasında UTF-8 yerel denemesi LC_CTYPE değerine dokunmaz", {
  eski <- Sys.getlocale("LC_CTYPE")
  withr::defer(suppressWarnings(Sys.setlocale("LC_CTYPE", eski)))
  hedef <- .yerel_farkli_hedef(eski)
  skip_if(is.na(hedef), "Mevcuttan farklı kurulabilir bir LC_CTYPE bulunamadı.")

  expect_false(mergen_utf8_yerel_ayari_dene("LC_CTYPE", hedef,
                                            bilgi = list(system.codepage = 1254L), windows = TRUE))
  expect_identical(Sys.getlocale("LC_CTYPE"), eski)

  # Eski R sürümlerinde alan yoksa ya da NA ise geçiş yapılmaz (güvenli varsayılan).
  expect_false(mergen_utf8_yerel_ayari_dene("LC_CTYPE", hedef, bilgi = list(codepage = 1254L), windows = TRUE))
  expect_false(mergen_utf8_yerel_ayari_dene("LC_CTYPE", hedef,
                                            bilgi = list(system.codepage = NA_integer_), windows = TRUE))
  expect_identical(Sys.getlocale("LC_CTYPE"), eski)
})

test_that("sistem kod sayfası UTF-8 ise ya da Windows dışında yerel denemesi uygulanır", {
  eski <- Sys.getlocale("LC_CTYPE")
  withr::defer(suppressWarnings(Sys.setlocale("LC_CTYPE", eski)))
  hedef <- .yerel_farkli_hedef(eski)
  skip_if(is.na(hedef), "Mevcuttan farklı kurulabilir bir LC_CTYPE bulunamadı.")

  expect_true(mergen_utf8_yerel_ayari_dene("LC_CTYPE", hedef,
                                           bilgi = list(system.codepage = 65001L), windows = TRUE))
  expect_false(identical(Sys.getlocale("LC_CTYPE"), eski))

  suppressWarnings(Sys.setlocale("LC_CTYPE", eski))
  expect_true(mergen_utf8_yerel_ayari_dene("LC_CTYPE", hedef, bilgi = list(), windows = FALSE))
  expect_false(identical(Sys.getlocale("LC_CTYPE"), eski))
})

test_that("Türkçe klasör adlı çalışma dizininde yerel ayar denemesi sonrası kaynak yolu ve _snaps klasörü çalışır", {
  # Windows dışında Türkçe dosya adı yalnız UTF-8 yerelde temsil edilebilir.
  skip_if(!identical(.Platform$OS.type, "windows") && !isTRUE(l10n_info()[["UTF-8"]]),
          "Türkçe dosya adları için UTF-8 yerel gerekli.")
  eski_yerel <- Sys.getlocale("LC_CTYPE")
  withr::defer(suppressWarnings(Sys.setlocale("LC_CTYPE", eski_yerel)))

  kok <- withr::local_tempdir(pattern = "mergen-yerel-")
  uygulama <- file.path(kok, "04 - Geliştirme", "MERGEN Bilge")
  expect_true(dir.create(file.path(uygulama, "www", "css"), recursive = TRUE))
  expect_true(dir.create(file.path(uygulama, "Eğitim", "Uygulama Uzmanı"), recursive = TRUE))
  withr::local_dir(uygulama)

  # testthat'in _snaps yolu gibi, geçişten ÖNCE üretilmiş yerel bir yol.
  onceki_yol <- normalizePath(".", winslash = "/", mustWork = TRUE)

  # global.R ve run_mergen_prod.R'deki Türkçe LC_CTYPE denemesi (gerçek koruma ile).
  mergen_utf8_yerel_ayari_dene("LC_CTYPE", "Turkish_Turkey.UTF-8")
  sistem <- suppressWarnings(as.integer(l10n_info()[["system.codepage"]]))
  if (identical(.Platform$OS.type, "windows") && !identical(sistem, 65001L)) {
    expect_identical(Sys.getlocale("LC_CTYPE"), eski_yerel)
  }

  # app.R'deki www kaydı gibi göreli yol: önceden staticPath -> normalizePath düşüyordu.
  css <- normalizePath(file.path("www", "css"), winslash = "/", mustWork = TRUE)
  expect_true(dir.exists(css))
  expect_true(grepl("Geliştirme", enc2utf8(css), fixed = TRUE))

  onek <- "mergen-yerel-ayar-test-css"
  withr::defer(if (onek %in% names(shiny::resourcePaths())) shiny::removeResourcePath(onek))
  expect_no_error(shiny::addResourcePath(onek, file.path("www", "css")))
  expect_true(onek %in% names(shiny::resourcePaths()))

  egitim <- normalizePath(file.path("Eğitim", "Uygulama Uzmanı"), winslash = "/", mustWork = TRUE)
  expect_true(dir.exists(egitim))

  # testthat'in uç noktası: dir.create(self$snap_dir) önceden dönüştürme hatası veriyordu.
  snaps <- file.path(onceki_yol, "_snaps")
  expect_true(dir.create(snaps, showWarnings = FALSE))
  expect_true(dir.exists(snaps))
})

test_that("global.R ve run_mergen_prod.R yerel ayarı doğrudan Sys.setlocale ile zorlamaz", {
  for (goreli in c("global.R", "run_mergen_prod.R")) {
    metin <- .yerel_dosya_metni(goreli)
    satirlar <- sub("\r$", "", strsplit(metin, "\n", fixed = TRUE)[[1]])
    kod <- satirlar[!grepl("^\\s*#", satirlar)]
    expect_false(any(grepl("Sys.setlocale(", kod, fixed = TRUE)),
                 info = paste(goreli, "UTF-8 yerel geçişini merkezi yardımcı dışında yapıyor."))
    expect_true(any(grepl("mergen_utf8_yerel_ayari_dene(\"LC_CTYPE\", \"Turkish_Turkey.UTF-8\")", kod, fixed = TRUE)),
                info = paste(goreli, "Türkçe LC_CTYPE denemesi merkezi yardımcıdan geçmeli."))
  }
})
