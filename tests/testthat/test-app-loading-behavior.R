# ==============================================================================
# Dosya Yolu: tests/testthat/test-app-loading-behavior.R
# Açıklama: R/module_app_loading.R açılış yükleme katmanı yardımcılarının
#           DAVRANIŞSAL testleri. Bu dosya daha önce hiçbir test tarafından
#           çağrılmıyordu.
#
#           Kapsananlar:
#           - app_loading_asset(): www altındaki bir varlığı UTF-8 metin olarak
#             okur, UTF-8 BOM'unu ayıklar, eksik dosyada uyarıp "" döndürür.
#           - app_loading_progress_svg(): ince ilerleme çizgisi işaretlemesi.
#           - appLoadingUI(): açılış katmanı UI yapısı (id/sınıf/erişilebilirlik).
#
#           Ağ/DB/LLM/tarayıcı GEREKMEZ. Varlık okuma testleri geçici dizinlerde
#           ya da repo kökünde withr::with_dir ile deterministik tutulur.
# ==============================================================================

# Modül dosyasını izole bir ortama yükler. Kaynak yüklenirken yan etki yoktur
# (yalnızca fonksiyon tanımları). UI testleri için shiny aranır.
.source_app_loading_for_test <- function() {
  env <- new.env(parent = globalenv())
  if (!exists("%||%", envir = env, inherits = TRUE)) {
    env$`%||%` <- function(a, b) if (is.null(a)) b else a
  }
  source(
    file.path(resolve_repo_root_for_tests(), "R", "module_app_loading.R"),
    encoding = "UTF-8",
    local = env
  )
  env
}

# ------------------------------------------------------------------------------
# app_loading_asset
# ------------------------------------------------------------------------------
testthat::test_that("app_loading_asset eksik dosyada uyarır ve boş dize döndürür", {
  env <- .source_app_loading_for_test()
  sonuc <- NULL
  # Eksik dosya uyarısı strict runner'da yutulmalı; expect_warning ile tüketilir.
  testthat::expect_warning(
    sonuc <- env$app_loading_asset("css/kesinlikle_olmayan_dosya_xyz.css"),
    regexp = "bulunamad"
  )
  testthat::expect_identical(sonuc, "")
})

testthat::test_that("app_loading_asset UTF-8 BOM'unu ayıklar ve Türkçe metni korur", {
  env <- .source_app_loading_for_test()
  tmp <- withr::local_tempdir()
  # app_loading_asset göreli yolun başına "www/" ekler; dosya www altında olmalı.
  dir.create(file.path(tmp, "www", "css"), recursive = TRUE, showWarnings = FALSE)
  hedef <- file.path(tmp, "www", "css", "ornek.css")

  # BOM (EF BB BF) + Türkçe içerik yaz.
  icerik <- "/* Çağrı Ömer Şıkır */"
  con <- file(hedef, open = "wb")
  writeBin(as.raw(c(0xEF, 0xBB, 0xBF)), con)
  writeBin(charToRaw(enc2utf8(icerik)), con)
  close(con)

  okunan <- withr::with_dir(tmp, env$app_loading_asset("css/ornek.css"))
  # BOM ayıklanmalı: çıktı BOM karakteriyle başlamaz, "/*" ile başlar.
  testthat::expect_true(startsWith(okunan, "/*"))
  testthat::expect_identical(enc2utf8(okunan), enc2utf8(icerik))
  testthat::expect_identical(Encoding(okunan), "UTF-8")
})

testthat::test_that("app_loading_asset boş dosya için boş dize döndürür", {
  env <- .source_app_loading_for_test()
  tmp <- withr::local_tempdir()
  # Boş dosya www altına yerleştirilir; size <= 0 dalında uyarısız "" dönmeli.
  dir.create(file.path(tmp, "www", "js"), recursive = TRUE, showWarnings = FALSE)
  file.create(file.path(tmp, "www", "js", "bos.js"))
  okunan <- withr::with_dir(tmp, env$app_loading_asset("js/bos.js"))
  testthat::expect_identical(okunan, "")
})

testthat::test_that("app_loading_asset çalışma dizini alt klasördeyken repo köküne yürür", {
  env <- .source_app_loading_for_test()
  tmp <- withr::local_tempdir()
  dir.create(file.path(tmp, "www", "js"), recursive = TRUE, showWarnings = FALSE)
  dir.create(file.path(tmp, "alt", "ic"), recursive = TRUE, showWarnings = FALSE)
  hedef <- file.path(tmp, "www", "js", "app_loading_nested_fixture.js")
  writeBin(
    charToRaw(enc2utf8("window.__mergen_nested_fixture = 'Çağrı';")),
    hedef
  )

  okunan <- withr::with_dir(
    file.path(tmp, "alt", "ic"),
    env$app_loading_asset("js/app_loading_nested_fixture.js")
  )

  testthat::expect_true(grepl("Çağrı", okunan, fixed = TRUE))
})

testthat::test_that("app_loading_asset MERGEN_REPO_ROOT adayını çalışma dizininden önce kullanabilir", {
  env <- .source_app_loading_for_test()
  tmp <- withr::local_tempdir()
  repo <- file.path(tmp, "repo")
  cwd <- file.path(tmp, "baska_yer")
  dir.create(file.path(repo, "www", "css"), recursive = TRUE, showWarnings = FALSE)
  dir.create(cwd, recursive = TRUE, showWarnings = FALSE)
  hedef <- file.path(repo, "www", "css", "lane.css")
  writeBin(
    charToRaw(enc2utf8("/* Şerit varlığı */")),
    hedef
  )

  okunan <- withr::with_envvar(
    c(MERGEN_REPO_ROOT = repo),
    withr::with_dir(cwd, env$app_loading_asset("css/lane.css"))
  )

  testthat::expect_true(grepl("Şerit", okunan, fixed = TRUE))
})

testthat::test_that("app_loading_asset repo kökündeki gerçek CSS varlığını okur", {
  env <- .source_app_loading_for_test()
  repo_root <- resolve_repo_root_for_tests()
  # Gerçek varlık mevcutsa içerik dolu gelir; aksi halde test atlanır.
  if (!file.exists(file.path(repo_root, "www", "css", "app_loading.css"))) {
    testthat::skip("www/css/app_loading.css bulunamadı")
  }
  okunan <- withr::with_dir(repo_root, env$app_loading_asset("css/app_loading.css"))
  testthat::expect_true(is.character(okunan))
  testthat::expect_true(nzchar(okunan))
})

# ------------------------------------------------------------------------------
# app_loading_progress_svg
# ------------------------------------------------------------------------------
testthat::test_that("app_loading_progress_svg boş başlayan ölçekli ilerleme çizgisi üretir", {
  env <- .source_app_loading_for_test()
  svg <- env$app_loading_progress_svg()
  testthat::expect_true(grepl("<svg", svg, fixed = TRUE))
  # Dolgu çizgisi 0-100 birime ölçeklenir ve ilk boyamada boştur.
  testthat::expect_true(grepl("id=\"alo-progress-line\"", svg, fixed = TRUE))
  testthat::expect_true(grepl("pathLength=\"100\"", svg, fixed = TRUE))
  testthat::expect_true(grepl("stroke-dasharray=\"100\"", svg, fixed = TRUE))
  testthat::expect_true(grepl("stroke-dashoffset=\"100\"", svg, fixed = TRUE))
  # İz ve dolgu: iki çizgi; dekoratif olduğu için erişilebilirlik ağacından gizli.
  testthat::expect_identical(length(gregexpr("<line", svg, fixed = TRUE)[[1]]), 2L)
  testthat::expect_true(grepl("aria-hidden=\"true\"", svg, fixed = TRUE))
  testthat::expect_false(grepl("<polygon", svg, fixed = TRUE))
})

testthat::test_that("app_loading.js ilerlemeyi yeni çizgi kimliğine uygular", {
  js <- paste(readLines(file.path(resolve_repo_root_for_tests(), "www", "js", "app_loading.js"),
                        warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  testthat::expect_true(grepl("getElementById(\"alo-progress-line\")", js, fixed = TRUE))
  testthat::expect_true(grepl("progressLine.style.strokeDashoffset = String(100 - p);", js, fixed = TRUE))
  testthat::expect_false(grepl("alo-progress-hept", js, fixed = TRUE))
  # Yükleme ekranında akan kod katmanı başlatılmaz.
  testthat::expect_false(grepl("alo-codestream", js, fixed = TRUE))
})

testthat::test_that("akan kod motoru ve araç arka plan katmanı tamamen kaldırılmıştır", {
  kok <- resolve_repo_root_for_tests()
  for (rel in c("www/js/app_loading_codestream.js", "www/js/app_loading_snippets.js",
                "www/js/app_loading_content.js", "www/js/tool_backgrounds.js",
                "www/js/tool_backgrounds_snippets.js", "www/css/tool_backgrounds.css",
                "R/module_tool_background_settings.R")) {
    testthat::expect_false(file.exists(file.path(kok, rel)), info = rel)
  }
  modul <- paste(readLines(file.path(kok, "R", "module_app_loading.R"), warn = FALSE,
                           encoding = "UTF-8"), collapse = "\n")
  testthat::expect_false(grepl("codestream", modul, fixed = TRUE))
  ui <- paste(readLines(file.path(kok, "ui.R"), warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  testthat::expect_false(grepl("tool-bg-layer", ui, fixed = TRUE))
})

# ------------------------------------------------------------------------------
# appLoadingUI
# ------------------------------------------------------------------------------
testthat::test_that("appLoadingUI açılış katmanı yapısını ve marka metnini üretir", {
  testthat::skip_if_not_installed("shiny")
  suppressMessages(library(shiny))
  env <- .source_app_loading_for_test()

  repo_root <- resolve_repo_root_for_tests()
  # Repo kökünde çalışarak gerçek www varlıkları satır içine gömülür ve
  # eksik-dosya uyarısı oluşmaz (strict runner uyumu).
  ui <- withr::with_dir(repo_root, env$appLoadingUI())
  html <- paste(as.character(ui), collapse = "\n")

  testthat::expect_true(grepl("id=\"app-loading-overlay\"", html, fixed = TRUE))
  testthat::expect_true(grepl("MERGEN", html, fixed = TRUE))
  testthat::expect_true(grepl("Bilge", html, fixed = TRUE))
  # Başlangıç durum metni Türkçe korunmalı.
  testthat::expect_true(grepl("Başlatılıyor", html, fixed = TRUE))
  # Yükleme amblemi (alo-mark) ve okunabilir yüzde göstergesi yer almalı.
  testthat::expect_true(grepl("alo-mark", html, fixed = TRUE))
  testthat::expect_true(grepl("alo-readout-num", html, fixed = TRUE))
  testthat::expect_true(grepl("id=\"alo-progress-line\"", html, fixed = TRUE))
  # Sade zemin: sürekli dekoratif katmanlar yok.
  for (sinif in c("alo-aurora", "alo-stars", "alo-corner", "alo-vignette", "alo-codestream", "mlane-card-glow")) {
    testthat::expect_false(grepl(sinif, html, fixed = TRUE), info = sinif)
  }
  # Eksik şirket logosu kırık görsel yerine alanıyla birlikte gizlenir.
  testthat::expect_true(grepl("onerror=\"this.parentNode.hidden = true;\"", html, fixed = TRUE))
})