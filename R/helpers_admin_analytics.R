# Dosya Yolu: R/helpers_admin_analytics.R
# Açıklama: Yönetici analitik modülleri (Genel Analiz, Geri Bildirim Analizi,
#            Hata Analizi) tarafından paylaşılan yardımcı fonksiyonlar ve sabitler.

# ==============================================================================
# SABİTLER
# ==============================================================================

# Türkçe ay kısaltmaları
admin_turkish_months <- c("Oca", "Şub", "Mar", "Nis", "May", "Haz",
                          "Tem", "Ağu", "Eyl", "Eki", "Kas", "Ara")

# Türkçe gün isimleri (Pazartesi'den başlar)
admin_turkish_days <- c("Pazartesi", "Salı", "Çarşamba",
                        "Perşembe", "Cuma", "Cumartesi", "Pazar")

# Türkçe DataTable dil ayarları
admin_turkish_dt_language <- list(
  processing   = "İşleniyor...",
  search       = "Ara:",
  lengthMenu   = "_MENU_ kayıt göster",
  info         = "_TOTAL_ kayıttan _START_ - _END_ arası gösteriliyor",
  infoEmpty    = "Kayıt yok",
  infoFiltered = "(_MAX_ kayıt içinden filtrelendi)",
  infoPostFix  = "",
  loadingRecords = "Yükleniyor...",
  zeroRecords  = "Eşleşen kayıt bulunamadı",
  emptyTable   = "Tabloda veri yok",
  paginate = list(
    first    = "İlk",
    previous = "Önceki",
    `next`   = "Sonraki",
    last     = "Son"
  ),
  aria = list(
    sortAscending  = ": artan sıralama",
    sortDescending = ": azalan sıralama"
  )
)

# DataTable başlık hizalama callback'i (tüm admin tablolarda ortak)
admin_dt_header_callback <- JS(
  "function(thead, data, start, end, display) {",
  "  var api = this.api();",
  "  api.columns().every(function(idx) {",
  "    var col = api.column(idx);",
  "    var th = $(col.header());",
  "    var td = $(col.nodes()).first();",
  "    if (td.hasClass('dt-center')) th.css('text-align', 'center');",
  "    else if (td.hasClass('dt-right')) th.css('text-align', 'right');",
  "    else th.css('text-align', 'left');",
  "    if (idx === 0) { th.css('font-size', '0'); }",
  "  });",
  "}"
)

# ==============================================================================
# YARDIMCI FONKSİYONLAR
# ==============================================================================

#' Güvenli SQL sorgusu çalıştırıcı
#' @param query SQL sorgu metni
#' @return data.frame (hata durumunda boş data.frame)
admin_safe_query <- function(query) {
  tryCatch({
    conn_info <- get_connection()
    on.exit(release_connection(conn_info))
    result <- DBI::dbGetQuery(conn_info$conn, query)

    # Okuma sınırı: önce DB okuma yardımcısı tercih edilir; bu yol mojibake
    # onarımına ek olarak [[MERGEN-U+...]] kaçış token'larını da geri açar.
    # Yardımcı yüklü değilse eski UTF-8 çerçeve normalizasyonuna düşülür.
    if (exists("normalize_db_read_visible_frame", mode = "function", inherits = TRUE)) {
      result <- normalize_db_read_visible_frame(result, repair_mojibake = TRUE)
    } else if (exists("normalize_text_frame_utf8", mode = "function", inherits = TRUE)) {
      result <- normalize_text_frame_utf8(result, repair_mojibake = TRUE)
    }

    result
  }, error = function(e) {
    log_error("[ADMIN] SQL Hatası: {conditionMessage(e)}")
    data.frame()
  })
}

#' Türkçe tarih formatlayıcı (ör: "05 Mar")
#' @param date_val Tarih değeri
#' @return Formatlanmış tarih metni
admin_format_turkish_date <- function(date_val) {
  if (is.na(date_val) || is.null(date_val)) return("")
  d <- as.Date(date_val)
  day_num <- format(d, "%d")
  month_num <- as.numeric(format(d, "%m"))
  paste0(day_num, " ", admin_turkish_months[month_num])
}

#' Sayı formatlayıcı (NA/NULL güvenli)
#' @param x Sayısal değer
#' @return Formatlanmış metin
admin_format_number <- function(x) {
  if (is.na(x) || is.null(x)) return("0")
  as.character(as.integer(x))
}

#' Metrik kartı oluşturucu: gösterge panelinin ince çizgili bir hücresi
#' @param title Kart başlığı
#' @param value Gösterilecek değer
#' @param tooltip Araç ipucu metni (opsiyonel)
admin_create_metric_card <- function(title, value, tooltip = NULL) {
  # Sade pano: etiket, büyük değer; simge, ton rengi ve şerit yok.
  div(
    class = "metric-card",
    tabindex = if (!is.null(tooltip) && nzchar(tooltip)) "0",
    `data-admin-tooltip` = tooltip,
    span(class = "metric-title", title),
    span(class = "metric-value", value)
  )
}

#' Bilgi butonu oluşturucu (araç ipucu ile)
#' @param info_text Araç ipucu metni
admin_create_info_button <- function(info_text) {
  tags$span(
    class = "info-btn", role = "img",
    tabindex = "0",
    `data-admin-tooltip` = info_text,
    `aria-label` = info_text,
    icon("info-circle")
  )
}

#' Sade pano grafik renkleri: tema belirteçlerine (www/css/theme_tokens.css)
#' bağlı CSS değişkenleri. Tarayıcı bunları SVG'de çözer; grafikler koyu/açık
#' temaya kendiliğinden uyar. Seri sırası sabittir, döngüyle çoğaltılmaz.
admin_grafik_renk <- list(
  seri = c("var(--chart-1)", "var(--chart-2)", "var(--chart-3)", "var(--chart-4)", "var(--chart-5)"),
  ana = "var(--chart-1)",
  olumlu = "var(--chart-3)",
  olumsuz = "var(--chart-2)",
  diger = "var(--chart-other)",
  rampa = c("var(--chart-ramp-1)", "var(--chart-ramp-2)", "var(--chart-ramp-3)", "var(--chart-ramp-4)"),
  # Iraksak beşli ölçek (kötü -> iyi): iki ton, ortada nötr
  irak = c("var(--chart-2)", "var(--chart-2-soft)", "var(--chart-other)", "var(--chart-3-soft)", "var(--chart-3)"),
  eksen = "var(--chart-axis)",
  metin = "var(--color-text)",
  izgara = "var(--chart-grid)",
  yuzey = "var(--color-surface)",
  bos = "var(--color-surface-2)",
  rampa_murekkep = c("var(--chart-ramp-ink-low)", "var(--chart-ramp-ink-high)")
)

#' Highcharter araç ipucu teması: yüzey, ince kenar ve ana metin rengi
#' @return Araç ipucu ayarları listesi
admin_hc_tooltip_theme <- function() {
  list(
    backgroundColor = "var(--chart-tooltip-bg)",
    borderColor = "var(--color-border-strong)",
    borderRadius = 8,
    shadow = FALSE,
    style = list(color = admin_grafik_renk$metin)
  )
}

# Eksen ayarı tek eksen (adlı liste) ya da eksen listesi olabilir; grafiğin
# kendi verdiği değerler korunur, yalnız boş kalanlar sessiz tonla dolar.
.admin_hc_eksen_sade <- function(eksen, tamsayi = FALSE) {
  tek <- function(e) {
    # Sayım eksenlerinde 0,25 gibi kesirli çentik oluşmaz
    if (tamsayi) e$allowDecimals <- e$allowDecimals %||% FALSE
    if (isTRUE(e$stackLabels$enabled)) {
      e$stackLabels$style$color <- e$stackLabels$style$color %||% admin_grafik_renk$metin
    }
    e$labels$style$color <- e$labels$style$color %||% admin_grafik_renk$eksen
    if (!is.null(e$title)) e$title$style$color <- e$title$style$color %||% admin_grafik_renk$eksen
    e$gridLineColor <- e$gridLineColor %||% admin_grafik_renk$izgara
    e$lineColor <- e$lineColor %||% admin_grafik_renk$izgara
    e$tickColor <- e$tickColor %||% admin_grafik_renk$izgara
    e
  }
  if (length(eksen) && is.null(names(eksen))) lapply(eksen, tek) else tek(eksen %||% list())
}

#' Yönetici grafiğine sade pano dilini uygular: saydam zemin, sabit seri
#' sırası, sessiz eksen/ızgara, tema yüzeyli ipucu ve kontur taşımayan etiketler.
admin_hc_sade <- function(hc) {
  if (!inherits(hc, "highchart")) return(hc)
  o <- hc$x$hc_opts
  o$chart$backgroundColor <- "transparent"
  o$colors <- o$colors %||% admin_grafik_renk$seri
  o$xAxis <- .admin_hc_eksen_sade(o$xAxis)
  o$yAxis <- .admin_hc_eksen_sade(o$yAxis, tamsayi = TRUE)
  o$legend$itemStyle$color <- o$legend$itemStyle$color %||% admin_grafik_renk$metin
  o$legend$itemStyle$fontWeight <- o$legend$itemStyle$fontWeight %||% "500"
  o$tooltip <- utils::modifyList(admin_hc_tooltip_theme(), o$tooltip %||% list())
  etiket <- o$plotOptions$series$dataLabels$style
  etiket$color <- etiket$color %||% admin_grafik_renk$metin
  etiket$textOutline <- etiket$textOutline %||% "none"
  etiket$fontWeight <- etiket$fontWeight %||% "500"
  o$plotOptions$series$dataLabels$style <- etiket
  if (identical(o$chart$type, "bar") && isTRUE(o$plotOptions$bar$dataLabels$enabled)) {
    o$plotOptions$bar$dataLabels$inside <- o$plotOptions$bar$dataLabels$inside %||% FALSE
    o$plotOptions$bar$dataLabels$crop <- o$plotOptions$bar$dataLabels$crop %||% FALSE
    o$plotOptions$bar$dataLabels$overflow <- o$plotOptions$bar$dataLabels$overflow %||% "allow"
    o$chart$marginRight <- o$chart$marginRight %||% 44
    if (length(o$yAxis) && !is.null(names(o$yAxis))) {
      o$yAxis$maxPadding <- o$yAxis$maxPadding %||% 0.22
    }
  }
  # Dilimler/sütunlar arasında yüzey renginde ince boşluk
  o$plotOptions$series$borderColor <- o$plotOptions$series$borderColor %||% admin_grafik_renk$yuzey
  # İnce işaret: az kategorili çubuk kartı dolduran bloğa dönüşmez
  o$plotOptions$series$maxPointWidth <- o$plotOptions$series$maxPointWidth %||% 36
  # Veri yoksa boş kart yerine ortada sessiz bir not görünür
  if (!any(vapply(o$series, function(s) NROW(s$data) > 0L, logical(1)))) {
    # Highcharts boş veri modülü aynı noktaya ikinci bir etiket yazmasın.
    o$lang$noData <- ""
    o$subtitle <- list(text = "Henüz veri yok", verticalAlign = "middle", floating = TRUE,
                       style = list(color = admin_grafik_renk$eksen, fontSize = "13px"))
  } else {
    # Tek noktalı çizgi/alan serisi işaretsizse hiç görünmez; nokta işareti açılır
    o$series <- lapply(o$series, function(s) {
      if (length(s$data) == 1L) s$marker$enabled <- TRUE
      # Highcharts 9, CSS değişkenine alfa uygulayamaz; saydamlığı tarayıcı çözer.
      if (!is.null(s$fillOpacity) && is.null(s$fillColor) && isTRUE(s$color %in% c(admin_grafik_renk$seri, admin_grafik_renk$rampa, admin_grafik_renk$diger))) {
        oran <- format(100 * s$fillOpacity, decimal.mark = ".", trim = TRUE)
        s$fillColor <- sprintf("color-mix(in srgb, %s %s%%, transparent)", s$color, oran)
        s$fillOpacity <- NULL
      }
      s
    })
  }
  hc$x$hc_opts <- o
  hc
}

#' Boş tablo: sütunsuz DT kartı boş bırakır; yerine ortada sessiz bir not çıkar.
admin_bos_tablo <- function() {
  DT::datatable(
    data.frame(Bilgi = "Henüz veri yok"),
    options = list(dom = "t", ordering = FALSE, paging = FALSE),
    class = "admin-datatable admin-bos-tablo", rownames = FALSE
  )
}

#' mergen_renderHighchart (helpers_chartlab.R) ile aynı UTF-8 sınırı; ek olarak
#' grafik sade pano diline getirilir. Yalnız yönetici sayfalarında kullanılır.
admin_renderHighchart <- function(expr) {
  build <- shiny::exprToFunction(substitute(expr), env = parent.frame(), quoted = TRUE)
  highcharter::renderHighchart(mergen_hc_utf8(admin_hc_sade(build())))
}

#' Isı haritası hücreleri: değeri tek tonlu rampanın dört basamağından birine
#' yerleştirir; sıfır hücre boş yüzey rengini alır. Hücre yazısı dolgu tonuna
#' göre açık/koyu mürekkeple okunur kalır.
#' @param noktalar list(x, y, değer) üçlülerinden oluşan liste
admin_hc_rampa_hucreleri <- function(noktalar) {
  degerler <- vapply(noktalar, function(p) suppressWarnings(as.numeric(p[[3]])), numeric(1))
  ust <- max(c(degerler, 1), na.rm = TRUE)
  lapply(seq_along(noktalar), function(i) {
    v <- degerler[i]
    k <- if (is.na(v) || v <= 0) 0L else min(4L, max(1L, as.integer(ceiling(4 * v / ust))))
    murekkep <- if (k == 0L) admin_grafik_renk$eksen else admin_grafik_renk$rampa_murekkep[1L + (k >= 3L)]
    list(
      x = noktalar[[i]][[1]], y = noktalar[[i]][[2]], value = v,
      color = if (k == 0L) admin_grafik_renk$bos else admin_grafik_renk$rampa[k],
      dataLabels = list(style = list(color = murekkep))
    )
  })
}

#' Tablo hücresi için renk noktalı etiket (HTML metni). Metin kaçırılır; renk
#' yalnız admin_grafik_renk değerlerinden (var(--...)) gelir.
#' @param metin Görünen etiket
#' @param renk Nokta rengi
admin_nokta_etiket <- function(metin, renk) {
  stopifnot(all(grepl("^var\\(--[a-z0-9-]+\\)$", renk)))
  sprintf('<span class="admin-nokta-etiket" style="--nokta: %s;">%s</span>',
          renk, htmltools::htmlEscape(as.character(metin)))
}

# Yalnızca gerçek uçları %0 ve %100 göster; öteki paylarda tam sayı düzenini koru.
admin_yuzde_metni <- function(x, toplam) {
  if (!is.finite(toplam) || toplam <= 0) return(rep("", length(x)))
  oran <- 100 * x / toplam
  metin <- paste0("%", round(oran))
  uc <- x > 0 & x < toplam & round(oran) %in% c(0, 100)
  metin[uc] <- paste0("%", formatC(oran[uc], format = "f", digits = 1, decimal.mark = ","))
  metin[uc & oran < 0.1] <- "<%0,1"
  metin[uc & oran > 99.9] <- ">%99,9"
  metin
}

#' Oran çubuğu: az parçalı dağılımı (beğeni/beğenmeme gibi) halka grafik
#' yerine tek bölünmüş çubuk ve kısa açıklama satırlarıyla gösterir.
#' @param adlar Parça adları
#' @param sayilar Parça sayıları
#' @param renkler Parça renkleri; yalnız admin_grafik_renk değerleri (var(--...))
#' @param vurgu Üstte büyük yüzdeyle yazılacak parçanın sırası (NULL: yok)
admin_oran_cubugu <- function(adlar, sayilar, renkler, vurgu = NULL) {
  # Satır içi stile yalnız güvenilir tema değişkenleri girer
  stopifnot(length(adlar) == length(sayilar), length(renkler) == length(adlar),
            all(grepl("^var\\(--[a-z0-9-]+\\)$", renkler)))
  sayilar <- suppressWarnings(as.numeric(sayilar))
  if (any(!is.finite(sayilar) | sayilar < 0)) {
    return(htmltools::div(class = "admin-oran admin-oran-bos", "Veri eksik"))
  }
  toplam <- sum(sayilar)
  if (!length(sayilar) || toplam <= 0) {
    return(htmltools::div(class = "admin-oran admin-oran-bos", "Henüz veri yok"))
  }
  yuzde <- admin_yuzde_metni(sayilar, toplam)
  sayi <- format(sayilar, big.mark = ".", decimal.mark = ",", scientific = FALSE, trim = TRUE)
  dolu <- which(sayilar > 0)
  h <- htmltools::tags
  h$div(
    class = "admin-oran",
    if (!is.null(vurgu)) h$div(
      class = "admin-oran-vurgu",
      h$span(class = "admin-oran-deger", yuzde[vurgu]),
      h$span(class = "admin-oran-etiket", adlar[vurgu])
    ),
    h$div(
      class = "admin-oran-cubuk", role = "img",
      `aria-label` = paste(sprintf("%s %s (%s)", adlar, sayi, yuzde), collapse = ", "),
      lapply(dolu, function(i) h$span(
        class = "admin-oran-parca",
        style = sprintf("flex-grow: %s; background: %s;", sayilar[i], renkler[i])
      ))
    ),
    h$ul(
      class = "admin-oran-lejant",
      lapply(seq_along(adlar), function(i) h$li(
        h$span(class = "admin-oran-nokta", style = sprintf("background: %s;", renkler[i])),
        h$span(class = "admin-oran-ad", adlar[i]),
        h$span(class = "admin-oran-sayi", sayi[i]),
        h$span(class = "admin-oran-yuzde", yuzde[i])
      ))
    )
  )
}

#' Kod/sayı sütunlarını sabit sıralı oran çubuğuna çevirir; sırada olmayan
#' kodlar sonda "Diğer" parçasında toplanır.
#' @param kodlar Veri tabanından gelen kod sütunu (ör. like/dislike)
#' @param sayilar Kodlara karşılık gelen sayılar
#' @param sira Gösterim sırasındaki kodlar
#' @param etiketler Sıradaki kodların Türkçe adları
#' @param renkler Sıradaki kodların renkleri (admin_grafik_renk değerleri)
#' @param vurgu Üstte büyük yüzdeyle yazılacak parçanın sırası (NULL: yok)
admin_oran_cubugu_kod <- function(kodlar, sayilar, sira, etiketler, renkler, vurgu = NULL) {
  kodlar <- as.character(kodlar %||% character(0))
  sayilar <- suppressWarnings(as.numeric(sayilar %||% numeric(0)))
  adet <- vapply(sira, function(k) sum(sayilar[kodlar %in% k]), numeric(1))
  diger <- sum(sayilar[!kodlar %in% sira])
  if (!is.finite(diger) || diger != 0) {
    etiketler <- c(etiketler, "Diğer")
    adet <- c(adet, diger)
    renkler <- c(renkler, admin_grafik_renk$diger)
  }
  admin_oran_cubugu(unname(etiketler), unname(adet), unname(renkler), vurgu)
}

#' Standart yönetici sayfa düzeni: üst çubukta yer kalmadığında başlık
#' sekmelerle birlikte gösterilir.
#' @param ns Modül namespace fonksiyonu
#' @param page_title Sayfa adı (bölgenin erişilebilir adı)
#' @param refresh_btn_id Yenile butonu input ID
#' @param last_update_id Son güncelleme span ID
#' @param tabs_id Sekme paneli input ID
#' @param tab_panels tabPanel listesi
#' @param content_output_id İçerik alanı uiOutput ID
admin_page_layout <- function(ns, page_title,
                              refresh_btn_id = "refresh_analytics",
                              last_update_id = "admin_last_update",
                              tabs_id = "admin_tabs",
                              tab_panels = list(),
                              content_output_id = "tab_content_area") {
  tagList(
    tags$head(
      tags$link(rel = "stylesheet", type = "text/css", href = "css/admin_analytics.css"),
      tags$link(rel = "stylesheet", type = "text/css", href = "css/admin_destek_analytics.css")
    ),
    div(
      class = "admin-analytics-container",
      role = "region",
      `aria-label` = page_title,
      div(
        class = "admin-arac-cubugu",
        tags$strong(class = "admin-dar-baslik", page_title),
        div(
          class = "admin-tabs-container",
          do.call(tabsetPanel, c(
            list(id = ns(tabs_id), type = "pills"),
            tab_panels
          ))
        ),
        div(
          class = "admin-guncel",
          span(id = ns(last_update_id), class = "admin-guncel-zaman", "Son güncelleme --"),
          actionButton(
            ns(refresh_btn_id),
            label = NULL,
            icon = icon("rotate-right"),
            class = "admin-yenile-btn",
            title = "Yenile",
            `aria-label` = "Verileri yenile"
          )
        )
      ),
      div(
        class = "admin-scrollable-content",
        uiOutput(ns(content_output_id))
      )
    )
  )
}

admin_require_session <- function(session) {
  if (exists("mergen_session_identity_signal", mode = "function")) {
    mergen_session_identity_signal(session)()
  }
  cfg <- tryCatch(make_user_session_data_accessors(session)$get_user_config(NULL),
                  error = function(e) NULL)
  seviye <- if (is.list(cfg)) cfg$auth_level else NULL
  shiny::req(is.character(seviye), length(seviye) == 1L, !is.na(seviye),
             identical(toupper(trimws(seviye)), "ADMIN"))
  invisible(TRUE)
}

#' Standart admin modül sunucu altyapısı (otomatik yenileme + manuel yenileme)
#' @param input Shiny input
#' @param session Shiny session
#' @param refresh_btn_id Yenile butonu ID
#' @param last_update_id Son güncelleme span ID
#' @param refresh_interval_ms Otomatik yenileme aralığı (ms)
#' @return Liste: refresh_trigger (reactiveVal), last_update (reactiveVal)
admin_refresh_setup <- function(input, session, refresh_btn_id = "refresh_analytics",
                                last_update_id = "admin_last_update",
                                refresh_interval_ms = 600000) {
  ns <- session$ns
  refresh_trigger <- reactiveVal(0)
  last_update <- reactiveVal(format(Sys.time(), "%d.%m.%Y %H:%M:%S"))

  # Otomatik yenileme (varsayılan: 10 dakika)
  observe({
    admin_require_session(session)
    invalidateLater(refresh_interval_ms)
    isolate({
      refresh_trigger(refresh_trigger() + 1)
      last_update(format(Sys.time(), "%d.%m.%Y %H:%M:%S"))
      session$sendCustomMessage("updateAdminTimestamp", list(
        id = ns(last_update_id),
        time = last_update()
      ))
    })
  })

  # Manuel yenileme butonu
  observeEvent(input[[refresh_btn_id]], {
    admin_require_session(session)
    shinyjs::runjs("$('.tooltip').remove();")
    refresh_trigger(refresh_trigger() + 1)
    last_update(format(Sys.time(), "%d.%m.%Y %H:%M:%S"))
    session$sendCustomMessage("updateAdminTimestamp", list(
      id = ns(last_update_id),
      time = last_update()
    ))
    showToast(session, "Veriler güncellendi", "success")
  })

  list(
    trigger = refresh_trigger,
    last_update = last_update
  )
}
