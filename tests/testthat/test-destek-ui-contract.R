# ==============================================================================
# Dosya Yolu: tests/testthat/test-destek-ui-contract.R
# Açıklama: R/module_destek.R koordinatör modülünün DAVRANIŞSAL/YAPI testleri.
#
#           destekUI(id, sayfa) sayfa parametresine göre ekran okuyucu başlığını,
#           gömülecek alt-UI'yi ve alt sayfalardaki merkeze dönüş bağlantısını
#           belirler. Yardım Merkezi tek destek merkezidir: Yardım Asistanı
#           alanının altında "Bize ulaşın", "Bildir" ve "MERGEN Bilge" satır
#           grupları durur. Alt-UI'ler küçük stub'larla değiştirilerek yalnızca
#           koordinatör mantığı izole edilir. destekServer dört alt sunucuyu
#           başlatır; bu çağrılar sayaçla doğrulanır. Ağ/DB GEREKMEZ.
# ==============================================================================

.source_destek_for_test <- function(server_recorder = NULL, surum_gecmisi = NULL) {
  testthat::skip_if_not_installed("shiny")
  suppressMessages(library(shiny))
  env <- new.env(parent = globalenv())
  if (!exists("%||%", envir = env, inherits = TRUE)) {
    env$`%||%` <- function(a, b) if (is.null(a)) b else a
  }
  # Alt-UI stub'ları: hangi alt sayfanın gömüldüğünü ayırt edilebilir kılar.
  env$destekYardimUI <- function(id, gruplar = NULL) shiny::div(class = "stub-yardim", id, gruplar)
  env$destekGeriBildirimUI <- function(id) shiny::div(class = "stub-geri", id)
  env$destekSurumUI <- function(id) shiny::div(class = "stub-surum", id)
  env$destekHakkindaUI <- function(id) shiny::div(class = "stub-hakkinda", id)
  # Merkez satırlarının bağımlılıkları: e-posta bağlantısı ve sürüm geçmişi.
  env$mergen_mailto_href <- function(to, subject = NULL, body = NULL) paste0("mailto:", to)
  env$get_app_version_full_label <- function() "MERGEN Bilge v1.0"
  env$get_version_history <- if (is.function(surum_gecmisi)) surum_gecmisi else function() {
    list(versions = list(list(version = "1.4", title = "Kurumsal tasarım")))
  }
  # Alt-server stub'ları: çağrıldıklarını kaydeder.
  if (!is.null(server_recorder)) {
    env$destekYardimServer <- function(id, ...) server_recorder$yardim <- server_recorder$yardim + 1L
    env$destekGeriBildirimServer <- function(id, ...) server_recorder$geri <- server_recorder$geri + 1L
    env$destekSurumServer <- function(id, ...) server_recorder$surum <- server_recorder$surum + 1L
    env$destekHakkindaServer <- function(id, ...) server_recorder$hakkinda <- server_recorder$hakkinda + 1L
  }
  source(
    file.path(resolve_repo_root_for_tests(), "R", "module_destek.R"),
    encoding = "UTF-8",
    local = env
  )
  env
}

.destek_html <- function(env, sayfa) {
  paste(as.character(env$destekUI("dst", sayfa = sayfa)), collapse = "\n")
}

# ------------------------------------------------------------------------------
# destekUI: başlık + alt-UI yönlendirme
# ------------------------------------------------------------------------------
testthat::test_that("destekUI 'yardim' sayfası Yardım Merkezi başlığını ve merkez satır gruplarını verir", {
  env <- .source_destek_for_test()
  html <- .destek_html(env, "yardim")
  # Görünür sayfa adı üst çubuktadır; sayfada yalnızca ekran okuyucu başlığı kalır.
  testthat::expect_match(html, '<h1 class="sr-only">Yardım Merkezi</h1>', fixed = TRUE)
  testthat::expect_true(grepl("stub-yardim", html, fixed = TRUE))
  testthat::expect_false(grepl("stub-hakkinda", html, fixed = TRUE))
  for (grup in c("Bize ulaşın", "Bildir", "MERGEN Bilge")) {
    testthat::expect_match(html, sprintf('<h3 class="destek-grup-baslik">%s</h3>', grup), fixed = TRUE)
  }
  # Sayfa tema belirteçleriyle renklenir; genel açık tema metin kuralları uygulanmaz.
  testthat::expect_match(html, 'class="destek-container mb-belirtec-yuzey destek-sayfa-yardim"', fixed = TRUE)
  # Merkez sayfasında dönüş bağlantısı olmaz.
  testthat::expect_false(grepl("destek-geri", html, fixed = TRUE))
})

testthat::test_that("merkez satırları geri bildirim ve hata sekmesine ad alanlı hedefle gider", {
  env <- .source_destek_for_test()
  html <- .destek_html(env, "yardim")
  testthat::expect_match(html, 'data-destek-sekme="dst-geri_bildirim_module-tab_btn_geri_bildirim"', fixed = TRUE)
  testthat::expect_match(html, 'data-destek-sekme="dst-geri_bildirim_module-tab_btn_hata"', fixed = TRUE)
  testthat::expect_match(html, 'data-destek-git="destek_surum"', fixed = TRUE)
  testthat::expect_match(html, 'data-destek-git="destek_hakkinda"', fixed = TRUE)
  # Uygulama içi satırlar klavyeyle erişilebilir yerel düğmelerdir.
  testthat::expect_match(html, '<button type="button" class="destek-satir"', fixed = TRUE)
  # İletişim satırları gerçek bağlantıdır.
  testthat::expect_match(html, 'href="mailto:destek@mergen.ai"', fixed = TRUE)
  testthat::expect_match(html, 'href="tel:+908501234567"', fixed = TRUE)
})

testthat::test_that("merkez satırlarının hedef sekmeleri kenar çubuğunda gerçekten vardır", {
  env <- .source_destek_for_test()
  html <- .destek_html(env, "yardim")
  hedefler <- unique(regmatches(html, gregexpr('data-destek-git="[^"]+"', html))[[1]])
  hedefler <- sub('^data-destek-git="([^"]+)"$', "\\1", hedefler)
  testthat::expect_setequal(hedefler, c("destek_geri_bildirim", "destek_surum", "destek_hakkinda"))
  ui_metni <- paste(readLines(file.path(resolve_repo_root_for_tests(), "ui.R"), encoding = "UTF-8", warn = FALSE),
                    collapse = "\n")
  for (hedef in c(hedefler, "destek_yardim")) {
    testthat::expect_match(ui_metni, sprintf('tabName = "%s"', hedef), fixed = TRUE)
  }
})

testthat::test_that("Yenilikler satırı en yeni sürümü gösterir, geçmiş yoksa sade açıklamaya düşer", {
  env <- .source_destek_for_test()
  testthat::expect_match(.destek_html(env, "yardim"), "v1.4 \u00b7 Kurumsal tasarım", fixed = TRUE)

  bos <- .source_destek_for_test(surum_gecmisi = function() NULL)
  testthat::expect_match(.destek_html(bos, "yardim"), "Sürüm notları ve güncellemeler", fixed = TRUE)

  hatali <- .source_destek_for_test(surum_gecmisi = function() stop("okunamadı"))
  testthat::expect_match(.destek_html(hatali, "yardim"), "Sürüm notları ve güncellemeler", fixed = TRUE)
})

testthat::test_that("destekUI 'geri_bildirim' sayfası doğru başlığı, alt-UI'yi ve merkeze dönüşü verir", {
  env <- .source_destek_for_test()
  html <- .destek_html(env, "geri_bildirim")
  testthat::expect_true(grepl("Geri Bildirim &amp; Hata", html, fixed = TRUE) ||
                        grepl("Geri Bildirim & Hata", html, fixed = TRUE))
  testthat::expect_true(grepl("stub-geri", html, fixed = TRUE))
  testthat::expect_match(html, 'class="destek-geri" data-destek-git="destek_yardim"', fixed = TRUE)
})

testthat::test_that("destekUI 'surum' sayfası Yenilikler başlığını verir ve eski özel düzen sınıfını taşımaz", {
  env <- .source_destek_for_test()
  html <- .destek_html(env, "surum")
  testthat::expect_true(grepl("Yenilikler", html, fixed = TRUE))
  testthat::expect_true(grepl("stub-surum", html, fixed = TRUE))
  testthat::expect_false(grepl("destek-sayfa-yardim", html, fixed = TRUE))
  testthat::expect_false(grepl("destek-content-full-surum", html, fixed = TRUE))
  testthat::expect_false(grepl("settings-header-fixed", html, fixed = TRUE))
})

testthat::test_that("destekUI 'hakkinda' sayfası için Hakkında başlığı ve alt-UI'yi verir", {
  env <- .source_destek_for_test()
  html <- .destek_html(env, "hakkinda")
  testthat::expect_true(grepl("Hakkında", html, fixed = TRUE))
  testthat::expect_true(grepl("stub-hakkinda", html, fixed = TRUE))
  testthat::expect_true(grepl("destek-geri", html, fixed = TRUE))
})

testthat::test_that("destekUI bilinmeyen sayfada 'Destek' başlığına düşer ve içerik gömmez", {
  env <- .source_destek_for_test()
  html <- .destek_html(env, "bilinmeyen_sayfa")
  testthat::expect_match(html, '<h1 class="sr-only">Destek</h1>', fixed = TRUE)
  # Hiçbir alt-UI stub'ı eşleşmemeli (switch varsayılanı içerik üretmez).
  testthat::expect_false(grepl("stub-yardim", html, fixed = TRUE))
  testthat::expect_false(grepl("stub-surum", html, fixed = TRUE))
})

testthat::test_that("destekUI varsayılan sayfa parametresi 'yardim'dir", {
  env <- .source_destek_for_test()
  html <- paste(as.character(env$destekUI("dst")), collapse = "\n")  # sayfa verilmedi
  testthat::expect_true(grepl("Yardım Merkezi", html, fixed = TRUE))
  testthat::expect_true(grepl("stub-yardim", html, fixed = TRUE))
})

# ------------------------------------------------------------------------------
# destekServer: alt sunucuların başlatılması
# ------------------------------------------------------------------------------
testthat::test_that("destekServer dört alt sunucuyu da tam bir kez başlatır", {
  rec <- new.env()
  rec$yardim <- 0L; rec$geri <- 0L; rec$surum <- 0L; rec$hakkinda <- 0L
  env <- .source_destek_for_test(server_recorder = rec)

  shiny::testServer(env$destekServer, args = list(current_user_id = 5L), {
    session$flushReact()
  })

  testthat::expect_identical(rec$yardim, 1L)
  testthat::expect_identical(rec$geri, 1L)
  testthat::expect_identical(rec$surum, 1L)
  testthat::expect_identical(rec$hakkinda, 1L)
})
