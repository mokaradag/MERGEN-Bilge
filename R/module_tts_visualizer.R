# R/module_tts_visualizer.R
# Dosya Yolu: R/module_tts_visualizer.R
# Açıklama: TTS (Metinden Sese) ve AI Uzman konuşması sırasında sayfa başlığında
#           görünen persona hapı: avatar, ad, beş ince ses çubuğu ve durdurma
#           düğmesi. Çubuklar yalnız konuşurken CSS ile oynar (canvas yok);
#           durum ve kimlik güncellemeleri www/js/tts_visualizer.js içindedir.

#' TTS Görselleştirici UI
#'
#' Persona hapını tanımlar. Avatar görseli yüklenemezse baş harf görünür.
#'
#' @param id Modül ad alanı kimliği
#' @return Görselleştirici için UI tanımı
ttsVisualizerUI <- function(id) {
  ns <- NS(id)

  tags$div(
    class = "tts-outer-wrapper",
    tags$div(
      id = ns("container"),
      class = "tts-visualizer-container shiny-visual-hidden",
      tags$span(
        class = "tts-avatar", `aria-hidden` = "true",
        tags$span(id = ns("char_initial"), class = "tts-avatar-harf", ""),
        tags$img(
          id = ns("char_avatar"),
          class = "tts-avatar-img",
          alt = "",
          # Boş src tarayıcıda mevcut sayfa URL'sine istek atar ve gizli konsol hatası üretir.
          src = "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw=="
        )
      ),
      tags$span(id = ns("char_name"), class = "tts-name-text", ""),
      tags$span(
        class = "tts-cubuklar", `aria-hidden` = "true",
        tags$i(), tags$i(), tags$i(), tags$i(), tags$i()
      ),
      tags$button(
        type = "button",
        class = "tts-dur",
        title = "Seslendirmeyi durdur",
        `aria-label` = "Seslendirmeyi durdur",
        tags$i(class = "fa-solid fa-stop", `aria-hidden` = "true")
      )
    )
  )
}

#' TTS Görselleştirici Sunucu Modülü
#'
#' Seçili personanın adını, baş harfini ve avatarını istemciye bildirir;
#' TTS motorundan gelen sinyallere göre konuşma durumunu iletir.
#'
#' @param id Modül ad alanı kimliği
#' @param settings_data Merkezi ayarlar reaktif değerleri
#' @return trigger ve stop fonksiyonlarını içeren bir liste
ttsVisualizerServer <- function(id, settings_data) {
  moduleServer(id, function(input, output, session) {

    #' Görselleştirici Durumunu Güncelle
    #'
    #' @param state Durum ("idle", "talking", "stop")
    #' @param duration Konuşma süresi (saniye)
    send_state <- function(state = "idle", duration = NULL) {
      # Promise/later geri çağrılarından da çağrılır; bağlamsız okuma güvenli olmalı.
      char_id <- normalize_character_id(isolate(settings_data$selected_character))
      char_info <- get_character_record(char_id)

      ad <- if (!is.null(char_info)) char_info$full_name %||% char_info$display_name else "Emre Onat"
      avatar <- if (!is.null(char_info) && !is.null(char_info$avatar)) char_info$avatar else ""

      # Kimlik ve durum tek mesajla gider; DOM güncellemesi istemcidedir.
      session$sendCustomMessage(
        "updateTTSVisualizer",
        list(
          state = state,
          duration = duration,
          name = ad,
          initial = toupper(substr(ad, 1, 1)),
          avatar = avatar
        )
      )
    }

    trigger_animation <- function(duration = 5) {
      send_state(state = "talking", duration = duration)
    }

    stop_animation <- function() {
      send_state(state = "stop")
    }

    # Görünürlük: TTS veya AI Uzman açıkken hap başlıkta görünür.
    observe({
      tts_on <- isTRUE(settings_data$enable_tts_audio)
      ai_expert_on <- isTRUE(settings_data$enable_ai_expert) &&
                       identical(settings_data$experience_mode, "kesif")
      is_enabled <- tts_on || ai_expert_on
      shinyjs::toggleClass(id = "container", class = "shiny-visual-hidden", condition = !is_enabled)

      if (is_enabled) {
        # Sekme geçişlerinden sonra hap etkin sayfa başlığına yerleşir.
        shinyjs::delay(200, {
          session$sendCustomMessage("mountTTSVisualizer", list())
          send_state(state = "idle")
        })
      } else {
        stop_animation()
      }
    })

    # Persona değiştiğinde ad ve avatar güncellenir.
    observeEvent(settings_data$selected_character, {
      send_state(state = "idle")
    }, ignoreNULL = FALSE)

    list(
      trigger = trigger_animation,
      stop = stop_animation
    )
  })
}
