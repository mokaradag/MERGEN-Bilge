# ==============================================================================
# Dosya Yolu: tests/testthat/test-startup-screen-module-behavior.R
# Açıklama: R/module_startup_screen.R deneyim modu ekranı modülünün
#           davranışsal testleri. UI yapısı/Türkçe metinler, apply_experience_mode
#           mod->ayar eşlemesi, ekran kararı (startup_mode_screen) ve mod seçimi
#           (selected_experience_mode) gözlemcileri doğrulanır. Tarayıcı veya
#           müzik gerektirmez.
# ==============================================================================

testthat::local_edition(3)

if (requireNamespace("shiny", quietly = TRUE)) {
  suppressMessages(library(shiny))
}

.startup_env <- new.env(parent = globalenv())
# UI tanımı (createStartupScreenUI + saf .startup_*) ayrı dosyada; sunucu
# gözlemcileri ve apply_experience_mode module_startup_screen.R içindedir.
# Başlangıç şeridi köprüsü (startupLaneObserversInit) ve saf şerit
# çözümleyicileri gerçek sahip dosyalarından yüklenir; startupScreenObserversInit
# şerit köprüsünü çağırdığı için izole çalıştırmada da bulunmalıdır.
source(
  file.path(resolve_repo_root_for_tests(), "R", "helpers_startup_lane.R"),
  encoding = "UTF-8",
  local = .startup_env
)
source(
  file.path(resolve_repo_root_for_tests(), "R", "module_startup_lane.R"),
  encoding = "UTF-8",
  local = .startup_env
)
source(
  file.path(resolve_repo_root_for_tests(), "R", "module_startup_screen_ui.R"),
  encoding = "UTF-8",
  local = .startup_env
)
source(
  file.path(resolve_repo_root_for_tests(), "R", "module_startup_screen.R"),
  encoding = "UTF-8",
  local = .startup_env
)

# -----------------------------------------------------------------------------
# createStartupScreenUI
# -----------------------------------------------------------------------------

test_that("createStartupScreenUI deneyim modu ekranını ve Türkçe öğeleri üretir", {
  skip_if_not_installed("shiny")

  html <- paste(as.character(.startup_env$createStartupScreenUI()), collapse = "\n")

  expect_true(grepl('id="mb-mod-ekrani"', html, fixed = TRUE))
  expect_true(grepl('role="dialog"', html, fixed = TRUE))
  expect_true(grepl('aria-labelledby="mb-mod-baslik"', html, fixed = TRUE))
  expect_true(grepl("Nasıl çalışmak istersiniz?", html, fixed = TRUE))
  expect_true(grepl(">Başla<", html, fixed = TRUE))
  expect_true(grepl("dilediğinizde değiştirebilirsiniz", html, fixed = TRUE))
  # Görünüm seçimi iki tema düğmesi sunar; Bütünleşik persona grubu etiketlidir.
  expect_true(grepl('data-tema="dark"', html, fixed = TRUE))
  expect_true(grepl('data-tema="light"', html, fixed = TRUE))
  expect_true(grepl('aria-label="Asistan"', html, fixed = TRUE))
  # Ekran varsayılan gizlidir; görünürlüğü istemci betiği yönetir.
  expect_true(grepl("hidden", html, fixed = TRUE))
  # Kaldırılan derin uzay/video öğeleri geri gelmemeli.
  expect_false(grepl("deep-space", html, fixed = TRUE))
  expect_false(grepl("Bir daha gösterme", html, fixed = TRUE))
  expect_false(grepl("<video", html, fixed = TRUE))
})

test_that("createStartupScreenUI üç mod seçeneğini radyo grubu olarak üretir", {
  skip_if_not_installed("shiny")

  html <- paste(as.character(.startup_env$createStartupScreenUI()), collapse = "\n")

  expect_true(grepl('role="radiogroup"', html, fixed = TRUE))
  for (mod in c("odak", "denge", "kesif")) {
    expect_true(grepl(sprintf('data-mode="%s"', mod), html, fixed = TRUE), info = mod)
    expect_true(grepl(sprintf('aria-describedby="mb-mod-ozet-%s"', mod), html, fixed = TRUE), info = mod)
  }
  expect_true(grepl("Odak", html, fixed = TRUE))
  expect_true(grepl("Dinamik", html, fixed = TRUE))
  expect_true(grepl("Bütünleşik", html, fixed = TRUE))
})

test_that("mod özellik haritası tek kaynaktaki ayarlarla tutarlıdır", {
  skip_if_not_installed("shiny")

  html <- paste(as.character(.startup_env$createStartupScreenUI()), collapse = "\n")
  harita_ham <- regmatches(html, regexpr("data-ozellikler=\"[^\"]*\"", html))
  harita_ham <- gsub("&quot;", "\"", sub("^data-ozellikler=\"(.*)\"$", "\\1", harita_ham), fixed = TRUE)
  harita <- jsonlite::fromJSON(harita_ham)

  expect_length(harita$odak, 0L)
  expect_setequal(harita$denge, c("takip", "muzik"))
  expect_setequal(harita$kesif, c("takip", "muzik", "ses", "uzman"))

  ayarlar <- .startup_env$mb_deneyim_modu_ayarlari()
  expect_true(isTRUE(ayarlar$denge$enable_background_music))
  expect_false(isTRUE(ayarlar$denge$enable_tts_audio))
})

test_that("mod özeti ekran okuyucu için doğal Türkçe cümle üretir", {
  expect_identical(.startup_env$.startup_mod_ozet("odak"), "Tüm ek özellikler kapalı.")
  expect_identical(.startup_env$.startup_mod_ozet("kesif"), "Tüm özellikler açık.")
  expect_identical(
    .startup_env$.startup_mod_ozet("denge"),
    "Takip soruları ve arka plan müziği açık; sesli yanıtlar ve proaktif uzman kapalı."
  )
})

test_that("persona satırı yapılandırılmış personalardan üretilir", {
  skip_if_not_installed("shiny")

  html <- paste(as.character(.startup_env$createStartupScreenUI()), collapse = "\n")
  for (ch in get_characters_data()$styles) {
    expect_true(grepl(sprintf('data-character="%s"', ch$id), html, fixed = TRUE), info = ch$id)
  }
})

# -----------------------------------------------------------------------------
# apply_experience_mode (saf karar tablosu)
# -----------------------------------------------------------------------------

# apply_experience_mode için sahte session + ayar ortamı kurar.
.kurulum <- function() {
  kayit <- new.env()
  kayit$msgs <- list()
  kayit$inputs <- list()

  sahte_session <- list(
    sendCustomMessage = function(type, message) kayit$msgs[[type]] <- message,
    sendInputMessage = function(inputId, message) kayit$inputs[[inputId]] <- message,
    userData = new.env()
  )

  settings_data <- new.env()
  settings_data$selected_character <- "emre"

  list(kayit = kayit, session = sahte_session, settings = settings_data)
}

test_that("apply_experience_mode 'kesif' modunda tüm özellikleri açar ve müziği senkronlar", {
  k <- .kurulum()
  testthat::local_mocked_bindings(runjs = function(code, ...) invisible(NULL), .package = "shinyjs")
  # updateCheckboxInput gerçek ShinySession ister; sahte session ile no-op'a çevir.
  testthat::local_mocked_bindings(updateCheckboxInput = function(...) invisible(NULL), .package = "shiny")

  .startup_env$apply_experience_mode(k$session, k$settings, "kesif", sync_music = TRUE)

  expect_equal(k$settings$experience_mode, "kesif")
  expect_true(isTRUE(k$settings$enable_tts_audio))
  expect_true(isTRUE(k$settings$enable_followups))
  expect_true(isTRUE(k$settings$enable_background_music))
  expect_true(isTRUE(k$settings$enable_ai_expert))
  # Müzik durumu açık olarak istemciye bildirilmeli.
  expect_true("toggleMusic" %in% names(k$kayit$msgs))
  expect_true(isTRUE(k$kayit$msgs$toggleMusic$enabled))
})

test_that("apply_experience_mode 'odak' modunda tüm özellikleri kapatır", {
  k <- .kurulum()
  testthat::local_mocked_bindings(runjs = function(code, ...) invisible(NULL), .package = "shinyjs")
  testthat::local_mocked_bindings(updateCheckboxInput = function(...) invisible(NULL), .package = "shiny")

  .startup_env$apply_experience_mode(k$session, k$settings, "odak", sync_music = TRUE)

  expect_equal(k$settings$experience_mode, "odak")
  expect_false(isTRUE(k$settings$enable_tts_audio))
  expect_false(isTRUE(k$settings$enable_followups))
  expect_false(isTRUE(k$settings$enable_background_music))
  expect_false(isTRUE(k$settings$enable_ai_expert))
  expect_false(isTRUE(k$kayit$msgs$toggleMusic$enabled))
})

test_that("apply_experience_mode 'denge' modunda takip soruları ve müzik açık, TTS/uzman kapalı", {
  k <- .kurulum()
  testthat::local_mocked_bindings(runjs = function(code, ...) invisible(NULL), .package = "shinyjs")
  testthat::local_mocked_bindings(updateCheckboxInput = function(...) invisible(NULL), .package = "shiny")

  .startup_env$apply_experience_mode(k$session, k$settings, "denge", sync_music = FALSE)

  expect_equal(k$settings$experience_mode, "denge")
  expect_false(isTRUE(k$settings$enable_tts_audio))
  expect_true(isTRUE(k$settings$enable_followups))
  expect_true(isTRUE(k$settings$enable_background_music))
  expect_false(isTRUE(k$settings$enable_ai_expert))
  # sync_music = FALSE -> toggleMusic mesajı gönderilmemeli.
  expect_false("toggleMusic" %in% names(k$kayit$msgs))
})

test_that("apply_experience_mode geçersiz mod için hiçbir ayarı değiştirmez", {
  k <- .kurulum()
  testthat::local_mocked_bindings(runjs = function(code, ...) invisible(NULL), .package = "shinyjs")
  testthat::local_mocked_bindings(updateCheckboxInput = function(...) invisible(NULL), .package = "shiny")

  .startup_env$apply_experience_mode(k$session, k$settings, "gecersiz_mod", sync_music = TRUE)

  expect_null(k$settings$experience_mode)
  expect_null(k$settings$enable_tts_audio)
  expect_false("toggleMusic" %in% names(k$kayit$msgs))
})

test_that("mod uygulaması tamamlanmadan ayrı bir tercih kaydı oluşturulmaz", {
  k <- .kurulum()
  testthat::local_mocked_bindings(updateCheckboxInput = function(...) invisible(NULL), .package = "shiny")
  .startup_env$apply_experience_mode(k$session, k$settings, "kesif", sync_music = FALSE)
  expect_null(k$kayit$msgs$saveSettings)
})

# -----------------------------------------------------------------------------
# startupScreenObserversInit (ekran kararı ve mod seçimi)
# -----------------------------------------------------------------------------

# Sunucu modülünü sahte mesaj kaydıyla testServer içinde kurar.
.gozlemci_kur <- function(kayit) {
  function(input, output, session) {
    session$sendCustomMessage <- function(type, message) kayit$msgs[[type]] <- message
    sd <- shiny::reactiveValues(selected_character = "emre", enable_background_music = TRUE)
    session$userData$sd <- sd
    .startup_env$startupScreenObserversInit(input, session, sd)
  }
}

test_that("ekran gösterilecekse açılış tamamlanmış sayılmaz", {
  skip_if_not_installed("shiny")
  kayit <- new.env(); kayit$msgs <- list()
  testthat::local_mocked_bindings(
    runjs = function(code, ...) invisible(NULL),
    delay = function(ms, expr) expr,
    .package = "shinyjs"
  )

  shiny::testServer(.gozlemci_kur(kayit), {
    session$setInputs(startup_mode_screen = list(goster = TRUE))
    session$flushReact()

    expect_false(isTRUE(session$userData$startup_screen_dismissed))
    expect_false("toggleMusic" %in% names(kayit$msgs))
  })
})

test_that("ekran gösterilmiyorsa kayıtlı ayarlarla devam edilir", {
  skip_if_not_installed("shiny")
  kayit <- new.env(); kayit$msgs <- list()
  testthat::local_mocked_bindings(
    runjs = function(code, ...) invisible(NULL),
    delay = function(ms, expr) expr,
    .package = "shinyjs"
  )

  shiny::testServer(.gozlemci_kur(kayit), {
    session$setInputs(startup_mode_screen = list(goster = FALSE))
    session$flushReact()

    expect_true(isTRUE(session$userData$startup_screen_dismissed))
    expect_true("updateCharacterButtons" %in% names(kayit$msgs))
    expect_true(isTRUE(kayit$msgs$toggleMusic$enabled))
  })
})

test_that("Hızlı Başlangıç şeridinde açılış müziği başlatılmaz", {
  skip_if_not_installed("shiny")
  kayit <- new.env(); kayit$msgs <- list()
  testthat::local_mocked_bindings(
    runjs = function(code, ...) invisible(NULL),
    delay = function(ms, expr) expr,
    .package = "shinyjs"
  )

  shiny::testServer(.gozlemci_kur(kayit), {
    session$setInputs(startup_lane_resolved = list(lane = "fast_lane", source = "stored"))
    session$setInputs(startup_mode_screen = list(goster = FALSE))
    session$flushReact()

    expect_true(isTRUE(session$userData$startup_screen_dismissed))
    expect_false("toggleMusic" %in% names(kayit$msgs))
  })
})

test_that("Bütünleşik seçimi ekrandan gelen personayı normalleştirip uygular", {
  skip_if_not_installed("shiny")
  kayit <- new.env(); kayit$msgs <- list()
  testthat::local_mocked_bindings(
    runjs = function(code, ...) invisible(NULL),
    delay = function(ms, expr) expr,
    .package = "shinyjs"
  )
  testthat::local_mocked_bindings(updateCheckboxInput = function(...) invisible(NULL), .package = "shiny")

  shiny::testServer(.gozlemci_kur(kayit), {
    # Gerçek oturumda ilk flush, kullanıcı seçiminden önce gerçekleşir.
    session$flushReact()
    session$setInputs(selected_experience_mode = list(mode = "kesif", character = "selin", source = "welcome"))
    session$flushReact()

    sd <- session$userData$sd
    expect_false(isTRUE(session$userData$startup_screen_dismissed))
    expect_null(kayit$msgs$toggleMusic)
    expect_identical(kayit$msgs$saveSettings, c(
      list(experience_mode_chosen = TRUE, experience_mode = "kesif", selected_character = "selin"),
      .startup_env$mb_deneyim_modu_ayarlari()$kesif
    ))
    session$setInputs(startup_mode_screen = list(goster = FALSE))
    expect_true(isTRUE(session$userData$startup_screen_dismissed))
    expect_true(kayit$msgs$toggleMusic$enabled)
    expect_identical(shiny::isolate(sd$experience_mode), "kesif")
    expect_identical(shiny::isolate(sd$selected_character), "selin")
    expect_identical(kayit$msgs$updateSettingsMode$mode, "kesif")
    expect_identical(kayit$msgs$updateCharacterButtons$character, "selin")
  })
})

test_that("Bütünleşik dışı modda ekrandan gelen persona yok sayılır", {
  skip_if_not_installed("shiny")
  kayit <- new.env(); kayit$msgs <- list()
  testthat::local_mocked_bindings(
    runjs = function(code, ...) invisible(NULL),
    delay = function(ms, expr) expr,
    .package = "shinyjs"
  )
  testthat::local_mocked_bindings(updateCheckboxInput = function(...) invisible(NULL), .package = "shiny")

  shiny::testServer(.gozlemci_kur(kayit), {
    # Gerçek oturumda ilk flush, kullanıcı seçiminden önce gerçekleşir.
    session$flushReact()
    session$setInputs(selected_experience_mode = list(mode = "denge", character = "selin", source = "welcome"))
    session$flushReact()

    sd <- session$userData$sd
    expect_identical(shiny::isolate(sd$experience_mode), "denge")
    expect_identical(shiny::isolate(sd$selected_character), "emre")
  })
})

test_that("geçersiz mod seçimi hiçbir ayarı değiştirmez", {
  skip_if_not_installed("shiny")
  kayit <- new.env(); kayit$msgs <- list()
  testthat::local_mocked_bindings(
    runjs = function(code, ...) invisible(NULL),
    delay = function(ms, expr) expr,
    .package = "shinyjs"
  )

  shiny::testServer(.gozlemci_kur(kayit), {
    # Gerçek oturumda ilk flush, kullanıcı seçiminden önce gerçekleşir.
    session$flushReact()
    session$setInputs(selected_experience_mode = list(mode = "uzay", source = "welcome"))
    session$flushReact()

    expect_false(isTRUE(session$userData$startup_screen_dismissed))
    expect_null(shiny::isolate(session$userData$sd$experience_mode))
    expect_false("updateSettingsMode" %in% names(kayit$msgs))
  })
})
