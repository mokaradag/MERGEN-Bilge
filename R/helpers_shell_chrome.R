# R/helpers_shell_chrome.R
# Açıklama: Uygulama kabuğunun (üst çubuk ve kenar çubuğu) statik denetim
#           düğmeleri için SAF tag üreticileri: üst çubuk Ayarlar / Destek /
#           Yönetici Paneli simge menüleri, kurum logosu alanı ve kenar çubuğu
#           sabitleme düğmesi. Kullanıcı girdisi almaz, HTML() kullanmaz;
#           Shiny output/observer içermez. Menü öğelerini istemcide
#           layout-manager.js kenar çubuğundaki gizli gruplardan
#           (mb-nav-tool-<anahtar>) createElement/textContent ile üretir.

# Üst çubuk araç tanımları (sabit; anahtar, Font Awesome simgesi, etiket).
.MB_TOPBAR_TOOLS <- list(
  list(tool = "ayarlar", icon = "gear", label = "Ayarlar"),
  list(tool = "destek", icon = "circle-question", label = "Destek"),
  list(tool = "yonetim", icon = "shield-halved", label = "Yönetici Paneli")
)

#' Üst çubuk simge menüleri
#'
#' @description Her araç kendi alt sayfalarını küçük bir açılır menüde
#'   listeler. Yönetim düğmesi gizli başlar; yalnız sunucu yönetici grubunu
#'   çizdiğinde istemci tarafından görünür yapılır (yetki sunucudadır).
#'
#' @return Shiny tag (li.dropdown)
mb_topbar_tools_ui <- function() {
  tags$li(
    class = "dropdown mb-topbar-tools",
    lapply(.MB_TOPBAR_TOOLS, function(arac) {
      tags$div(
        class = "dropdown mb-topbar-tool",
        `data-mb-tool` = arac$tool,
        hidden = if (identical(arac$tool, "yonetim")) NA else NULL,
        tags$button(
          type = "button",
          class = "mb-topbar-tool-btn dropdown-toggle",
          `data-toggle` = "dropdown",
          `aria-haspopup` = "true",
          `aria-expanded` = "false",
          `aria-label` = arac$label,
          title = arac$label,
          tags$i(class = paste0("fas fa-", arac$icon), `aria-hidden` = "true")
        ),
        tags$ul(
          class = "dropdown-menu dropdown-menu-right mb-topbar-tool-menu",
          role = "menu",
          `aria-label` = arac$label
        )
      )
    })
  )
}

#' Üst çubuk kurum logosu alanı
#'
#' @description VM'deki img/company_logo.svg gösterilir; görsel yüklenemezse
#'   alan gizlenir (yerel çalışmada boş kutu kalmaz).
#'
#' @return Shiny tag (li.dropdown)
mb_topbar_company_logo_ui <- function() {
  tags$li(
    class = "dropdown mb-topbar-company",
    tags$img(
      class = "mb-topbar-company-logo",
      src = "img/company_logo.svg",
      alt = "Kurum logosu",
      onerror = "this.parentNode.hidden = true;"
    )
  )
}

#' Kenar çubuğu sabitleme düğmesi
#'
#' @description Sabitli (geniş) ve daraltılmış ray arasında geçiş yapar.
#'   Durum ve erişilebilir ad layout-manager.js tarafından yönetilir.
#'
#' @return Shiny tag (button)
mb_sidebar_pin_button <- function() {
  tags$button(
    type = "button",
    class = "mb-sidebar-util-btn mb-sidebar-pin-btn active",
    `aria-pressed` = "true",
    `aria-label` = "Kenar çubuğunu daralt",
    title = "Kenar çubuğunu daralt",
    tags$i(class = "fas fa-thumbtack", `aria-hidden` = "true")
  )
}
