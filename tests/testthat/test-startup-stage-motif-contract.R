# ==============================================================================
# Dosya Yolu: tests/testthat/test-startup-stage-motif-contract.R
# Açıklama:   Başlangıç ekranlarının (açılış katmanı, şerit seçici, API anahtarı
#             kurulum adımı, mod ekranı) köşe heptagonu ve şirket logosu her
#             ekran genişliğinde aynı yerde durur. Açılış katmanının CSS'i satır
#             içi gömüldüğü için ayrı kopyadır; bu test kopyanın ortak kuralla
#             birebir aynı kaldığını doğrular. Tarayıcı/ağ GEREKMEZ.
# ==============================================================================

.sahne_css <- function(yol) {
  paste(readLines(file.path(resolve_repo_root_for_tests(), yol), encoding = "UTF-8", warn = FALSE),
        collapse = "\n")
}

# Bir kural gövdesindeki konum/ölçü bildirimlerini ad -> değer listesine çevirir.
.sahne_olculer <- function(css, secici) {
  desen <- paste0(gsub("([.#()-])", "\\\\\\1", secici), "\\s*\\{([^}]*)\\}")
  govde <- regmatches(css, regexpr(desen, css, perl = TRUE))
  testthat::expect_length(govde, 1L)
  govde <- sub("^[^{]*\\{", "", sub("\\}$", "", govde))
  parcalar <- trimws(strsplit(govde, ";", fixed = TRUE)[[1]])
  parcalar <- parcalar[nzchar(parcalar)]
  degerler <- setNames(trimws(sub("^[^:]+:", "", parcalar)), trimws(sub(":.*$", "", parcalar)))
  degerler[intersect(c("top", "left", "right", "bottom", "width", "height", "opacity"), names(degerler))]
}

.dar_blok <- function(css) {
  bas <- regexpr("@media \\(max-width: 640px\\) \\{", css, perl = TRUE)
  testthat::expect_true(bas > 0)
  substring(css, bas)
}

testthat::test_that("köşe heptagonu açılış katmanında ve kurulum ekranlarında aynı ölçüdedir", {
  acilis <- .sahne_css("www/css/app_loading.css")
  ortak <- .sahne_css("www/css/startup_mode_screen.css")

  genis_acilis <- .sahne_olculer(acilis, "#app-loading-overlay .alo-motif")
  genis_ortak <- .sahne_olculer(ortak, ".mb-sahne-motif")
  testthat::expect_identical(genis_acilis[names(genis_ortak)], genis_ortak)
  testthat::expect_identical(unname(genis_ortak[c("right", "bottom", "width", "height")]),
                             c("-170px", "-170px", "340px", "340px"))

  # Dar ekranda da aynı köşe ve boyut (sağ alt; üst köşeye kaçmaz).
  dar_acilis <- .sahne_olculer(.dar_blok(acilis), "#app-loading-overlay .alo-motif")
  dar_ortak <- .sahne_olculer(.dar_blok(ortak), ".mb-sahne-motif")
  testthat::expect_identical(dar_acilis, dar_ortak)
  testthat::expect_false("top" %in% names(dar_ortak))
})

testthat::test_that("şirket logosu açılış katmanında ve kurulum ekranlarında aynı yerdedir", {
  acilis <- .sahne_css("www/css/app_loading.css")
  ortak <- .sahne_css("www/css/startup_mode_screen.css")

  testthat::expect_identical(
    .sahne_olculer(acilis, "#app-loading-overlay .alo-company")[c("top", "left")],
    .sahne_olculer(ortak, ".mb-sahne-sirket")[c("top", "left")]
  )
  testthat::expect_identical(
    .sahne_olculer(.dar_blok(acilis), "#app-loading-overlay .alo-company"),
    .sahne_olculer(.dar_blok(ortak), ".mb-sahne-sirket")
  )
})

testthat::test_that("mod ekranı ve API anahtarı adımı ortak sahne sınıflarını kullanır, yerel kopya taşımaz", {
  mod_ui <- .sahne_css("R/module_startup_screen_ui.R")
  anahtar_ui <- .sahne_css("R/module_api_key_choice_modal.R")
  anahtar_css <- .sahne_css("www/css/api_key_choice_modal.css")

  for (kaynak in list(mod_ui, anahtar_ui)) {
    testthat::expect_true(grepl("class = \"mb-sahne-motif\"", kaynak, fixed = TRUE))
    testthat::expect_true(grepl("class = \"mb-sahne-sirket\"", kaynak, fixed = TRUE))
  }
  for (eski in c("akc-motif", "akc-sirket", "mb-mod-motif", "mb-mod-sirket")) {
    testthat::expect_false(grepl(eski, anahtar_css, fixed = TRUE), info = eski)
    testthat::expect_false(grepl(eski, .sahne_css("www/css/startup_mode_screen.css"), fixed = TRUE), info = eski)
  }
})
