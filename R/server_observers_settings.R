# R/server_observers_settings.R
# Dosya Yolu: R/server_observers_settings.R
# Açıklama: Ayarlar modülünden gelen değişikliklere tepki veren observer fonksiyonları.
# Bu dosya server.R'den ayrılarak modülerlik sağlanmıştır.

#' Ayar Gözlemcilerini Başlat
#' @description Ayarlar modülündeki değişiklikleri dinleyen observer'ları kurar
#' @param input Shiny input nesnesi
#' @param session Shiny session nesnesi
#' @param values Ana reaktif değerler
#' @param settings_data Ayarlar modülünden dönen reaktif ayarlar
settingsObserversInit <- function(input, session, values, settings_data) {
  

  # Zaman damgası görünürlüğü değiştiğinde
  observeEvent(settings_data$enable_timestamps, {
    session$sendCustomMessage("toggleAllTimestamps", list(enabled = settings_data$enable_timestamps))
  }, ignoreNULL = FALSE)
  
  # Persona görseli kapalıysa yanıt başlıklarında marka işareti görünür
  observeEvent(settings_data$enable_persona_avatar, {
    shinyjs::toggleClass(
      selector = "body",
      class = "persona-gorseli-kapali",
      condition = !isTRUE(settings_data$enable_persona_avatar)
    )
  }, ignoreNULL = FALSE)

  # Düşünme görünümü gövde sınıfıyla uygulanır; "satir" sınıfsız varsayılandır
  observeEvent(settings_data$thinking_view, {
    siniflar <- c(kart = "dusunme-kart", tek_satir = "dusunme-tek-satir")
    for (gorunum in names(siniflar)) {
      shinyjs::toggleClass(
        selector = "body",
        class = siniflar[[gorunum]],
        condition = identical(settings_data$thinking_view, gorunum)
      )
    }
  })

  # Yazı boyutu değiştiğinde
  observeEvent(settings_data$font_size, {
    values$current_font_size <- settings_data$font_size
    session$sendCustomMessage("updateFontSize", list(size = settings_data$font_size))
  })
  
  # Geniş ekran modu değiştiğinde
  observeEvent(settings_data$enable_widescreen, {
    enabled_val <- isTRUE(settings_data$enable_widescreen)
    session$sendCustomMessage("toggleWidescreen", list(enabled = enabled_val))
  }, ignoreNULL = FALSE, ignoreInit = FALSE)
  
  # Animasyonlar değiştiğinde
  observeEvent(settings_data$enable_animations, {
    shinyjs::toggleClass(
      selector = "body", 
      class = "animations-enabled", 
      condition = settings_data$enable_animations
    )
  }, ignoreNULL = FALSE)
    
  invisible(NULL)
}

#' Görsel Ayarları Senkronizasyonu Başlat (Sohbet -> Ayarlar)
#' @description Ana sohbet arayüzündeki görsel ayar değişikliklerini ayarlar modülüne senkronize eder
#' @param input Shiny input nesnesi
#' @param settings_data Ayarlar modülünden dönen reaktif ayarlar
visualSettingsSyncInit <- function(input, settings_data) {
  
  observeEvent(input$chat_image_size, {
    if (!is.null(input$chat_image_size)) {
      settings_data$image_size <- input$chat_image_size
    }
  }, ignoreInit = TRUE)
  
  observeEvent(input$chat_image_quality_hd, {
    settings_data$image_quality_hd <- isTRUE(input$chat_image_quality_hd)
  }, ignoreInit = TRUE)

  # Özetleme ayarları senkronizasyonu (Sohbet -> Ayarlar, anlık)
  observeEvent(input$chat_summary_detail, {
    if (!is.null(input$chat_summary_detail)) {
      settings_data$summary_detail_level <- input$chat_summary_detail
    }
  }, ignoreInit = TRUE)

  observeEvent(input$chat_summary_focus, {
    if (!is.null(input$chat_summary_focus)) {
      settings_data$summary_focus_mode <- input$chat_summary_focus
    }
  }, ignoreInit = TRUE)

  # Analiz ayarları senkronizasyonu (Sohbet -> Ayarlar, anlık)
  observeEvent(input$chat_deep_thinking, {
    settings_data$analysis_deep_thinking <- isTRUE(input$chat_deep_thinking)
  }, ignoreInit = TRUE)

  observeEvent(input$chat_analysis_detail, {
    if (!is.null(input$chat_analysis_detail)) {
      settings_data$analysis_detail_level <- input$chat_analysis_detail
    }
  }, ignoreInit = TRUE)

  # Excel Analizi Derin Düşünme (Sohbet -> Ayarlar)
  observeEvent(input$chat_excel_deep_thinking, {
    settings_data$excel_deep_thinking <- isTRUE(input$chat_excel_deep_thinking)
  }, ignoreInit = TRUE)

  observeEvent(input$chat_excel_deep_level, {
    v <- input$chat_excel_deep_level
    if (!is.null(v) && v %in% c("low", "high")) settings_data$excel_deep_level <- v
  }, ignoreInit = TRUE)

  # Kod Uzmanı Derin Düşünme (Sohbet -> Ayarlar)
  observeEvent(input$chat_coding_deep_thinking, {
    settings_data$coding_deep_thinking <- isTRUE(input$chat_coding_deep_thinking)
  }, ignoreInit = TRUE)

  observeEvent(input$chat_coding_deep_level, {
    v <- input$chat_coding_deep_level
    if (!is.null(v) && v %in% c("low", "high")) settings_data$coding_deep_level <- v
  }, ignoreInit = TRUE)

  invisible(NULL)
}