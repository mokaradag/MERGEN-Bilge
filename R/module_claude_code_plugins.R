# ==============================================================================
# Dosya Yolu: R/module_claude_code_plugins.R
# Açıklama: Claude Code Plugin yönetim modülü. Bilge Yolaç komut kutusundaki
#           çipten açılan plugin paneli UI ve server mantığını içerir.
#           Yalnızca yerel gömülü pluginleri (bilge_yolac_plugins/) gösterir.
#           CLI veya internet bağlantısı gerektirmez.
# ==============================================================================

# ==============================================================================
# PLUGIN PANELİ UI
# Komut kutusundaki "Eklentiler" çipiyle açılan panel. Sayaç rozeti çipin
# içindedir (claudeCodeUI); panel varsayılan olarak kapalıdır.
# ==============================================================================

#' Plugin paneli UI bileşeni
#'
#' @param ns Namespace fonksiyonu (ana modülün ns'i)
#' @return Plugin açılır paneli HTML yapısı
claudeCodePluginsUI <- function(ns) {
  div(
    id = ns("plugins_wrapper"),
    class = "cc-popover cc-plugins-popover",
    role = "dialog",
    `aria-label` = "Eklentiler",
    div(
      class = "cc-popover-head",
      div(class = "cc-popover-title", "Yerel Eklentiler"),
      actionButton(
        ns("refresh_plugins"),
        label = NULL,
        icon = icon("sync"),
        class = "btn-sm cc-plugins-refresh-btn",
        title = "Eklenti listesini yenile",
        `aria-label` = "Eklenti listesini yenile"
      )
    ),
    div(
      id = ns("plugins_panel"),
      class = "cc-plugins-content",
      uiOutput(ns("local_plugins_ui"))
    )
  )
}

# ==============================================================================
# PLUGIN PANELİ SERVER
# ==============================================================================

#' Plugin paneli server mantığı
#'
#' @param input Shiny input
#' @param output Shiny output
#' @param session Shiny session
#' @param ns Namespace fonksiyonu
#' @param rv Ana modülün reaktif değerleri
claudeCodePluginsServer <- function(input, output, session, ns, rv) {

  # Plugin reaktif değerleri
  plugin_rv <- reactiveValues(
    local_plugins = list(),
    last_refresh  = NULL,
    is_loading    = FALSE
  )

  # --- Yerel pluginleri tara (CLI bağımsız) ---
  refresh_local_plugins <- function() {
    plugin_rv$is_loading <- TRUE

    yerel_sonuc <- tryCatch(
      scan_local_plugins(),
      error = function(e) {
        log_warn(paste(
          CLAUDE_CODE_PLUGINS_LOG_PREFIX,
          "Plugin tarama hatası:", conditionMessage(e)
        ))
        list(success = FALSE, plugins = list(), error = conditionMessage(e))
      }
    )

    if (yerel_sonuc$success) {
      plugin_rv$local_plugins <- yerel_sonuc$plugins
    }

    plugin_rv$last_refresh <- Sys.time()
    plugin_rv$is_loading <- FALSE

    # Sayaç rozetini güncelle
    toplam <- length(plugin_rv$local_plugins)
    session$sendCustomMessage(
      type = "cc-plugins-update-count",
      message = list(
        badgeId = ns("plugins_count_badge"),
        count   = toplam
      )
    )
  }

  # --- Sayfa yüklendiğinde otomatik ilk tarama (CLI durumundan bağımsız) ---
  observe({
    req(is.null(plugin_rv$last_refresh))
    refresh_local_plugins()
  }, priority = 40)

  # --- Yenile düğmesi ---
  observeEvent(input$refresh_plugins, {
    refresh_local_plugins()
  })

  # --- Yerel Plugin Listesi UI ---
  output$local_plugins_ui <- renderUI({
    plugins <- plugin_rv$local_plugins

    if (isTRUE(plugin_rv$is_loading)) {
      return(div(
        class = "cc-plugins-loading",
        icon("spinner", class = "fa-spin"),
        " Yükleniyor..."
      ))
    }

    if (length(plugins) == 0) {
      return(div(
        class = "cc-plugins-empty",
        tags$small("Yerel eklenti bulunamadı.")
      ))
    }

    div(
      class = "cc-plugins-list cc-local-plugins-list",
      lapply(plugins, function(plugin) {
        plugin_adi <- plugin$name %||% ""
        plugin_aciklama <- plugin$description %||% ""
        plugin_surum <- plugin$version %||% ""
        bilesenler <- plugin$components %||% character(0)

        div(
          class = "cc-plugin-card cc-plugin-local",
          `data-plugin-name` = plugin_adi,

          # Plugin Başlığı
          div(
            class = "cc-plugin-card-header",
            icon("puzzle-piece"),
            span(class = "cc-plugin-name", plugin_adi),
            # Sürüm rozeti
            if (nzchar(plugin_surum)) {
              tags$span(class = "cc-plugin-version-badge", plugin_surum)
            },
            # Durum rengi tema belirtecinden gelir (sabit renk açık temada okunmuyordu).
            tags$span(
              class = "cc-plugin-status-badge cc-status-ton-success",
              icon(claude_code_plugin_status$aktif$ikon),
              claude_code_plugin_status$aktif$metin
            )
          ),

          # Plugin Açıklaması
          if (nzchar(plugin_aciklama)) {
            div(class = "cc-plugin-desc", tags$small(plugin_aciklama))
          },

          # Bileşen rozetleri
          if (length(bilesenler) > 0) {
            div(
              class = "cc-plugin-components",
              lapply(bilesenler, function(b) {
                # Boş/NA bileşen adı `[[` erişiminde hata üretip panel render'ını
                # düşürüyordu.
                b <- as.character(b %||% "")[1]
                if (is.na(b) || !nzchar(b)) return(NULL)
                bilesen_bilgi <- claude_code_plugin_bilesenler[[b]]
                if (!is.null(bilesen_bilgi)) {
                  tags$span(
                    class = "cc-plugin-component-badge",
                    title = bilesen_bilgi$aciklama,
                    icon(bilesen_bilgi$ikon),
                    bilesen_bilgi$etiket
                  )
                }
              })
            )
          }
        )
      })
    )
  })

  # Reaktif değerleri döndür (ana modülden erişim için)
  plugin_rv
}