# Dosya Yolu: R/module_admin_geri_bildirim_genel.R
# Açıklama: Yönetici paneli - Genel Analiz modülünün "Geri Bildirim" sekmesi.
#            Beğeni/beğenmeme istatistikleri, model bazlı geri bildirim tablosu,
#            geri bildirim trendi, yanıt uzunluğu ve süresi analizi.

# ==============================================================================
# GERİ BİLDİRİM SEKMESİ (GENEL ANALİZ İÇİNDEKİ) - UI VE GRAFİKLER
# ==============================================================================

#' Geri Bildirim sekmesinin UI içeriğini oluşturur
admin_feedback_ui <- function(data, ns, create_metric_card, create_info_button, format_number) {

  like_count <- 0
  dislike_count <- 0
  if (nrow(data$feedback_summary) > 0) {
    like_count <- sum(data$feedback_summary$cnt[data$feedback_summary$FeedbackType == "like"])
    dislike_count <- sum(data$feedback_summary$cnt[data$feedback_summary$FeedbackType == "dislike"])
  }

  satisfaction <- "N/A"
  total_fb <- like_count + dislike_count
  if (total_fb > 0) {
    satisfaction <- sprintf("%.1f%%", (like_count / total_fb) * 100)
  }

  tagList(
    div(
      class = "metrics-grid",
      create_metric_card("Beğeni Sayısı", format_number(like_count)),
      create_metric_card("Beğenmeme Sayısı", format_number(dislike_count)),
      create_metric_card("Memnuniyet Oranı", satisfaction)
    ),
    fluidRow(
      column(
        width = 12,
        div(
          class = "analytics-card",
          div(
            class = "card-title-row",
            h4(class = "card-title", "Modellere Göre Geri Bildirim"),
            create_info_button("Her model için beğeni, beğenmeme sayıları ve toplam yanıt sayısı.")
          ),
          div(class = "table-container", DT::DTOutput(ns("model_feedback_table")))
        )
      )
    ),
    fluidRow(
      column(
        width = 6,
        div(
          class = "analytics-card",
          div(
            class = "card-title-row",
            h4(class = "card-title", "Geri Bildirim Eğilimi (30 Gün)"),
            create_info_button("Son 30 gündeki günlük beğeni/beğenmeme trendi.")
          ),
          highcharter::highchartOutput(ns("feedback_trend_chart"), height = "300px")
        )
      ),
      column(
        width = 6,
        div(
          class = "analytics-card",
          div(
            class = "card-title-row",
            h4(class = "card-title", "Yanıt Uzunluğu ve Geri Bildirim"),
            create_info_button("Yanıt uzunluğuna göre geri bildirim dağılımı.")
          ),
          highcharter::highchartOutput(ns("response_length_feedback_chart"), height = "300px")
        )
      )
    ),
    fluidRow(
      column(
        width = 6,
        div(
          class = "analytics-card",
          div(
            class = "card-title-row",
            h4(class = "card-title", "Yanıt Süresi ve Geri Bildirim İlişkisi"),
            create_info_button("Yanıt süresine göre geri bildirim dağılımı.")
          ),
          highcharter::highchartOutput(ns("response_time_feedback_chart"), height = "300px")
        )
      ),
      column(
        width = 6,
        div(
          class = "analytics-card",
          div(
            class = "card-title-row",
            h4(class = "card-title", "Geri Bildirim Dağılımı"),
            create_info_button("Beğeni ve beğenmeme dağılımını gösterir.")
          ),
          uiOutput(ns("feedback_donut_chart"))
        )
      )
    )
  )
}

#' Geri Bildirim grafiklerini ve tablolarını kaydeder
admin_feedback_outputs <- function(output, analytics_data_fn, turkish_dt_language, format_turkish_date) {

  # Model geri bildirim tablosu
	output$model_feedback_table <- DT::renderDT({
	  data <- analytics_data_fn()$model_feedback
	  if (nrow(data) == 0) return(admin_bos_tablo())

	  data$row_num <- 1:nrow(data)
	  data$like_rate <- round(ifelse(data$total_responses > 0, (data$likes / data$total_responses) * 100, 0), 1)
	  data$dislike_rate <- round(ifelse(data$total_responses > 0, (data$dislikes / data$total_responses) * 100, 0), 1)

	  like_max <- max(data$likes, na.rm = TRUE)
	  dislike_max <- max(data$dislikes, na.rm = TRUE)

	  if (!is.finite(like_max) || like_max <= 0) like_max <- 1
	  if (!is.finite(dislike_max) || dislike_max <= 0) dislike_max <- 1

	  # Hücre içi çubuk: renk ve yazı tema sınıflarından gelir, yalnız genişlik değişir
	  bar_hucre <- function(deger, max_deger, tur_sinifi) {
		oran <- if (is.na(deger) || max_deger <= 0) 0 else round((deger / max_deger) * 100, 1)
		sprintf(
		  '<div class="admin-hucre-cubuk %s"><span class="admin-hucre-dolgu" style="width:%s%%;"></span><span class="admin-hucre-deger">%s</span></div>',
		  tur_sinifi, oran, admin_format_number(deger)
		)
	  }

	  data$likes_display <- vapply(data$likes, function(x) bar_hucre(x, like_max, "admin-hucre-olumlu"), character(1))
	  data$dislikes_display <- vapply(data$dislikes, function(x) bar_hucre(x, dislike_max, "admin-hucre-olumsuz"), character(1))

	  display_data <- data[, c(
		"row_num",
		"ModelUsed",
		"likes_display",
		"likes",
		"dislikes_display",
		"dislikes",
		"total_responses",
		"like_rate",
		"dislike_rate"
	  )]

	  colnames(display_data) <- c(
		"#",
		"Model",
		"Beğeni",
		"likes_sort",
		"Beğenmeme",
		"dislikes_sort",
		"Toplam Yanıt",
		"Beğeni Oranı (%)",
		"Beğenmeme Oranı (%)"
	  )

	  DT::datatable(
		display_data,
		escape = -c(3L, 5L),
		options = list(
		  dom = 'ftp',
		  pageLength = 10,
		  ordering = TRUE,
		  order = list(list(6, 'desc')),
		  language = turkish_dt_language,
		  columnDefs = list(
			list(className = 'dt-center', targets = c(0, 2, 4, 6, 7, 8)),
			list(className = 'row-number-col', targets = 0),
			list(width = '40px', targets = 0),
			list(width = '120px', targets = c(2, 4)),
			list(orderable = FALSE, targets = 0),
			list(visible = FALSE, targets = c(3, 5)),
			list(orderData = 3, targets = 2),
			list(orderData = 5, targets = 4)
		  ),
		  headerCallback = admin_dt_header_callback
		),
		class = "admin-datatable",
		rownames = FALSE
	  )
	})

  # Geri bildirim gruplu sütun grafik yardımcısı
  gruplu_sutun_grafik <- function(data, kategori_sutunu, bucket_order) {
    data[[kategori_sutunu]] <- factor(data[[kategori_sutunu]], levels = bucket_order)
    data <- data[order(data[[kategori_sutunu]]), ]
    data <- data[!is.na(data[[kategori_sutunu]]), ]
    if (nrow(data) == 0) return(highcharter::highchart())

    highcharter::highchart() %>%
      highcharter::hc_chart(type = "column") %>%
      highcharter::hc_title(text = NULL) %>%
      highcharter::hc_xAxis(
        categories = as.character(data[[kategori_sutunu]])
      ) %>%
      highcharter::hc_yAxis(
        title = list(text = "Geri Bildirim Sayısı")
      ) %>%
      highcharter::hc_plotOptions(column = list(borderWidth = 0)) %>%
      highcharter::hc_add_series(name = "Beğeni", data = data$likes, color = admin_grafik_renk$olumlu) %>%
      highcharter::hc_add_series(name = "Beğenmeme", data = data$dislikes, color = admin_grafik_renk$olumsuz) %>%
      highcharter::hc_tooltip(
        shared = TRUE
      ) %>%
      highcharter::hc_legend() %>%
      highcharter::hc_credits(enabled = FALSE)
  }

  # Yanıt süresi ve geri bildirim ilişkisi
  output$response_time_feedback_chart <- admin_renderHighchart({
    data <- analytics_data_fn()$response_time_feedback
    if (nrow(data) == 0) return(highcharter::highchart())
    gruplu_sutun_grafik(data, "duration_bucket", c("0-5 sn", "5-10 sn", "10-20 sn", "20+ sn"))
  })

  # Yanıt uzunluğu ve geri bildirim
  output$response_length_feedback_chart <- admin_renderHighchart({
    data <- analytics_data_fn()$response_length_feedback
    if (nrow(data) == 0) return(highcharter::highchart())
    gruplu_sutun_grafik(data, "length_bucket", c("Kısa (< 500)", "Orta (500-1500)", "Uzun (1500-3000)", "Çok Uzun (> 3000)"))
  })

  # Geri bildirim eğilimi (30 gün, alan grafik)
  output$feedback_trend_chart <- admin_renderHighchart({
    data <- analytics_data_fn()$feedback_trend
    if (nrow(data) == 0) return(highcharter::highchart())

    tek_nokta <- nrow(data) == 1

    data <- data[order(data$feedback_date), , drop = FALSE]
    data$date_label <- unname(vapply(data$feedback_date, format_turkish_date, character(1)))
    data$likes <- suppressWarnings(as.numeric(data$likes))
    data$dislikes <- suppressWarnings(as.numeric(data$dislikes))

    highcharter::highchart() %>%
      highcharter::hc_chart(type = "areaspline") %>%
      highcharter::hc_title(text = NULL) %>%
      highcharter::hc_xAxis(
        type = "category",
        categories = as.list(data$date_label)
      ) %>%
      highcharter::hc_yAxis(
        title = list(text = "Geri Bildirim Sayısı")
      ) %>%
      highcharter::hc_plotOptions(
        areaspline = list(
          marker = list(enabled = tek_nokta, radius = 4),
          lineWidth = 2
        )
      ) %>%
      highcharter::hc_add_series(
        name = "Beğeni",
        data = unname(data$likes),
        color = admin_grafik_renk$olumlu,
        marker = list(enabled = tek_nokta, radius = 4),
        fillOpacity = 0.12
      ) %>%
      highcharter::hc_add_series(
        name = "Beğenmeme",
        data = unname(data$dislikes),
        color = admin_grafik_renk$olumsuz,
        marker = list(enabled = tek_nokta, radius = 4),
        fillOpacity = 0.12
      ) %>%
      highcharter::hc_tooltip(
        shared = TRUE
      ) %>%
      highcharter::hc_legend() %>%
      highcharter::hc_credits(enabled = FALSE)
  })
}