# ==============================================================================
# Dosya Yolu: R/module_settings_yapilandirma_advanced_ui.R
# Açıklama: Yapılandırma alt sekmesinin ses, yapay zekâ uzmanı, araç ve açılış
#            ayar grupları. R/module_settings_yapilandirma_ui.R ana kompozitörü
#            bu saf grup yapıcılarını çağırır; server/runtime mantığı içermez.
#            Satır ve anahtar yapı taşları (mb_ayar_*) ana UI dosyasındadır.
# ==============================================================================

.syap_audio_card <- function(ns) {
  mb_ayar_grup(
    NULL,
    mb_ayar_satir(
      "Yanıtları seslendir",
      "Yapay zekâ yanıtlarını otomatik olarak seslendirir.",
      mb_ayar_anahtar(ns("enable_tts_audio"), "Yanıtları seslendir")
    ),
    mb_ayar_satir(
      "Arka plan müziği",
      "Uygulama genelinde arka plan müziği çalar.",
      mb_ayar_anahtar(ns("enable_background_music"), "Arka plan müziği")
    ),
    mb_ayar_satir(
      "Müzik ses düzeyi",
      "Değişiklik anında uygulanır.",
      div(
        class = "mb-kaydirici",
        sliderInput(
          inputId = ns("music_volume"),
          label = tags$span(class = "sr-only", "Müzik ses düzeyi"),
          min = 0,
          max = 1,
          value = 0.3,
          step = 0.05,
          ticks = FALSE,
          width = "100%"
        )
      )
    )
  )
}

.syap_ai_expert_card <- function(ns) {
  secim <- function(input_id, erisim_adi, choices, selected) {
    selectInput(
      inputId = input_id,
      label = tags$span(class = "sr-only", erisim_adi),
      choices = choices,
      selected = selected,
      width = "100%",
      selectize = FALSE
    )
  }

  mb_ayar_grup(
    "Yapay zekâ uzmanı",
    aciklama = "Yalnızca Bütünleşik deneyim modunda geçerlidir.",
    id = ns("ai_expert_settings_card"),
    mb_ayar_satir(
      "Proaktif konuşma",
      "Boşta kaldığınızda uzmanın kendiliğinden konuşmasına izin verir.",
      mb_ayar_anahtar(ns("enable_ai_expert"), "AI Uzman Konuşması")
    ),
    mb_ayar_satir(
      "Konuşma uzunluğu",
      "Her konuşmanın kaç cümle süreceği.",
      secim(ns("ai_expert_talk_length"), "Konuşma uzunluğu", c(
        "Kısa (1-2 cümle)" = "kisa",
        "Orta (3-5 cümle)" = "orta",
        "Uzun (5-8 cümle)" = "uzun"
      ), "orta")
    ),
    mb_ayar_satir(
      "Konuşma sıklığı",
      "Boşta ne kadar sürede bir konuşma başlatacağı.",
      secim(ns("ai_expert_talk_frequency"), "Konuşma sıklığı", c(
        "Az (60 sn)" = "az",
        "Orta (35 sn)" = "orta",
        "Sık (20 sn)" = "sik"
      ), "orta")
    ),
    mb_ayar_satir(
      "Konuşma tarzı",
      "Uzmanın tonu.",
      secim(ns("ai_expert_talk_style"), "Konuşma tarzı", c(
        "Profesyonel" = "profesyonel",
        "Samimi" = "samimi",
        "Motivasyonel" = "motivasyonel",
        "Bilimsel" = "bilimsel"
      ), "profesyonel")
    )
  )
}

.syap_image_card <- function(ns) {
  mb_ayar_grup(
    "Görsel oluşturma",
    aciklama = "Görsel Uzmanı etkinken geçerlidir.",
    id = ns("image_settings_card"),
    mb_ayar_satir(
      "Görsel boyutu",
      "Üretilecek görselin en-boy oranı.",
      selectInput(
        inputId = ns("image_size"),
        label = tags$span(class = "sr-only", "Görsel boyutu"),
        choices = c(
          "Kare (1024x1024)" = "1024x1024",
          "Yatay (1792x1024)" = "1792x1024",
          "Dikey (1024x1792)" = "1024x1792"
        ),
        selected = "1024x1024",
        width = "100%",
        selectize = FALSE
      )
    ),
    mb_ayar_satir(
      "HD kalite",
      "Daha ayrıntılı görsel; üretimi daha uzun sürer.",
      tags$label(
        class = "mb-anahtar-yalin",
        tags$input(type = "checkbox", id = ns("image_quality_hd")),
        tags$span(class = "sr-only", "HD kalite")
      )
    )
  )
}

.syap_summarization_card <- function(ns) {
  mb_ayar_grup(
    "Dosya özetleme",
    aciklama = "Dosya Özetleme etkinken geçerlidir.",
    id = ns("summarization_settings_card"),
    mb_ayar_satir(
      "Ayrıntı düzeyi",
      "Özetin ne kadar ayrıntılı olacağı.",
      selectInput(
        inputId = ns("summary_detail_level"),
        label = tags$span(class = "sr-only", "Özet ayrıntı düzeyi"),
        choices = c(
          "Kısa Özet" = "brief",
          "Standart" = "standard",
          "Detaylı" = "detailed"
        ),
        selected = "standard",
        width = "100%",
        selectize = FALSE
      )
    ),
    mb_ayar_satir(
      "Odak",
      "Özetin ağırlık vereceği konu.",
      selectInput(
        inputId = ns("summary_focus_mode"),
        label = tags$span(class = "sr-only", "Özet odağı"),
        choices = c(
          "Genel" = "general",
          "Sayısal Veri" = "numerical",
          "Karar & Öneri" = "decisions",
          "Karşılaştırma" = "comparison"
        ),
        selected = "general",
        width = "100%",
        selectize = FALSE
      )
    )
  )
}

.syap_analysis_card <- function(ns) {
  mb_ayar_grup(
    "Proje ve kaynak analizi",
    aciklama = "Proje ve Kaynak Analizi etkinken geçerlidir.",
    id = ns("analysis_settings_card"),
    mb_ayar_satir(
      "Derin düşünme",
      "Birden çok sorgu seçip toplu analiz eder.",
      tags$label(
        class = "mb-anahtar-yalin",
        tags$input(type = "checkbox", id = ns("analysis_deep_thinking")),
        tags$span(class = "sr-only", "Çoklu sorgu analizi")
      )
    ),
    mb_ayar_satir(
      "Ayrıntı düzeyi",
      "Yanıtın ne kadar ayrıntılı olacağı.",
      selectInput(
        inputId = ns("analysis_detail_level"),
        label = tags$span(class = "sr-only", "Analiz ayrıntı düzeyi"),
        choices = c(
          "Özet" = "ozet",
          "Standart" = "standart",
          "Detaylı" = "detayli"
        ),
        selected = "standart",
        width = "100%",
        selectize = FALSE
      )
    )
  )
}

#' Açılış grubu (Hızlı Başlangıç / Zengin Deneyim + giriş animasyonu)
#' @description Başlangıç şeridi seçimi. Hızlı Başlangıç sinematik girişi,
#'   açılış müziğini ve zengin medya ön yüklemesini atlar; Zengin Deneyim
#'   sinematik açılışı korur. Tercih localStorage'a
#'   (mergen_settings.startup_lane) kaydedilir ve bir sonraki açılışta
#'   uygulanır. Saf UI; sunucu gözlemcisi R/module_settings_yapilandirma.R
#'   içindedir.
.syap_startup_lane_card <- function(ns) {
  mb_ayar_grup(
    "Açılış",
    aciklama = "Tercih bu tarayıcıda saklanır ve bir sonraki açılışta uygulanır.",
    id = ns("startup_lane_card"),
    div(
      class = "mb-ayar-satir mb-ayar-secenekler startup-lane-choices",
      radioButtons(
        inputId = ns("startup_experience_lane"),
        label = tags$span(class = "sr-only", "Başlangıç deneyimi"),
        choiceNames = list(
          tagList(
            tags$span(class = "mb-secenek-ad", "Hızlı Başlangıç"),
            tags$span(
              class = "mb-secenek-aciklama",
              "Doğrudan Ana Söyleşi açılır; zengin medya gerektiğinde yüklenir."
            )
          ),
          tagList(
            tags$span(class = "mb-secenek-ad", "Zengin Deneyim"),
            tags$span(
              class = "mb-secenek-aciklama",
              "Sinematik açılış, Keşfet akışı ve deneyim modları."
            )
          )
        ),
        choiceValues = list("fast_lane", "rich_lane"),
        selected = character(0)
      )
    ),
    mb_ayar_satir(
      "Giriş animasyonu",
      "Zengin Deneyim açılışında derin uzay girişini gösterir.",
      mb_ayar_anahtar(ns("show_intro_animation"), "Giriş animasyonunu göster", TRUE)
    )
  )
}
