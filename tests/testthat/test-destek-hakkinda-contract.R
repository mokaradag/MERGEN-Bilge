# ==============================================================================
# Dosya Yolu: tests/testthat/test-destek-hakkinda-contract.R
# Açıklama: R/module_destek_hakkinda.R Hakkında sayfası UI/sunucu testleri.
#
#           destekHakkindaUI(): marka işareti, ürün adı ve sürüm; "Temel
#           özellikler" ve "Sayfa rehberi" ince çizgili listeler (yapı). Uydurma
#           istatistik ve eski hero/kart ızgarası bulunmaz.
#           destekHakkindaServer(): statik içerik; sunucu mantığı yok, güvenle
#           çalışmalı. Ağ/DB GEREKMEZ.
# ==============================================================================

.source_hakkinda_for_test <- function() {
  testthat::skip_if_not_installed("shiny")
  suppressMessages(library(shiny))
  env <- new.env(parent = globalenv())
  if (!exists("%||%", envir = env, inherits = TRUE)) {
    env$`%||%` <- function(a, b) if (is.null(a)) b else a
  }
  # UI sürüm satırı ve marka işareti için global yardımcılar stub'lanır.
  env$get_current_version <- function() "1.4"
  env$mb_brand_mark_svg <- function() shiny::tags$svg(class = "mb-brand-mark-svg")
  source(
    file.path(resolve_repo_root_for_tests(), "R", "module_destek_hakkinda.R"),
    encoding = "UTF-8",
    local = env
  )
  env
}

.hakkinda_html <- function() {
  env <- .source_hakkinda_for_test()
  paste(as.character(env$destekHakkindaUI("hk")), collapse = "\n")
}

testthat::test_that("destekHakkindaUI marka işareti, ürün adı ve güncel sürümü gösterir", {
  html <- .hakkinda_html()
  testthat::expect_true(grepl("destek-hakkinda-container", html, fixed = TRUE))
  testthat::expect_match(html, '<h2 class="destek-hakkinda-title">MERGEN Bilge</h2>', fixed = TRUE)
  testthat::expect_match(html, '<p class="destek-hakkinda-surum">Sürüm 1.4</p>', fixed = TRUE)
  # Marka işareti süslemedir; ekran okuyucudan gizlenir.
  testthat::expect_match(html, 'class="destek-hakkinda-isaret" aria-hidden="true"', fixed = TRUE)
  testthat::expect_true(grepl("Türkçe odaklı yapay zekâ asistanı", html, fixed = TRUE))
})

testthat::test_that("destekHakkindaUI temel özellikleri ve sayfa rehberini sade listeler olarak verir", {
  html <- .hakkinda_html()
  for (bolum in c("Temel özellikler", "Sayfa rehberi")) {
    testthat::expect_match(html, sprintf('<h3 class="destek-hakkinda-section-title">%s</h3>', bolum), fixed = TRUE)
  }
  for (ozellik in c("Akıllı söyleşi", "Güvenlik", "Dosya analizi", "Beş asistan personası")) {
    testthat::expect_true(grepl(ozellik, html, fixed = TRUE), info = ozellik)
  }
  satir_sayisi <- length(gregexpr('class="destek-hakkinda-satir"', html, fixed = TRUE)[[1]])
  testthat::expect_gte(satir_sayisi, 10L)
})

testthat::test_that("destekHakkindaUI uydurma istatistik, hero ve kart ızgarası taşımaz", {
  html <- .hakkinda_html()
  # Ölçülmeyen "Memnuniyet" yüzdesi ve sayaçlar sayfadan kaldırıldı.
  testthat::expect_false(grepl("Memnuniyet", html, fixed = TRUE))
  testthat::expect_false(grepl("99", html, fixed = TRUE))
  testthat::expect_false(grepl("data-target", html, fixed = TRUE))
  for (eski in c("destek-hakkinda-hero", "destek-features-grid", "destek-feature-card",
                 "destek-hakkinda-stats", "destek-guide-card")) {
    testthat::expect_false(grepl(eski, html, fixed = TRUE), info = eski)
  }
})

testthat::test_that("sayfa rehberindeki sayfa adları kenar çubuğundaki adlarla aynıdır", {
  html <- .hakkinda_html()
  ui_metni <- paste(readLines(file.path(resolve_repo_root_for_tests(), "ui.R"), encoding = "UTF-8", warn = FALSE),
                    collapse = "\n")
  basliklar <- regmatches(html, gregexpr('destek-hakkinda-satir-baslik">[^<]+<', html))[[1]]
  basliklar <- sub('^destek-hakkinda-satir-baslik">([^<]+)<$', "\\1", basliklar)
  rehber <- setdiff(basliklar, c("Akıllı söyleşi", "Güvenlik", "Dosya analizi", "Beş asistan personası"))
  testthat::expect_gte(length(rehber), 5L)
  for (sayfa in rehber) {
    testthat::expect_match(ui_metni, sprintf('menuItem("%s"', sayfa), fixed = TRUE)
  }
})

testthat::test_that("Hakkında'daki persona sayısı tanımlı persona sayısıyla tutarlıdır", {
  kok <- resolve_repo_root_for_tests()
  karakterler <- readLines(file.path(kok, "R", "config_characters.R"), encoding = "UTF-8", warn = FALSE)
  tanimli <- sum(grepl("^\\s*full_name = \"", karakterler))
  testthat::expect_identical(tanimli, 5L)
  testthat::expect_true(grepl("Beş asistan personası", .hakkinda_html(), fixed = TRUE))
})

testthat::test_that("destekHakkindaServer statik sayfada hatasız çalışır", {
  env <- .source_hakkinda_for_test()
  testthat::expect_no_error(shiny::testServer(env$destekHakkindaServer, args = list(), {
    session$flushReact()
  }))
})
