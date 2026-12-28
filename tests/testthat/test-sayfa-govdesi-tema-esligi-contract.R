# ==============================================================================
# Dosya Yolu: tests/testthat/test-sayfa-govdesi-tema-esligi-contract.R
# Açıklama: Sayfa gövdelerinde koyu/açık tema renk eşliğinin regresyon testleri.
#
#           - Tüm sekme içerikleri tek kapta .mb-belirtec-yuzey ile işaretlidir;
#             genel açık tema başlık/metin kuralları bu alt ağaca uygulanmaz
#             (soluk açıklamalar açık temada gövde rengine dönmez).
#           - Sayfa-yerel yüklenen yönetici stil dosyası, tablo denetimlerini
#             (arama, sayfalama, kayıt sayısı) tüm sayfalarda ezmez.
#           - DT'nin kendi stil dosyası sayfalama rengini ezemez.
#           - Ay başlıkları, dosya yükleme alanı, belge kodu ve söyleşi
#             düzenleyicisi sabit renk yerine tema belirteçleriyle çizilir.
#           Ağ/DB GEREKMEZ.
# ==============================================================================

.sgte_oku <- function(rel) {
  yol <- file.path(resolve_repo_root_for_tests(), rel)
  paste(readLines(yol, encoding = "UTF-8", warn = FALSE), collapse = "\n")
}

# Seçici metniyle başlayan ilk kuralın gövdesini döndürür.
.sgte_kural <- function(css, secici) {
  bas <- regexpr(secici, css, fixed = TRUE)
  if (bas < 0) return(NA_character_)
  kalan <- substring(css, bas)
  substring(kalan, 1, regexpr("}", kalan, fixed = TRUE))
}

testthat::test_that("tüm sekme içerikleri tek kapta belirteç yüzeyi olarak işaretlenir", {
  ui <- .sgte_oku("ui.R")
  testthat::expect_match(ui, 'tagAppendAttributes(class = "mb-belirtec-yuzey", tabItems(', fixed = TRUE)
  # İşaret tek yerde durur; sayfa modülleri ayrıca işaretlemez.
  testthat::expect_equal(lengths(regmatches(ui, gregexpr("mb-belirtec-yuzey", ui, fixed = TRUE))), 2L)
})

testthat::test_that("sınıf shinydashboard sekme kabının kendisine eklenir", {
  testthat::skip_if_not_installed("shinydashboard")
  suppressMessages({
    library(shiny)
    library(shinydashboard)
  })
  html <- as.character(tagAppendAttributes(
    class = "mb-belirtec-yuzey",
    tabItems(tabItem(tabName = "deneme", div("içerik")))
  ))
  testthat::expect_match(html, '<div class="tab-content mb-belirtec-yuzey">', fixed = TRUE)
  testthat::expect_match(html, 'id="shiny-tab-deneme"', fixed = TRUE)
})

testthat::test_that("genel açık tema başlık ve metin kuralları belirteç yüzeyini atlar", {
  css <- .sgte_oku("www/css/theme_light_core.css")
  for (h in paste0("h", 1:6)) {
    testthat::expect_match(
      css,
      sprintf('html[data-theme="light"] %s:not(:where(.mb-lacivert-yuzey *)):not(:where(.mb-belirtec-yuzey *))', h),
      fixed = TRUE, info = h
    )
  }
  for (e in c("p", "span", "div")) {
    testthat::expect_match(
      css,
      sprintf('html[data-theme="light"] %s:not(:where(.mb-lacivert-yuzey)):not(:where(.mb-belirtec-yuzey)):not(:where(.mb-lacivert-yuzey *)):not(:where(.mb-belirtec-yuzey *))', e),
      fixed = TRUE, info = e
    )
  }
})

testthat::test_that("yönetici stil dosyası tablo denetimlerini genel olarak ezmez", {
  css <- .sgte_oku("www/css/admin_analytics.css")
  for (secici in c(".dataTables_paginate", ".dataTables_filter input",
                   ".dataTables_filter label", ".dataTables_length",
                   ".dataTables_info")) {
    testthat::expect_false(grepl(secici, css, fixed = TRUE), info = secici)
  }
})

testthat::test_that("sayfalama düğmeleri DT varsayılanına karşı belirteç rengini korur", {
  css <- .sgte_oku("www/css/datatables.css")
  # Öğe niteleyicisi (a) olmadan DT'nin sonradan yüklenen !important renkleri kazanır.
  testthat::expect_false(grepl(".dataTables_paginate .paginate_button", css, fixed = TRUE))
  secili <- .sgte_kural(css, ".dataTables_wrapper .dataTables_paginate a.paginate_button.current,")
  testthat::expect_match(secili, "background: var(--color-selection-fill) !important;", fixed = TRUE)
  testthat::expect_match(secili, "color: var(--color-selection-fg) !important;", fixed = TRUE)
  uzerinde <- .sgte_kural(css, ".dataTables_wrapper .dataTables_paginate a.paginate_button:hover {")
  testthat::expect_match(uzerinde, "color: var(--color-text) !important;", fixed = TRUE)
})

testthat::test_that("ay başlığı ve sayısı iki temada da belirteç rengindedir", {
  css <- .sgte_oku("www/css/liste_sayfalari.css")
  sayi <- .sgte_kural(css, ".mb-liste-grup > span {")
  testthat::expect_match(sayi, "color: var(--color-text-dim);", fixed = TRUE)
  baslik <- .sgte_kural(css, ".mb-liste-grup {")
  testthat::expect_match(baslik, "color: var(--color-text-soft);", fixed = TRUE)
  # Ortak liste dili tema dallanması ve sabit renk içermez.
  testthat::expect_false(grepl("data-theme", css, fixed = TRUE))
  testthat::expect_false(grepl("#[0-9a-fA-F]{3,8}\\b|rgba?\\(", css, perl = TRUE))
})

testthat::test_that("dosya yükleme alanı sabit renk taşımaz, kural ipucu sınıfla çizilir", {
  css <- .sgte_oku("www/css/file_manager.css")
  for (renk in c("#e0e0e0", "#cfd8dc", "rgba(255,255,255,0.15)")) {
    testthat::expect_false(grepl(renk, css, fixed = TRUE), info = renk)
  }
  testthat::expect_match(.sgte_kural(css, ".upload-hint {"), "color: var(--color-muted);", fixed = TRUE)
  gozat <- .sgte_kural(css, "#bulk_upload_div .btn-file {")
  testthat::expect_match(gozat, "background: var(--color-accent-fill);", fixed = TRUE)
  testthat::expect_match(gozat, "color: var(--color-accent-fg);", fixed = TRUE)
  ipucu <- .sgte_kural(css, ".files-secim-kurali {")
  testthat::expect_match(ipucu, "color: var(--color-text-dim);", fixed = TRUE)
  ui <- .sgte_oku("R/module_file_manager_ui.R")
  testthat::expect_match(ui, 'class = "files-secim-kurali"', fixed = TRUE)
  testthat::expect_false(grepl("#a3a3a3", ui, fixed = TRUE))
})

testthat::test_that("belge gövdesindeki satır içi kod Bootstrap pembesi yerine belirteç kullanır", {
  css <- .sgte_oku("www/css/admin_documentation.css")
  testthat::expect_match(.sgte_kural(css, ".mb-doc-body code {"), "color: var(--color-text);", fixed = TRUE)
  testthat::expect_match(.sgte_kural(css, ".mb-doc-source code {"), "color: var(--color-text);", fixed = TRUE)
})

testthat::test_that("açık temada söyleşi metin alanı ikinci odak çerçevesi çizmez", {
  css <- .sgte_oku("www/css/theme_light_chat.css")
  kural <- .sgte_kural(css, 'html[data-theme="light"] .input-wrapper .chat-input:focus,')
  testthat::expect_match(kural, 'html[data-theme="light"] .input-wrapper .chat-input:focus-visible', fixed = TRUE)
  testthat::expect_match(kural, "outline: none !important;", fixed = TRUE)
  testthat::expect_match(kural, "box-shadow: none !important;", fixed = TRUE)
  # Odak halkası düzenleyici kutusunda kalır.
  testthat::expect_match(css, 'html[data-theme="light"] .input-wrapper:focus-within {', fixed = TRUE)
})
