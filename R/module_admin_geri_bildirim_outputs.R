# Dosya Yolu: R/module_admin_geri_bildirim_outputs.R
# Açıklama: Yönetici paneli - Geri Bildirim Analizi modülünün grafik/tablo
#            çıktı (output) renderer'ları. Bakım bütçesini korumak için
#            R/module_admin_geri_bildirim.R server gövdesinden BİREBİR çıkarıldı
#            (davranış değişmedi). admin_gb_outputs(...) tüm highcharter ve DT
#            render fonksiyonlarını kaydeder; veri reaktifleri (gb_data,
#            etiket_sayilari) ile global admin yardımcıları (JS,
#            admin_turkish_dt_language, admin_dt_header_callback,
#            admin_format_turkish_date) çağrı anında çözülür.
#
#            Koruyan testler:
#              - tests/testthat/test-admin-geri-bildirim-outputs-behavior.R
#              - tests/testthat/test-admin-geri-bildirim-refactor-contract.R

#' Geri Bildirim Analizi grafiklerini ve tablolarını (output) kaydeder
#' @param output Shiny output nesnesi
#' @param gb_data Geri bildirim verisi reaktifi (admin_gb_fetch_data sonucu)
#' @param etiket_sayilari Etiket sayımı reaktifi (admin_gb_count_tags sonucu)
admin_gb_outputs <- function(output, gb_data, etiket_sayilari) {
    # ============================================================
    # GRAFİKLER: GENEL BAKIŞ
    # ============================================================

    # Günlük trend (tek tonlu sütun; ortalama memnuniyet ipucunda)
	output$gb_gunluk_trend_chart <- admin_renderHighchart({
	  data <- gb_data()$gunluk_trend
	  if (nrow(data) == 0) return(highcharter::highchart())

	  data$tarih <- as.Date(data$tarih)
	  data <- data[order(data$tarih), , drop = FALSE]
	  data$tarih_label <- unname(vapply(data$tarih, admin_format_turkish_date, character(1)))
	  data$cnt <- suppressWarnings(as.numeric(data$cnt))
	  data$ort_memnuniyet <- suppressWarnings(round(as.numeric(data$ort_memnuniyet), 2))

	  if (all(is.na(data$cnt)) && all(is.na(data$ort_memnuniyet))) {
		return(highcharter::highchart())
	  }

	  highcharter::highchart() %>%
		highcharter::hc_chart() %>%
		highcharter::hc_title(text = NULL) %>%
		highcharter::hc_xAxis(
		  type = "category",
		  categories = as.list(data$tarih_label)
		) %>%
		highcharter::hc_yAxis(title = list(text = "Bildirim Sayısı"), min = 0) %>%
		highcharter::hc_add_series(
		  name = "Bildirim Sayısı",
		  data = lapply(seq_len(nrow(data)), function(i) list(y = data$cnt[i], memnuniyet = data$ort_memnuniyet[i])),
		  type = "column",
		  color = admin_grafik_renk$ana,
		  borderWidth = 0
		) %>%
		# Ortalama memnuniyet ikinci eksen yerine ipucunda okunur
		highcharter::hc_tooltip(
		  pointFormat = "<b>{point.y}</b> bildirim<br/>Ort. memnuniyet: <b>{point.memnuniyet}</b>"
		) %>%
		highcharter::hc_legend(enabled = FALSE) %>%
		highcharter::hc_credits(enabled = FALSE)
	})

    # Memnuniyet dağılımı (oran çubuğu: kötüden iyiye ıraksak iki ton, nötr orta)
    output$gb_memnuniyet_polar_chart <- renderUI({
      data <- gb_data()$memnuniyet_dagilim
      admin_oran_cubugu_kod(
        data$Memnuniyet, data$cnt, sira = as.character(1:5),
        etiketler = c("Çok Kötü", "Kötü", "Orta", "İyi", "Çok İyi"),
        renkler = admin_grafik_renk$irak, vurgu = NULL
      )
    })

    # ============================================================
    # GRAFİKLER: MEMNUNİYET ANALİZİ
    # ============================================================

    # Memnuniyet puanı dağılımı (gradyan sütun grafik)
    output$gb_memnuniyet_column_chart <- admin_renderHighchart({
      data <- gb_data()$memnuniyet_dagilim
      if (nrow(data) == 0) return(highcharter::highchart())

      etiketler <- c("1 - Çok Kötü", "2 - Kötü", "3 - Orta", "4 - İyi", "5 - Çok İyi")

      tam_data <- data.frame(Memnuniyet = 1:5, cnt = 0)
      for (i in 1:nrow(data)) {
        idx <- data$Memnuniyet[i]
        if (idx >= 1 && idx <= 5) tam_data$cnt[idx] <- data$cnt[i]
      }

      chart_data <- lapply(1:5, function(i) {
        list(y = tam_data$cnt[i])
      })

      highcharter::highchart() %>%
        highcharter::hc_chart(type = "column") %>%
        highcharter::hc_title(text = NULL) %>%
        highcharter::hc_xAxis(
          categories = etiketler
        ) %>%
        highcharter::hc_yAxis(
          title = list(text = "Bildirim Sayısı"),
          min = 0
        ) %>%
        highcharter::hc_plotOptions(
          column = list(
            borderWidth = 0,
            borderRadius = 6,
            dataLabels = list(enabled = TRUE, style = list(textOutline = "none", fontWeight = "bold"))
          )
        ) %>%
        highcharter::hc_add_series(name = "Bildirim", data = chart_data, color = admin_grafik_renk$ana) %>%
        highcharter::hc_legend(enabled = FALSE) %>%
        highcharter::hc_credits(enabled = FALSE)
    })

    # Haftalık memnuniyet trendi (areaspline)
    output$gb_memnuniyet_trend_chart <- admin_renderHighchart({
      data <- gb_data()$memnuniyet_trend
      if (nrow(data) == 0) return(highcharter::highchart())

      data <- data[order(data$yil, data$hafta), ]
      data$ort_memnuniyet <- round(data$ort_memnuniyet, 2)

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
          y = data$ort_memnuniyet[i],
          cnt = data$cnt[i],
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
          title = list(text = "Ortalama Memnuniyet"), allowDecimals = TRUE,
          min = 1, max = 5
        ) %>%
        highcharter::hc_plotOptions(
          areaspline = list(
            marker = list(enabled = TRUE, radius = 4),
            lineWidth = 3
          )
        ) %>%
        highcharter::hc_add_series(
          name = "Memnuniyet", data = chart_data,
          color = admin_grafik_renk$ana,
          fillOpacity = 0.12
        ) %>%
        highcharter::hc_tooltip(
          formatter = JS("function() { return '<b>Hafta başlangıcı:</b> ' + this.point.hafta_basi + '<br/><b>Ort. Memnuniyet:</b> ' + this.y + '<br/><b>Bildirim:</b> ' + this.point.cnt; }")
        ) %>%
        highcharter::hc_legend(enabled = FALSE) %>%
        highcharter::hc_credits(enabled = FALSE)
    })

    # Memnuniyet \U2014 NPS korelasyonu (bubble grafik)
	output$gb_korelasyon_chart <- admin_renderHighchart({
	  data <- gb_data()$memnuniyet_nps_korelasyon
	  if (nrow(data) == 0) return(highcharter::highchart())

	  data$Memnuniyet <- suppressWarnings(as.numeric(data$Memnuniyet))
	  data$ort_nps <- suppressWarnings(round(as.numeric(data$ort_nps), 1))
	  data$cnt <- suppressWarnings(as.numeric(data$cnt))
	  data <- data[!is.na(data$Memnuniyet) & !is.na(data$ort_nps), , drop = FALSE]
	  if (nrow(data) == 0) return(highcharter::highchart())

	  y_ust_limit <- max(10.8, max(data$ort_nps, na.rm = TRUE) + 0.8)

	  chart_data <- lapply(seq_len(nrow(data)), function(i) {
		list(
		  x = data$Memnuniyet[i],
		  y = data$ort_nps[i],
		  z = data$cnt[i],
		  name = paste0("Memnuniyet: ", data$Memnuniyet[i])
		)
	  })

	  highcharter::highchart() %>%
		highcharter::hc_chart(type = "bubble") %>%
		highcharter::hc_title(text = NULL) %>%
		highcharter::hc_xAxis(
		  title = list(text = "Memnuniyet Puanı (1-5)"),
		  min = 0.5,
		  max = 5.5
		) %>%
		highcharter::hc_yAxis(
		  title = list(text = "Ortalama NPS Puanı (0-10)"), allowDecimals = TRUE,
		  min = 0,
		  max = y_ust_limit,
		  maxPadding = 0.18,
		  endOnTick = FALSE
		) %>%
		highcharter::hc_plotOptions(
		  bubble = list(
			minSize = 12,
			maxSize = 48
		  )
		) %>%
		highcharter::hc_add_series(
		  name = "Korelasyon",
		  data = chart_data,
		  color = admin_grafik_renk$ana,
		  marker = list(fillOpacity = 1, fillColor = sprintf("color-mix(in srgb, %s 55%%, transparent)", admin_grafik_renk$ana))
		) %>%
		highcharter::hc_tooltip(
		  formatter = JS("function() { return '<b>' + this.point.name + '</b><br/>Ort. NPS: ' + this.y + '<br/>Yanıt Sayısı: ' + this.point.z; }")
		) %>%
		highcharter::hc_legend(enabled = FALSE) %>%
		highcharter::hc_credits(enabled = FALSE)
	})

    # Kullanıcı bazlı memnuniyet tablosu
    output$gb_kullanici_tablo <- DT::renderDT({
      display_data <- admin_gb_prepare_kullanici_table_data(gb_data()$kullanici_memnuniyet)
      if (nrow(display_data) == 0) return(admin_bos_tablo())

      DT::datatable(
        display_data,
        options = list(
          dom = 't', pageLength = 20, scrollY = FALSE,
          ordering = TRUE, order = list(list(2, 'desc')),
          language = admin_turkish_dt_language,
          columnDefs = list(
            list(className = 'dt-center', targets = c(0, 2, 3, 4, 5)),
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
    # GRAFİKLER: NPS ANALİZİ
    # ============================================================

    # NPS Solid Gauge (gösterge)
    output$gb_nps_gauge_chart <- admin_renderHighchart({
      data <- gb_data()$nps_dagilim
      if (nrow(data) == 0 || is.na(data$toplam[1]) || data$toplam[1] == 0)
        return(highcharter::highchart())

      t <- data
      nps_val <- round(((t$promoter[1] - t$detractor[1]) / t$toplam[1]) * 100)

      highcharter::highchart() %>%
        highcharter::hc_chart(type = "solidgauge") %>%
        highcharter::hc_title(text = NULL) %>%
        highcharter::hc_pane(
          center = list("50%", "60%"),
          size = "100%",
          startAngle = -120,
          endAngle = 120,
          background = list(
            innerRadius = "60%",
            outerRadius = "100%",
            shape = "arc",
            borderWidth = 0,
            backgroundColor = admin_grafik_renk$izgara
          )
        ) %>%
        # Göstergede ızgara/çentik çizgisi yok; yalnız iz ve değer yayı görünür
        highcharter::hc_yAxis(
          min = -100, max = 100,
          lineWidth = 0,
          tickWidth = 0,
          gridLineWidth = 0,
          minorTickWidth = 0,
          minorGridLineWidth = 0,
          labels = list(enabled = FALSE)
        ) %>%
        highcharter::hc_plotOptions(
          solidgauge = list(
            dataLabels = list(
              enabled = TRUE,
              borderWidth = 0,
              y = -30,
              style = list(fontSize = "34px", fontWeight = "650", color = admin_grafik_renk$metin, textOutline = "none"),
              format = "{y}"
            ),
            rounded = TRUE
          )
        ) %>%
        highcharter::hc_add_series(
          name = "NPS",
          data = list(list(y = nps_val, color = admin_grafik_renk$ana)),
          innerRadius = "60%"
        ) %>%
        highcharter::hc_tooltip(enabled = FALSE) %>%
        highcharter::hc_credits(enabled = FALSE)
    })

    # NPS puan dağılımı (0-10, renkli sütun)
    output$gb_nps_dagilim_chart <- admin_renderHighchart({
      data <- gb_data()$nps_puan_dagilim
      if (nrow(data) == 0) return(highcharter::highchart())

      # 0-10 arası tüm puanları doldur
      tam <- data.frame(NPS_Puan = 0:10, cnt = 0)
      for (i in 1:nrow(data)) {
        idx <- data$NPS_Puan[i] + 1
        if (idx >= 1 && idx <= 11) tam$cnt[idx] <- data$cnt[i]
      }

      # Renk segmenti izler: 0-6 eleştirmen, 7-8 pasif, 9-10 destekçi
      renkler <- c(rep(admin_grafik_renk$olumsuz, 7), rep(admin_grafik_renk$diger, 2), rep(admin_grafik_renk$olumlu, 2))

      chart_data <- lapply(1:11, function(i) {
        list(y = tam$cnt[i], color = renkler[i])
      })

      highcharter::highchart() %>%
        highcharter::hc_chart(type = "column") %>%
        highcharter::hc_title(text = NULL) %>%
        highcharter::hc_xAxis(
          categories = as.character(0:10),
          title = list(text = "NPS Puanı")
        ) %>%
        highcharter::hc_yAxis(
          title = list(text = "Yanıt Sayısı"),
          min = 0
        ) %>%
        highcharter::hc_plotOptions(
          column = list(
            borderWidth = 0, borderRadius = 4,
            dataLabels = list(enabled = TRUE, style = list(textOutline = "none"))
          )
        ) %>%
        highcharter::hc_add_series(name = "Yanıt", data = chart_data) %>%
        highcharter::hc_legend(enabled = FALSE) %>%
        highcharter::hc_credits(enabled = FALSE)
    })

    # NPS trend (yığılmış alan - haftalık)
    output$gb_nps_trend_chart <- admin_renderHighchart({
      data <- gb_data()$nps_trend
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

      # Haftalık bileşim: üst üste sütun (yumuşatılmış alanlar birbirini örtmez)
      highcharter::highchart() %>%
        highcharter::hc_chart(type = "column") %>%
        highcharter::hc_title(text = NULL) %>%
        highcharter::hc_xAxis(
          categories = as.list(data$label)
        ) %>%
        highcharter::hc_yAxis(
          title = list(text = "Yanıt Sayısı")
        ) %>%
        highcharter::hc_plotOptions(
          column = list(stacking = "normal", borderWidth = 1)
        ) %>%
        highcharter::hc_add_series(
          name = "Destekçi (9-10)", data = data$promoter, color = admin_grafik_renk$olumlu
        ) %>%
        highcharter::hc_add_series(
          name = "Pasif (7-8)", data = data$passive, color = admin_grafik_renk$diger
        ) %>%
        highcharter::hc_add_series(
          name = "Eleştirmen (0-6)", data = data$detractor, color = admin_grafik_renk$olumsuz
        ) %>%
        highcharter::hc_tooltip(
          shared = TRUE
        ) %>%
        highcharter::hc_legend() %>%
        highcharter::hc_credits(enabled = FALSE)
    })

    # NPS segment dağılımı (oran çubuğu)
    output$gb_nps_pie_chart <- renderUI({
      t <- gb_data()$nps_dagilim
      if (identical(nrow(t), 0L) || isTRUE(t$toplam[1] == 0))
        return(div(class = "admin-oran admin-oran-bos", "Henüz veri yok"))
      if (!isTRUE(is.finite(t$toplam[1]) & t$toplam[1] > 0))
        return(div(class = "admin-oran admin-oran-bos", "Veri eksik"))
      deger <- function(x) if (length(x)) x[1] else NA_real_
      admin_oran_cubugu(
        adlar = c("Destekçi (9-10)", "Pasif (7-8)", "Eleştirmen (0-6)"),
        sayilar = c(deger(t$promoter), deger(t$passive), deger(t$detractor)),
        renkler = c(admin_grafik_renk$olumlu, admin_grafik_renk$diger, admin_grafik_renk$olumsuz),
        vurgu = 1L
      )
    })

    # ============================================================
    # GRAFİKLER: ETİKET & İÇERİK
    # ============================================================

    # Etiket sıklığı (yatay çubuk)
    output$gb_etiket_bar_chart <- admin_renderHighchart({
      data <- etiket_sayilari()
      if (nrow(data) == 0) return(highcharter::highchart())

      data <- data[order(-data$cnt), ]

      highcharter::highchart() %>%
        highcharter::hc_chart(type = "bar") %>%
        highcharter::hc_title(text = NULL) %>%
        highcharter::hc_xAxis(
          categories = data$etiket_tr,
          labels = list(style = list(fontSize = "13px"))
        ) %>%
        highcharter::hc_yAxis(
          title = list(text = "Seçilme Sayısı"),
          min = 0
        ) %>%
        highcharter::hc_plotOptions(
          bar = list(
            borderWidth = 0, borderRadius = 4,
            dataLabels = list(enabled = TRUE, style = list(textOutline = "none", fontWeight = "bold"))
          )
        ) %>%
        highcharter::hc_add_series(name = "Seçilme", data = as.list(data$cnt), color = admin_grafik_renk$ana) %>%
        highcharter::hc_legend(enabled = FALSE) %>%
        highcharter::hc_credits(enabled = FALSE)
    })

    # Detaylı geri bildirim tablosu
    output$gb_detay_tablo <- DT::renderDT({
      display_data <- admin_gb_prepare_detay_table_data(gb_data()$tumu)
      if (nrow(display_data) == 0) return(admin_bos_tablo())

      DT::datatable(
        display_data,
        escape = FALSE,
        options = list(
          dom = 'frtip', pageLength = 15,
          ordering = TRUE, order = list(list(11, 'desc')),
          language = admin_turkish_dt_language,
          columnDefs = list(
            list(className = 'dt-center', targets = c(0, 2, 4, 9, 10, 11)),
            list(className = 'row-number-col', targets = 0),
            list(width = '40px', targets = c(0, 10)),
            list(width = '180px', targets = c(7, 8)),
            list(orderable = FALSE, targets = c(0, 10)),
            # Gizli sıralama sütunları
            list(visible = FALSE, targets = c(3, 5)),
            # Memnuniyet sütunu memn_sort'a göre sıralansın
            list(orderData = 3, targets = 2),
            # NPS sütunu nps_sort'a göre sıralansın
            list(orderData = 5, targets = 4)
          ),
          headerCallback = admin_dt_header_callback
        ),
        class = "admin-datatable", rownames = FALSE
      )
    })
}
