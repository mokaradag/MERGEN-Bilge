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

# UTF-8 olmayan bir Türkçe LC_CTYPE adı döndürür; yoksa NA. Linux'ta ISO-8859-9,
# Türkçe harfler için CP1254 ile aynı baytları kullandığından VM'nin yerine geçer.
.km_turkce_yerel_sec <- function() {
  eski <- Sys.getlocale("LC_CTYPE")
  on.exit(suppressWarnings(Sys.setlocale("LC_CTYPE", eski)), add = TRUE)
  windows <- identical(.Platform$OS.type, "windows")
  if (windows && !isTRUE(l10n_info()[["UTF-8"]])) return(eski)
  adaylar <- if (windows) "Turkish_Turkey.1254" else c("tr_TR.ISO-8859-9", "tr_TR.iso88599", "tr_TR.ISO8859-9")
  for (aday in adaylar) {
    if (nzchar(suppressWarnings(Sys.setlocale("LC_CTYPE", aday))) && !isTRUE(l10n_info()[["UTF-8"]])) {
      return(aday)
    }
  }
  NA_character_
}

.km_turkce_yerele_gec <- function(ortam = parent.frame()) {
  hedef <- .km_turkce_yerel_sec()
  skip_if(is.na(hedef), "UTF-8 olmayan Türkçe yerel (CP1254/ISO-8859-9) bu sistemde yok.")
  eski <- Sys.getlocale("LC_CTYPE")
  withr::defer(suppressWarnings(Sys.setlocale("LC_CTYPE", eski)), envir = ortam)
  suppressWarnings(Sys.setlocale("LC_CTYPE", hedef))
  invisible(hedef)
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
  ortam <- .km_dogrulayici_ortami()
  yol <- .km_turkce_ornek_dosya()
  .km_turkce_yerele_gec()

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
  kok <- resolve_repo_root_for_tests()
  dosyalar <- list.files(kok, pattern = "\\.[Rr]$", recursive = TRUE, full.names = TRUE)
  goreli <- substring(dosyalar, nchar(normalizePath(kok, winslash = "/")) + 2L)
  haric_tutulan <- grepl("^(renv|packrat|artifacts|node_modules)/|(^|/)\\.", goreli)
  dosyalar <- dosyalar[!haric_tutulan]
  expect_gt(length(dosyalar), 100L)

  ortam <- .km_dogrulayici_ortami()
  linux_benzetimi <- !identical(.Platform$OS.type, "windows")
  atla <- if (linux_benzetimi) {
    vapply(dosyalar, function(yol) .km_cp1254_ozel_karakter_iceriyor(.km_dosya_metni(yol)), logical(1))
  } else {
    rep(FALSE, length(dosyalar))
  }
  .km_turkce_yerele_gec()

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
  # Türkçe yerel bulunmayan ortamlarda da gerilemeyi yakalayan yapısal güvence.
  govde <- paste(deparse(body(.km_dogrulayici_ortami()$source_manifest_try_parse_file)), collapse = "\n")
  expect_true(grepl("l10n_info()", govde, fixed = TRUE))
  expect_true(grepl("enc2native(txt)", govde, fixed = TRUE))
})
