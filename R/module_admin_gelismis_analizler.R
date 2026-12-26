# Dosya Yolu: R/module_admin_gelismis_analizler.R
# Açıklama: Yönetici paneli - Genel Analiz modülünün "Gelişmiş Analizler" sekmesi.
#            İlk yanıt beğeni oranı, bugünkü istatistikler, model kullanım trendi,
#            saatlere göre yanıt süresi, söyleşi uzunluğu ve model dağılımı.

# ==============================================================================
# GELİŞMİŞ ANALİZLER SEKMESİ - UI VE GRAFİKLER
# ==============================================================================

#' Gelişmiş Analizler sekmesinin UI içeriğini oluşturur
admin_advanced_analytics_ui <- function(data, ns, create_metric_card, create_info_button, format_number) {

  first_response_like <- "-"
  if (nrow(data$first_response_success) > 0) {
    frs <- data$first_response_success
    total <- frs$first_likes[1] + frs$first_dislikes[1]
    if (total > 0) {
      first_response_like <- sprintf("%.1f%%", (frs$first_likes[1] / total) * 100)
    }
  }

  today_chats <- if (nrow(data$today_stats) > 0 && !is.na(data$today_stats$chats_today[1])) data$today_stats$chats_today[1] else 0
  today_ai <- if (nrow(data$today_stats) > 0 && !is.na(data$today_stats$ai_calls_today[1])) data$today_stats$ai_calls_today[1] else 0
  today_avg <- if (nrow(data$today_stats) > 0 && !is.na(data$today_stats$avg_response_today[1]))
    sprintf("%.1f sn", data$today_stats$avg_response_today[1]) else "-"

  tagList(
    div(
      class = "metrics-grid",
      create_metric_card("İlk Yanıt Beğeni Oranı", first_response_like,
        tooltip = "Her söyleşideki ilk YZ yanıtının beğenilme oranı."),
      create_metric_card("Bugünkü Söyleşi", format_number(today_chats),
        tooltip = "Bugün oluşturulan söyleşi sayısı."),
      create_metric_card("Bugünkü YZ Çağrısı", format_number(today_ai),
        tooltip = "Bugün yapılan YZ API çağrısı sayısı."),
      create_metric_card("Bugünkü Ortalama Yanıt", today_avg,
        tooltip = "Bugünkü ortalama YZ yanıt süresi.")
    ),
    fluidRow(
      column(
        width = 12,
        div(
          class = "analytics-card",
          div(
            class = "card-title-row",
            h4(class = "card-title", "Model Kullanım Trendi (Son 14 Gün)"),
            create_info_button("Son 14 gündeki model kullanım dağılımı.")
          ),
          highcharter::highchartOutput(ns("model_usage_trend_chart"), height = "320px")
        )
      )
    ),
    fluidRow(
      column(
        width = 12,
        div(
          class = "analytics-card",
          div(
            class = "card-title-row",
            h4(class = "card-title", "Saatlere Göre Ortalama Yanıt Süresi"),
            create_info_button("Günün saatlerine göre ortalama YZ yanıt süresi.")
          ),
          highcharter::highchartOutput(ns("avg_response_by_hour_chart"), height = "320px")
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
            h4(class = "card-title", "Söyleşi Uzunluğu Dağılımı"),
            create_info_button("Söyleşilerin mesaj sayısına göre dağılımı.")
          ),
          highcharter::highchartOutput(ns("chat_length_dist_chart"), height = "320px")
        )
      ),
      column(
        width = 6,
        div(
          class = "analytics-card",
          div(
            class = "card-title-row",
            h4(class = "card-title", "Model Dağılımı"),
            create_info_button("Kullanılan modellerin dağılımı.")
          ),
          highcharter::highchartOutput(ns("model_distribution_chart"), height = "320px")
        )
      )
    )
  )
}

#' Gelişmiş Analizler grafiklerini kaydeder
admin_advanced_analytics_outputs <- function(output, analytics_data_fn, format_turkish_date) {

  # Model kullanım trendi (çizgi grafik, çoklu seri)
  output$model_usage_trend_chart <- admin_renderHighchart({
    data <- analytics_data_fn()$model_usage_trend
    if (nrow(data) == 0) return(highcharter::highchart())

    dates <- sort(unique(data$usage_date))
    date_labels <- sapply(dates, format_turkish_date)

    # Renk döngüyle üretilmez: ilk beş model sabit seri rengini alır, kalanlar "Diğer"
    data$cnt <- as.numeric(data$cnt)
    data$ModelUsed <- as.character(data$ModelUsed)
    data$ModelUsed[!nzchar(trimws(data$ModelUsed))] <- NA_character_
    toplamlar <- sort(tapply(data$cnt, data$ModelUsed, sum), decreasing = TRUE)
    one_cikan <- head(names(toplamlar), length(admin_grafik_renk$seri))

    hc <- highcharter::highchart() %>%
      highcharter::hc_chart(type = "spline") %>%
      highcharter::hc_title(text = NULL) %>%
      highcharter::hc_xAxis(categories = date_labels) %>%
      highcharter::hc_yAxis(
        title = list(text = "Kullanım Sayısı")
      ) %>%
      highcharter::hc_plotOptions(
        spline = list(
          marker = list(enabled = TRUE, radius = 4), lineWidth = 2,
          states = list(hover = list(lineWidth = 2.5))
        )
      ) %>%
      highcharter::hc_tooltip(
        shared = TRUE
      ) %>%
      highcharter::hc_legend() %>%
      highcharter::hc_credits(enabled = FALSE)

    for (i in seq_along(one_cikan)) {
      model <- data[data$ModelUsed %in% one_cikan[i], , drop = FALSE]
      gunluk <- lapply(dates, function(d) sum(model$cnt[model$usage_date %in% d]))
      hc <- hc %>% highcharter::hc_add_series(
        name = htmltools::htmlEscape(one_cikan[i]), data = gunluk, color = admin_grafik_renk$seri[i]
      )
    }
    kalan <- data[!data$ModelUsed %in% one_cikan, , drop = FALSE]
    if (nrow(kalan)) {
      kalan$ModelUsed[is.na(kalan$ModelUsed) | !nzchar(trimws(kalan$ModelUsed))] <- "Model belirtilmemiş"
      noktalar <- lapply(dates, function(d) {
        gun <- kalan[kalan$usage_date %in% d, , drop = FALSE]
        if (!nrow(gun)) return(list(y = 0, kirilim = ""))
        birlesik <- tapply(gun$cnt, gun$ModelUsed, sum, na.rm = TRUE)
        birlesik <- sort(birlesik, decreasing = TRUE)
        ayrinti <- sprintf("%s: %s", htmltools::htmlEscape(names(birlesik)), as.numeric(birlesik))
        list(y = sum(gun$cnt, na.rm = TRUE), kirilim = paste(ayrinti, collapse = "<br/>"))
      })
      hc <- hc %>% highcharter::hc_add_series(
        name = if ("Diğer" %in% one_cikan) "Diğer (toplam)" else "Diğer",
        data = noktalar, color = admin_grafik_renk$diger,
        tooltip = list(pointFormat = "{series.name}: <b>{point.y}</b><br/>{point.kirilim}<br/>")
      )
    }
    hc
  })

  # Saatlere göre ortalama yanıt süresi (alan grafik)
  output$avg_response_by_hour_chart <- admin_renderHighchart({
    data <- analytics_data_fn()$avg_response_by_hour
    if (nrow(data) == 0) return(highcharter::highchart())

    data <- data[order(data$hour_num), ]
    data$avg_duration <- round(data$avg_duration, 2)

    highcharter::highchart() %>%
      highcharter::hc_chart(type = "areaspline") %>%
      highcharter::hc_title(text = NULL) %>%
      highcharter::hc_xAxis(
        categories = sprintf("%02d:00", data$hour_num),
        labels = list(step = 2)
      ) %>%
      highcharter::hc_yAxis(
        title = list(text = "Ort. Yanıt Süresi (sn)"), allowDecimals = TRUE
      ) %>%
      highcharter::hc_plotOptions(
        areaspline = list(marker = list(enabled = TRUE, radius = 3), lineWidth = 2.5)
      ) %>%
      highcharter::hc_add_series(
        name = "Ort. Süre", data = data$avg_duration, color = admin_grafik_renk$ana,
        fillOpacity = 0.12
      ) %>%
      highcharter::hc_tooltip(
        valueSuffix = " sn"
      ) %>%
      highcharter::hc_legend(enabled = FALSE) %>%
      highcharter::hc_credits(enabled = FALSE)
  })

  # Söyleşi uzunluğu dağılımı (sıralı kovalar, tek tonlu sütun)
  output$chat_length_dist_chart <- admin_renderHighchart({
    data <- analytics_data_fn()$chat_length_distribution
    if (nrow(data) == 0) return(highcharter::highchart())

    bucket_order <- c("1-2 mesaj", "3-5 mesaj", "6-10 mesaj", "11-20 mesaj", "20+ mesaj")
    shiny::validate(shiny::need(all(data$length_bucket %in% bucket_order) &&
      all(is.finite(data$chat_count) & data$chat_count >= 0), "Söyleşi dağılımı verileri eksik."))
    adet <- vapply(bucket_order, function(k) sum(as.numeric(data$chat_count[data$length_bucket == k])), numeric(1))
    if (sum(adet) == 0) return(highcharter::highchart())
    oran <- round(100 * adet / sum(adet), 1)

    highcharter::highchart() %>%
      highcharter::hc_chart(type = "column") %>%
      highcharter::hc_title(text = NULL) %>%
      highcharter::hc_xAxis(categories = as.list(bucket_order)) %>%
      highcharter::hc_yAxis(title = list(text = "Söyleşi Sayısı"), min = 0) %>%
      highcharter::hc_plotOptions(column = list(borderWidth = 0, borderRadius = 4)) %>%
      highcharter::hc_add_series(
        name = "Söyleşi", color = admin_grafik_renk$ana,
        data = lapply(seq_along(adet), function(i) list(y = unname(adet[i]), oran = unname(oran[i])))
      ) %>%
      highcharter::hc_tooltip(pointFormat = "<b>{point.y}</b> söyleşi (%{point.oran})") %>%
      highcharter::hc_legend(enabled = FALSE) %>%
      highcharter::hc_credits(enabled = FALSE)
  })

  # Model dağılımı (sıralı tek tonlu yatay çubuk)
  output$model_distribution_chart <- admin_renderHighchart({
    data <- analytics_data_fn()$model_performance
    if (nrow(data) == 0) return(highcharter::highchart())
    ham_ad <- as.character(data$ModelUsed)
    ham_ad[is.na(ham_ad) | !nzchar(trimws(ham_ad))] <- "Model belirtilmemiş"
    birlesik <- tapply(as.numeric(data$total_count), ham_ad, sum, na.rm = TRUE)
    birlesik <- sort(birlesik, decreasing = TRUE)
    modeller <- names(birlesik)
    adet <- as.numeric(birlesik)
    toplam <- sum(adet)
    pay <- admin_yuzde_metni(adet, toplam)

    highcharter::highchart() %>%
      highcharter::hc_chart(type = "bar") %>%
      highcharter::hc_title(text = NULL) %>%
      highcharter::hc_xAxis(categories = as.list(htmltools::htmlEscape(modeller))) %>%
      highcharter::hc_yAxis(title = list(text = "Çağrı Sayısı"), min = 0) %>%
      highcharter::hc_plotOptions(
        bar = list(borderWidth = 0, borderRadius = 4, dataLabels = list(enabled = TRUE, inside = FALSE, crop = FALSE, overflow = "allow"))
      ) %>%
      highcharter::hc_add_series(
        name = "Kullanım", color = admin_grafik_renk$ana,
        data = lapply(seq_along(adet), function(i) list(y = adet[i], pay = htmltools::htmlEscape(pay[i])))
      ) %>%
      highcharter::hc_tooltip(pointFormat = if (is.finite(toplam) && toplam > 0) {
        "<b>{point.y}</b> çağrı ({point.pay})"
      } else "<b>{point.y}</b> çağrı") %>%
      highcharter::hc_legend(enabled = FALSE) %>%
      highcharter::hc_credits(enabled = FALSE)
  })
}
