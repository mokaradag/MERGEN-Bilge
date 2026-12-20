# R/module_destek_surum.R
# Dosya Yolu: R/module_destek_surum.R
# Açıklama: Yenilikler (sürüm notları) alt sayfası modülü.
#            Sürüm seçici ve seçili sürümün başlık, öne çıkanlar ve ayrıntı
#            listelerini sade bir belge düzeninde gösterir.

# ==============================================================================
# SÜRÜM BİLGİLENDİRME UI
# ==============================================================================

destekSurumUI <- function(id) {
  ns <- NS(id)
  div(
    class = "destek-surum-container",
    # Sürüm seçici (bölümlü seçici; düğmeler istemcide oluşturulur)
    div(
      class = "destek-surum-tabs mb-segmented",
      id = ns("version_tabs"),
      role = "group",
      `aria-label` = "Sürüm"
    ),
    # Sürüm içerik alanı
    div(
      class = "destek-surum-content",
      id = ns("version_content"),
      `aria-live` = "polite"
    )
  )
}

# ==============================================================================
# SÜRÜM BİLGİLENDİRME SERVER
# ==============================================================================

destekSurumServer <- function(id) {
  moduleServer(id, function(input, output, session) {
    ns <- session$ns

    # Sürüm verilerini yükle ve istemciye gönder
    observe({
      version_data <- get_version_history()
      if (is.null(version_data)) return()

      session$sendCustomMessage("initSurumPage", list(
        versions = version_data$versions,
        tabsId = ns("version_tabs"),
        contentId = ns("version_content")
      ))
    }) |> bindEvent(TRUE, once = TRUE)

    invisible(NULL)
  })
}