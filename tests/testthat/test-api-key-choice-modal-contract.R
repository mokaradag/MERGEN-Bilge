# ==============================================================================
# Dosya Yolu: tests/testthat/test-api-key-choice-modal-contract.R
# Açıklama:   API Anahtarı Seçim (onboarding) modalı sözleşmesi. Statik ve
#             hafif kontroller: kaynak manifest sırası, güvenlik sınırları
#             (Sys.info fallback yok, istemciye ham anahtar sızmaz), yerel
#             varlık kuralı (CDN/uzak kaynak yok), "bir daha gösterme"
#             bastırma bayrağı ve UI varlık manifesti kaydı. Uygulama boot
#             etmez, ağır bağımlılık derlemez.
# ==============================================================================

.akc_repo_root <- function() {
  if (exists("repo_root_for_tests", inherits = TRUE)) {
    return(get("repo_root_for_tests", inherits = TRUE))
  }

  candidates <- c(
    getwd(),
    file.path(getwd(), ".."),
    file.path(getwd(), "..", "..")
  )

  for (candidate in candidates) {
    if (file.exists(file.path(candidate, "app.R")) &&
        dir.exists(file.path(candidate, "R"))) {
      return(normalizePath(candidate, winslash = "/", mustWork = FALSE))
    }
  }

  stop("Repo kökü bulunamadı.", call. = FALSE)
}

.akc_read <- function(rel_path) {
  readLines(
    file.path(.akc_repo_root(), rel_path),
    warn = FALSE,
    encoding = "UTF-8"
  )
}

.akc_text <- function(rel_path) {
  paste(.akc_read(rel_path), collapse = "\n")
}

test_that("seçim modalı yardımcısı manifestte module_api_key.R'den önce yüklenir", {
  manifest_lines <- .akc_read("R/config_source_manifest.R")

  helper_pos <- grep("\"R/module_api_key_choice_modal\\.R\"", manifest_lines)
  module_pos <- grep("\"R/module_api_key\\.R\"", manifest_lines)

  expect_length(helper_pos, 1)
  expect_length(module_pos, 1)
  expect_lt(helper_pos, module_pos)
})

test_that("seçim modalı yardımcısı R/CSS/JS dosyaları repoda mevcut, dekor varlık klasörü yok", {
  root <- .akc_repo_root()

	expected <- c(
	  "R/helpers_api_key_password_toggle.R",
	  "R/module_api_key_choice_modal.R",
	  "www/css/api_key_choice_modal.css",
	  "www/css/api_key_password_toggle.css",
	  "www/js/api_key_choice_modal.js"
	)

  missing <- expected[!file.exists(file.path(root, expected))]
  expect_equal(missing, character(0))
  # Dekoratif video/poster/SVG katmanları kaldırıldı; klasör geri gelmemeli.
  expect_false(dir.exists(file.path(root, "www", "assets", "api-key-choice")))
})

test_that("seçim modalı yardımcısı Sys.info kullanıcısına fallback yapmaz", {
  helper_lines <- .akc_read("R/module_api_key_choice_modal.R")
  forbidden_pattern <- "Sys\\.info\\(\\)\\[\\[\"user\"\\]\\]"
  expect_false(any(grepl(forbidden_pattern, helper_lines)))
})

test_that("seçim modalı varsayılan kurum anahtarı değerini gömmez / sızdırmaz", {
  helper_lines <- .akc_read("R/module_api_key_choice_modal.R")
  js_lines <- .akc_read("www/js/api_key_choice_modal.js")
  css_lines <- .akc_read("www/css/api_key_choice_modal.css")

  # Ham anahtar/varsayılan anahtar değeri hiçbir istemci/üretici dosyada olmamalı.
  expect_false(any(grepl("MERGEN_DEFAULT_API_KEY", helper_lines, fixed = TRUE)))
  expect_false(any(grepl("MERGEN_DEFAULT_API_KEY", js_lines, fixed = TRUE)))
  expect_false(any(grepl("MERGEN_DEFAULT_API_KEY", css_lines, fixed = TRUE)))

  # İstemci tarafı oturum anahtarını okumaz; paylaşılan mergen_settings
  # nesnesini yeniden yazmaz (başka sekmenin ayarını ezmez).
  expect_false(any(grepl("ai_api_key", js_lines, fixed = TRUE)))
  expect_false(any(grepl("mergen_settings\"", js_lines, fixed = TRUE)))
  expect_false(any(grepl("setItem(SETTINGS_LS", js_lines, fixed = TRUE)))
  expect_true(any(grepl("api_key_onboarding_suppressed", js_lines, fixed = TRUE)))
})

test_that("bastırma tercihi tarayıcı geneli değil kullanıcı etiketiyle saklanır", {
  js_text <- .akc_text("www/js/api_key_choice_modal.js")
  module_text <- .akc_text("R/module_api_key.R")

  expect_true(grepl("message.userTag", js_text, fixed = TRUE))
  # Her kullanıcının bayrağı ayrı anahtardadır; ortak nesne okunup yazılmaz.
  expect_true(grepl("SUPPRESS_USER_PREFIX + tag", js_text, fixed = TRUE))
  expect_false(grepl("suppressMap(", js_text, fixed = TRUE))
  # Etiket yoksa bastırma yoktur ve bayrak yazılmaz.
  expect_false(grepl("readSettings()[SUPPRESS_KEY] === true", js_text, fixed = TRUE))
  expect_false(grepl("s[SUPPRESS_KEY] =", js_text, fixed = TRUE))
  # Sunucuya giden bayrak etiketini taşır; modal kutusu seçim yapılana dek bekler.
  expect_true(grepl("tag: currentUserTag()", js_text, fixed = TRUE))
  expect_true(grepl("reportDontShowPending(el.checked)", js_text, fixed = TRUE))
  # Sunucu tercihi kullanıcı etiketiyle ister.
  expect_true(grepl("userTag     = etiket", module_text, fixed = TRUE))
  expect_true(grepl("etiket <- api_key_pref_user_tag(owner$username)", module_text, fixed = TRUE))
})

test_that("seçim modalı iki yollu/tek yollu mantığı, input id'leri ve dontshow kutusunu korur", {
  helper_text <- paste(
    .akc_text("R/module_api_key_choice_modal.R"),
    .akc_text("R/helpers_api_key_password_toggle.R"),
    sep = "\n"
  )

  # Mevcut kaydet observer'ının bağlanabilmesi için aynı input id'leri.
  expect_true(grepl("api_key_plain_input", helper_text, fixed = TRUE))
  expect_true(grepl("tags$form", helper_text, fixed = TRUE))
  expect_true(grepl("data-akc-password-form", helper_text, fixed = TRUE))
  expect_true(grepl("onsubmit = \"return false;\"", helper_text, fixed = TRUE))
  expect_true(grepl("htmltools::tagQuery", helper_text, fixed = TRUE))
  expect_true(grepl("$find(\"input\")", helper_text, fixed = TRUE))
  expect_true(grepl("autocomplete = \"new-password\"", helper_text, fixed = TRUE))
  expect_true(grepl("name = \"api_key_username\"", helper_text, fixed = TRUE))
  expect_true(grepl("autocomplete = \"username\"", helper_text, fixed = TRUE))
  expect_true(grepl("hidden = \"hidden\"", helper_text, fixed = TRUE))
  expect_true(grepl("api_key_save_btn", helper_text, fixed = TRUE))
  # Temizle düğmesi ve sunucu işleyicisi kaldırıldı; hayalet kimlik kalmaz.
  expect_false(grepl("api_key_clear_btn", helper_text, fixed = TRUE))
  expect_false(grepl("api_key_clear_btn", .akc_text("R/module_api_key.R"), fixed = TRUE))
  # Varsayılan kurum anahtarı yolu için ayrı eylem.
  expect_true(grepl("api_key_use_default_btn", helper_text, fixed = TRUE))
  # default_available bayrağına göre dallanma korunur.
  expect_true(grepl("default_available", helper_text, fixed = TRUE))
  # "Bir daha sorma" kutusu (yalnızca varsayılan anahtar varken).
  expect_true(grepl("akc-dontshow", helper_text, fixed = TRUE))
  # Anahtar alanı JS'e bağlı aç/kapa taşımaz; kişisel satır seçilince yalnız
  # CSS kardeş seçicisiyle açılır, böylece betik gecikse de kullanılabilir.
  expect_false(grepl("akc-reveal", helper_text, fixed = TRUE))
  css_text <- .akc_text("www/css/api_key_choice_modal.css")
  expect_true(grepl(".akc-secim--kisisel:checked ~ .akc-liste .akc-key-entry", css_text, fixed = TRUE))
  # Seçili olmayan yolun "Devam" düğmesi ve kişisel yolda "Bir daha sorma" gizlenir.
  expect_true(grepl(".akc-secim--kurum:checked ~ .akc-foot .akc-devam--kisisel", css_text, fixed = TRUE))
  expect_true(grepl(".akc-secim--kisisel:checked ~ .akc-foot .akc-dontshow", css_text, fixed = TRUE))
})

test_that("onboarding kararı istemci bastırma bayrağı için tolerans penceresi kullanır", {
  module_text <- .akc_text("R/module_api_key.R")
  # Modal, istemci tercihi gelmeden açılıp "bir daha gösterme" seçeneğini
  # işlevsiz bırakmamalı: bayrak gelene kadar veya tolerans dolana kadar bekle.
  expect_true(grepl("flag_arrived", module_text, fixed = TRUE))
  expect_true(grepl("api_key_decision_start", module_text, fixed = TRUE))
})

test_that("modal merkezleme, sayfa bulanıklığı ve giriş hareketi CSS ile çalışır", {
  css_text <- .akc_text("www/css/api_key_choice_modal.css")
  # Dikey + yatay ortalama (Bootstrap 3 uyumlu, JS'siz).
  expect_true(grepl("vertical-align: middle", css_text, fixed = TRUE))
  expect_true(grepl("margin: 0 auto", css_text, fixed = TRUE))
  # Global 60vh modal-body kaydırma kısıtı bu modalda kaldırılır.
  expect_true(grepl("max-height: none !important", css_text, fixed = TRUE))
  expect_true(grepl(".akc-key-form", css_text, fixed = TRUE))
  expect_true(grepl("margin: 0", css_text, fixed = TRUE))
  # Sayfa (modal arkası) bulanıklığı CSS ile.
  expect_true(grepl("backdrop-filter: blur", css_text, fixed = TRUE))
  # Giriş hareketi yalnız azaltılmış hareket tercihi yokken çalışır.
  expect_true(grepl("@keyframes akcCardIn", css_text, fixed = TRUE))
  expect_true(grepl("@media (prefers-reduced-motion: no-preference)", css_text, fixed = TRUE))
})

test_that("seçim modalı yatay kaydırma taşmasını önler", {
  css_text <- .akc_text("www/css/api_key_choice_modal.css")

  expect_true(grepl("overflow-x: hidden", css_text, fixed = TRUE))
  expect_true(grepl("scrollbar-gutter: stable", css_text, fixed = TRUE))
})

test_that("seçim modalı satır açıklamalarını iki temada kontrast güvenli belirteçle boyar", {
  css_text <- .akc_text("www/css/api_key_choice_modal.css")
  dikkat <- regmatches(
    css_text,
    regexpr("\\.api-key-choice-modal-root \\.akc-slogan \\{[^}]*\\}", css_text, perl = TRUE)
  )

  expect_length(dikkat, 1L)
  expect_true(grepl("color: var(--color-text-soft)", dikkat, fixed = TRUE))
  # Yerel sabit renk paleti yok; renkler tema belirteçlerinden gelir.
  expect_false(grepl("--akc-", css_text, fixed = TRUE))
  expect_false(grepl("#[0-9a-fA-F]{3,6}\\b", css_text, perl = TRUE))
})

test_that("seçim modalı dekoratif video, poster veya arka plan katmanı taşımaz", {
  helper_text <- .akc_text("R/module_api_key_choice_modal.R")
  css_text <- .akc_text("www/css/api_key_choice_modal.css")

  expect_false(grepl("tags$video", helper_text, fixed = TRUE))
  expect_false(grepl("assets/api-key-choice", helper_text, fixed = TRUE))
  expect_false(grepl("assets/api-key-choice", css_text, fixed = TRUE))
  for (sinif in c("akc-video", "akc-aurora", "akc-scrim", "akc-card-glow", "akc-ribbon", "akc-emblem")) {
    expect_false(grepl(sinif, helper_text, fixed = TRUE), info = sinif)
    expect_false(grepl(sinif, css_text, fixed = TRUE), info = sinif)
  }
  # Başlıkta paylaşılan marka işareti kullanılır.
  expect_true(grepl("mb_brand_mark_svg()", helper_text, fixed = TRUE))
})

test_that("ilk açılış kurulum adımı lacivert sahneyi paylaşır ve yalnız onboarding penceresinde açılır", {
  js_text <- .akc_text("www/js/api_key_choice_modal.js")
  css_text <- .akc_text("www/css/api_key_choice_modal.css")
  mod_css <- .akc_text("www/css/startup_mode_screen.css")

  # Ayarlar'dan açılan pencere kurulum adımına dönüşmez.
  expect_true(grepl("root.getAttribute(\"data-akc-onboarding\") !== \"1\"", js_text, fixed = TRUE))
  expect_true(grepl("root.classList.add(\"akc-kurulum\", \"mb-lacivert-yuzey\")", js_text, fixed = TRUE))
  # Adım sayacı metin düğümleriyle yazılır (innerHTML yok).
  kurulum_govdesi <- regmatches(js_text, regexpr("function kurulumHazirla\\(root\\) \\{[\\s\\S]*?\\n  \\}\\n", js_text, perl = TRUE))
  expect_length(kurulum_govdesi, 1L)
  expect_false(grepl("innerHTML", kurulum_govdesi, fixed = TRUE))
  expect_true(grepl("textContent", kurulum_govdesi, fixed = TRUE))
  # Boş kişisel anahtarla "Devam/Kaydet" pasiftir.
  expect_true(grepl("devam.disabled = !alan.value.trim()", js_text, fixed = TRUE))
  # Sahne belirteçleri mod ekranıyla ortak sınıftan gelir.
  expect_true(grepl(".mb-lacivert-yuzey {", mod_css, fixed = TRUE))
  expect_true(grepl("var(--mbm-zemin)", css_text, fixed = TRUE))
})

test_that("module_api_key.R seçim modalını çağırır ve bastırma bayrağını okur", {
  module_text <- .akc_text("R/module_api_key.R")

  expect_true(grepl("show_api_key_choice_modal", module_text, fixed = TRUE))
  expect_true(grepl("api_key_use_default_btn", module_text, fixed = TRUE))
  expect_true(grepl("api_key_onboarding_suppressed", module_text, fixed = TRUE))

  # Eski sabit genişlik/inline tooltip modal markup'ı geri gelmemeli.
  expect_false(grepl("secure_tooltip", module_text, fixed = TRUE))
})

test_that("Yapılandırma onboarding anahtarı geç yükleme ve Shiny input senkronunu korur", {
  js_text <- .akc_text("www/js/api_key_choice_modal.js")

  # api_key_choice_modal.js ertelenmiş yüklenebildiği için ilk
  # shiny:connected/shiny:bound olayları kaçsa bile, dosya yüklenince
  # Yapılandırma anahtarı localStorage durumuna yeniden çekilmelidir.
  expect_true(grepl("function syncSettingsToggleSoon", js_text, fixed = TRUE))
  expect_true(grepl("DOMContentLoaded", js_text, fixed = TRUE))
  expect_true(grepl(
    "window.jQuery(document).on(\"shiny:connected.mergenApiKeyChoice\", syncSettingsToggleSoon)",
    js_text,
    fixed = TRUE
  ))

  # Görsel checked durumu ile Shiny input değeri ayrışmamalıdır.
  expect_true(grepl("Shiny.setInputValue(el.id, checked", js_text, fixed = TRUE))
  expect_true(grepl(
    "setSettingsToggleChecked(el, !isSuppressed(), true)",
    js_text,
    fixed = TRUE
  ))
})

test_that("seçim modalı varlıkları yereldir (CDN/uzak kaynak yok)", {
  # CSS/JS/R üretici içinde uzak URL olmamalı (yalnızca yerel yollar).
	for (rel in c(
	  "www/css/api_key_choice_modal.css",
	  "www/css/api_key_password_toggle.css",
	  "www/js/api_key_choice_modal.js",
	  "R/helpers_api_key_password_toggle.R",
	  "R/module_api_key_choice_modal.R"
	)) {
    text <- .akc_text(rel)
    expect_false(
      grepl("https?://", text, perl = TRUE),
      info = paste("Uzak URL bulundu:", rel)
    )
    expect_false(
      grepl("//cdn", text, fixed = TRUE),
      info = paste("CDN referansı bulundu:", rel)
    )
  }
})

test_that("seçim modalı CSS/JS dosyaları UI varlık manifestinde kayıtlı", {
  manifest_text <- .akc_text("R/config_ui_assets.R")
  expect_true(grepl("css/api_key_choice_modal.css", manifest_text, fixed = TRUE))
  expect_true(grepl("css/api_key_password_toggle.css", manifest_text, fixed = TRUE))
  expect_true(grepl("js/api_key_choice_modal.js", manifest_text, fixed = TRUE))
  expect_false(grepl("js/api_key_password_toggle.js", manifest_text, fixed = TRUE))
})

test_that("API anahtarı parola alanları tarayıcı yerleşik göster/gizle kontrolünü kullanır", {
  helper_text <- .akc_text("R/helpers_api_key_password_toggle.R")
  choice_text <- .akc_text("R/module_api_key_choice_modal.R")
  settings_text <- .akc_text("R/module_settings_yapilandirma.R")
  css_text <- .akc_text("www/css/api_key_password_toggle.css")

  expect_true(grepl("api_key_password_input_with_toggle <- function", helper_text, fixed = TRUE))
  expect_true(grepl("data-api-key-password-input", helper_text, fixed = TRUE))
  expect_true(grepl("api-key-password-label", helper_text, fixed = TRUE))
  expect_true(grepl("api-key-password-control", helper_text, fixed = TRUE))

  # Özel göster/gizle düğmesi artık üretilmemeli; tarayıcı yerleşik kontrolü kullanılır.
  expect_false(grepl("data-api-key-password-toggle", helper_text, fixed = TRUE))
  expect_false(grepl("api-key-password-toggle", helper_text, fixed = TRUE))
  expect_false(grepl("tags$button", helper_text, fixed = TRUE))
  expect_false(grepl("icon(\"eye-slash\")", helper_text, fixed = TRUE))

  expect_true(grepl("api_key_password_input_with_toggle", choice_text, fixed = TRUE))
  expect_true(grepl("api_key_password_input_with_toggle", settings_text, fixed = TRUE))

  expect_true(grepl("api-key-password-control", css_text, fixed = TRUE))
  expect_true(grepl("color-scheme: dark", css_text, fixed = TRUE))
  expect_true(grepl("color-scheme: light", css_text, fixed = TRUE))
  expect_true(grepl("::-ms-reveal", css_text, fixed = TRUE))

  # CSS artık özel toggle sınıfı veya konumlandırması taşımamalı.
  expect_false(grepl("api-key-password-toggle", css_text, fixed = TRUE))
  expect_false(grepl("translateY(-50%)", css_text, fixed = TRUE))
})

test_that("seçim modalı Shiny custom message handler imzalarını korur", {
  js_lines <- .akc_read("www/js/api_key_choice_modal.js")
  js_text <- paste(js_lines, collapse = "\n")

  # Shiny >= 1.11 custom message handler imzasını denetler:
  # handler tek argüman almalıdır. Sıfır argümanlı handler kayıt hatası üretir.
  zero_arg_handler_lines <- grep(
    "addCustomMessageHandler\\s*\\([^\\n]*function\\s*\\(\\s*\\)",
    js_lines,
    value = TRUE,
    perl = TRUE
  )

  expect_equal(zero_arg_handler_lines, character(0))
  expect_true(grepl(
    "mergenApiKeyChoiceInit[^\\n]*function\\s*\\(\\s*message\\s*\\)",
    js_text,
    perl = TRUE
  ))
  # Açılış mesajı bekleyen onay kutusu girdisinin kimliğini taşır.
  expect_true(grepl("message.dontShowInputId", js_text, fixed = TRUE))
})

test_that("seçim modalı kontrol yüzeyini handler'lardan önce hazırlar", {
  js_lines <- .akc_read("www/js/api_key_choice_modal.js")
  js_text <- paste(js_lines, collapse = "\n")

  init_pos <- grep(
    "window\\.MergenApiKeyChoice = window\\.MergenApiKeyChoice \\|\\| \\{\\};",
    js_lines
  )
  handler_pos <- grep("Shiny\\.addCustomMessageHandler", js_lines)

  expect_true(length(init_pos) >= 1L)
  expect_true(length(handler_pos) >= 1L)
  expect_lt(min(init_pos), min(handler_pos))

  # reportToServer erken/bozuk durumlarda tanımsız nesneye erişmemeli.
  expect_true(grepl(
    "var choice = window.MergenApiKeyChoice || {};",
    js_text,
    fixed = TRUE
  ))

  # Dosya sonunda nesne yeniden atanmamalı; erken gelen _inputId korunmalı.
  expect_false(grepl("window.MergenApiKeyChoice = {", js_text, fixed = TRUE))
  expect_true(grepl(
    "window.MergenApiKeyChoice._inputId = window.MergenApiKeyChoice._inputId || null;",
    js_text,
    fixed = TRUE
  ))
})
test_that("seçim modalı bekleyen kutu değerini jeton/etiketle bildirir ve etiketsiz hatırlatmayı reddeder", {
  js_text <- paste(.akc_read("www/js/api_key_choice_modal.js"), collapse = "\n")
  # Bekleyen "bir daha gösterme" değeri çıplak mantıksal değil, jeton ve etiketle gider.
  expect_true(grepl("nonce: choice._modalNonce", js_text, fixed = TRUE))
  expect_false(grepl("setInputValue(choice._dontShowInputId, !!checked", js_text, fixed = TRUE))
  # Etiketsiz hatırlatma önceki kullanıcının etiketine yazmaz; sonuç ok:false döner.
  hatirlat <- regmatches(js_text, regexpr("mergenApiKeyChoiceRemember[\\s\\S]*?\\n    \\}\\);", js_text, perl = TRUE))
  expect_length(hatirlat, 1L)
  expect_true(grepl("sonucBildir(false);", hatirlat, fixed = TRUE))
  expect_true(grepl("typeof message.userTag !== \"string\" || !message.userTag", hatirlat, fixed = TRUE))
  # Geç gelen mesaj etkin tarayıcı kimliğini değiştirmez; onay etiket ve jeton taşır.
  expect_false(grepl("_userTag = message.userTag", hatirlat, fixed = TRUE))
  expect_true(grepl("writeSource(kaynak, message.userTag, ", hatirlat, fixed = TRUE))
  expect_true(grepl("nonce: typeof message.nonce", hatirlat, fixed = TRUE))
})

test_that("Init mesajı etiketi her zaman atar; eski sekme yazımı yeni tercihi ezmez", {
  yol <- file.path(resolve_repo_root_for_tests(), "www", "js", "api_key_choice_modal.js")
  js_text <- rawToChar(readBin(yol, "raw", file.info(yol)$size))
  Encoding(js_text) <- "UTF-8"
  js_text <- gsub("\r\n?", "\n", js_text)
  init <- regmatches(js_text, regexpr("mergenApiKeyChoiceInit[\\s\\S]*?var tries", js_text, perl = TRUE))
  expect_true(grepl('_userTag =\n        message && typeof message.userTag === "string" ? message.userTag : "";',
                    init, fixed = TRUE))
  expect_false(grepl("message.userTag) {", init, fixed = TRUE))
  # Sürüm saat değil kullanıcı başına sayaçtır; değer ve sürüm tek kayıttadır.
  expect_false(grepl("serverOffset", js_text, fixed = TRUE))
  expect_false(grepl("issuedAt", js_text, fixed = TRUE))
  expect_true(grepl("JSON.stringify({ v: deger, n: kayit.n + 1 })", js_text, fixed = TRUE))
  expect_true(grepl("kayit.n > taban", js_text, fixed = TRUE))
  expect_true(grepl("writeSource(kaynak, message.userTag, taban)", js_text, fixed = TRUE))
  # Kutu durumu modal düğmesinden önce (yakalama evresi) bildirilir.
  expect_true(grepl('closest(".api-key-choice-modal-root")', js_text, fixed = TRUE))
})
