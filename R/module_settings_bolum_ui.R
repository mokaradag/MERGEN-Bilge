# ==============================================================================
# Dosya Yolu: R/module_settings_bolum_ui.R
# Açıklama: Ayarlar sayfalarının ortak "bölüm listesi" iskeleti: başlık şeridi,
#            sol bölüm listesi, bölüm/grup/satır yapı taşları, açma/kapama
#            anahtarı ve durum iletisi. Kişiselleştirme ve Yapılandırma aynı
#            listeyi paylaşır; bir bölüm diğer sekmedeyse
#            www/js/settings_bolumler.js o sekmeye geçip bölümü açar.
#            Saf UI; sunucu/runtime mantığı içermez.
# ==============================================================================

# Bölüm listesi: anahtar, görünen ad ve bölümün yaşadığı sekme.
MB_AYAR_BOLUMLERI <- list(
  list(anahtar = "genel", ad = "Genel", sekme = "settings_yapilandirma"),
  list(anahtar = "persona", ad = "Persona", sekme = "settings_kisisel"),
  list(anahtar = "araclar", ad = "Araçlar", sekme = "settings_yapilandirma"),
  list(anahtar = "bilge_yolac", ad = "Bilge Yolaç", sekme = "settings_yapilandirma"),
  list(anahtar = "arayuz", ad = "Arayüz", sekme = "settings_yapilandirma"),
  list(anahtar = "ses", ad = "Ses", sekme = "settings_yapilandirma"),
  list(anahtar = "api", ad = "API anahtarı", sekme = "settings_yapilandirma")
)

#' Ayarlar sayfası iskeleti: başlık şeridi + sol bölüm listesi + içerik
#' @param ns Modül ad alanı fonksiyonu
#' @param etkin Sayfa açıldığında gösterilen bölümün anahtarı
#' @param ... mb_ayar_bolum() çıktıları
mb_ayar_sayfa <- function(ns, etkin, ...) {
  div(
    class = "settings-container mb-ayar",
    .syap_header_row(ns),
    div(
      class = "mb-ayar-govde",
      mb_ayar_gezinme(etkin),
      div(class = "mb-ayar-icerik", ...)
    )
  )
}

#' Sol bölüm listesi (her iki ayar sekmesinde aynı)
mb_ayar_gezinme <- function(etkin) {
  tags$nav(
    class = "mb-ayar-gezinme",
    `aria-label` = "Ayar bölümleri",
    lapply(MB_AYAR_BOLUMLERI, function(b) {
      tags$button(
        type = "button",
        class = "mb-ayar-gezinme-oge",
        `data-mb-ayar-bolum-git` = b$anahtar,
        `data-mb-ayar-sekme` = b$sekme,
        `aria-current` = if (identical(b$anahtar, etkin)) "true" else NULL,
        b$ad
      )
    })
  )
}

#' Tek ayar bölümü; etkin olmayan bölümler gizli başlar
mb_ayar_bolum <- function(anahtar, baslik, aciklama, ..., gizli = FALSE) {
  tags$section(
    class = "mb-ayar-bolum",
    `data-mb-ayar-bolum` = anahtar,
    hidden = if (isTRUE(gizli)) NA else NULL,
    tags$h3(class = "mb-ayar-bolum-baslik", baslik),
    tags$p(class = "mb-ayar-bolum-aciklama", aciklama),
    ...
  )
}

#' Bölüm içindeki ayar grubu (başlık bölüm adını tekrarlıyorsa NULL verilir)
mb_ayar_grup <- function(baslik, ..., aciklama = NULL, id = NULL) {
  div(
    class = "mb-ayar-grup",
    id = id,
    if (!is.null(baslik)) tags$h4(class = "mb-ayar-grup-baslik", baslik),
    if (!is.null(aciklama)) tags$p(class = "mb-ayar-grup-aciklama", aciklama),
    div(class = "mb-ayar-liste", ...)
  )
}

#' Ayar satırı: solda ad + tek satır açıklama, sağda denetim
mb_ayar_satir <- function(baslik, aciklama, kontrol) {
  div(
    class = "mb-ayar-satir",
    div(
      class = "mb-ayar-satir-metin",
      tags$span(class = "mb-ayar-satir-baslik", baslik),
      if (!is.null(aciklama)) tags$span(class = "mb-ayar-satir-aciklama", aciklama)
    ),
    if (!is.null(kontrol)) div(class = "mb-ayar-satir-kontrol", kontrol)
  )
}

#' Açma/kapama anahtarı: görünür ad satır başlığıdır, denetim adı gizli etikettir
mb_ayar_anahtar <- function(input_id, erisim_adi, value = FALSE) {
  div(
    class = "mb-anahtar",
    checkboxInput(
      inputId = input_id,
      label = tags$span(class = "sr-only", erisim_adi),
      value = value
    )
  )
}

#' Satır açıklamasındaki durum iletisi (renkler tema belirteçlerinden gelir)
#' @param tur "tamam", "uyari", "hata" veya "bekliyor"
#' @param ileti Ana ileti
#' @param ayrinti İsteğe bağlı ikinci satır (metin veya etiket)
mb_ayar_durum <- function(tur, ileti, ayrinti = NULL) {
  # Sınıf adları tam yazılır (CSS hayalet seçici taraması kaynakta arar).
  gorunum <- switch(tur,
    tamam = list("mb-ayar-durum mb-ayar-durum--tamam", icon("circle-check")),
    uyari = list("mb-ayar-durum mb-ayar-durum--uyari", icon("triangle-exclamation")),
    hata = list("mb-ayar-durum mb-ayar-durum--hata", icon("circle-exclamation")),
    list("mb-ayar-durum mb-ayar-durum--bekliyor", icon("spinner", class = "fa-spin"))
  )
  tags$span(
    class = gorunum[[1]],
    role = if (tur %in% c("hata", "uyari")) "alert" else "status",
    tags$span(class = "mb-ayar-durum-ileti", gorunum[[2]], ileti),
    if (!is.null(ayrinti) && length(ayrinti) > 0 && !identical(ayrinti, "")) {
      tags$span(class = "mb-ayar-durum-ayrinti", ayrinti)
    }
  )
}

#' Sayfa başlık şeridi: başlık + Varsayılana Dön / Ayarları Kaydet
.syap_header_row <- function(ns) {
  fluidRow(
    id = ns("settings_header"),
    column(
      width = 12,
      div(
        class = "chat-header settings-header-fixed",
        div(
          class = "chat-header-left",
          h4("Ayarlar", class = "page-title")
        ),
        div(
          class = "chat-header-right",
          # Dar ekranda metin gizlenir (.btn-text); ad title/aria-label ile kalır.
          actionButton(
            ns("reset_settings"),
            label = tagList(icon("undo"), tags$span(class = "btn-text", "Varsayılana Dön")),
            class = "btn-modern btn-secondary",
            title = "Varsayılana Dön",
            `aria-label` = "Varsayılana Dön"
          ),
          actionButton(
            ns("save_settings"),
            label = tagList(icon("save"), tags$span(class = "btn-text", "Ayarları Kaydet")),
            class = "btn-modern btn-primary",
            title = "Ayarları Kaydet",
            `aria-label` = "Ayarları Kaydet"
          )
        )
      )
    )
  )
}
