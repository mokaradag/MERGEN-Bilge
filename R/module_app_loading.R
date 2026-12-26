# R/module_app_loading.R
# Dosya Yolu: R/module_app_loading.R
# Açıklama: Uygulama açılışında tüm ekranı kaplayan modern, çok aşamalı
#   yükleme katmanı. SSO kimlik doğrulama, oturum kurulumu ve çalışma alanı
#   hazırlığı boyunca gerçek ilerlemeyi yansıtır.
#
#   Stil ve betikler artık ayrı www varlık dosyalarında tutulur:
#     www/css/app_loading.css
#     www/js/app_loading_lane.js
#     www/js/app_loading.js
#   Bu dosyalar derleme anında okunup ilk boyamada satır içine gömülür; bu
#   sayede harici varlık yüklenmesini beklemeden ekran tutarlı görünür ve
#   R dosyası küçük/okunabilir kalır. Bu varlıklar bilinçli olarak normal
#   UI manifestine (R/config_ui_assets.R) eklenmez.

#' Açılış varlık dosyası yolunu çöz
#' @description Açılış katmanı ilk boyamada satır içi CSS/JS'e bağımlıdır.
#'   Shiny uygulaması normalde repo kökünden başlatılır; ancak servis
#'   sarmalayıcıları ve izole testler çalışma dizinini değiştirebilir. Bu
#'   nedenle yalnızca getwd()/www varsayımına bağlı kalmadan önce
#'   MERGEN_REPO_ROOT, sonra çalışma dizini ve üst dizinleri taranır.
#' @param rel_path www köküne göre göreli yol
#' @return Tam dosya yolu ya da bulunamazsa boş dize
app_loading_asset_path <- function(rel_path) {
  rel_path <- as.character(rel_path %||% "")[1]
  if (!nzchar(rel_path)) {
    return("")
  }

  rel_path <- gsub("^/+|^www/+", "", rel_path)

  candidates <- character(0)
  env_root <- Sys.getenv("MERGEN_REPO_ROOT", unset = "")
  if (nzchar(env_root)) {
    candidates <- c(candidates, env_root)
  }

  cwd <- base::try(getwd(), silent = TRUE)
  if (inherits(cwd, "try-error")) {
    cwd <- ""
  }
  if (nzchar(cwd)) {
    current <- normalizePath(cwd, winslash = "/", mustWork = FALSE)
    repeat {
      candidates <- c(candidates, current)
      parent <- dirname(current)
      if (!nzchar(parent) || identical(parent, current)) {
        break
      }
      current <- parent
    }
  }

  candidates <- unique(Filter(nzchar, candidates))
  for (root in candidates) {
    path <- file.path(root, "www", rel_path)
    if (file.exists(path)) {
      return(path)
    }
  }

  ""
}

#' Açılış varlık dosyasını UTF-8 metin olarak oku
#' @description www altındaki bir CSS/JS dosyasını ham bayt olarak okuyup
#'   UTF-8 metne dönüştürür; satır içine gömme için kullanılır.
#' @param rel_path www köküne göre göreli yol (örn. "css/app_loading.css")
#' @return Karakter dizisi (dosya içeriği) ya da bulunamazsa boş dize
app_loading_asset <- function(rel_path) {
  path <- app_loading_asset_path(rel_path)

  if (!nzchar(path) || !file.exists(path)) {
    warning(sprintf("Açılış yükleme varlığı bulunamadı: www/%s", rel_path), call. = FALSE)
    return("")
  }

  size <- suppressWarnings(file.info(path)$size[1])
  if (is.na(size) || size <= 0) {
    return("")
  }

  con <- file(path, open = "rb")
  on.exit(close(con), add = TRUE)
  raw_data <- readBin(con, what = "raw", n = size)

  # Olası UTF-8 BOM'unu ayıkla
  if (length(raw_data) >= 3 &&
      raw_data[1] == as.raw(0xEF) &&
      raw_data[2] == as.raw(0xBB) &&
      raw_data[3] == as.raw(0xBF)) {
    raw_data <- raw_data[-(1:3)]
  }

  txt <- rawToChar(raw_data)
  Encoding(txt) <- "UTF-8"
  txt
}

#' İnce ilerleme çizgisi SVG'sini üret
#' @description Marka adının altında duran ince ilerleme çizgisi. Dolgu
#'   çizgisi pathLength=100 ile 0-100 birime ölçeklenir; app_loading.js
#'   ilerlemeyi stroke-dashoffset ile sürer. Satır içi başlangıç %0'dır
#'   (boş); ilk boyamada sıçrama veya geri sarma görülmez.
#' @return SVG karakter dizisi
app_loading_progress_svg <- function() {
  paste0(
    '<svg class="alo-progress-svg" viewBox="0 0 240 2" preserveAspectRatio="none" ',
    'aria-hidden="true" focusable="false">',
    '<line class="alo-progress-track" x1="0" y1="1" x2="240" y2="1"/>',
    '<line class="alo-progress-fill" id="alo-progress-line" x1="0" y1="1" x2="240" y2="1" ',
    'pathLength="100" stroke-dasharray="100" stroke-dashoffset="100"/>',
    '</svg>'
  )
}

#' Açılış kabuk kapısı (pre-paint) head etiketleri
#' @description Tarayıcı, HTML'i parça parça alırken kenar çubuğu/başlık
#'   işaretlemesi yükleme katmanından ÖNCE geldiği için ilk boyamada kabuk
#'   kısa süre görünebilir (flash). Bu kapı <head> içinde çalışır: gövde
#'   boyanmadan önce <html> elemanına "mergen-boot-shell-gate" sınıfını
#'   uygular ve shinydashboard kabuğunu (başlık, kenar çubuğu, içerik)
#'   görünmez tutar. Yükleme katmanı, şerit seçicisi ve SSO hata yüzeyi
#'   açık istisnadır. Kapı yalnızca GÖSTERİLEN ilerleme %100'e ulaştığında
#'   www/js/app_loading.js tarafından bırakılır; katman hiç kurulamazsa
#'   DOMContentLoaded yetenek denetimi kabuğu kalıcı gizli bırakmaz.
#'   visibility kullanılır (display değil): kabuk açığa çıkarken yerleşim
#'   sıçraması olmaz ve katman/istisna yüzeyleri alt öğe olarak görünür kalır.
#' @return Shiny tagList (style + script; ui.R head içinde en erken noktada)
app_loading_shell_gate_head_tags <- function() {
  tagList(
    tags$style(HTML(paste(
      "html.mergen-boot-shell-gate .main-header,",
      "html.mergen-boot-shell-gate .main-sidebar,",
      "html.mergen-boot-shell-gate .content-wrapper {",
      "  visibility: hidden !important;",
      "}",
      "html.mergen-boot-shell-gate #app-loading-overlay,",
      "html.mergen-boot-shell-gate #mergen-lane-select,",
      "html.mergen-boot-shell-gate .sso-auth-overlay {",
      "  visibility: visible !important;",
      "}",
      sep = "\n"
    ))),
    tags$script(HTML(paste(
      "(function () {",
      "  var kok = document.documentElement;",
      "  kok.classList.add(\"mergen-boot-shell-gate\");",
      "  function birak() {",
      "    kok.classList.remove(\"mergen-boot-shell-gate\");",
      "  }",
      "  window.MergenBootShellGate = {",
      "    release: birak,",
      "    isHeld: function () {",
      "      return kok.classList.contains(\"mergen-boot-shell-gate\");",
      "    }",
      "  };",
      "  document.addEventListener(\"DOMContentLoaded\", function () {",
      "    var katman = document.getElementById(\"app-loading-overlay\");",
      "    if (!katman || !window.MergenAppLoading) {",
      "      birak();",
      "    }",
      "  });",
      "})();",
      sep = "\n"
    )))
  )
}

#' İlk açılış başlangıç şeridi seçicisi işaretlemesi
#' @description Kayıtlı şerit tercihi yoksa gösterilen tam ekran seçici.
#'   Deneyim modu ekranıyla (R/module_startup_screen_ui.R) aynı dili taşır:
#'   büyük başlık ve ince çerçeveli seçenek satırları; satıra tıklamak
#'   seçimi hemen uygular. Altta Görünüm (Koyu/Açık) seçimi bulunur. Görünürlüğü www/js/app_loading_lane.js yönetir
#'   (varsayılan gizli).
#' @return tags$div
app_loading_lane_selector_ui <- function() {
  lane_card <- function(lane, title, desc, svg_path) {
    tags$div(
      class = "mlane-card",
      `data-lane` = lane,
      role = "button",
      tabindex = "0",
      `aria-label` = paste0(title, ": ", desc),
      tags$span(
        class = "mlane-card-icon",
        `aria-hidden` = "true",
        HTML(paste0(
          '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" ',
          'stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" ',
          'aria-hidden="true" focusable="false">', svg_path, '</svg>'
        ))
      ),
      tags$span(
        class = "mlane-card-text",
        tags$span(class = "mlane-card-title", title),
        tags$span(class = "mlane-card-desc", desc)
      ),
      tags$span(class = "mlane-card-chevron", `aria-hidden` = "true", HTML(
        '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" focusable="false"><path d="m9 6 6 6-6 6"/></svg>'
      ))
    )
  }

  tags$div(
    id = "mergen-lane-select",
    class = "mlane-overlay mb-lacivert-yuzey",
    hidden = "hidden",
    role = "dialog",
    `aria-modal` = "true",
    `aria-labelledby` = "mlane-title",
    tags$div(
      class = "mlane-panel",
      if (exists("mb_brand_mark_svg", mode = "function")) {
        tags$span(class = "mlane-mark", `aria-hidden` = "true", mb_brand_mark_svg())
      } else {
        NULL
      },
      tags$h2(id = "mlane-title", class = "mlane-title", tabindex = "-1",
              "Nasıl başlamak istersiniz?"),
      tags$p(
        class = "mlane-subtitle",
        "Tercihiniz kaydedilir; Ayarlar > Genel bölümünden dilediğinizde değiştirebilirsiniz."
      ),
      tags$div(
        class = "mlane-cards",
        lane_card(
          "fast_lane",
          "Hızlı Başlangıç",
          "Doğrudan Ana Söyleşi'ye geçin; diğer sayfalar gerektiğinde yüklenir.",
          '<path d="M13 2 4.5 13.5H11L9.5 22 19 10h-6.5L13 2Z"/>'
        ),
        lane_card(
          "rich_lane",
          "Zengin Deneyim",
          "Çalışma modunuzu seçin. Bazı sayfalar ilk açtığınızda yüklenir.",
          paste0(
            '<circle cx="12" cy="12" r="3"/>',
            '<circle cx="12" cy="12" r="6.5" opacity=".7"/>',
            '<circle cx="12" cy="12" r="10" opacity=".4"/>'
          )
        )
      ),
      # İlk açılışta tema da sorulur; seçim uygulamanın temasını hemen değiştirir.
      tags$div(
        class = "mlane-gorunum", role = "group", `aria-labelledby` = "mlane-gorunum-ad",
        tags$span(id = "mlane-gorunum-ad", class = "mlane-gorunum-ad", "Görünüm"),
        lapply(list(c("dark", "Koyu"), c("light", "Açık")), function(t) {
          tags$button(
            type = "button", class = "mlane-tema", `data-tema` = t[[1]], `aria-pressed` = "false",
            tags$span(class = "mlane-tema-ornek", `aria-hidden` = "true", tags$i(), tags$b()),
            t[[2]]
          )
        })
      )
    )
  )
}

#' Uygulama Yükleme Ekranı UI
#' @description Açılış yükleme katmanını üretir ve ayrı www varlıklarını
#'   satır içine gömer. ui.R içinde mümkün olan en erken noktada çağrılmalıdır.
#' @return Shiny tagList
appLoadingUI <- function() {
  # MERGEN_STARTUP_LANE dağıtım varsayılanı istemciye gömülür; şerit
  # çözümleme önceliği istemcide: kayıtlı tercih > ortam varsayılanı >
  # ask_once (ilk açılış seçicisi).
  lane_env_default <- if (exists("mergen_startup_lane_env_default", mode = "function")) {
    mergen_startup_lane_env_default()
  } else {
    "ask_once"
  }

  tagList(
    tags$div(
      id = "app-loading-overlay",
      # Kritik konum/zemin satır içinde: <style> ayrıştırılmadan da ekran
      # opak biçimde kaplanır. Zemin, kenar çubuğunun kurumsal lacivertidir.
      style = paste0(
        "position:fixed;top:0;left:0;right:0;bottom:0;z-index:2147483600;",
        "background:#0d1f4c;background:oklch(25% 0.09 264);"
      ),
      # Kırpılmış yedigen köşe kesiti (yalnız köşe; tam yedigen çizilmez).
      if (exists("mb_hept_contour", mode = "function")) {
        tags$div(class = "alo-motif", `aria-hidden` = "true", mb_hept_contour("sidebar"))
      } else {
        NULL
      },
      # Şirket logosu yalnız kurum sunucusunda bulunur; yoksa alan gizlenir.
      tags$div(
        class = "alo-company",
        tags$img(
          src = "img/company_logo.svg",
          alt = "Şirket Logosu",
          onerror = "this.parentNode.hidden = true;"
        )
      ),
      tags$div(
        class = "alo-stage",
        if (exists("mb_brand_mark_svg", mode = "function")) {
          tags$span(class = "alo-mark", `aria-hidden` = "true", mb_brand_mark_svg())
        } else {
          NULL
        },
        tags$div(
          class = "alo-wordmark",
          tags$span("MERGEN", class = "alo-wordmark-primary"),
          tags$span("Bilge", class = "alo-wordmark-accent")
        ),
        tags$div(class = "alo-progress", HTML(app_loading_progress_svg())),
        tags$div(
          class = "alo-status",
          tags$span("Başlatılıyor", class = "alo-status-text"),
          # Türkçe yüzde biçimi: işaret sayının önünde (%41).
          tags$span(
            class = "alo-readout",
            tags$span("%", class = "alo-readout-pct"),
            tags$span("0", class = "alo-readout-num")
          )
        )
      ),
      # İlk açılış başlangıç şeridi seçicisi (kayıtlı tercih yoksa görünür)
      app_loading_lane_selector_ui(),
      # Satır içi stil ve betikler (ayrı www dosyalarından okunur).
      # Şerit çözümleyici (app_loading_lane.js) ilerleme denetleyicisinden
      # (app_loading.js) ÖNCE gömülür; ilerleme aşama planı şeride bağlıdır.
      tags$style(HTML(app_loading_asset("css/app_loading.css"))),
      tags$script(HTML(sprintf(
        "window.__mergenStartupLaneEnvDefault = %s;",
        jsonlite::toJSON(lane_env_default, auto_unbox = TRUE)
      ))),
      tags$script(HTML(app_loading_asset("js/app_loading_lane.js"))),
      tags$script(HTML(app_loading_asset("js/app_loading.js")))
    )
  )
}
