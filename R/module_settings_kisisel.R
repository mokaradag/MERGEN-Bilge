# R/module_settings_kisisel.R
# Dosya Yolu: R/module_settings_kisisel.R
# Açıklama: Ayarlar sayfasının "Persona" bölümü (Kişiselleştirme alt sekmesi).
#            Persona seçimi kompakt avatar satırı ve kısa açıklamadır; deneyim
#            modu üç seçenekli sade listedir. Sayfa iskeleti ve bölüm listesi
#            R/module_settings_yapilandirma_ui.R içindeki mb_ayar_* yapı
#            taşlarından gelir.

# Deneyim modu seçenekleri (mode_selection.js aynı kimlikleri kullanır).
MB_DENEYIM_MODLARI <- list(
  list(mod = "odak", ad = "Odak", aciklama = "Hızlı ve doğrudan yanıtlar; ek özellikler kapalı."),
  list(mod = "denge", ad = "Dinamik", aciklama = "Takip soruları ve arka plan müziği açık."),
  list(mod = "kesif", ad = "Bütünleşik", aciklama = "Sesli yanıtlar dahil tüm özellikler açık.")
)

#' Kişiselleştirme Alt Sekmesi UI
#'
#' @param id Modül ad alanı kimliği
#' @return Kişiselleştirme sekmesi için UI tanımı
settingsKisiselUI <- function(id) {
  ns <- NS(id)

  mod_secenekleri <- lapply(MB_DENEYIM_MODLARI, function(m) {
    secili <- identical(m$mod, "odak")
    tags$button(
      type = "button",
      class = paste("mode-card", if (secili) "selected"),
      role = "radio",
      `aria-checked` = if (secili) "true" else "false",
      tabindex = if (secili) "0" else "-1",
      `data-mode` = m$mod,
      tags$span(class = "mode-card-title", m$ad),
      tags$span(class = "mode-card-desc", m$aciklama)
    )
  })

  mb_ayar_sayfa(
    ns,
    etkin = "persona",
    mb_ayar_bolum(
      "persona", "Persona",
      "Yanıtların tonunu ve yaklaşımını belirleyen karakteri seçin.",
      mb_ayar_grup(
        NULL,
        div(
          class = "mb-persona-satiri character-selector-buttons",
          id = ns("character_buttons"),
          role = "group",
          `aria-label` = "Persona seçimi"
        ),
        uiOutput(ns("persona_bilgi"))
      ),
      # Hızlı Başlangıç şeridinde mod seçenekleri gizlenir, yerine not
      # gösterilir (html.mergen-fast-lane kuralı, www/css/settings_page.css).
      mb_ayar_grup(
        "Deneyim modu",
        aciklama = "Mod değişikliği ilgili ayarları kaydettiğinizde günceller.",
        div(
          class = "fast-lane-mode-note",
          paste(
            "Hızlı Başlangıç etkin: deneyim modları Zengin Deneyim'de kullanılabilir.",
            "Açılış tercihini Genel bölümünden değiştirebilirsiniz."
          )
        ),
        div(
          class = "settings-mode-container",
          role = "radiogroup",
          `aria-label` = "Deneyim modu",
          mod_secenekleri
        )
      )
    )
  )
}

#' Kişiselleştirme Alt Sekmesi Sunucu
#'
#' @param id Modül ad alanı kimliği
#' @param settings Merkezi ayarlar reaktif değerleri (paylaşımlı)
#' @param parent_session Üst oturum nesnesi
#' @return Koordinatörün kullanacağı reaktif değerleri içeren liste
settingsKisiselServer <- function(id, settings, parent_session = NULL) {
  moduleServer(id, function(input, output, session) {
    ns <- session$ns

    # Kaydet/Sıfırla tetikleyicileri (koordinatör tarafından dinlenir)
    save_trigger <- reactiveVal(0)
    reset_trigger <- reactiveVal(0)

    observeEvent(input$save_settings, {
      save_trigger(isolate(save_trigger()) + 1)
    }, ignoreInit = TRUE)

    observeEvent(input$reset_settings, {
      reset_trigger(isolate(reset_trigger()) + 1)
    }, ignoreInit = TRUE)

    # Geçici seçimler (kaydedilene kadar uygulanmaz)
    temp_selected_character <- reactiveVal(CHARACTER_DEFAULT_ID)
    temp_experience_mode <- reactiveVal("odak")
    # Kullanıcı mod kartına tıkladı mı (aynı mod tekrar seçildiğinde uygulama için)
    mode_was_clicked <- reactiveVal(FALSE)

    # Karakter verileri
    characters_data <- reactive(get_characters_data())

    # Karakter UI başlatma (bir kez çalışır)
    observeEvent(TRUE, {
      chars <- characters_data()
      if (is.null(chars)) return()

      # Persona düğmeleri: avatar (yüklenemezse baş harfler) + ad
      buttons_html <- lapply(chars$styles, function(char) {
        secili <- identical(char$id, settings$selected_character)
        avatar <- get_character_asset_paths(char$id)$avatar
        tags$button(
          type = "button",
          class = paste0("character-btn mb-persona", if (secili) " active" else ""),
          id = paste0("char_", char$id),
          `data-character` = char$id,
          `aria-pressed` = if (secili) "true" else "false",
          onclick = sprintf("Shiny.setInputValue('%s', '%s', {priority: 'event'})",
                           session$ns("character_clicked"), char$id),
          tags$span(
            class = "mb-persona-avatar",
            `aria-hidden` = "true",
            toupper(substr(char$label, 1, 1)),
            if (nzchar(avatar)) tags$img(src = avatar, alt = "", onerror = "this.remove();")
          ),
          tags$span(class = "mb-persona-ad", char$label)
        )
      })

      removeUI(selector = paste0("#", session$ns("character_buttons"), " > *"), immediate = TRUE)
      insertUI(
        selector = paste0("#", session$ns("character_buttons")),
        where = "beforeEnd",
        ui = tagList(buttons_html),
        immediate = TRUE
      )

      # Varsayılan karakteri göster (DOM'a eklendikten sonra)
      # insertUI asenkron olduğu için kısa gecikme ile buton stillerini güncelle
      # onFlushed reaktif bağlam değildir, isolate() ile sarmalanmalıdır.
      secili_karakter <- isolate(settings$selected_character)
      shiny::onFlushed(function() {
        update_character_display(secili_karakter)
      }, once = TRUE, session = session)
    }, once = TRUE, ignoreInit = FALSE)

    # Ekranda gösterilen persona (tıklama önizlemesi veya dış senkronizasyon)
    gosterilen_persona <- reactiveVal(normalize_character_id(CHARACTER_DEFAULT_ID))

    # Persona görünümünü güncelleme fonksiyonu
    # Not: Hem reaktif bağlamdan (observeEvent) hem de reaktif olmayan
    # bağlamdan (onFlushed) çağrılabilir; reactiveVal ataması her ikisinde de
    # güvenlidir.
    update_character_display <- function(char_id) {
      # Eski kimlikler de güvenle çözülsün diye normalleştir
      char_id <- normalize_character_id(char_id)
      char <- get_character_record(char_id)
      if (is.null(char)) return()

      gosterilen_persona(char_id)
      session$sendCustomMessage("updateCharacterButtons", list(character = char_id))
    }

    # Seçili personanın kısa tanıtımı (metin escape edilir)
    output$persona_bilgi <- renderUI({
      char <- get_character_record(gosterilen_persona())
      div(
        class = "mb-persona-bilgi",
        tags$strong(paste(char$full_name %||% char$label, "·", char$selection_card_tr)),
        tags$p(char$lore_tr)
      )
    })

    # Karakter tıklama (geçici, kaydedilmez)
    observeEvent(input$character_clicked, {
      req(input$character_clicked)
      char_id <- input$character_clicked

      cat(sprintf("[SETTINGS-KISISEL] Karakter tıklandı: %s\n", char_id))

      temp_selected_character(char_id)

      # Yalnızca geçici önizleme; gerçek uygulama "Ayarları Kaydet" ile yapılır.
      update_character_display(char_id)
    })

    # Deneyim modu değişikliği - sadece geçici olarak kaydet, "Ayarları Kaydet" ile uygulanır
    observeEvent(input$experience_mode_changed, {
      req(input$experience_mode_changed)
      mode <- input$experience_mode_changed$mode
      if (is.null(mode) || !mode %in% c("odak", "denge", "kesif")) return()

      cat(sprintf("[SETTINGS-KISISEL] Mod geçici olarak seçildi: %s (kaydet ile uygulanacak)\n", mode))
      temp_experience_mode(mode)
      mode_was_clicked(TRUE)
    }, ignoreInit = TRUE)

	# Giriş ekranından mod değiştiğinde temp_experience_mode'u senkronize et
	observeEvent(settings$experience_mode, {
	  current <- temp_experience_mode()
	  if (!identical(settings$experience_mode, current)) {
		temp_experience_mode(settings$experience_mode)
		# Mod kartlarını JS tarafında da güncelle
		session$sendCustomMessage("updateSettingsMode", list(mode = settings$experience_mode))
	  }
	}, ignoreInit = TRUE)

	# Giriş ekranı veya dış akışlardan gelen karakter değişimini senkronize et
	observeEvent(settings$selected_character, {
	  # Dış akışlardan gelen kimliği yeni persona kimliğine normalleştir
	  char_id <- normalize_character_id(settings$selected_character)

	  current <- temp_selected_character()

	  if (!identical(char_id, current)) {
		cat(sprintf("[SETTINGS-KISISEL] Dış karakter senkronizasyonu: %s\n", char_id))
		temp_selected_character(char_id)
	  }

	  update_character_display(char_id)
	}, ignoreInit = TRUE)

    # Koordinatöre döndürülecek değerler
    return(list(
      save_trigger = save_trigger,
      reset_trigger = reset_trigger,
      temp_selected_character = temp_selected_character,
      temp_experience_mode = temp_experience_mode,
      mode_was_clicked = mode_was_clicked,
      update_character_display = update_character_display
    ))
  })
}