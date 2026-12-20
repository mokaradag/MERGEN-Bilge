# ==============================================================================
# Dosya Yolu: tests/testthat/test-destek-merkez-sade-contract.R
# Açıklama: Tek destek merkezi düzeninin regresyon testleri.
#
#           - Geri bildirim ve hata formları emoji, renk sınıfı ya da süs
#             simgesi taşımaz; seçim düğmeleri aria-pressed ile durum bildirir.
#           - Yardım Asistanı soru alanı etiketlidir; robot avatarı ve
#             "Çevrimiçi" rozeti kaldırılmıştır; yanıt akışı .is-acik ile açılır.
#           - Ctrl+Enter yalnız görünür Destek formunu gönderir (gizli sekme
#             başka sayfadaki kısayolu yakalamaz).
#           - Uydurma istatistik sayacı (Hakkında) kodu geri gelmez.
#           - Destek stil dosyaları yalnız tema belirteçleriyle renklenir.
#           Ağ/DB GEREKMEZ.
# ==============================================================================

.destek_sade_kok <- function() resolve_repo_root_for_tests()

.destek_sade_oku <- function(rel) {
  paste(readLines(file.path(.destek_sade_kok(), rel), encoding = "UTF-8", warn = FALSE),
        collapse = "\n")
}

.destek_sade_form_env <- function() {
  testthat::skip_if_not_installed("shiny")
  suppressMessages(library(shiny))
  env <- new.env(parent = globalenv())
  if (!exists("%||%", envir = env, inherits = TRUE)) {
    env$`%||%` <- function(a, b) if (is.null(a)) b else a
  }
  env$mb_brand_mark_svg <- function() shiny::tags$svg(class = "mb-brand-mark-svg")
  for (dosya in c("module_destek_hata_bildir.R", "module_destek_geri_bildirim.R",
                  "module_destek_yardim.R")) {
    source(file.path(.destek_sade_kok(), "R", dosya), encoding = "UTF-8", local = env)
  }
  env
}

# Yaygın emoji blokları (yüz, simge, işaret) ve süs sembolleri.
.destek_emoji_var <- function(metin) {
  grepl("[\\x{1F300}-\\x{1FAFF}\\x{2600}-\\x{27BF}]", metin, perl = TRUE)
}

testthat::test_that("geri bildirim formu emoji ve renkli etiket sınıfı taşımaz", {
  env <- .destek_sade_form_env()
  html <- paste(as.character(env$destekGeriBildirimUI("gb")), collapse = "\n")
  testthat::expect_false(.destek_emoji_var(html))
  for (eski in c("destek-emoji", "destek-section-icon", "destek-icon-pulse", "destek-tab-icon-",
                 "destek-section-header", "destek-success-icon-wrapper")) {
    testthat::expect_false(grepl(eski, html, fixed = TRUE), info = eski)
  }
  # Beş adımlı sözel ölçek: sayısal değer ve okunur etiket birlikte.
  for (etiket in c("Çok kötü", "Kötü", "Orta", "İyi", "Çok iyi")) {
    testthat::expect_match(html, sprintf(">%s</button>", etiket), fixed = TRUE)
  }
})

testthat::test_that("seçim düğmeleri yerel düğmedir ve aria-pressed ile durum bildirir", {
  env <- .destek_sade_form_env()
  html <- paste(as.character(env$destekGeriBildirimUI("gb")), collapse = "\n")
  for (sinif in c("destek-satisfaction-item", "destek-nps-btn", "destek-tag-btn",
                  "destek-category-btn", "destek-priority-btn")) {
    desen <- sprintf('<button type="button" class="%s"[^>]*aria-pressed="false"', sinif)
    testthat::expect_true(grepl(desen, html, perl = TRUE), info = sinif)
  }
  # Bildirim türü seçicisi: etkin düğme aria-pressed="true" ile başlar.
  testthat::expect_match(html, 'class="destek-tabs mb-segmented" role="group" aria-label="Bildirim türü"', fixed = TRUE)
  testthat::expect_match(html, 'id="gb-tab_btn_geri_bildirim" class="destek-tab-btn active" aria-pressed="true"', fixed = TRUE)
  # Onay kutusu klavyeyle erişilebilir role="checkbox" düğmesidir.
  testthat::expect_match(html, 'role="checkbox" aria-checked="false"', fixed = TRUE)
})

testthat::test_that("Destek formlarının girdi kimlikleri korunur", {
  env <- .destek_sade_form_env()
  html <- paste(as.character(env$destekGeriBildirimUI("gb")), collapse = "\n")
  for (kimlik in c("gb-memnuniyet", "gb-nps_puan", "gb-secili_etiketler", "gb-en_cok_sevilen",
                   "gb-gelistirme", "gb-iletisim_izni", "gb-gonder_geri_bildirim",
                   "gb-hata_bildir_module-konu_1", "gb-hata_bildir_module-gonder_hata",
                   "gb-hata_bildir_module-dosya_input", "gb-basari_ekrani")) {
    testthat::expect_match(html, sprintf('id="%s"', kimlik), fixed = TRUE)
  }
})

testthat::test_that("Yardım Asistanı alanı etiketlidir, avatar ve çevrimiçi rozeti taşımaz", {
  env <- .destek_sade_form_env()
  html <- paste(as.character(env$destekYardimUI("yd")), collapse = "\n")
  testthat::expect_match(html, '<label class="sr-only" for="yd-chatbot_input">', fixed = TRUE)
  testthat::expect_match(html, 'aria-label="Gönder"', fixed = TRUE)
  testthat::expect_match(html, 'id="yd-chatbot_messages" class="destek-chatbot-messages" aria-live="polite"', fixed = TRUE)
  testthat::expect_match(html, "Nasıl yardımcı olabiliriz?", fixed = TRUE)
  for (eski in c("destek-chatbot-avatar", "Çevrimiçi", "fa-robot", "destek-contact-card")) {
    testthat::expect_false(grepl(eski, html, fixed = TRUE), info = eski)
  }
})

testthat::test_that("yardım istemcisi avatar üretmez ve yanıt akışını .is-acik ile açıp kapar", {
  js <- .destek_sade_oku("www/js/destek_yardim_chatbot.js")
  testthat::expect_false(grepl("destek-chatbot-avatar", js, fixed = TRUE))
  testthat::expect_match(js, "classList.toggle('is-acik', acik)", fixed = TRUE)
  testthat::expect_match(js, "destekChatbotAkisAc(container, false)", fixed = TRUE)
  css <- .destek_sade_oku("www/css/destek_yardim_chatbot.css")
  testthat::expect_match(css, ".destek-asistan.is-acik .destek-asistan-akis", fixed = TRUE)
})

testthat::test_that("Ctrl+Enter yalnız görünür Destek gönder düğmesini tetikler", {
  js <- .destek_sade_oku("www/js/destek_form.js")
  testthat::expect_match(js, "querySelectorAll('.destek-tab-content .destek-submit-btn')", fixed = TRUE)
  testthat::expect_match(js, "offsetParent !== null", fixed = TRUE)
  # Eski kısayol gizli sayfadaki düğmeyi koşulsuz tıklıyordu.
  testthat::expect_false(grepl("querySelector('.destek-submit-btn')", js, fixed = TRUE))
})

testthat::test_that("Hakkında istatistik sayacı ve shiny:value dinleyicisi geri gelmez", {
  js <- .destek_sade_oku("www/js/destek_form.js")
  for (eski in c("İSTATİSTİK SAYAÇ", "destek-stat-animated", "data-target", "shiny:value")) {
    testthat::expect_false(grepl(eski, js, fixed = TRUE), info = eski)
  }
  # Merkez satırları sekmeleri kenar çubuğu bağlantısı üzerinden açar.
  testthat::expect_match(js, "[data-destek-git]", fixed = TRUE)
  testthat::expect_match(js, ".sidebar-menu a[data-value=", fixed = TRUE)
})

testthat::test_that("Destek stil dosyaları sabit renk yerine tema belirteçleri kullanır", {
  dosyalar <- c("www/css/destek_page.css", "www/css/destek_forms.css",
                "www/css/destek_submission.css", "www/css/destek_about_responsive.css",
                "www/css/destek_yardim_chatbot.css", "www/css/surum_bilgilendirme.css")
  for (dosya in dosyalar) {
    css <- .destek_sade_oku(dosya)
    testthat::expect_false(grepl("#[0-9a-fA-F]{3,8}\\b", css, perl = TRUE), info = dosya)
    testthat::expect_false(grepl("linear-gradient", css, fixed = TRUE), info = dosya)
    testthat::expect_false(grepl("html[data-theme=", css, fixed = TRUE), info = dosya)
    testthat::expect_match(css, "var(--color-", fixed = TRUE, info = dosya)
  }
})

testthat::test_that("belirteçle renklenen sayfalar genel açık tema metin kurallarından muaftır", {
  css <- .destek_sade_oku("www/css/theme_light_core.css")
  # Başlıklar ve satır içi metin genel kuralları .mb-belirtec-yuzey alt ağacını atlar;
  # aksi halde soluk açıklamalar açık temada gövde rengine döner.
  testthat::expect_match(css, 'html[data-theme="light"] h3:not(:where(.mb-lacivert-yuzey *)):not(:where(.mb-belirtec-yuzey *))', fixed = TRUE)
  testthat::expect_match(css, 'html[data-theme="light"] span:not(:where(.mb-lacivert-yuzey)):not(:where(.mb-belirtec-yuzey)):not(:where(.mb-lacivert-yuzey *)):not(:where(.mb-belirtec-yuzey *))', fixed = TRUE)
  # Destek kabı işaretlidir ve temel metin rengini belirteçten alır.
  destek <- .destek_sade_oku("R/module_destek.R")
  testthat::expect_match(destek, '"destek-container mb-belirtec-yuzey"', fixed = TRUE)
  sayfa <- .destek_sade_oku("www/css/destek_page.css")
  testthat::expect_match(sayfa, "color: var(--color-text);", fixed = TRUE)
})
