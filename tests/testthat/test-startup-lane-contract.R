# ==============================================================================
# Dosya Yolu: tests/testthat/test-startup-lane-contract.R
# Açıklama: Başlangıç deneyimi şeridi (Hızlı Başlangıç / Zengin Deneyim)
#           statik sözleşme testleri. İki şerit modelinin parçalarını korur:
#
#           1) İlk açılış şerit seçicisi: lacivert zemin, iki seçenek
#              satırı, medyasız
#           2) Hızlı şerit: sohbet-kabuğu hazır-olma sözleşmesi; mod ekranı ve
#              açılış müziği atlanır; hiçbir özellik silinmez
#           3) Zengin şerit: ilk açılışta deneyim modu ekranı; ilerleme ekranı
#              alt-ilerleme/etkin-aşama metni kazanır
#           4) Ayarlar entegrasyonu: Yapılandırma kartı + Kişiselleştirme notu
#           5) Manifest ve varlık sahipliği kaydı
#
#           Testler statiktir: tarayıcı/DB/LLM/ağ GEREKMEZ. Dosyalar Windows
#           VM güvenli bayt-okuma deseniyle taranır.
# ==============================================================================

.startup_lane_repo_root <- function() {
  resolve_repo_root_for_tests()
}

.read_repo_text_startup_lane <- function(rel_path) {
  full_path <- file.path(.startup_lane_repo_root(), rel_path)
  size <- suppressWarnings(file.info(full_path)$size[1])
  if (is.na(size) || size <= 0) {
    # BOŞ DOSYA DA VACUOUS GEÇİRİR: bu dosyalardaki taramaların çoğu
    # `expect_false(grepl(...))` biçimindedir ve boş dize hepsini karşılar.
    stop(sprintf("Kaynak dosya BOŞ ya da okunamıyor: %s", full_path), call. = FALSE)
  }
  con <- file(full_path, open = "rb")
  on.exit(close(con), add = TRUE)
  raw_data <- readBin(con, what = "raw", n = size)
  txt <- suppressWarnings(
    iconv(list(raw_data), from = "UTF-8", to = "UTF-8")[[1]]
  )
  # GEÇERSİZ UTF-8 SESSİZCE KABUL EDİLMEZ.
  #
  # `sub = "byte"` her geçersiz baytı kaçırır ve HER ZAMAN bir dize döndürür,
  # dolayısıyla aşağıdaki `NA` kapısı ULAŞILAMAZ kalıyordu: UTF-8 dışı bir
  # kodlamayla kaydedilmiş kaynak dosya kaçırılmış mojibake olarak taranıyor,
  # ASCII sözleşme belirteçleri yine eşleşiyor ve NEGATİF iddialar bozuk bir
  # dosya için de geçiyordu. `test-true-streaming-reset-ui-contract.R` ile
  # `test-ux-regression-guardrails.R` zaten bu kuralı uygular.
  if (is.na(txt)) {
    stop(sprintf("Kaynak dosya geçerli UTF-8 değil: %s", rel_path), call. = FALSE)
  }
  enc2utf8(gsub("\r\n?|\r", "\n", txt, perl = TRUE))
}

.startup_lane_has <- function(txt, pattern) {
  grepl(pattern, txt, fixed = TRUE, useBytes = TRUE)
}

# ------------------------------------------------------------------------------
# 1) İlk açılış şerit seçicisi
# ------------------------------------------------------------------------------

testthat::test_that("appLoadingUI ilk açılış şerit seçicisini iki kartla üretir", {
  testthat::skip_if_not_installed("shiny")
  testthat::skip_if_not_installed("jsonlite")
  suppressMessages(library(shiny))

  env <- new.env(parent = globalenv())
  env$`%||%` <- function(a, b) if (is.null(a)) b else a
  source(
    file.path(.startup_lane_repo_root(), "R", "module_app_loading.R"),
    encoding = "UTF-8",
    local = env
  )

  ui <- withr::with_dir(.startup_lane_repo_root(), env$appLoadingUI())
  html <- paste(as.character(ui), collapse = "\n")

  # Seçici kökü: varsayılan gizli, erişilebilir diyalog
  testthat::expect_true(grepl('id="mergen-lane-select"', html, fixed = TRUE))
  testthat::expect_true(grepl('hidden="hidden"', html, fixed = TRUE))
  testthat::expect_true(grepl('role="dialog"', html, fixed = TRUE))

  # Tam olarak iki birincil kart: Hızlı Başlangıç + Zengin Deneyim
  kart_sayisi <- length(gregexpr('class="mlane-card"', html, fixed = TRUE)[[1]])
  testthat::expect_identical(kart_sayisi, 2L)
  testthat::expect_true(grepl('data-lane="fast_lane"', html, fixed = TRUE))
  testthat::expect_true(grepl('data-lane="rich_lane"', html, fixed = TRUE))
  testthat::expect_true(grepl("Hızlı Başlangıç", html, fixed = TRUE))
  testthat::expect_true(grepl("Zengin Deneyim", html, fixed = TRUE))

  # Kart açıklamaları (ürün metni)
  testthat::expect_true(grepl("Doğrudan Ana Söyleşi'ye geç", html, fixed = TRUE))
  testthat::expect_true(grepl("Çalışma modunuzu seçin", html, fixed = TRUE))
  testthat::expect_true(grepl("Nasıl başlamak istersiniz?", html, fixed = TRUE))

  # Klavye erişimi: kartlar buton rolü ve tabindex taşır
  testthat::expect_true(grepl('role="button"', html, fixed = TRUE))
  testthat::expect_true(grepl('tabindex="0"', html, fixed = TRUE))

  # Ortam varsayılanı istemciye gömülür
  testthat::expect_true(grepl("__mergenStartupLaneEnvDefault", html, fixed = TRUE))
})

testthat::test_that("şerit seçicisi ağır medya bağımlılığı içermez", {
  env <- new.env(parent = globalenv())
  env$`%||%` <- function(a, b) if (is.null(a)) b else a
  source(
    file.path(.startup_lane_repo_root(), "R", "module_app_loading.R"),
    encoding = "UTF-8",
    local = env
  )

  selector_html <- paste(as.character(env$app_loading_lane_selector_ui()), collapse = "\n")

  # Seçici işaretlemesi video/Three.js/persona medyası REFERANSI içermez;
  # ikonlar satır içi hafif SVG'dir.
  testthat::expect_false(grepl("<video", selector_html, fixed = TRUE))
  testthat::expect_false(grepl("three", tolower(selector_html), fixed = TRUE))
  testthat::expect_false(grepl(".mp4", selector_html, fixed = TRUE))
  testthat::expect_false(grepl("characters/", selector_html, fixed = TRUE))
  testthat::expect_true(grepl("<svg", selector_html, fixed = TRUE))

  # Şerit çözümleyici betik, ilerleme denetleyicisinden ÖNCE gömülür.
  module_txt <- .read_repo_text_startup_lane("R/module_app_loading.R")
  lane_pos <- regexpr('js/app_loading_lane.js', module_txt, fixed = TRUE)
  main_pos <- regexpr('app_loading_asset("js/app_loading.js")', module_txt, fixed = TRUE)
  testthat::expect_true(lane_pos > 0 && main_pos > 0 && lane_pos < main_pos)
})

testthat::test_that("app_loading_lane.js şerit çözümleme sözleşmesini uygular", {
  txt <- .read_repo_text_startup_lane("www/js/app_loading_lane.js")
  testthat::expect_true(nzchar(txt))

  # Kalıcılık: mergen_settings.startup_lane anahtarı
  testthat::expect_true(.startup_lane_has(txt, "mergen_settings"))
  testthat::expect_true(.startup_lane_has(txt, "settings.startup_lane"))

  # Öncelik: kayıtlı tercih > ortam varsayılanı > seçici
  testthat::expect_true(.startup_lane_has(txt, "readStoredLane"))
  testthat::expect_true(.startup_lane_has(txt, "__mergenStartupLaneEnvDefault"))
  testthat::expect_true(.startup_lane_has(txt, "showSelector"))

  # Seçim kalıcıdır ve Shiny'e bildirilir
  testthat::expect_true(.startup_lane_has(txt, "persist: true"))
  testthat::expect_true(.startup_lane_has(txt, "startup_lane_resolved"))

  # Hızlı şerit sınıfı erken uygulanır; kaldırılan giriş atlama sınıfı
  # ve tercihi geri gelmemeli.
  testthat::expect_true(.startup_lane_has(txt, 'html.classList.toggle("mergen-fast-lane", lane === "fast_lane")'))
  testthat::expect_false(.startup_lane_has(txt, "mergen-skip-intro"))
  testthat::expect_false(.startup_lane_has(txt, "skip_intro"))

  # Dış API yüzeyi
  testthat::expect_true(.startup_lane_has(txt, "window.MergenStartupLane"))
  testthat::expect_true(.startup_lane_has(txt, "whenResolved"))
  testthat::expect_true(.startup_lane_has(txt, "isSelectorOpen"))

  # Ayarlardan canlı şerit uygulama köprüsü
  testthat::expect_true(.startup_lane_has(txt, "applyStartupLane"))

  # Çözüm kaynağı protokolü: dağıtım varsayılanı kullanıcı tercihi olarak
  # sunucuya "stored/selector" gibi bildirilmez (Codex P2: env varsayılanının
  # kalıcılaşması). Seçici seçimi "selector", kayıtlı tercih "stored",
  # ortam varsayılanı "env_default" kaynağıyla gönderilir.
  testthat::expect_true(.startup_lane_has(txt, 'source: "selector"'))
  testthat::expect_true(.startup_lane_has(txt, 'source: "stored"'))
  testthat::expect_true(.startup_lane_has(txt, 'source: "env_default"'))

  # Seçici/çözümleyici video-Three.js ön yüklemesi başlatmaz
  testthat::expect_false(.startup_lane_has(txt, "createElement(\"video\")"))
  testthat::expect_false(.startup_lane_has(txt, "THREE."))
})

# ------------------------------------------------------------------------------
# 2) Hızlı şerit boot sözleşmesi
# ------------------------------------------------------------------------------

testthat::test_that("app_loading.js hızlı ve zengin şerit ilerleme sözleşmelerini ayırır", {
  txt <- .read_repo_text_startup_lane("www/js/app_loading.js")

  # Hızlı şerit kapanış anahtarları R yardımcının kümesiyle aynı olmalı
  # (mergen_fast_lane_required_boot_keys ile hizalı üç anahtar).
  testthat::expect_true(.startup_lane_has(txt, "FAST_LANE_REQUIRED"))
  testthat::expect_true(.startup_lane_has(
    txt, '["connect", "auth_ready", "welcome_client_ready"]'
  ))

  # Hızlı şerit yüzde planı ve kapanış kontrolü
  testthat::expect_true(.startup_lane_has(txt, "FAST_LANE_PCT"))
  testthat::expect_true(.startup_lane_has(txt, "maybeFinishFastLane"))
  testthat::expect_true(.startup_lane_has(txt, "isFastLane"))

  # Hızlı şeritte plan dışı kontrol noktaları yüzde/etiket ilerletemez;
  # sohbet kabuğu aşamaları gölgelenemez (Codex P2).
  testthat::expect_true(.startup_lane_has(
    txt, 'if (isFastLane() && typeof FAST_LANE_PCT[key] !== "number")'
  ))

  # Uzun aşamalarda etkin-aşama metni; kaldırılan medya bandı geri gelmemeli.
  testthat::expect_true(.startup_lane_has(txt, "sürüyor"))
  testthat::expect_false(.startup_lane_has(txt, "reportMediaProgress"))
  testthat::expect_false(.startup_lane_has(txt, "character_media_ready"))

  # Seçici açıkken yalnızca boot-ready kapanışı ertelenir; ready=true
  # seçimi atlayıp kabuğu açamaz, ancak SSO/disconnect/watchdog emniyet
  # yolları gerektiğinde katmanı kapatabilir.
  testthat::expect_true(.startup_lane_has(txt, "laneSelectorOpen"))
  testthat::expect_true(.startup_lane_has(txt, "laneNeedsSelection"))
  testthat::expect_true(.startup_lane_has(txt, "pendingFinishUntilLaneResolved"))
  testthat::expect_true(.startup_lane_has(txt, "finish({ deferForLane: true })"))
  testthat::expect_true(.startup_lane_has(
    txt, "if (opts.deferForLane === true && !finished && (laneSelectorOpen() || laneNeedsSelection()))"
  ))
})

testthat::test_that("başlangıç şeridi sunucu gözlemcisi çözümü işler ve mod ekranı kararını bildirir", {
  lane_txt <- .read_repo_text_startup_lane("R/module_startup_lane.R")

  # Şerit gözlemcisi ve oturum durumu
  testthat::expect_true(.startup_lane_has(lane_txt, "input$startup_lane_resolved"))
  testthat::expect_true(.startup_lane_has(lane_txt, "session$userData$startup_lane"))
  testthat::expect_true(.startup_lane_has(lane_txt, "mergen_normalize_startup_lane"))

  # Kaldırılan persona medyası kontrol noktası geri gelmemeli.
  testthat::expect_false(.startup_lane_has(lane_txt, "character_media_ready"))

  # Yalnızca gerçek kullanıcı tercihleri (stored/selector) ayar durumuna
  # yazılır; env_default kalıcılaştırılmaz (Codex P2). Sunucu köprüsü de
  # kaynağı (getSource) taşımalıdır; aksi halde kaynaksız yeniden gönderim
  # env varsayılanını kullanıcı tercihi gibi gösterirdi.
  testthat::expect_true(.startup_lane_has(lane_txt, 'c("stored", "selector")'))
  testthat::expect_true(.startup_lane_has(lane_txt, "user_choice"))
  testthat::expect_true(.startup_lane_has(lane_txt, "getSource"))
  lane_js <- .read_repo_text_startup_lane("www/js/app_loading_lane.js")
  testthat::expect_true(.startup_lane_has(lane_js, "getSource"))
  testthat::expect_true(.startup_lane_has(lane_js, "resolvedSource"))
  testthat::expect_true(.startup_lane_has(lane_js, 'resolvedSource = opts.source || "stored"'))

  # Şerit çözülmeden mod ekranı kararı gönderilmez; hızlı şerit ekranı atlar
  testthat::expect_true(.startup_lane_has(lane_txt, "window.MergenStartupLane"))
  testthat::expect_true(.startup_lane_has(lane_txt, "lane !== 'fast_lane' && !!ekran && ekran.gerekliMi()"))

  # Başlangıç ekranı modülü şerit gözlemcilerini delege eder ve hızlı
  # şeritte açılış müziğini başlatmaz (katı varsayılan).
  screen_txt <- .read_repo_text_startup_lane("R/module_startup_screen.R")
  testthat::expect_true(.startup_lane_has(screen_txt, "startupLaneObserversInit(input, session, settings_data"))
  testthat::expect_true(.startup_lane_has(screen_txt, "fast_lane_active"))
  testthat::expect_true(.startup_lane_has(screen_txt, "if (!fast_lane_active)"))

  # Kaldırılan giriş animasyonu ayarı geri gelmemeli.
  testthat::expect_false(.startup_lane_has(screen_txt, "show_intro_animation"))
})

testthat::test_that("kayıtlı sohbet açılış yüklemesi şerit çözümüne kilitlidir", {
  startup_txt <- .read_repo_text_startup_lane("R/server_observers_startup.R")

  # Yarış düzeltmesi: karar şerit payload'ından verilir; erken auth/init
  # tetiklemesi şerit çözülmeden DB yüklemesi başlatamaz.
  testthat::expect_true(.startup_lane_has(startup_txt, "shiny::isolate(input$startup_lane_resolved)"))
  testthat::expect_true(.startup_lane_has(startup_txt, "lane_wait_registered"))
  # Eski yarışlı okuma geri gelmemeli: session$userData$startup_lane şerit
  # kararının kaynağı olamaz (istemci round-trip'i auth'tan geç kalabilir).
  testthat::expect_false(.startup_lane_has(
    startup_txt, "mergen_startup_lane_is_fast(session$userData$startup_lane)"
  ))

  # Hızlı şeritte ön izleme worker sarmalayıcısı ile kritik yol dışındadır;
  # tam liste açılışta değil tembel tetikleyici ile yüklenir.
  testthat::expect_true(.startup_lane_has(startup_txt, '"startup_saved_chats_preview"'))
  testthat::expect_true(.startup_lane_has(startup_txt, "saved_chats_full_pending"))

  # Tembel tam yükleme kimliği çalıştırma anında tekrar çözer.
  testthat::expect_true(.startup_lane_has(startup_txt, "run_user_id <- resolve_current_user_id()"))

  # Şerit API'si olmayan istemcide sunucu köprüsü kapıyı kilitlemez:
  # legacy rich_lane bildirimi her durumda gönderilir.
  lane_txt <- .read_repo_text_startup_lane("R/module_startup_lane.R")
  testthat::expect_true(.startup_lane_has(lane_txt, "legacy_no_api"))
})

testthat::test_that("karşılama hazır-olma kontrolü yalnız çizilmiş DOM'u bekler", {
  txt <- .read_repo_text_startup_lane("R/server_welcome_handlers.R")
  testthat::expect_true(.startup_lane_has(txt, "mergen-fast-lane"))
  # Arka plan videosu kaldırıldı: iki şerit de selamlama + son söyleşiler bekler.
  testthat::expect_true(.startup_lane_has(txt, "if ((greetingReady && recentReady) || attempts >= 120)"))
  testthat::expect_false(.startup_lane_has(txt, "bgPlaying"))
  testthat::expect_true(.startup_lane_has(txt, "welcome_client_ready"))

  # Şerit seçici açıkken 12 sn backstop welcome_client_ready'yi erken
  # gönderemez: sayaç seçici kapanana dek bekletilir (Codex P2).
  testthat::expect_true(.startup_lane_has(txt, "needsSelection"))
  guard_pos <- regexpr("needsSelection", txt, fixed = TRUE)
  attempts_pos <- regexpr("attempts += 1;", txt, fixed = TRUE)
  testthat::expect_true(guard_pos > 0 && attempts_pos > 0 && guard_pos < attempts_pos)
})

testthat::test_that("karşılama iki şeritte de statiktir", {
  # Karşılamada ağır medya yoktur; şeride özel karşılama kuralı gerekmez.
  css <- .read_repo_text_startup_lane("www/css/welcome_modern.css")
  testthat::expect_false(.startup_lane_has(css, "mergen-fast-lane"))
  testthat::expect_false(.startup_lane_has(css, "video"))

  # Kaldırılan derin uzay sahnesinin açılış kuralları geri gelmemeli.
  loading_css <- .read_repo_text_startup_lane("www/css/app_loading.css")
  testthat::expect_false(.startup_lane_has(loading_css, "deep-space"))
})

# ------------------------------------------------------------------------------
# 3) Zengin şerit deneyim modu ekranı
# ------------------------------------------------------------------------------

testthat::test_that("zengin şerit deneyim modu ekranı üç modu, personayı ve görünümü sunar", {
  ui_txt <- .read_repo_text_startup_lane("R/module_startup_screen_ui.R")

  testthat::expect_true(.startup_lane_has(ui_txt, "Nasıl çalışmak istersiniz?"))
  testthat::expect_true(.startup_lane_has(ui_txt, '"Odak"'))
  testthat::expect_true(.startup_lane_has(ui_txt, '"Dinamik"'))
  testthat::expect_true(.startup_lane_has(ui_txt, '"Bütünleşik"'))
  testthat::expect_true(.startup_lane_has(ui_txt, '`aria-label` = "Asistan"'))
  # Görünüm seçimi iki temayı sunar; seçim uygulama temasını değiştirir.
  testthat::expect_true(.startup_lane_has(ui_txt, '"Görünüm"'))
  testthat::expect_true(.startup_lane_has(ui_txt, 'tema_dugmesi("dark", "Koyu")'))
  testthat::expect_true(.startup_lane_has(ui_txt, 'tema_dugmesi("light", "Açık")'))
  js_txt <- .read_repo_text_startup_lane("www/js/startup_mode_screen.js")
  testthat::expect_true(.startup_lane_has(js_txt, "window.MergenTheme.set(tema, { persist: true })"))

  # Kaldırılan derin uzay, sürüm modalı ve "Bir daha gösterme" geri gelmemeli.
  for (eski in c("explore-btn", "KEŞFET", "skip-intro-checkbox", "Bir daha gösterme",
                 "surum-modal-overlay", "cinematic-character-step", "intro-music-data")) {
    testthat::expect_false(.startup_lane_has(ui_txt, eski), info = eski)
  }
})

testthat::test_that("tema yöneticisinde başlangıç için koyu-tema kilidi kalmaz", {
  # Mod ekranı lacivert sahneyi kendi taşır; önizleme uygulama temasını izler.
  txt <- .read_repo_text_startup_lane("www/js/theme_manager.js")
  for (eski in c("holdCinematicDark", "releaseCinematicDark", "deep-space-active", "pendingTheme")) {
    testthat::expect_false(.startup_lane_has(txt, eski), info = eski)
  }

  # Bilinçli güncelleme: Destek > Yenilikler sürüm seçicisi ortak bölümlü
  # seçici belirteçlerini kullanır; bu belirteçler açık temada kendiliğinden
  # değiştiği için ayrı açık tema kuralı gerekmez.
  surum_txt <- .read_repo_text_startup_lane("www/css/surum_bilgilendirme.css")
  testthat::expect_true(.startup_lane_has(surum_txt, "var(--mb-seg-track)"))
  testthat::expect_true(.startup_lane_has(surum_txt, "var(--mb-seg-on)"))
  surum_ui <- .read_repo_text_startup_lane("R/module_destek_surum.R")
  testthat::expect_true(.startup_lane_has(surum_ui, '"destek-surum-tabs mb-segmented"'))
  testthat::expect_false(.startup_lane_has(surum_txt, "surum-modal"))
  testthat::expect_false(.startup_lane_has(surum_txt, "deep-space-version-badge"))
})

# ------------------------------------------------------------------------------
# 4) Ayarlar entegrasyonu
# ------------------------------------------------------------------------------

testthat::test_that("Yapılandırma Başlangıç Deneyimi kartını ve gözlemcisini içerir", {
  # Kompozitör kartı çağırır; kartın kendisi gelişmiş kart dosyasındadır.
  ui_txt <- .read_repo_text_startup_lane("R/module_settings_yapilandirma_ui.R")
  testthat::expect_true(.startup_lane_has(ui_txt, ".syap_startup_lane_card(ns)"))

  adv_txt <- .read_repo_text_startup_lane("R/module_settings_yapilandirma_advanced_ui.R")
  testthat::expect_true(.startup_lane_has(adv_txt, ".syap_startup_lane_card"))
  # Ayarlar > Genel bölümündeki "Açılış" grubu.
  testthat::expect_true(.startup_lane_has(adv_txt, '"Açılış"'))
  testthat::expect_true(.startup_lane_has(adv_txt, "startup_experience_lane"))
  testthat::expect_true(.startup_lane_has(adv_txt, '"fast_lane"'))
  testthat::expect_true(.startup_lane_has(adv_txt, '"rich_lane"'))

  srv_txt <- .read_repo_text_startup_lane("R/module_settings_yapilandirma.R")
  testthat::expect_true(.startup_lane_has(srv_txt, "input$startup_experience_lane"))
  # BEKLEYEN-DURUM SÖZLEŞMESİ: radyo seçimi yalnızca temp_startup_lane'i
  # günceller; kalıcılaştırma/uygulama "Ayarları Kaydet" akışına aittir.
  # Anında saveSettings/applyStartupLane gönderimi geri GELMEMELİDİR.
  testthat::expect_true(.startup_lane_has(srv_txt, "temp_startup_lane"))
  testthat::expect_false(.startup_lane_has(srv_txt, 'saveSettings", list(startup_lane = lane)'))
  testthat::expect_false(.startup_lane_has(srv_txt, '"applyStartupLane"'))

  # Kaydetme uygulaması: yardımcı module_startup_lane.R içindedir ve koordinatör
  # save_all_settings akışından bekleyen değerle çağrılır.
  lane_srv_txt <- .read_repo_text_startup_lane("R/module_startup_lane.R")
  testthat::expect_true(.startup_lane_has(lane_srv_txt, "mergen_apply_saved_startup_lane"))
  testthat::expect_true(.startup_lane_has(lane_srv_txt, '"applyStartupLane"'))

  coord_txt <- .read_repo_text_startup_lane("R/module_settings.R")
  testthat::expect_true(.startup_lane_has(
    coord_txt,
    "mergen_apply_saved_startup_lane(session, settings, yapilandirma$temp_startup_lane())"
  ))
})

testthat::test_that("ayarlar koordinatörü şerit varsayılanını, yüklemeyi ve sıfırlamayı yönetir", {
  txt <- .read_repo_text_startup_lane("R/module_settings.R")
  # Varsayılan ask_once (ilk açılışta seçici)
  testthat::expect_true(.startup_lane_has(txt, 'startup_lane            = "ask_once"'))
  # localStorage'tan geri yükleme yalnızca kesin şeritleri kabul eder
  testthat::expect_true(.startup_lane_has(txt, 'loaded$startup_lane'))
  testthat::expect_true(.startup_lane_has(txt, 'c("fast_lane", "rich_lane")'))
  # Sıfırlama: kalıcı tercih ask_once kalır; radyo görünür varsayılana
  # (Zengin Deneyim) çekilir; seçimsiz radyo grubu belirsiz durum üretiyordu.
  testthat::expect_true(.startup_lane_has(txt, 'settings$startup_lane             <- "ask_once"'))
  testthat::expect_true(.startup_lane_has(txt, '"startup_experience_lane"), selected = "rich_lane"'))
  testthat::expect_true(.startup_lane_has(txt, 'applyStartupLane", list(lane = "rich_lane")'))
})

testthat::test_that("Kişiselleştirme hızlı şeritte Deneyim Modu kartlarını gizler, zengin şeritte gösterir", {
  kisisel_txt <- .read_repo_text_startup_lane("R/module_settings_kisisel.R")
  testthat::expect_true(.startup_lane_has(kisisel_txt, "fast-lane-mode-note"))
  testthat::expect_true(.startup_lane_has(kisisel_txt, "Hızlı Başlangıç etkin"))
  # Kartların kendisi silinmez (Zengin Deneyim'de görünür)
  testthat::expect_true(.startup_lane_has(kisisel_txt, "settings-mode-container"))

  css_txt <- .read_repo_text_startup_lane("www/css/settings_page.css")
  testthat::expect_true(.startup_lane_has(css_txt, "html.mergen-fast-lane .settings-mode-container"))
  testthat::expect_true(.startup_lane_has(css_txt, "html.mergen-fast-lane .fast-lane-mode-note"))
})

# ------------------------------------------------------------------------------
# 5) Manifest / varlık sahipliği
# ------------------------------------------------------------------------------

testthat::test_that("şerit yardımcıları manifest ve varlık sahipliğinde kayıtlıdır", {
  manifest_txt <- .read_repo_text_startup_lane("R/config_source_manifest.R")
  testthat::expect_true(.startup_lane_has(manifest_txt, '"R/helpers_startup_lane.R"'))
  testthat::expect_true(.startup_lane_has(manifest_txt, '"R/module_startup_lane.R"'))
  # Yardımcı, appLoadingUI'den önce yüklenmelidir
  helper_pos <- regexpr('"R/helpers_startup_lane.R"', manifest_txt, fixed = TRUE)
  loading_pos <- regexpr('"R/module_app_loading.R"', manifest_txt, fixed = TRUE)
  testthat::expect_true(helper_pos > 0 && loading_pos > 0 && helper_pos < loading_pos)

  zones_txt <- .read_repo_text_startup_lane("R/config_ui_asset_zones.R")
  testthat::expect_true(.startup_lane_has(zones_txt, '"js/app_loading_lane.js"'))

  report_txt <- .read_repo_text_startup_lane("tests/scripts/frontend_maintainability_report.R")
  testthat::expect_true(.startup_lane_has(report_txt, '"www/js/app_loading_lane.js"'))
})

testthat::test_that("açılış katmanı kısmi hazır-olmayı dürüst etiketler ve geri çekilen hazır-olmada kapanmaz (gerçek JavaScript)", {
  node <- Sys.which("node")
  testthat::skip_if(!nzchar(node), "Node kullanılamıyor")
  script <- file.path(resolve_repo_root_for_tests(), "tests", "scripts", "app_loading_readiness_regressions.js")
  # Devralınan NODE_OPTIONS süreci askıda bırakmasın; sonlu süre aşımı testi düşürür.
  out <- withr::with_envvar(c(NODE_OPTIONS = NA), suppressWarnings(
    system2(node, shQuote(script), stdout = TRUE, stderr = TRUE, timeout = 120)))
  durum <- attr(out, "status")
  if (is.null(durum)) durum <- 0L
  testthat::expect_identical(as.integer(durum), 0L, info = paste(out, collapse = "\n"))
  testthat::expect_true(any(grepl("app_loading_readiness_regressions: OK", out, fixed = TRUE)))
})
