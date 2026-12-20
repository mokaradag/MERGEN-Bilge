# R/module_startup_screen.R
# Dosya Yolu: R/module_startup_screen.R
# Açıklama: Zengin Deneyim deneyim modu ekranının SUNUCU mantığı. Ekran
# gösterilmediğinde kayıtlı ayarlarla devam eder; gösterildiğinde seçilen
# modu ve personayı uygular. UI tanımı R/module_startup_screen_ui.R,
# istemci akışı www/js/startup_mode_screen.js içindedir.

#' Giriş Ekranı Gözlemcilerini Başlat
#' @description Deneyim modu ekranı ile ilgili server-side observer'ları kurar
#' @param input Shiny input nesnesi
#' @param session Shiny session nesnesi
#' @param settings_data Ayarlar modülünden dönen reaktif ayarlar
startupScreenObserversInit <- function(input, session, settings_data) {

  # Başlangıç şeridi (startup lane) çözümü istemcidedir
  # (www/js/app_loading_lane.js). Şerit köprüsü R/module_startup_lane.R
  # içindedir: şerit çözülünce mod ekranı kararı (startup_mode_screen)
  # bildirilir; Hızlı Başlangıç ekranı hiç göstermez.
  startupLaneObserversInit(input, session, settings_data)

  ensure_welcome_screen_ready <- function() {
    if (isTRUE(session$userData$welcome_screen_attached)) {
      return(invisible(NULL))
    }

    shinyjs::delay(120, {
      session$sendCustomMessage("reloadWelcomeScreen", list(
        timestamp = as.numeric(Sys.time())
      ))
    })

    invisible(NULL)
  }

  # Persona düğmelerini (Ayarlar > Persona) verilen personaya eşitle.
  persona_dugmelerini_esitle <- function(char_id) {
    char <- get_character_record(char_id)
    if (is.null(char)) return(invisible(NULL))
    session$sendCustomMessage("updateCharacterButtons", list(
      character = char_id,
      accent = char$accent,
      accent_active = char$accent_active,
      accent_hover = char$accent_hover
    ))
    invisible(NULL)
  }

  # Mod ekranı kararı: ekran gösterilmiyorsa kayıtlı ayarlarla devam edilir.
  observeEvent(input$startup_mode_screen, {
    karar <- input$startup_mode_screen
    goster <- isTRUE(if (is.list(karar)) karar$goster else karar)
    if (goster) {
      # Ekran açık; seçim selected_experience_mode ile gelir.
      return(invisible(NULL))
    }

    session$userData$startup_screen_dismissed <- TRUE

    lane_now <- tryCatch({
      lp <- shiny::isolate(input$startup_lane_resolved)
      if (is.list(lp)) lp$lane else lp
    }, error = function(e) NULL)
    fast_lane_active <- identical(as.character(lane_now %||% "")[1], "fast_lane")

    char_id <- normalize_character_id(shiny::isolate(settings_data$selected_character))
    persona_dugmelerini_esitle(char_id)

    # Kayıtlı moda göre arka plan müziği. Hızlı Başlangıç şeridinde açılışta
    # müzik HİÇ başlatılmaz; kullanıcı müziği uygulama içinden açabilir.
    if (!fast_lane_active) {
      shinyjs::delay(450, {
        session$sendCustomMessage("toggleMusic", list(
          enabled = isTRUE(shiny::isolate(settings_data$enable_background_music)),
          character = char_id
        ))
      })
    }

    ensure_welcome_screen_ready()
  }, once = TRUE)

  # Mod seçimi (deneyim modu ekranından)
  observeEvent(input$selected_experience_mode, {
    req(is.list(input$selected_experience_mode))
    mode_data <- input$selected_experience_mode

    mode <- as.character(mode_data$mode %||% "")[1]
    if (!mode %in% names(mb_deneyim_modu_ayarlari())) return()

    session$userData$startup_screen_dismissed <- TRUE

    # Müzik aşağıda, ekran kapandıktan sonra tek kez başlatılır.
    apply_experience_mode(session, settings_data, mode, sync_music = FALSE)

    # Ayarlar > Persona mod seçeneklerini güncelle
    session$sendCustomMessage("updateSettingsMode", list(mode = mode))

    # Persona yalnız Bütünleşik modda ekrandan gelir; diğer modlarda
    # mevcut/varsayılan persona korunur. Kimlik her zaman normalleştirilir.
    char_id <- if (identical(mode, "kesif")) mode_data$character else NULL
    if (is.null(char_id) || !nzchar(as.character(char_id)[1])) {
      char_id <- shiny::isolate(settings_data$selected_character)
    }
    char_id <- normalize_character_id(char_id)
    cat(sprintf("[STARTUP] Persona belirlendi: %s (mod: %s)\n", char_id, mode))

    settings_data$selected_character <- char_id
    persona_dugmelerini_esitle(char_id)

    shinyjs::delay(500, {
      session$sendCustomMessage("toggleMusic", list(
        enabled = isTRUE(shiny::isolate(settings_data$enable_background_music)),
        character = char_id
      ))
    })

    shinyjs::runjs(sprintf(
      "try { var s = JSON.parse(localStorage.getItem('mergen_settings') || '{}'); s.selected_character = '%s'; localStorage.setItem('mergen_settings', JSON.stringify(s)); } catch(e) {}",
      char_id
    ))

    ensure_welcome_screen_ready()
  }, ignoreInit = TRUE)

  invisible(NULL)
}

#' Deneyim Modunu Uygula
#' @description Seçilen moda göre ayarları günceller
#' @param session Shiny session nesnesi
#' @param settings_data Ayarlar reaktif değerleri
#' @param mode Seçilen mod (odak, denge, kesif)
#' @param sync_music TRUE ise müzik durumu hemen eşitlenir
apply_experience_mode <- function(session, settings_data, mode, sync_music = TRUE) {
  s <- mb_deneyim_modu_ayarlari()[[mode]]
  if (is.null(s)) return()

  # Mod adını da güncelle (ekrandan seçildiğinde senkronizasyon için)
  settings_data$experience_mode <- mode

  # Reaktif değerleri güncelle
  settings_data$enable_tts_audio <- s$enable_tts_audio
  settings_data$enable_followups <- s$enable_followups
  settings_data$enable_background_music <- s$enable_background_music
  settings_data$enable_ai_expert <- s$enable_ai_expert

  # UI onay kutularını güncelle
  updateCheckboxInput(session, "settings_yapilandirma_module-enable_tts_audio", value = s$enable_tts_audio)
  updateCheckboxInput(session, "settings_yapilandirma_module-enable_followups", value = s$enable_followups)
  updateCheckboxInput(session, "settings_yapilandirma_module-enable_background_music", value = s$enable_background_music)
  updateCheckboxInput(session, "settings_yapilandirma_module-enable_ai_expert", value = s$enable_ai_expert)

  # Müzik durumunu güncelle (karakter bilgisiyle birlikte)
  if (isTRUE(sync_music)) {
    session$sendCustomMessage("toggleMusic", list(
      enabled = isTRUE(settings_data$enable_background_music),
      character = normalize_character_id(settings_data$selected_character)
    ))
  }

  # Mod tercihini localStorage'a kaydet
  shinyjs::runjs(sprintf(
    "try { var s = JSON.parse(localStorage.getItem('mergen_settings') || '{}'); s.experience_mode = '%s'; s.enable_tts_audio = %s; s.enable_followups = %s; s.enable_background_music = %s; s.enable_ai_expert = %s; localStorage.setItem('mergen_settings', JSON.stringify(s)); } catch(e) {}",
    mode,
    tolower(as.character(s$enable_tts_audio)),
    tolower(as.character(s$enable_followups)),
    tolower(as.character(s$enable_background_music)),
    tolower(as.character(s$enable_ai_expert))
  ))
}
