# Dosya Yolu: R/module_destek.R
# Açıklama: Destek sayfaları koordinatör modülü (tek destek merkezi).
#            Yardım Merkezi; Yardım Asistanı soru alanı ve "Bize ulaşın",
#            "Bildir", "MERGEN Bilge" satır gruplarıyla merkez sayfadır.
#            Alt sayfalar (Geri Bildirim & Hata, Yenilikler, Hakkında) merkeze
#            dönüş bağlantısı taşır. Sayfa adı üst çubukta görünür.

# ==============================================================================
# MERKEZ SATIRLARI
# ==============================================================================

# Tek satır: simge, başlık + kısa açıklama, sağda ok. Uygulama içi satır
# düğmedir (data-destek-git ile sekme açar); iletişim satırı bağlantıdır.
.destek_satir <- function(baslik, aciklama, simge, href = NULL, git = NULL, sekme = NULL) {
  icerik <- tagList(
    span(class = "destek-satir-simge", `aria-hidden` = "true", icon(simge)),
    span(
      class = "destek-satir-metin",
      span(class = "destek-satir-baslik", baslik),
      span(class = "destek-satir-aciklama", aciklama)
    ),
    span(class = "destek-satir-ok", `aria-hidden` = "true", icon("chevron-right"))
  )
  if (!is.null(href)) {
    return(tags$a(class = "destek-satir", href = href, icerik))
  }
  tags$button(
    type = "button",
    class = "destek-satir",
    `data-destek-git` = git,
    `data-destek-sekme` = sekme,
    icerik
  )
}

.destek_grup <- function(baslik, ...) {
  tags$section(
    class = "destek-grup",
    h3(class = "destek-grup-baslik", baslik),
    div(class = "destek-grup-liste", ...)
  )
}

# Yenilikler satırı en yeni sürümün numarasını ve başlığını gösterir.
.destek_son_surum_ozeti <- function() {
  gecmis <- tryCatch(get_version_history(), error = function(e) NULL)
  son <- if (length(gecmis$versions)) gecmis$versions[[1]] else NULL
  if (is.null(son) || !nzchar(as.character(son$version %||% "")[1])) {
    return("Sürüm notları ve güncellemeler")
  }
  baslik <- as.character(son$title %||% "")[1]
  paste0("v", son$version, if (nzchar(baslik)) paste0(" \u00b7 ", baslik))
}

destek_merkez_gruplari <- function(ns) {
  tagList(
    .destek_grup(
      "Bize ulaşın",
      .destek_satir(
        "E-posta desteği", "destek@mergen.ai", "envelope",
        href = mergen_mailto_href(
          to = "destek@mergen.ai",
          subject = "MERGEN Bilge - Destek Talebi",
          body = paste0(
            "Merhaba MERGEN Bilge Destek Ekibi,\n\n",
            "Aşağıdaki konu hakkında desteğinize ihtiyacım bulunmaktadır:\n\n",
            "Konu: \n",
            "Açıklama: \n\n",
            "İyi çalışmalar dilerim,\n\n",
            "Uygulama: ", get_app_version_full_label(), "\n",
            "Tarih: ", format(Sys.Date(), "%d.%m.%Y")
          )
        )
      ),
      .destek_satir("Telefon desteği", "+90 850 123 45 67", "phone", href = "tel:+908501234567")
    ),
    .destek_grup(
      "Bildir",
      .destek_satir(
        "Geri bildirim gönderin", "Memnuniyet, öneri ve fikirler", "comment-dots",
        git = "destek_geri_bildirim",
        sekme = ns("geri_bildirim_module-tab_btn_geri_bildirim")
      ),
      .destek_satir(
        "Hata bildirin", "Açıklama, adımlar ve ekran görüntüsüyle", "bug",
        git = "destek_geri_bildirim",
        sekme = ns("geri_bildirim_module-tab_btn_hata")
      )
    ),
    .destek_grup(
      "MERGEN Bilge",
      .destek_satir("Yenilikler", .destek_son_surum_ozeti(), "rocket", git = "destek_surum"),
      .destek_satir("Hakkında", "Sürüm, temel özellikler ve sayfa rehberi", "circle-info",
                    git = "destek_hakkinda")
    )
  )
}

# ==============================================================================
# DESTEK ANA UI
# ==============================================================================

destekUI <- function(id, sayfa = "yardim") {
  ns <- NS(id)

  baslik <- switch(sayfa,
    "yardim" = "Yardım Merkezi",
    "geri_bildirim" = "Geri Bildirim & Hata",
    "surum" = "Yenilikler",
    "hakkinda" = "Hakkında",
    "Destek"
  )

  icerik <- switch(sayfa,
    "yardim" = destekYardimUI(ns("yardim_module"), gruplar = destek_merkez_gruplari(ns)),
    "geri_bildirim" = destekGeriBildirimUI(ns("geri_bildirim_module")),
    "surum" = destekSurumUI(ns("surum_module")),
    "hakkinda" = destekHakkindaUI(ns("hakkinda_module")),
    NULL
  )

  # Alt sayfalar merkeze sade bir dönüş bağlantısıyla bağlanır.
  geri <- if (!identical(sayfa, "yardim")) {
    tags$button(
      type = "button",
      class = "destek-geri",
      `data-destek-git` = "destek_yardim",
      icon("chevron-left"),
      "Yardım Merkezi"
    )
  }

  div(
    # Sayfa yalnız tema belirteçleriyle renklenir (genel açık tema metin
    # kurallarından muaf); merkez sayfası üst boşluğu ayrı sınıfla alır.
    class = paste("destek-container mb-belirtec-yuzey", if (identical(sayfa, "yardim")) "destek-sayfa-yardim"),
    # Görünür sayfa adı üst çubuktadır; ekran okuyucu için sayfa başlığı.
    h1(class = "sr-only", baslik),
    div(
      class = "destek-content-full",
      div(class = "destek-page", geri, icerik)
    )
  )
}

# ==============================================================================
# DESTEK ANA SERVER
# ==============================================================================

destekServer <- function(id, current_user_id) {
  moduleServer(id, function(input, output, session) {
    ns <- session$ns

    # Alt modül sunucularını başlat
    destekYardimServer("yardim_module", current_user_id = current_user_id)
    destekGeriBildirimServer("geri_bildirim_module", current_user_id = current_user_id)
    destekSurumServer("surum_module")
    destekHakkindaServer("hakkinda_module")

    invisible(NULL)
  })
}
