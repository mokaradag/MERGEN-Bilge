# ==============================================================================
# Dosya Yolu: tests/testthat/test-api-key-choice-modal-builders-behavior.R
# Açıklama: API anahtarı seçim/onboarding modalı UI üreticilerinin davranışsal
#           testleri: api_key_choice_request_url, .api_key_choice_key_entry,
#           .api_key_choice_row, .api_key_choice_radio, api_key_choice_modal_dialog.
#           Korumalı input kimlikleri (api_key_plain_input, api_key_save_btn,
#           api_key_use_default_btn) ve varsayılan-anahtar durumuna göre iki
#           satırlı/tek yollu liste düzeni doğrulanır. Sır/secret kullanılmaz;
#           ağ/DB/LLM/tarayıcı GEREKMEZ.
# ==============================================================================

suppressMessages(library(shiny))

.akc_src <- function() {
  env <- new.env(parent = globalenv())
  # Kişisel kart şifre-girişi yardımcısına bağımlıdır.
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_api_key_password_toggle.R"),
         encoding = "UTF-8", local = env)
  source(file.path(resolve_repo_root_for_tests(), "R", "module_api_key_choice_modal.R"),
         encoding = "UTF-8", local = env)
  env
}

.akc_text <- function(ui) paste(as.character(ui), collapse = "\n")

testthat::test_that("api_key_choice_request_url güvenli çözümleme yapar", {
  env <- .akc_src()
  testthat::expect_identical(env$api_key_choice_request_url(NULL), "")
  testthat::expect_identical(env$api_key_choice_request_url(list()), "")
  testthat::expect_identical(env$api_key_choice_request_url(list(api_key_request_url = "")), "")
  testthat::expect_identical(
    env$api_key_choice_request_url(list(api_key_request_url = "http://intranet/talep")),
    "http://intranet/talep"
  )
})

testthat::test_that("kurum anahtarı seçimi bastırma bayrağını yalnız o kullanıcı için hatırlatır", {
  env <- .akc_src()
  mesajlar <- list()
  oturum <- list(sendCustomMessage = function(type, message) {
    mesajlar[[length(mesajlar) + 1L]] <<- list(type = type, message = message)
  })
  testthat::expect_true(env$remember_api_key_choice_default(oturum, "ayilmaz"))
  testthat::expect_length(mesajlar, 1L)
  testthat::expect_identical(mesajlar[[1]]$type, "mergenApiKeyChoiceRemember")
  # Saat damgası gönderilmez; taban sürüm yalnız verilirse eklenir.
  testthat::expect_identical(
    mesajlar[[1]]$message,
    list(settingsKey = "api_key_onboarding_suppressed", userTag = env$api_key_pref_user_tag("ayilmaz"),
       source = "default", nonce = "")
  )
  testthat::expect_true(env$remember_api_key_choice_default(oturum, "ayilmaz", base = 4))
  testthat::expect_identical(mesajlar[[2]]$message$base, 4)
  mesajlar <- mesajlar[1]
  # Sonuç girdisi verilirse tarayıcı kaydın yazıldığını bu girdiye bildirir.
  testthat::expect_true(env$remember_api_key_choice_default(oturum, "ayilmaz", result_input = "ak-sonuc"))
  testthat::expect_identical(mesajlar[[2]]$message$resultInputId, "ak-sonuc")
  mesajlar <- mesajlar[1]
  # Kimlik yoksa tercih hatırlanmaz (tarayıcı geneli bayrak yazılmaz).
  testthat::expect_false(env$remember_api_key_choice_default(oturum, NULL))
  testthat::expect_false(env$remember_api_key_choice_default(oturum))
  testthat::expect_length(mesajlar, 1L)
  testthat::expect_false(env$remember_api_key_choice_default(NULL, "ayilmaz"))

  # Kişisel anahtar kaydı hatırlanan kurum seçimini aynı kullanıcı için kaldırır.
  mesajlar <- list()
  testthat::expect_true(env$forget_api_key_choice_default(oturum, "ayilmaz"))
  testthat::expect_identical(mesajlar[[1]]$message$source, "personal")
  testthat::expect_identical(mesajlar[[1]]$message$userTag, env$api_key_pref_user_tag("ayilmaz"))
  testthat::expect_false(env$forget_api_key_choice_default(oturum, NULL))
  testthat::expect_length(mesajlar, 1L)

  # Onay girdisi ve yazım jetonu da gönderilir; işaretsiz seçim tercihi siler.
  mesajlar <- list()
  testthat::expect_true(env$forget_api_key_choice_default(oturum, "ayilmaz", result_input = "ak-sonuc", nonce = "y1"))
  testthat::expect_identical(mesajlar[[1]]$message$resultInputId, "ak-sonuc")
  testthat::expect_identical(mesajlar[[1]]$message$nonce, "y1")
  testthat::expect_true(env$clear_api_key_choice_pref(oturum, "ayilmaz", nonce = "y2"))
  testthat::expect_identical(mesajlar[[2]]$message$source, "clear")
  testthat::expect_false(env$clear_api_key_choice_pref(oturum, NULL))
})

testthat::test_that("seçim modalı açılışı modal jetonunu ve kullanıcı etiketini gönderir", {
  env <- .akc_src()
  mesajlar <- list()
  env$showModal <- function(...) invisible(NULL)
  env$api_key_choice_modal_dialog <- function(...) NULL
  oturum <- list(ns = function(x) paste0("ak-", x),
                 sendCustomMessage = function(type, message) {
                   mesajlar[[length(mesajlar) + 1L]] <<- list(type = type, message = message)
                 })
  testthat::expect_true(env$show_api_key_choice_modal(oturum, TRUE, nonce = "3-99", user_tag = "etk"))
  testthat::expect_identical(mesajlar[[1]]$type, "mergenApiKeyChoiceInit")
  testthat::expect_identical(mesajlar[[1]]$message$nonce, "3-99")
  testthat::expect_identical(mesajlar[[1]]$message$userTag, "etk")
  testthat::expect_identical(mesajlar[[1]]$message$dontShowInputId, "ak-api_key_dontshow")
})

testthat::test_that("api_key_pref_user_tag kullanıcıya özgü, kararlı ve kimliksiz durumda NULL'dır", {
  env <- .akc_src()
  etiket <- env$api_key_pref_user_tag("ayilmaz")
  testthat::expect_match(etiket, "^[0-9a-f]{24}$")
  testthat::expect_identical(etiket, env$api_key_pref_user_tag("ayilmaz"))
  testthat::expect_false(identical(etiket, env$api_key_pref_user_tag("bdemir")))
  # Etiket kullanıcı adını açık metin taşımaz.
  testthat::expect_false(grepl("ayilmaz", etiket, fixed = TRUE))
  testthat::expect_null(env$api_key_pref_user_tag(NULL))
  testthat::expect_null(env$api_key_pref_user_tag("  "))
  testthat::expect_null(env$api_key_pref_user_tag(NA_character_))
})

testthat::test_that(".api_key_choice_key_entry korumalı anahtar alanını ve güvenlik notunu üretir", {
  env <- .akc_src()
  txt <- .akc_text(env$.api_key_choice_key_entry(NS("a")))

  # Sunucu gözlemcisinin bağımlı olduğu korumalı kimlik ve parola formu.
  testthat::expect_true(grepl("a-api_key_plain_input", txt, fixed = TRUE))
  testthat::expect_true(grepl("data-akc-password-form=\"1\"", txt, fixed = TRUE))
  testthat::expect_true(grepl("Şifrelenerek saklanır; ekranda gösterilmez.", txt, fixed = TRUE))
  # Talep bağlantısı yalnız adres varken ve yeni sekmede güvenli açılır.
  testthat::expect_false(grepl("akc-link", txt, fixed = TRUE))
  talepli <- .akc_text(env$.api_key_choice_key_entry(NS("a"), "http://intranet/talep"))
  testthat::expect_true(grepl("Talep edin", talepli, fixed = TRUE))
  testthat::expect_true(grepl("rel=\"noopener noreferrer\"", talepli, fixed = TRUE))
})

testthat::test_that("seçim satırı gizli radyoya bağlı etiket, radyo ise Shiny girdisi olmayan yerel seçimdir", {
  env <- .akc_src()
  satir <- .akc_text(env$.api_key_choice_row(NS("a"), "kurum", "Kurum anahtarı", "Hemen başlayın; kota paylaşımlı."))
  testthat::expect_true(grepl("<label class=\"akc-satir akc-satir--kurum\" for=\"a-akc_secim_kurum\">", satir, fixed = TRUE))
  testthat::expect_true(grepl("<span class=\"akc-radyo\" aria-hidden=\"true\"></span>", satir, fixed = TRUE))

  radyo <- .akc_text(env$.api_key_choice_radio(NS("a"), "kisisel", checked = TRUE))
  testthat::expect_true(grepl("type=\"radio\"", radyo, fixed = TRUE))
  testthat::expect_true(grepl("id=\"a-akc_secim_kisisel\"", radyo, fixed = TRUE))
  testthat::expect_true(grepl("name=\"a-akc_secim\"", radyo, fixed = TRUE))
  testthat::expect_true(grepl("checked", radyo, fixed = TRUE))
  # Radyo Shiny girdi sınıfı taşımaz; seçim sunucuya gönderilmez.
  testthat::expect_false(grepl("shiny-input", radyo, fixed = TRUE))
  testthat::expect_false(grepl("checked", .akc_text(env$.api_key_choice_radio(NS("a"), "kurum")), fixed = TRUE))
})

testthat::test_that("api_key_choice_modal_dialog varsayılan anahtar VARKEN iki satır sunar ve kurumu önceden seçer", {
  env <- .akc_src()
  txt <- .akc_text(env$api_key_choice_modal_dialog(NS("a"), default_available = TRUE))

  testthat::expect_true(grepl("Hangi anahtarla başlayalım?", txt, fixed = TRUE))
  testthat::expect_true(grepl("akc-satir--kurum", txt, fixed = TRUE))
  testthat::expect_true(grepl("akc-satir--kisisel", txt, fixed = TRUE))
  testthat::expect_true(grepl("role=\"radiogroup\"", txt, fixed = TRUE))
  testthat::expect_true(grepl("aria-labelledby=\"a-api_key_choice_title\"", txt, fixed = TRUE))
  # Kurum radyosu işaretli, kişisel işaretsiz gelir.
  testthat::expect_match(txt, "id=\"a-akc_secim_kurum\"[^>]*checked")
  testthat::expect_false(grepl("id=\"a-akc_secim_kisisel\"[^>]*checked", txt))
  testthat::expect_true(grepl("Daha sonra", txt, fixed = TRUE))
  testthat::expect_true(grepl("Bir daha sorma", txt, fixed = TRUE))
  # Kurumsal anahtar yolu mevcutken use_default düğmesi görünür.
  testthat::expect_true(grepl("a-api_key_use_default_btn", txt, fixed = TRUE))
  testthat::expect_true(grepl("a-api_key_save_btn", txt, fixed = TRUE))
  testthat::expect_true(grepl("data-akc-default=\"1\"", txt, fixed = TRUE))
})

testthat::test_that("api_key_choice_modal_dialog varsayılan anahtar YOKKEN yalnız kişisel yolu sunar", {
  env <- .akc_src()
  txt <- .akc_text(env$api_key_choice_modal_dialog(NS("a"), default_available = FALSE))

  testthat::expect_true(grepl("API anahtarınızı ekleyin", txt, fixed = TRUE))
  testthat::expect_true(grepl("Kapat", txt, fixed = TRUE))
  testthat::expect_match(txt, "id=\"a-akc_secim_kisisel\"[^>]*checked")
  # Varsayılan anahtar yokken kurum satırı, "Bir daha sorma" ve use_default düğmesi yoktur.
  testthat::expect_false(grepl("akc-satir--kurum", txt, fixed = TRUE))
  testthat::expect_false(grepl("akc-dontshow", txt, fixed = TRUE))
  testthat::expect_false(grepl("a-api_key_use_default_btn", txt, fixed = TRUE))
  testthat::expect_true(grepl("data-akc-default=\"0\"", txt, fixed = TRUE))
})

testthat::test_that("seçim penceresi kart, etiket ve temizle düğmesi gibi kalabalık öğe taşımaz", {
  env <- .akc_src()
  iki_yol <- .akc_text(env$api_key_choice_modal_dialog(NS("a"), default_available = TRUE))
  for (eski in c("akc-card", "akc-tag", "Önerilen", "api_key_clear_btn", "akc-cards--")) {
    testthat::expect_false(grepl(eski, iki_yol, fixed = TRUE), info = eski)
  }
  # Kişisel düğme küçük pencerede "Kaydet"tir; kurulum adımında istemci "Devam" yazar.
  testthat::expect_match(iki_yol, "id=\"a-api_key_save_btn\"[^>]*><span class=\"action-label\">Kaydet</span>")
  testthat::expect_match(iki_yol, "id=\"a-api_key_use_default_btn\"[^>]*><span class=\"action-label\">Devam</span>")
})

testthat::test_that("api_key_choice_modal_dialog çağıranın başlığını korur ve kurulum adımına dönüşmez", {
  env <- .akc_src()
  txt <- .akc_text(env$api_key_choice_modal_dialog(NS("a"), default_available = TRUE,
                                                   title = "API Anahtarı Güncelleme"))
  testthat::expect_true(grepl("API Anahtarı Güncelleme", txt, fixed = TRUE))
  testthat::expect_false(grepl("Hangi anahtarla başlayalım?", txt, fixed = TRUE))
  # Ayarlar'dan açılan pencere her zaman küçük penceredir.
  testthat::expect_true(grepl("data-akc-onboarding=\"0\"", txt, fixed = TRUE))
  varsayilan <- .akc_text(env$api_key_choice_modal_dialog(NS("a"), default_available = TRUE))
  testthat::expect_true(grepl("data-akc-onboarding=\"1\"", varsayilan, fixed = TRUE))
  # Boş başlık çağıran başlığı sayılmaz.
  bos <- .akc_text(env$api_key_choice_modal_dialog(NS("a"), default_available = TRUE, title = "  "))
  testthat::expect_true(grepl("data-akc-onboarding=\"1\"", bos, fixed = TRUE))
})

# --- llm_worker_extract_preview_df (Türkçe alan adı toleranslı önizleme) -------

testthat::test_that("llm_worker_extract_preview_df liste olmayan girdide NULL döner", {
  env <- new.env(parent = globalenv())
  # llm_worker_extract_preview_df, main merge'i sonrasi _preview.R'ye TASINDI
  # (CLAUDE.md sozlesmesi). Eski _tool_results.R'den source etmek "fonksiyon
  # olmayana uygulama" hatasi verir.
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_llm_worker_tool_results_preview.R"),
         encoding = "UTF-8", local = env)
  testthat::expect_null(env$llm_worker_extract_preview_df(42))
  testthat::expect_null(env$llm_worker_extract_preview_df("metin"))
})

testthat::test_that("llm_worker_extract_preview_df Türkçe 'sonuç_önizleme' adını çözer", {
  env <- new.env(parent = globalenv())
  # llm_worker_extract_preview_df, main merge'i sonrasi _preview.R'ye TASINDI
  # (CLAUDE.md sozlesmesi). Eski _tool_results.R'den source etmek "fonksiyon
  # olmayana uygulama" hatasi verir.
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_llm_worker_tool_results_preview.R"),
         encoding = "UTF-8", local = env)

  # Türkçe alan adı deterministik biçimde (intToUtf8) kurulur: "sonuç_önizleme".
  turkce_ad <- intToUtf8(c(115, 111, 110, 117, 231, 95, 246, 110, 105, 122, 108, 101, 109, 101))
  df <- data.frame(a = 1:2, b = 3:4)
  raw <- list(durum = "ok", df)
  names(raw) <- c("durum", turkce_ad)

  out <- env$llm_worker_extract_preview_df(raw)
  testthat::expect_true(is.data.frame(out))
  testthat::expect_equal(nrow(out), 2L)
})

testthat::test_that("llm_worker_extract_preview_df ASCII 'preview' ve tek-data.frame yedeğini çözer", {
  env <- new.env(parent = globalenv())
  # llm_worker_extract_preview_df, main merge'i sonrasi _preview.R'ye TASINDI
  # (CLAUDE.md sozlesmesi). Eski _tool_results.R'den source etmek "fonksiyon
  # olmayana uygulama" hatasi verir.
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_llm_worker_tool_results_preview.R"),
         encoding = "UTF-8", local = env)

  # ASCII 'preview' alanı
  df1 <- data.frame(x = 1:3)
  out1 <- env$llm_worker_extract_preview_df(list(preview = df1, baska = "x"))
  testthat::expect_identical(out1, df1)

  # Eşleşen ad yok ama tek bir data.frame var -> onu döndür
  df2 <- data.frame(y = 5:6)
  out2 <- env$llm_worker_extract_preview_df(list(meta = 1L, tablo = df2))
  testthat::expect_identical(out2, df2)

  # Hiç data.frame yok -> NULL
  testthat::expect_null(env$llm_worker_extract_preview_df(list(a = 1L, b = "x")))
})
