# ==============================================================================
# Dosya Yolu: R/helpers_model_gorunumu.R
# Açıklama: Model listelerinin ortak görünümü. Modelin türünü (düşünen, kodlama,
#           araç, görsel, hızlı) yapılandırmadaki yeteneklerinden çözer ve
#           söyleşi, ortak oturum ve Ayarlar listelerinde aynı öğeyi çizer.
#           Saf yardımcılar; sunucu mantığı ve reaktif bağımlılık içermez.
# ==============================================================================

MB_MODEL_TURLERI <- list(
  dusunen = list(ad = "Düşünen model", simge = "brain"),
  kod     = list(ad = "Kodlama modeli", simge = "code"),
  arac    = list(ad = "Araç modeli", simge = "wrench"),
  gorsel  = list(ad = "Görsel anlayan model", simge = "eye"),
  hizli   = list(ad = "Hızlı yanıt modeli", simge = "bolt")
)

#' Modelin tür anahtarı
#'
#' Yapılandırmada açıkça yazılmış geçerli tür önceliklidir (kodlama ve araç
#' modelleri yalnızca böyle belirtilir). Yoksa tür, tanımlı yeteneklerden çözülür.
mb_model_turu <- function(model_id, config = api_config) {
  model_id <- as.character(model_id %||% "")[1]
  yazili <- as.character(as.list(config$local_model_types)[[model_id]] %||% "")[1]
  if (yazili %in% names(MB_MODEL_TURLERI)) return(yazili)

  yetenek <- config$local_model_capabilities[[model_id]]
  if (isTRUE(yetenek$thinking)) return("dusunen")
  if (isTRUE(yetenek$vision)) return("gorsel")
  "hizli"
}

#' Bir modelin listede görünen bilgileri: simge, tür adı, özellikler, açıklama
mb_model_gorunumu <- function(model_id, config = api_config) {
  model_id <- as.character(model_id %||% "")[1]
  tur <- MB_MODEL_TURLERI[[mb_model_turu(model_id, config)]]
  yetenek <- config$local_model_capabilities[[model_id]]
  baglam <- as.character(config$local_model_context_sizes[[model_id]] %||% "")[1]

  list(
    simge = tur$simge,
    tur_adi = tur$ad,
    ozellikler = c(
      if (isTRUE(yetenek$thinking)) "Düşünme",
      if (isTRUE(yetenek$vision)) "Görsel anlama",
      if (nzchar(baglam)) paste(baglam, "bağlam")
    ),
    aciklama = as.character(config$local_model_descriptions[[model_id]] %||% "")[1]
  )
}

#' Liste öğesinin içeriği: tür simgesi, ad, özellikler ve açıklama
#'
#' @param ad Modelin görünen adı.
#' @param gorunum mb_model_gorunumu() çıktısı.
#' @param onay Seçili işareti çizilsin mi (Ayarlar listesinde CSS gösterir/gizler).
mb_model_oge_icerigi <- function(ad, gorunum, onay = FALSE) {
  div(
    class = "model-item-content",
    span(
      class = "model-item-icon",
      title = gorunum$tur_adi,
      icon(gorunum$simge),
      span(class = "sr-only", gorunum$tur_adi)
    ),
    span(
      class = "model-item-text",
      span(
        class = "model-item-heading",
        span(class = "model-name", ad),
        if (length(gorunum$ozellikler)) {
          span(class = "model-item-meta", paste(gorunum$ozellikler, collapse = " · "))
        }
      ),
      # Açıklama addan farklıysa gösterilir.
      if (nzchar(gorunum$aciklama) && !identical(gorunum$aciklama, ad)) {
        span(class = "model-desc", gorunum$aciklama)
      }
    ),
    if (isTRUE(onay)) icon("check", class = "selected-icon")
  )
}

#' Ayarlar > Varsayılan model listesi
#'
#' Değerin sahibi yerel <select> öğesidir (Shiny girdisi ve araç kilidi ona
#' bağlıdır); düğme ile liste onun simgeli görünümüdür ve
#' www/js/settings_model_listesi.js tarafından eşitlenir.
mb_model_secim_ui <- function(input_id, modeller, config = api_config) {
  adlar <- names(modeller) %||% modeller
  modeller <- unname(modeller)
  liste_id <- paste0(input_id, "_listesi")

  div(
    class = "mb-model-secim",
    selectInput(
      inputId = input_id,
      label = tags$span(class = "sr-only", "Varsayılan model"),
      choices = stats::setNames(modeller, adlar),
      selected = modeller[1],
      width = "100%",
      selectize = FALSE
    ),
    tags$button(
      type = "button",
      class = "mb-model-secim-dugme",
      `aria-haspopup` = "listbox",
      `aria-expanded` = "false",
      `aria-controls` = liste_id,
      span(class = "mb-model-secim-simge", `aria-hidden` = "true"),
      span(class = "sr-only", "Varsayılan model:"),
      span(class = "mb-model-secim-ad"),
      span(class = "mb-model-secim-ok", `aria-hidden` = "true")
    ),
    tags$ul(
      id = liste_id,
      class = "mb-model-secim-liste",
      role = "listbox",
      `aria-label` = "Varsayılan model",
      hidden = NA,
      lapply(seq_along(modeller), function(i) {
        tags$li(
          class = "mb-model-secim-oge",
          role = "option",
          tabindex = "-1",
          `aria-selected` = "false",
          `data-deger` = modeller[i],
          mb_model_oge_icerigi(adlar[i], mb_model_gorunumu(modeller[i], config), onay = TRUE)
        )
      })
    )
  )
}
