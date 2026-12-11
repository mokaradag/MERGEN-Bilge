# ==============================================================================
# Dosya Yolu: tests/testthat/test-kaynak-manifesti-yerel-kodlama-behavior.R
# Açıklama: Kaynak manifesti doğrulayıcısı UTF-8 olmayan Türkçe yerelde (VM'de
#           CP1254) dosyaları safe_source()/source(encoding = "UTF-8") gibi yerel
#           kodlamaya çevirip ayrıştırmalıdır. Gerileme: module_chat_history.R
#           içindeki "Geçmiş = export_data" argüman adı açılışı "kaynak dosya
#           parse edilemedi ... invalid token" ile durduruyordu.
# ==============================================================================

.km_dosya_metni <- function(yol) {
  metin <- rawToChar(readBin(yol, what = "raw", n = file.info(yol)$size))
  Encoding(metin) <- "UTF-8"
  gsub("\r\n?", "\n", metin)
}

# Doğrulayıcının kendisini de aynı kurala göre yükler (CP1254 VM'de de çalışsın).
.km_dogrulayici_ortami <- function() {
  metin <- .km_dosya_metni(file.path(resolve_repo_root_for_tests(), "R", "bootstrap_source_manifest.R"))
  if (!isTRUE(l10n_info()[["UTF-8"]])) metin <- enc2native(metin)
  ortam <- new.env(parent = globalenv())
  for (ifade in parse(text = metin, keep.source = FALSE)) eval(ifade, envir = ortam)
  ortam
}

# Bu testler, R oturumunun başlangıçtaki yerel kodlamasını kullanır.
.km_turkce_yerel_gerekli <- function() {
  bilgi <- l10n_info()
  uygun <- if (identical(.Platform$OS.type, "windows")) {
    identical(bilgi[["system.codepage"]], 1254L) && identical(bilgi[["codepage"]], 1254L)
  } else {
    bilgi[["codeset"]] %in% c("CP1254", "WINDOWS-1254", "ISO-8859-9", "ISO8859-9")
  }
  skip_if_not(isFALSE(bilgi[["UTF-8"]]) && uygun,
              "R oturumu CP1254 veya ISO-8859-9 yerel kodlamasıyla başlatılmalı.")
}

# ISO-8859-9'da olmayıp CP1254'te olan karakterler (0x80-0x9F: €, œ, ‘ ...).
# Bunları içeren dosyalar yalnız Linux benzetiminde atlanır; VM'de hepsi denenir.
.km_cp1254_ozel_karakter_iceriyor <- function(metin) {
  ozel <- vapply(as.raw(0x80:0x9f), function(b) {
    iconv(rawToChar(b), from = "WINDOWS-1254", to = "UTF-8")
  }, character(1))
  ozel <- ozel[!is.na(ozel)]
  for (karakter in ozel) {
    kod <- sprintf("%X", utf8ToInt(karakter))
    desen <- sprintf("\\\\[uU]\\{?0*%s\\}?([^0-9A-Fa-f]|$)", kod)
    if (grepl(karakter, metin, fixed = TRUE) || grepl(desen, metin, ignore.case = TRUE)) return(TRUE)
  }
  FALSE
}

.km_turkce_ornek_dosya <- function() {
  yol <- withr::local_tempfile(fileext = ".R", .local_envir = parent.frame())
  satirlar <- c(
    "x <- list(Bilgi = data.frame(Durum = \"Kısmi sonuç: Bazı söyleşiler okunamadı.\"),",
    "          Geçmiş = 1)",
    "y <- list(`Oturum Sayısı` = 2)"
  )
  writeBin(charToRaw(enc2utf8(paste0(paste(satirlar, collapse = "\n"), "\n"))), yol)
  yol
}

test_that("Türkçe argüman adı içeren dosya UTF-8 olmayan Türkçe yerelde manifest doğrulamasından geçer", {
  .km_turkce_yerel_gerekli()
  ortam <- .km_dogrulayici_ortami()
  yol <- .km_turkce_ornek_dosya()

  # Hatanın kaynağı: UTF-8 baytlar bu yerelde doğrudan ayrıştırılamaz.
  expect_error(parse(text = .km_dosya_metni(yol), keep.source = FALSE, encoding = "UTF-8"))
  # Uygulamanın gerçek yükleme yolu bu dosyayı kabul eder; doğrulama da etmeli.
  expect_no_error(source(yol, encoding = "UTF-8", local = new.env()))
  expect_no_error(ortam$source_manifest_try_parse_file(yol))
})

test_that("UTF-8 yerelde manifest doğrulaması Türkçe argüman adlı dosyayı kabul etmeye devam eder", {
  skip_if_not(isTRUE(l10n_info()[["UTF-8"]]), "Bu oturumun yereli UTF-8 değil.")
  ortam <- .km_dogrulayici_ortami()
  expect_no_error(ortam$source_manifest_try_parse_file(.km_turkce_ornek_dosya()))
})

test_that("depodaki tüm R dosyaları UTF-8 olmayan Türkçe yerelde manifest doğrulayıcısıyla ayrıştırılır", {
  .km_turkce_yerel_gerekli()
  kok <- resolve_repo_root_for_tests()
  dosyalar <- list.files(kok, pattern = "\\.[Rr]$", recursive = TRUE, full.names = TRUE)
  goreli <- substring(dosyalar, nchar(normalizePath(kok, winslash = "/")) + 2L)
  haric_tutulan <- grepl("^(renv|packrat|artifacts|node_modules)/|(^|/)\\.", goreli)
  dosyalar <- dosyalar[!haric_tutulan]
  expect_gt(length(dosyalar), 100L)

  ortam <- .km_dogrulayici_ortami()
  # Windows yerel bilgisinde codeset alanı bulunmayabilir.
  iso_8859_9 <- isTRUE(l10n_info()[["codeset"]] %in% c("ISO-8859-9", "ISO8859-9"))
  atla <- if (iso_8859_9) {
    vapply(dosyalar, function(yol) .km_cp1254_ozel_karakter_iceriyor(.km_dosya_metni(yol)), logical(1))
  } else {
    rep(FALSE, length(dosyalar))
  }
  hatalar <- character()
  for (yol in dosyalar[!atla]) {
    hata <- tryCatch({
      ortam$source_manifest_try_parse_file(yol)
      NULL
    }, error = function(e) conditionMessage(e))
    if (!is.null(hata)) hatalar <- c(hatalar, hata)
  }
  expect_identical(hatalar, character())
})

test_that("manifest doğrulayıcısı UTF-8 olmayan yerelde metni yerel kodlamaya çevirerek ayrıştırır", {
  ortam <- .km_dogrulayici_ortami()
  donusum <- 0L
  ortam$l10n_info <- function() list(`UTF-8` = FALSE)
  ortam$enc2native <- function(metin) {
    donusum <<- donusum + 1L
    base::enc2native(metin)
  }

  expect_no_error(ortam$source_manifest_try_parse_file(.km_turkce_ornek_dosya()))
  expect_identical(donusum, 1L)
})

test_that("onarım desenleri yerel kod sayfasından bağımsız olarak özgün karakterleri üretir", {
  yol <- file.path(resolve_repo_root_for_tests(), "tests", "scripts", "repair_mb_messages_mojibake.R")
  ortam <- .km_dogrulayici_ortami()
  expect_no_error(ortam$source_manifest_try_parse_file(yol))

  # Yalnızca saf dönüşüm işlevlerini yükle, bakım betiğini çalıştırma.
  govde <- parse_r_file_utf8(yol)[[1L]][[2L]]
  islevler <- c("repair_mb_messages_strip_non_bmp", "repair_mb_messages_replace_common_mojibake")
  for (ifade in as.list(govde)[-1L]) {
    if (is.call(ifade) && identical(ifade[[1L]], quote(`<-`)) &&
        is.symbol(ifade[[2L]]) && as.character(ifade[[2L]]) %in% islevler) {
      eval(ifade, envir = ortam)
    }
  }

  onar <- ortam$repair_mb_messages_replace_common_mojibake
  expect_identical(onar("\u00E2\u0080\u0099"), "'")
  expect_identical(onar("\u00E2\u0080\u00A6"), "...")
  expect_identical(onar("\u00C3\u0153"), "\u00DC")
})
