# ==============================================================================
# Dosya Yolu: tests/testthat/test-startup-screen-ui-refactor-contract.R
# Açıklama: Deneyim modu ekranı UI/sunucu ayrımı ve istemci sözleşmesi.
#           createStartupScreenUI() ve saf .startup_*() yapıcıları
#           R/module_startup_screen_ui.R içindedir; sunucu gözlemcileri
#           R/module_startup_screen.R'de kalır. Mod seçenekleri tek veri
#           tablosundan üretilir; istemci akışı www/js/startup_mode_screen.js,
#           görünüm www/css/startup_mode_screen.css içindedir.
# ==============================================================================

testthat::local_edition(3)

if (requireNamespace("shiny", quietly = TRUE)) {
  suppressMessages(library(shiny))
}

.startup_repo_root <- resolve_repo_root_for_tests()
.startup_ui_path <- file.path(.startup_repo_root, "R", "module_startup_screen_ui.R")
.startup_srv_path <- file.path(.startup_repo_root, "R", "module_startup_screen.R")

# UI yapıcıları yalıtılmış ortama yüklenir.
.startup_ui_env <- new.env(parent = globalenv())
source(.startup_ui_path, encoding = "UTF-8", local = .startup_ui_env)

# ASCII çapaları için bayt-güvenli okuyucu (Windows VM'de geçersiz UTF-8'e dayanıklı).
.startup_read_bytes <- function(path) {
  raw <- readBin(path, what = "raw", n = file.info(path)$size)
  gsub("\r\n?", "\n", iconv(rawToChar(raw), from = "UTF-8", to = "UTF-8", sub = "byte"))
}

.startup_js <- function() {
  .startup_read_bytes(file.path(.startup_repo_root, "www", "js", "startup_mode_screen.js"))
}

.startup_css <- function() {
  .startup_read_bytes(file.path(.startup_repo_root, "www", "css", "startup_mode_screen.css"))
}

# -----------------------------------------------------------------------------
# UI/sunucu ayrım sözleşmesi
# -----------------------------------------------------------------------------

test_that("createStartupScreenUI ve saf .startup_* yapıcıları UI dosyasındadır", {
  expect_true(file.exists(.startup_ui_path))
  for (ad in c("createStartupScreenUI", "mb_deneyim_modu_ayarlari", ".startup_mod_secenekleri",
               ".startup_mod_ozellikleri", ".startup_mod_secenegi", ".startup_persona_satiri",
               ".startup_onizleme")) {
    expect_true(exists(ad, envir = .startup_ui_env, inherits = FALSE), info = ad)
  }
})

test_that("sunucu dosyası UI yapıcısını içermez, gözlemcileri içerir", {
  srv_env <- new.env(parent = globalenv())
  source(.startup_srv_path, encoding = "UTF-8", local = srv_env)

  expect_false(exists("createStartupScreenUI", envir = srv_env, inherits = FALSE))
  expect_true(exists("startupScreenObserversInit", envir = srv_env, inherits = FALSE))
  expect_true(exists("apply_experience_mode", envir = srv_env, inherits = FALSE))

  srv_text <- .startup_read_bytes(.startup_srv_path)
  expect_false(grepl("createStartupScreenUI <- function", srv_text, fixed = TRUE, useBytes = TRUE))
  # Mod ayarlarının tek kaynağı UI dosyasındaki tablodur (paralel harita yok).
  expect_true(grepl("mb_deneyim_modu_ayarlari()[[mode]]", srv_text, fixed = TRUE, useBytes = TRUE))
})

test_that("manifest UI dosyasını sunucu dosyasından önce yükler", {
  expect_source_manifest_contains_for_tests(c(
    "R/module_startup_screen_ui.R",
    "R/module_startup_screen.R"
  ))
  expect_source_manifest_order_for_tests(c(
    "R/module_startup_screen_ui.R",
    "R/module_startup_screen.R"
  ))
})

test_that("mod seçenekleri tek veri tablosundan üretilir (kopyalama yok)", {
  ui_text <- .startup_read_bytes(.startup_ui_path)
  expect_true(grepl("lapply(.startup_mod_secenekleri(), .startup_mod_secenegi)", ui_text, fixed = TRUE))
  hits <- gregexpr('class = "mb-mod-secenek"', ui_text, fixed = TRUE)[[1]]
  expect_equal(length(hits), 1L)

  secenekler <- .startup_ui_env$.startup_mod_secenekleri()
  expect_equal(vapply(secenekler, function(s) s$mod, character(1)), c("odak", "denge", "kesif"))
  expect_equal(vapply(secenekler, function(s) s$ad, character(1)), c("Odak", "Dinamik", "Bütünleşik"))
})

test_that("mod seçeneği radyo semantiği ve ekran okuyucu özeti taşır", {
  skip_if_not_installed("shiny")
  html <- as.character(.startup_ui_env$.startup_mod_secenegi(.startup_ui_env$.startup_mod_secenekleri()[[2]]))
  expect_true(grepl('role="radio"', html, fixed = TRUE))
  expect_true(grepl('aria-checked="false"', html, fixed = TRUE))
  expect_true(grepl('type="button"', html, fixed = TRUE))
  expect_true(grepl('id="mb-mod-ozet-denge" class="sr-only"', html, fixed = TRUE))
})

test_that("önizleme dekoratiftir ve ekran okuyucudan gizlenir", {
  skip_if_not_installed("shiny")
  html <- as.character(.startup_ui_env$.startup_onizleme())
  expect_true(grepl('class="mb-mod-pencere" aria-hidden="true"', html, fixed = TRUE))
  expect_true(grepl('class="mb-mod-ozellikler" aria-hidden="true"', html, fixed = TRUE))
  for (oz in c("takip", "muzik", "ses", "uzman")) {
    expect_true(grepl(sprintf('data-ozellik="%s"', oz), html, fixed = TRUE), info = oz)
  }
})

# -----------------------------------------------------------------------------
# İstemci akışı (www/js/startup_mode_screen.js)
# -----------------------------------------------------------------------------

test_that("ekran yalnız ilk Zengin Deneyim açılışında gösterilir", {
  js <- .startup_js()
  expect_true(grepl("window.MergenModEkrani = { gerekliMi: gerekliMi, goster: goster, kaldir: kaldir, kayitGuncel: kayitGuncel, kayitSonucu: kayitSonucu };", js, fixed = TRUE))
  expect_true(grepl("ayar.experience_mode_chosen !== true", js, fixed = TRUE))
  expect_false(grepl("localStorage.setItem", js, fixed = TRUE))

  kopru <- .startup_read_bytes(file.path(.startup_repo_root, "R", "module_startup_lane.R"))
  expect_true(grepl("lane !== 'fast_lane' && !!ekran && ekran.gerekliMi()", kopru, fixed = TRUE))
  expect_true(grepl("Shiny.setInputValue('startup_mode_screen'", kopru, fixed = TRUE))
})

test_that("Başla seçimi sunucuya olay önceliğiyle bildirilir", {
  js <- .startup_js()
  expect_true(grepl("shinyGonder('selected_experience_mode'", js, fixed = TRUE))
  expect_true(grepl("shinyGonder('explore_preheat_initial_greeting'", js, fixed = TRUE))
  expect_true(grepl("window.Shiny.setInputValue(ad, deger, { priority: 'event' });", js, fixed = TRUE))
  # Shiny olayları jQuery üzerinden dinlenir (yerel dinleyici olay almaz).
  # Bağlantı dinleyicisi ilk seçim ve tamamlanan ekranın eşitlenmesi için ortaktır.
  expect_true(grepl(".on('shiny:connected', function ()", js, fixed = TRUE))
  expect_true(grepl("else if (durum.baglantiBekliyor) secimiGonder();", js, fixed = TRUE))
  expect_false(grepl("document.addEventListener('shiny:", js, fixed = TRUE))
  # Çift tıklama ikinci kez göndermez.
  expect_true(grepl("if (!el || durum.bitti || durum.bekliyor || !durum.mod) return;", js, fixed = TRUE))
})

test_that("klavye: ok tuşları radyo seçimini taşır, Tab ekranda kalır", {
  js <- .startup_js()
  expect_true(grepl("ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1", js, fixed = TRUE))
  expect_true(grepl("d.tabIndex = secili ? 0 : -1;", js, fixed = TRUE))
  expect_true(grepl("if (olay.key === 'Tab') {", js, fixed = TRUE))
  # Persona satırı yalnız Bütünleşik modda erişilebilir.
  expect_true(grepl("kap.setAttribute('inert', '');", js, fixed = TRUE))
})

test_that("ekran kabuk katmanlarının üstünde, zorunlu pencerelerin altında durur", {
  js <- .startup_js()
  css <- .startup_css()
  # Gövdeye taşınır: içerik sarmalayıcısının yığın bağlamına takılmaz.
  expect_true(grepl("if (el.parentNode !== document.body) document.body.appendChild(el);", js, fixed = TRUE))
  # Üst çubuk (1000) üstünde, Bootstrap modal arka planı (1040) altında.
  expect_true(grepl("z-index: 1035;", css, fixed = TRUE))
  # Giriş hareketi açılış katmanı kalkınca başlar.
  expect_true(grepl("var KAPI_SINIFI = 'mergen-boot-shell-gate';", js, fixed = TRUE))
})

test_that("hareket azaltma tercihine uyulur; dalga yalnız transform kullanır", {
  css <- .startup_css()
  expect_true(grepl("@media (prefers-reduced-motion: no-preference) {", css, fixed = TRUE))
  azalt <- regmatches(css, regexpr("@media \\(prefers-reduced-motion: reduce\\) \\{[\\s\\S]*?\\n\\}", css, perl = TRUE))
  expect_length(azalt, 1L)
  expect_true(grepl("transition: none !important;", azalt, fixed = TRUE))

  dalga <- regmatches(css, regexpr("@keyframes mbModDalga \\{[\\s\\S]*?\\n\\}", css, perl = TRUE))
  expect_length(dalga, 1L)
  expect_true(grepl("transform: scaleY", dalga, fixed = TRUE))
  expect_false(grepl("height:", dalga, fixed = TRUE))
  # Dalga yalnız Bütünleşik seçiliyken oynar.
  expect_true(grepl('.mb-mod-ekrani[data-secili-mod="kesif"] .mb-mod-onizleme-dalga i {', css, fixed = TRUE))
})

test_that("ekran diyalog semantiği taşır ve varsayılan gizlidir", {
  skip_if_not_installed("shiny")
  html <- as.character(.startup_ui_env$createStartupScreenUI())
  expect_true(grepl('role="dialog"', html, fixed = TRUE))
  expect_true(grepl('aria-modal="true"', html, fixed = TRUE))
  expect_true(grepl('id="mb-mod-baslik"', html, fixed = TRUE))
  expect_true(grepl('hidden="hidden"', html, fixed = TRUE))
})
