# ==============================================================================
# Dosya Yolu: tests/testthat/test-acilir-pencere-sade-kabuk-contract.R
# Açıklama: "Sade pencere" açılır pencere kabuğunun regresyon testleri.
#
#           - Esc/perde ile kapanabilen Shiny pencerelerine yalnızca statik
#             kapat düğmesi eklenir; sunucu kararı bekleyen pencerelere
#             (data-keyboard="false") dokunulmaz.
#           - Yer tutucular Bootstrap'in #999 rengini ezer ve iki temada
#             sessiz metin belirtecini kullanır.
#           - Alt satır: sessiz kapatma düğmesi, hap biçimli eylem, koyu
#             kırmızı yıkıcı eylem; Bootstrap clearfix öğeleri esnek satırı
#             bozmaz.
#           - Silme onayları soru başlığı, kısa açıklama, "İptal" ve
#             btn-danger eylemiyle açılır.
#           Ağ/DB GEREKMEZ.
# ==============================================================================

.apsk_oku <- function(rel) {
  yol <- file.path(resolve_repo_root_for_tests(), rel)
  paste(readLines(yol, encoding = "UTF-8", warn = FALSE), collapse = "\n")
}

# Seçici metniyle başlayan ilk kuralın gövdesini döndürür.
.apsk_kural <- function(css, secici) {
  bas <- regexpr(secici, css, fixed = TRUE)
  if (bas < 0) return(NA_character_)
  kalan <- substring(css, bas)
  substring(kalan, 1, regexpr("}", kalan, fixed = TRUE))
}

testthat::test_that("kapat düğmesi yalnızca kendiliğinden kapanabilen pencerelere eklenir", {
  js <- .apsk_oku("www/js/ui_init.js")
  testthat::expect_match(js, "$(document).on('show.bs.modal', '#shiny-modal', function() {", fixed = TRUE)
  testthat::expect_match(js, "if (this.getAttribute('data-keyboard') === 'false') return;", fixed = TRUE)
  # Var olan kapat düğmesi çoğaltılmaz; başlıksız pencereye düğme eklenmez.
  testthat::expect_match(js, "if (!baslik || baslik.querySelector('.close')) return;", fixed = TRUE)
  testthat::expect_match(js, "kapat.setAttribute('data-dismiss', 'modal');", fixed = TRUE)
  testthat::expect_match(js, "kapat.setAttribute('aria-label', 'Kapat');", fixed = TRUE)
  # Düğme içeriği sabit metindir; HTML enjeksiyonu yapılmaz.
  testthat::expect_match(js, "kapat.textContent = '\\u00d7';", fixed = TRUE)
  testthat::expect_false(grepl("innerHTML", js, fixed = TRUE))
})

testthat::test_that("koruma, Shiny'nin kapanmaz pencere işaretiyle aynıdır", {
  testthat::skip_if_not_installed("shiny")
  kapanmaz <- as.character(shiny::modalDialog("x", title = "Başlık", easyClose = FALSE))
  kapanir <- as.character(shiny::modalDialog("x", title = "Başlık", easyClose = TRUE))
  testthat::expect_match(kapanmaz, 'data-keyboard="false"', fixed = TRUE)
  testthat::expect_false(grepl("data-keyboard", kapanir, fixed = TRUE))
  # Shiny başlığa kendi kapat düğmesini koymaz; düğme tek yerden gelir.
  testthat::expect_false(grepl('class="close"', kapanir, fixed = TRUE))
})

testthat::test_that("yer tutucular Bootstrap rengini ezip sessiz metin belirtecini kullanır", {
  css <- .apsk_oku("www/css/components.css")
  kural <- .apsk_kural(css, "input::placeholder,\ntextarea::placeholder,\n.form-control::placeholder {")
  testthat::expect_false(is.na(kural))
  testthat::expect_match(kural, "color: var(--color-text-dim);", fixed = TRUE)
  testthat::expect_match(kural, "opacity: 1;", fixed = TRUE)
})

testthat::test_that("alt satır sessiz kapatma, hap eylem ve koyu kırmızı yıkıcı eylem kullanır", {
  css <- .apsk_oku("www/css/components.css")
  testthat::expect_match(.apsk_kural(css, ".modal-footer::before,\n.modal-footer::after {"), "content: none;", fixed = TRUE)
  sessiz <- .apsk_kural(css, ".modal-footer [data-dismiss=\"modal\"],\n.modal-footer .btn-secondary {")
  testthat::expect_match(sessiz, "background: transparent !important;", fixed = TRUE)
  testthat::expect_match(.apsk_kural(css, ".modal-footer .btn,\n.modal-footer .btn-modern {"), "border-radius: 999px !important;", fixed = TRUE)
  tehlike <- .apsk_kural(css, ".modal-footer .btn-danger {")
  testthat::expect_match(tehlike, "color-mix(in oklab, var(--color-danger) 80%, black)", fixed = TRUE)
  testthat::expect_match(tehlike, "color: #ffffff !important;", fixed = TRUE)
  # Tek satırlık onay açıklaması altında fazladan boşluk bırakmaz.
  testthat::expect_match(.apsk_kural(css, ".modal-body > .modal-lead:last-child {"), "margin-bottom: 0;", fixed = TRUE)
})

testthat::test_that("silme onayları soru başlığı, açıklama, İptal ve tehlike eylemiyle açılır", {
  kontroller <- list(
    "R/module_saved_chats.R" = c("Söyleşi silinsin mi?", "Tüm söyleşiler silinsin mi?"),
    "R/module_file_manager.R" = c("Dosya silinsin mi?", "Tüm dosyalar silinsin mi?"),
    "R/module_image_gallery.R" = c("Görsel silinsin mi?", "Tüm görseller silinsin mi?")
  )
  for (dosya in names(kontroller)) {
    kod <- .apsk_oku(dosya)
    for (baslik in kontroller[[dosya]]) {
      testthat::expect_match(kod, paste0('title = "', baslik, '"'), fixed = TRUE, info = dosya)
    }
    testthat::expect_match(kod, 'class = "modal-lead"', fixed = TRUE, info = dosya)
    testthat::expect_match(kod, 'modalButton("İptal")', fixed = TRUE, info = dosya)
    testthat::expect_match(kod, "btn-danger", fixed = TRUE, info = dosya)
  }
})
