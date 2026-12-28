# ==============================================================================
# Dosya Yolu: R/module_settings_yapilandirma_ui.R
# Açıklama: "Yapılandırma" alt sekmesinin UI tanımı ve temel ayar grupları.
#            Sayfa iskeleti ve satır yapı taşları (mb_ayar_*)
#            R/module_settings_bolum_ui.R içindedir; sunucu mantığı
#            R/module_settings_yapilandirma.R içinde kalır. Her .syap_*(ns)
#            yapıcısı bir ayar grubunu üretir; sunucuya bağlanan ns kimlikleri
#            birebir korunur
#            (bkz. tests/testthat/test-settings-yapilandirma-ui-id-surface-behavior.R).
# ==============================================================================

#' Yapılandırma Alt Sekmesi UI Uygulaması
#'
#' @param id Modül ad alanı kimliği
#' @return Yapılandırma sekmesi için UI tanımı
settingsYapilandirmaUIImpl <- function(id) {
  ns <- NS(id)

  mb_ayar_sayfa(
    ns,
    etkin = "genel",
    mb_ayar_bolum(
      "genel", "Genel", "Model, yanıt önerileri ve açılış davranışı.",
      .syap_model_card(ns),
      .syap_startup_lane_card(ns),
      .syap_ai_expert_card(ns)
    ),
    mb_ayar_bolum(
      "araclar", "Araçlar",
      "Yapay zekânın kullanabileceği uzman araçlar ve araçlara özel tercihler.",
      .syap_tools_card(ns),
      .syap_image_card(ns),
      .syap_summarization_card(ns),
      .syap_analysis_card(ns),
      gizli = TRUE
    ),
    mb_ayar_bolum(
      "bilge_yolac", "Bilge Yolaç", "Bilge Yolaç CLI bağlantısı ve zaman aşımı.",
      .syap_claude_code_card(ns),
      gizli = TRUE
    ),
    mb_ayar_bolum(
      "arayuz", "Arayüz", "Söyleşi görünümü ve klavye kısayolları.",
      .syap_interface_shortcuts_row(ns),
      gizli = TRUE
    ),
    mb_ayar_bolum(
      "ses", "Ses", "Sesli yanıtlar ve arka plan müziği.",
      .syap_audio_card(ns),
      gizli = TRUE
    ),
    mb_ayar_bolum(
      "api", "API anahtarı", "Kişisel anahtarınız ve kullanım sınırı.",
      .syap_api_key_card(ns),
      gizli = TRUE
    )
  )
}

.syap_model_card <- function(ns) {
  model_meta <- list()
  for (mid in api_config$local_models) {
    caps <- api_config$local_model_capabilities[[mid]]
    model_meta[[mid]] <- list(
      description  = api_config$local_model_descriptions[[mid]] %||% "",
      context_size = api_config$local_model_context_sizes[[mid]] %||% "",
      thinking     = isTRUE(caps$thinking)
    )
  }

  mb_ayar_grup(
    "Model",
    mb_ayar_satir(
      "Varsayılan model",
      div(
        class = "model-info-panel",
        id = ns("model_info_panel"),
        `data-model-meta` = as.character(jsonlite::toJSON(model_meta, auto_unbox = TRUE)),
        tags$span(class = "model-info-description", id = ns("model_info_desc")),
        tags$span(
          class = "model-info-badges",
          tags$span(class = "model-badge context-badge", tags$span(class = "context-value", "-")),
          tags$span(class = "model-badge thinking-badge thinking-inactive", "Düşünme")
        )
      ),
      div(
        class = "setting-item",
        mb_model_secim_ui(ns("model_selection"), api_config$local_models, api_config)
      )
    ),
    mb_ayar_satir(
      "Takip soruları",
      "Yanıtların sonunda takip sorusu önerileri gösterir.",
      mb_ayar_anahtar(ns("enable_followups"), "Takip sorusu önerilerini göster")
    )
  )
}

.syap_api_key_card <- function(ns) {
  mb_ayar_grup(
    "Anahtar",
    mb_ayar_satir(
      "Kişisel API anahtarı",
      "LLM erişimi için kendi anahtarınızı ekleyin veya değiştirin.",
      actionButton(
        ns("update_api_key_btn"),
        label = "Anahtarı güncelle",
        class = "btn-modern btn-secondary"
      )
    ),
    mb_ayar_satir(
      "Kullanım sınırı",
      "Daha yüksek istek sınırı için hizmet masasından talep açın.",
      tags$a(
        href = getOption(
          "mergen.rate_limit_url",
          Sys.getenv("SERVICE_DESK_RATE_LIMIT_URL", "https://service-desk.example.com/rate-limit")
        ),
        target = "_blank",
        rel = "noopener noreferrer",
        class = "btn-modern btn-secondary",
        "Artış talep et",
        icon("arrow-up-right-from-square", class = "mb-dis-baglanti"),
        tags$span(class = "sr-only", "(yeni sekmede açılır)")
      )
    ),
    mb_ayar_satir(
      "Açılışta anahtar seçimi",
      "Kişisel anahtarınız yoksa açılışta seçim ekranını gösterir.",
      mb_ayar_anahtar(ns("show_api_key_onboarding"), "API anahtarı seçim ekranını göster", TRUE)
    )
  )
}

.syap_tools_card <- function(ns) {
  mb_ayar_grup(
    "Uzman araçları",
    aciklama = "Aynı anda bir araç etkin olabilir; etkin araca yeniden tıklamak onu kapatır.",
    div(
      class = "mb-gizli-girdiler",
      checkboxInput(ns("enable_rdata_tools"), "rData", value = FALSE),
      checkboxInput(ns("enable_mcp_tools"), "MCP Excel", value = FALSE),
      checkboxInput(ns("enable_summarization_tools"), "Özetleme", value = FALSE),
      checkboxInput(ns("enable_coding_tools"), "Kodlama", value = FALSE),
      checkboxInput(ns("enable_process_tools"), "Süreç", value = FALSE),
      checkboxInput(ns("enable_app_expert_tools"), "Uygulama", value = FALSE),
      checkboxInput(ns("enable_image_tools"), "Görsel", value = FALSE)
    ),
    div(
      class = "tool-selector-buttons",
      id = ns("tool_buttons"),
      role = "group",
      `aria-label` = "Uzman araçları"
    )
  )
}

.syap_claude_code_card <- function(ns) {
  mb_ayar_grup(
    "Bağlantı",
    mb_ayar_satir(
      "Zaman aşımı (sn)",
      "Komut başına en uzun bekleme: 30–14.400 saniye (en fazla 4 saat).",
      div(
        class = "mb-sayi-girdisi",
        numericInput(
          inputId = ns("claude_code_timeout"),
          label = tags$span(class = "sr-only", "Bilge Yolaç zaman aşımı (saniye)"),
          value = claude_code_config$timeout_seconds,
          min = 30,
          max = 14400,
          step = 300
        )
      )
    ),
    mb_ayar_satir(
      "Bağlantı testi",
      tagList(
        "CLI'nın API anahtarıyla yanıt verip vermediğini sınar.",
        uiOutput(ns("cc_test_result_ui"), inline = TRUE)
      ),
      actionButton(
        ns("cc_test_connection"),
        label = "Bağlantıyı sına",
        class = "btn-modern btn-secondary"
      )
    ),
    mb_ayar_satir(
      "CLI durumu",
      uiOutput(ns("cc_cli_status_info"), inline = TRUE),
      NULL
    )
  )
}

.syap_interface_shortcuts_row <- function(ns) {
  kisayol <- function(tus, aciklama) {
    div(class = "mb-ayar-satir shortcut-item", tags$span(aciklama), tags$kbd(tus))
  }

  tagList(
    mb_ayar_grup(
      "Görünüm",
      mb_ayar_satir(
        "Persona görseli",
        "Yanıtların başında personanın fotoğrafını gösterir; kapalıyken MERGEN Bilge işareti durur.",
        mb_ayar_anahtar(ns("enable_persona_avatar"), "Persona görseli", TRUE)
      ),
      mb_ayar_satir(
        "Zaman damgaları",
        "Her mesajın altında gönderim saatini gösterir.",
        mb_ayar_anahtar(ns("enable_timestamps"), "Zaman damgaları", TRUE)
      ),
      mb_ayar_satir(
        "Yazma göstergesi",
        "Yanıt hazırlanırken yazma göstergesini gösterir.",
        mb_ayar_anahtar(ns("enable_typing_indicator"), "Yazma göstergesi", TRUE)
      ),
      mb_ayar_satir(
        "Düşünme görünümü",
        "Durumun ve düşünce akışının nasıl gösterileceğini belirler.",
        selectInput(
          inputId = ns("thinking_view"),
          label = tags$span(class = "sr-only", "Düşünme görünümü"),
          choices = list("Sade satır" = "satir", "İnce kart" = "kart", "Canlı tek satır" = "tek_satir"),
          selected = "satir",
          width = "100%",
          selectize = FALSE
        )
      ),
      mb_ayar_satir(
        "Animasyonlar",
        "Arayüz geçiş ve giriş animasyonlarını etkinleştirir.",
        mb_ayar_anahtar(ns("enable_animations"), "Animasyonlar", TRUE)
      ),
      mb_ayar_satir(
        "Geniş ekran",
        "Söyleşi alanını geniş düzende kullanır.",
        mb_ayar_anahtar(ns("enable_widescreen"), "Geniş ekran", TRUE)
      ),
      mb_ayar_satir(
        "Akış modu",
        "Yanıtları tamamlanmayı beklemeden akış hâlinde gösterir.",
        mb_ayar_anahtar(ns("enable_streaming"), "Akış modu", TRUE)
      ),
      mb_ayar_satir(
        "Yazı tipi boyutu",
        "Mesaj metninin boyutu; kaydettiğinizde uygulanır.",
        selectInput(
          inputId = ns("font_size"),
          label = tags$span(class = "sr-only", "Yazı tipi boyutu"),
          choices = list(
            "Küçük (14px)" = "small",
            "Orta (16px)" = "medium",
            "Büyük (18px)" = "large",
            "Çok Büyük (20px)" = "xlarge"
          ),
          selected = "medium",
          width = "100%",
          selectize = FALSE
        )
      )
    ),
    mb_ayar_grup(
      "Kısayollar",
      kisayol("Enter", "Mesaj gönder"),
      kisayol("Shift + Enter", "Yeni satır"),
      kisayol("Ctrl + Alt + U", "Dosya yükle"),
      kisayol("Ctrl + Alt + N", "Yeni söyleşi"),
      kisayol("Page Up / Down", "Sayfa kaydır")
    )
  )
}
