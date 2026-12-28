# Dosya Yolu: R/module_admin_hata_analizi.R
# Açıklama: Yönetici paneli - Hata Bildirim Analizi modülü.
#            MB_Destek_Hata_Bildir tablosundaki hata bildirimlerini çok boyutlu
#            olarak analiz eder. Öncelik, kategori, durum takibi ve ek dosya
#            inceleme gibi gelişmiş özellikler sunar.

# ==============================================================================
# UI FONKSİYONU
# ==============================================================================

adminHataAnaliziUI <- function(id) {
  ns <- NS(id)

  admin_page_layout(
    ns = ns,
    page_title = "Hata Analizi",
    tab_panels = list(
      tabPanel(
        title = tags$span(
          title = "Genel hata bildirim metrikleri ve özet göstergeler",
          "Genel Bakış"
        ),
        value = "ha_overview"
      ),
      tabPanel(
        title = tags$span(
          title = "Öncelik seviyesi ve kategori bazlı detaylı analiz",
          "Öncelik & Kategori"
        ),
        value = "ha_oncelik"
      ),
      tabPanel(
        title = tags$span(
          title = "Tüm hata bildirimleri, ek dosyalar ve durum yönetimi",
          "Detaylı Bildirimler"
        ),
        value = "ha_detay"
      ),
      tabPanel(
        title = tags$span(
          title = "Zamana göre hata bildirimi trend analizi",
          "Zaman Analizi"
        ),
        value = "ha_zaman"
      )
    )
  )
}

# ==============================================================================
# SERVER FONKSİYONU
# ==============================================================================

adminHataAnaliziServer <- function(id) {
  moduleServer(id, function(input, output, session) {
    ns <- session$ns

    # Yenileme altyapısı
    refresh <- admin_refresh_setup(input, session)

    # Kategori, öncelik ve durum Türkçe karşılıkları helper dosyasında tutulur.
    kategori_cevirisi <- admin_ha_category_labels()
    oncelik_cevirisi <- admin_ha_priority_labels()
    durum_cevirisi <- admin_ha_status_labels()

    # ============================================================
    # VERİ ÇEKİMİ
    # ============================================================
    ha_data <- reactive({
      admin_require_session(session)
      refresh$trigger()
      admin_ha_fetch_data()
    })

    # ============================================================
    # KATEGORİ ÇÖZÜMLEME
    # ============================================================
    kategori_sayilari <- reactive({
      admin_ha_count_categories(
        ha_data()$kategoriler_ham,
        kategori_cevirisi = kategori_cevirisi
      )
    })

    # ============================================================
    # SEKME İÇERİĞİ YÖNLENDİRİCİ
    # ============================================================
    output$tab_content_area <- renderUI({
      admin_require_session(session)
      tab <- input$admin_tabs
      if (is.null(tab)) tab <- "ha_overview"

      admin_ha_tab_ui(
        tab = tab,
        ns = ns,
        data_provider = ha_data
      )
    })

    # Sekme UI üretimi R/helpers_admin_hata_analizi.R içindeki helperlara taşındı.

    # ============================================================
    # GRAFİKLER: GENEL BAKIŞ
    # ============================================================

    # Günlük trend
    output$ha_gunluk_trend_chart <- admin_renderHighchart({
      data <- ha_data()$gunluk_trend
      if (nrow(data) == 0) return(highcharter::highchart())

      data$tarih_label <- vapply(data$tarih, admin_format_turkish_date, character(1))

      highcharter::highchart() %>%
        highcharter::hc_chart(type = "areaspline") %>%
        highcharter::hc_title(text = NULL) %>%
        highcharter::hc_xAxis(
          categories = as.list(data$tarih_label)
        ) %>%
        highcharter::hc_yAxis(
          title = list(text = "Bildirim Sayısı"),
          min = 0
        ) %>%
        highcharter::hc_plotOptions(
          areaspline = list(marker = list(enabled = TRUE, radius = 3), lineWidth = 2.5)
        ) %>%
        highcharter::hc_add_series(
          name = "Hata Bildirimi", data = data$cnt,
          color = admin_grafik_renk$ana,
          fillOpacity = 0.12
        ) %>%
        highcharter::hc_legend(enabled = FALSE) %>%
        highcharter::hc_credits(enabled = FALSE)
    })

    # Durum dağılımı (oran çubuğu; durumlar sabit sırada kategorik renk alır)
    output$ha_durum_pie_chart <- renderUI({
      data <- ha_data()$durum_dagilim
      sira <- c("acik", "inceleme", "cozuldu", "kapandi", "reddedildi")
      admin_oran_cubugu_kod(
        data$Durum, data$cnt, sira = sira,
        etiketler = unname(durum_cevirisi[sira]), renkler = admin_grafik_renk$seri
      )
    })

    # ============================================================
    # GRAFİKLER: ÖNCELİK & KATEGORİ
    # ============================================================

    # Öncelik dağılımı (oran çubuğu; düşükten kritiğe tek tonlu rampa)
    output$ha_oncelik_chart <- renderUI({
      data <- ha_data()$oncelik_dagilim
      renkler <- admin_ha_priority_colors()
      admin_oran_cubugu_kod(
        data$Oncelik, data$cnt, sira = names(renkler),
        etiketler = unname(oncelik_cevirisi[names(renkler)]), renkler = unname(renkler)
      )
    })

    # Kategori dağılımı (sıralı tek tonlu yatay çubuk)
    output$ha_kategori_treemap_chart <- admin_renderHighchart({
      data <- kategori_sayilari()
      if (nrow(data) == 0) return(highcharter::highchart())
      data <- data[order(-data$cnt), , drop = FALSE]

      highcharter::highchart() %>%
        highcharter::hc_chart(type = "bar") %>%
        highcharter::hc_title(text = NULL) %>%
        highcharter::hc_xAxis(categories = as.list(data$kategori_tr)) %>%
        highcharter::hc_yAxis(title = list(text = "Bildirim Sayısı"), min = 0) %>%
        highcharter::hc_plotOptions(
          bar = list(borderWidth = 0, borderRadius = 4, dataLabels = list(enabled = TRUE))
        ) %>%
        highcharter::hc_add_series(name = "Bildirim", data = as.list(data$cnt), color = admin_grafik_renk$ana) %>%
        highcharter::hc_legend(enabled = FALSE) %>%
        highcharter::hc_credits(enabled = FALSE)
    })

    # Isı haritası (Öncelik \U00D7 Kategori)
    output$ha_heatmap_chart <- admin_renderHighchart({
      data <- ha_data()$oncelik_kategori
      if (nrow(data) == 0) return(highcharter::highchart())

      heatmap <- admin_ha_prepare_heatmap_data(
        data = data,
        kategori_cevirisi = kategori_cevirisi,
        oncelik_cevirisi = oncelik_cevirisi
      )

      kategoriler <- heatmap$kategoriler
      oncelikler <- heatmap$oncelikler
      heatmap_data <- admin_hc_rampa_hucreleri(heatmap$heatmap_data)

      highcharter::highchart() %>%
        highcharter::hc_chart(type = "heatmap") %>%
        highcharter::hc_title(text = NULL) %>%
        highcharter::hc_xAxis(
          categories = kategoriler,
          title = list(text = NULL)
        ) %>%
        highcharter::hc_yAxis(
          categories = oncelikler,
          title = list(text = "Öncelik"),
          reversed = TRUE
        ) %>%
        highcharter::hc_add_series(
          name = "Bildirim", data = heatmap_data,
          borderWidth = 2, borderColor = admin_grafik_renk$yuzey,
          dataLabels = list(
            enabled = TRUE, style = list(textOutline = "none", fontWeight = "600", fontSize = "13px")
          )
        ) %>%
        highcharter::hc_tooltip(
          formatter = JS("function() { return '<b>' + this.series.xAxis.categories[this.point.x] + '</b> \U00D7 <b>' + this.series.yAxis.categories[this.point.y] + '</b><br/>Bildirim: ' + this.point.value; }")
        ) %>%
        highcharter::hc_legend(enabled = FALSE) %>%
        highcharter::hc_credits(enabled = FALSE)
    })

    # Öncelik bazlı trend (yığılmış alan)
    output$ha_oncelik_trend_chart <- admin_renderHighchart({
      data <- ha_data()$oncelik_trend
      if (nrow(data) == 0) return(highcharter::highchart())

      tarihler <- sort(unique(data$tarih))
      tarih_labels <- vapply(tarihler, admin_format_turkish_date, character(1))

      oncelik_renkler <- admin_ha_priority_colors()
      # Seriler öncelik sırasıyla yığılır; tanımsız öncelikler sona eklenir
      oncelikler <- c(intersect(names(oncelik_renkler), unique(data$Oncelik)),
                      setdiff(unique(data$Oncelik), names(oncelik_renkler)))

      hc <- highcharter::highchart() %>%
        highcharter::hc_chart(type = "areaspline") %>%
        highcharter::hc_title(text = NULL) %>%
        highcharter::hc_xAxis(
          categories = as.list(tarih_labels)
        ) %>%
        highcharter::hc_yAxis(
          title = list(text = "Bildirim Sayısı")
        ) %>%
        highcharter::hc_plotOptions(
          areaspline = list(stacking = "normal", marker = list(enabled = FALSE), lineWidth = 2)
        ) %>%
        highcharter::hc_tooltip(
          shared = TRUE
        ) %>%
        highcharter::hc_legend() %>%
        highcharter::hc_credits(enabled = FALSE)

      for (o in oncelikler) {
        o_data <- data[data$Oncelik == o, ]
        counts <- sapply(tarihler, function(t) {
          row <- o_data[o_data$tarih == t, ]
          if (nrow(row) > 0) row$cnt[1] else 0
        })
        o_label <- ifelse(o %in% names(oncelik_cevirisi), oncelik_cevirisi[o], o)
        o_renk <- if (o %in% names(oncelik_renkler)) unname(oncelik_renkler[o]) else admin_grafik_renk$diger
        hc <- hc %>% highcharter::hc_add_series(name = o_label, data = as.list(counts), color = o_renk, fillOpacity = 0.75)
      }

      hc
    })

    # ============================================================
    # GRAFİKLER: ZAMAN ANALİZİ
    # ============================================================

    # Haftalık trend
    output$ha_haftalik_trend_chart <- admin_renderHighchart({
      data <- ha_data()$haftalik_trend
      if (nrow(data) == 0) return(highcharter::highchart())

      data <- data[order(data$yil, data$hafta), ]

      # Tek değer olduğunda "H10" gibi kısa etiketler yerine tarih aralığı göster
      data$label <- vapply(seq_len(nrow(data)), function(i) {
        if (nrow(data) <= 3) {
          tryCatch(format(as.Date(data$hafta_basi[i]), "%d.%m.%Y"), error = function(e) paste0("H", data$hafta[i]))
        } else {
          paste0("H", data$hafta[i])
        }
      }, character(1))

      chart_data <- lapply(seq_len(nrow(data)), function(i) {
        list(
          y = data$cnt[i],
          hafta_basi = tryCatch(format(as.Date(data$hafta_basi[i]), "%d.%m.%Y"), error = function(e) "-")
        )
      })

      highcharter::highchart() %>%
        highcharter::hc_chart(type = "areaspline") %>%
        highcharter::hc_title(text = NULL) %>%
        highcharter::hc_xAxis(
          categories = as.list(data$label)
        ) %>%
        highcharter::hc_yAxis(
          title = list(text = "Bildirim Sayısı"),
          min = 0
        ) %>%
        highcharter::hc_plotOptions(
          areaspline = list(marker = list(enabled = TRUE, radius = 4), lineWidth = 3)
        ) %>%
        highcharter::hc_add_series(
          name = "Hata Bildirimi", data = chart_data,
          color = admin_grafik_renk$ana,
          fillOpacity = 0.12
        ) %>%
        highcharter::hc_tooltip(
          formatter = JS("function() { return '<b>Hafta başlangıcı:</b> ' + this.point.hafta_basi + '<br/><b>Bildirim:</b> ' + this.y; }")
        ) %>%
        highcharter::hc_legend(enabled = FALSE) %>%
        highcharter::hc_credits(enabled = FALSE)
    })

    # Saatlik dağılım
    output$ha_saatlik_chart <- admin_renderHighchart({
      # Yenile butonuna açık bağımlılık (grafik yeniden çizilsin)
      refresh$trigger()
      data <- ha_data()$saatlik_dagilim
      if (nrow(data) == 0) return(highcharter::highchart())

      # 24 saatlik sütun: boş saat sıfır görünür, tek saatlik veri de çizilir
      saat_adet <- vapply(0:23, function(h) sum(as.numeric(data$cnt[data$saat %in% h])), numeric(1))

      highcharter::highchart() %>%
        highcharter::hc_chart(type = "column") %>%
        highcharter::hc_title(text = NULL) %>%
        highcharter::hc_xAxis(
          categories = sprintf("%02d:00", 0:23),
          labels = list(step = 3)
        ) %>%
        highcharter::hc_yAxis(
          title = list(text = "Bildirim Sayısı"),
          min = 0
        ) %>%
        highcharter::hc_plotOptions(column = list(borderWidth = 0, borderRadius = 3)) %>%
        highcharter::hc_add_series(
          name = "Bildirim", data = unname(saat_adet),
          color = admin_grafik_renk$ana
        ) %>%
        highcharter::hc_legend(enabled = FALSE) %>%
        highcharter::hc_credits(enabled = FALSE)
    })

    # Kullanıcı bazlı tablo
    output$ha_kullanici_tablo <- DT::renderDT({
      data <- ha_data()$kullanici_bildirim
      if (nrow(data) == 0) return(admin_bos_tablo())

      data$row_num <- 1:nrow(data)
      data$son_bildirim <- format(as.POSIXct(data$son_bildirim), "%d.%m.%Y %H:%M")
      data$kullanici <- ifelse(!is.na(data$KullaniciAdi) & nzchar(data$KullaniciAdi), data$KullaniciAdi, "-")

      display_data <- data[, c("row_num", "kullanici", "bildirim_sayisi", "kritik_sayisi", "son_bildirim")]
      colnames(display_data) <- c("#", "Kullanıcı", "Bildirim", "Kritik", "Son Bildirim")

      DT::datatable(
        display_data,
        options = list(
          dom = 't', pageLength = 20, scrollY = FALSE,
          ordering = TRUE, order = list(list(2, 'desc')),
          language = admin_turkish_dt_language,
          columnDefs = list(
            list(className = 'dt-center', targets = c(0, 2, 3, 4)),
            list(className = 'row-number-col', targets = 0),
            list(width = '40px', targets = 0),
            list(orderable = FALSE, targets = 0)
          ),
          headerCallback = admin_dt_header_callback
        ),
        class = "admin-datatable", rownames = FALSE
      )
    })

    # ============================================================
    # DETAYLI BİLDİRİMLER / EK DOSYA / DURUM RUNTIME
    # ============================================================
    admin_ha_register_detail_runtime(
      input = input,
      output = output,
      session = session,
      ha_data = ha_data,
      refresh = refresh,
      kategori_cevirisi = kategori_cevirisi,
      oncelik_cevirisi = oncelik_cevirisi,
      durum_cevirisi = durum_cevirisi
    )
  })
}