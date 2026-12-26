# ==============================================================================
# Dosya Yolu: R/module_claude_code_sessions_ui.R
# Açıklama: Bilge Yolaç Oturumları sayfasının UI tanımı ve SAF HTML üreticileri.
#           Sunucu mantığı R/module_claude_code_sessions.R içindedir ve bu
#           dosyadaki saf satır/durum/zaman üreticilerini kullanır.
#
#           Tasarım sözleşmesi: tüm yüzeyler tema token'larıyla
#           (var(--color-surface), var(--color-text) vb.) stillendirilir;
#           koyu/açık tema desteği www/css/claude_code_sessions.css içindedir.
# ==============================================================================

claudeCodeSessionsUI <- function(id) {
  ns <- NS(id)

  # Durum sekmesi etiketi: ad + sunucudan gelen satır içi sayı (boşsa gizlenir).
  sekme <- function(etiket, sayi_id) {
    tagList(
      tags$span(etiket),
      textOutput(
        ns(sayi_id),
        inline = TRUE,
        container = function(...) tags$span(class = "mb-segmented-count", ...)
      )
    )
  }

  tagList(
    div(
      class = "claude-code-sessions-container",

      div(
        class = "chat-header settings-header-fixed",
        div(
          class = "chat-header-left",
          h4("Bilge Yolaç Oturumları", class = "page-title")
        ),
        div(
          class = "chat-header-right ccs-header-actions",
          actionButton(
            ns("refresh_sessions"),
            label = tagList(icon("arrows-rotate"), span(class = "btn-text", "Yenile")),
            class = "btn-modern chat-icon-btn ccs-refresh-btn",
            title = "Oturum listesini yenile",
            `aria-label` = "Oturum listesini yenile"
          ),
          actionButton(
            ns("goto_workbench"),
            label = tagList(icon("terminal"), span("Çalışma Alanı")),
            class = "btn-modern ccs-workbench-btn",
            title = "Bilge Yolaç çalışma alanına git",
            `aria-label` = "Çalışma alanına git"
          ),
          actionButton(
            ns("new_session"),
            label = tagList(icon("plus"), span("Yeni Oturum")),
            class = "btn-modern btn-primary ccs-new-session-btn",
            title = "Çalışma alanında yeni bir ajan oturumu başlat",
            `aria-label` = "Yeni oturum başlat"
          )
        )
      ),

      div(
        class = "ccs-page-body",

        div(
          class = "ccs-toolbar",
          div(
            class = "ccs-search",
            icon("magnifying-glass", class = "ccs-search-icon"),
            textInput(
              ns("filter_query"),
              label = "Oturum ara",
              value = "",
              placeholder = "Başlık veya klasör ara…"
            )
          ),
          # Durum sekmeleri yerel radyo grubudur: klavyeyle gezilir ve "Tümü"
          # her zaman yeniden seçilebilir (eski selectize "Tümü" kaybı oluşmaz).
          div(
            class = "mb-segmented ccs-status-tabs",
            radioButtons(
              ns("filter_status"),
              label = "Durum",
              choiceNames = list(
                sekme("Tümü", "count_all"),
                sekme("Devam edilebilir", "count_resumable"),
                tags$span("Tamamlandı"),
                tags$span("Durduruldu"),
                sekme("Başarısız", "count_failed"),
                sekme("Arşiv", "count_archived")
              ),
              choiceValues = list("", "resumable", "completed", "stopped", "failed", "archived"),
              selected = "",
              inline = TRUE
            )
          ),
          div(
            class = "ccs-toolbar-end",
            # Model listesi sunucu tarafında birikimli doldurulur; yerel select
            # "Tüm modeller" seçeneğini her zaman erişilebilir tutar.
            selectInput(
              ns("filter_model"),
              label = "Model",
              choices = c("Tüm modeller" = ""),
              selectize = FALSE
            ),
            selectInput(
              ns("filter_sort"),
              label = "Sırala",
              choices = c(
                "Son etkinlik" = "last_activity",
                "Oluşturma tarihi" = "created",
                "Çalıştırma sayısı" = "run_count"
              ),
              selected = "last_activity",
              selectize = FALSE
            )
          )
        ),

        uiOutput(ns("sessions_list"), class = "ccs-sessions-area"),

        div(
          class = "ccs-load-more-row",
          uiOutput(ns("load_more_ui"))
        )
      )
    )
  )
}

# ------------------------------------------------------------------------------
# SAF ÜRETİCİLER (sunucu modülü tarafından kullanılır)
# ------------------------------------------------------------------------------

# Oturum durumunu ton sınıfı + Türkçe etikete çevirir (saf fonksiyon).
# Sınıf adları hayalet seçici taramasının görebilmesi için AÇIK yazılır.
ccs_status_badge_info <- function(status, has_cli_id = FALSE, is_deleted = FALSE) {
  status <- as.character(status %||% "")[1]
  if (is.na(status)) status <- ""

  if (isTRUE(is_deleted)) {
    return(list(label = "Arşivlendi", class = "ccs-badge-archived"))
  }

  switch(
    status,
    "completed" = list(label = "Tamamlandı", class = "ccs-badge-success"),
    "failed" = list(label = "Başarısız", class = "ccs-badge-danger"),
    "stopped" = list(label = "Durduruldu", class = "ccs-badge-warning"),
    "active" = list(label = "Aktif", class = "ccs-badge-info"),
    list(label = "Bilinmiyor", class = "ccs-badge-muted")
  )
}

# Durum göstergesi: renkli nokta (dekoratif) + okunur etiket (saf fonksiyon).
ccs_status_dot <- function(rozet) {
  tags$span(
    class = paste("ccs-status", rozet$class),
    tags$span(class = "ccs-status-dot", `aria-hidden` = "true"),
    rozet$label
  )
}

# Zaman değerini kısa Türkçe göreli etikete çevirir (saf fonksiyon).
ccs_time_label <- function(x, now = Sys.time()) {
  if (is.null(x) || !length(x) || is.na(x[1])) {
    return("-")
  }

  zaman <- x[1]
  if (is.character(zaman)) {
    zaman <- tryCatch(
      as.POSIXct(zaman, tz = "Europe/Istanbul"),
      error = function(e) NA
    )
  }

  if (is.na(zaman)) {
    return(as.character(x[1]))
  }

  fark_sn <- as.numeric(difftime(now, zaman, units = "secs"))

  if (fark_sn < 0) fark_sn <- 0

  if (fark_sn < 60) {
    "az önce"
  } else if (fark_sn < 3600) {
    paste0(floor(fark_sn / 60), " dk önce")
  } else if (fark_sn < 86400) {
    paste0(floor(fark_sn / 3600), " sa önce")
  } else if (fark_sn < 7 * 86400) {
    paste0(floor(fark_sn / 86400), " gün önce")
  } else {
    format(zaman, "%d.%m.%Y")
  }
}

# Tek bir oturum kaydından liste satırı üretir (saf fonksiyon). Kullanıcı
# metinleri düz metin düğümü / öznitelik olarak verilir; htmltools kaçışlar
# (XSS sınırı). Satır tıklaması fare kısayoludur; klavye yolu eylem düğmeleridir.
ccs_session_row <- function(row, ns, resumable = NULL) {
  kayit_id <- suppressWarnings(as.integer(row$ClaudeSessionRecordID))
  baslik <- as.character(row$SessionTitle %||% "Adsız Oturum")[1]
  if (is.na(baslik) || !nzchar(baslik)) baslik <- "Adsız Oturum"
  klasor_yolu <- as.character(row$SourceWorkdir %||% row$Workdir %||% "")[1]
  if (is.na(klasor_yolu) || !nzchar(klasor_yolu)) klasor_yolu <- as.character(row$Workdir %||% "")[1]
  if (is.na(klasor_yolu)) klasor_yolu <- ""

  dosyali <- suppressWarnings(as.integer(row$RunsWithFiles %||% 0L)[1])
  run_sayisi <- suppressWarnings(as.integer(row$RunCount %||% 0L))
  if (!length(run_sayisi) || is.na(run_sayisi)) run_sayisi <- 0L
  silinmis <- isTRUE(as.logical(row$IsDeleted %||% FALSE)) ||
    identical(suppressWarnings(as.integer(row$IsDeleted %||% 0L)), 1L)

  cli_id <- as.character(row$ClaudeCliSessionID %||% "")[1]
  devam_edilebilir <- if (!is.null(resumable)) {
    isTRUE(resumable) && !silinmis && !is.na(cli_id) && nzchar(trimws(cli_id))
  } else {
    !is.na(cli_id) && nzchar(trimws(cli_id)) && !silinmis
  }

  rozet <- ccs_status_badge_info(row$Status, devam_edilebilir, silinmis)
  son_zaman <- row$LastRunAt %||% row$CreatedAt
  son_etkinlik <- ccs_time_label(son_zaman)

  set_input <- function(input_ad) {
    sprintf(
      "event.stopPropagation();var d=this.closest('details');if(d){var s=d.querySelector('summary');if(s&&d.contains(document.activeElement)){s.focus();}d.removeAttribute('open');}Shiny.setInputValue('%s', %d, {priority:'event'});",
      ns(input_ad),
      kayit_id
    )
  }

  ikon_dugme <- function(sinif, ikon, etiket, input_ad, ipucu = etiket) {
    tags$button(
      type = "button",
      class = paste("ccs-icon-btn", sinif),
      title = ipucu,
      onclick = set_input(input_ad),
      icon(ikon),
      tags$span(class = "sr-only", etiket)
    )
  }

  menu_ogesi <- function(sinif, ikon, etiket, input_ad) {
    tags$button(
      type = "button",
      class = paste("ccs-row-menu-item", sinif),
      onclick = set_input(input_ad),
      icon(ikon),
      tags$span(etiket)
    )
  }

  div(
    class = paste0("ccs-session-row", if (silinmis) " ccs-row-archived" else ""),
    `data-record-id` = kayit_id,
    role = "listitem",
    onclick = sprintf(
      "if(event.target.closest('button,summary,details')){return;}Shiny.setInputValue('%s', %d, {priority:'event'});",
      ns("session_open"),
      kayit_id
    ),

    div(
      class = "ccs-cell-main",
      div(class = "ccs-row-title", title = baslik, baslik),
      if (nzchar(klasor_yolu)) {
        div(
          class = "ccs-row-folder",
          title = klasor_yolu,
          icon("folder"),
          tags$span(klasor_yolu)
        )
      }
    ),
    div(class = "ccs-cell-status", ccs_status_dot(rozet)),
    div(
      class = "ccs-cell-runs", paste0(run_sayisi, " çalıştırma"),
      if (isTRUE(dosyali > 0L)) div(paste0(dosyali, " dosyalı"))
    ),
    div(
      class = "ccs-cell-time",
      title = as.character(son_zaman %||% "")[1],
      son_etkinlik
    ),

    div(
      class = "ccs-row-actions",
      ikon_dugme("ccs-open-btn", "eye", "Aç", "session_open", "Oturum detayını aç"),
      if (!silinmis) {
        ikon_dugme(
          "ccs-resume-btn", if (devam_edilebilir) "play" else "clock-rotate-left",
          if (devam_edilebilir) "Devam Et" else "Geçmişi yükle", "session_resume",
          if (devam_edilebilir) {
            "Devam edilebilir: çalışma alanında sürdür"
          } else {
            "Geçmişi çalışma alanına yükle"
          }
        )
      } else {
        ikon_dugme("ccs-restore-btn", "box-open", "Geri Yükle", "session_restore", "Arşivden çıkar")
      },
      # Seyrek ve geri alınması zor eylemler "Diğer" menüsünde durur.
      tags$details(
        class = "ccs-row-more",
        tags$summary(
          class = "ccs-icon-btn",
          title = "Diğer eylemler",
          icon("ellipsis"),
          tags$span(class = "sr-only", "Diğer eylemler")
        ),
        div(
          class = "ccs-row-menu",
          if (!silinmis) {
            menu_ogesi("ccs-archive-btn", "box-archive", "Arşivle", "session_archive")
          } else {
            menu_ogesi("ccs-delete-btn ccs-menu-danger", "trash", "Kalıcı Sil", "session_delete")
          }
        )
      )
    )
  )
}

# Boş/erişilemez durum kartları (saf fonksiyon).
ccs_sessions_empty_state <- function(type = "empty") {
  bilgi <- switch(
    type,
    "unavailable" = list(
      ikon = "database",
      baslik = "Kalıcı oturum tabloları henüz kurulmamış",
      metin = paste(
        "MB_ClaudeCode_Sessions / MB_ClaudeCode_Runs tabloları bulunamadı.",
        "Bilge Yolaç bellek-içi modda çalışmaya devam eder. Kurulum betiği:",
        "docs/sql/2026-07-bilge-yolac-sessions.sql (bkz. RUNBOOK.md)."
      )
    ),
    "auth" = list(
      ikon = "user-clock",
      baslik = "Kimlik doğrulama hazırlanıyor",
      metin = "Oturumlarınız kimlik doğrulama tamamlandığında listelenecek."
    ),
    list(
      ikon = "clock-rotate-left",
      baslik = "Henüz kayıtlı oturum yok",
      metin = paste(
        "Çalışma alanında bir komut çalıştırdığınızda oturum otomatik olarak",
        "burada saklanır; daha sonra inceleyebilir veya devam edebilirsiniz."
      )
    )
  )

  div(
    class = "ccs-empty-state",
    div(class = "ccs-empty-icon", icon(bilgi$ikon)),
    h4(class = "ccs-empty-title", bilgi$baslik),
    p(class = "ccs-empty-text", bilgi$metin)
  )
}

# Detay modalındaki tek çalıştırma zaman çizelgesi öğesi (saf fonksiyon).
ccs_run_timeline_item <- function(run_row) {
  durum <- as.character(run_row$Status %||% "")[1]
  rozet <- ccs_status_badge_info(durum)

  prompt_metin <- as.character(run_row$Prompt %||% "")[1]
  if (is.na(prompt_metin)) prompt_metin <- ""
  if (nchar(prompt_metin) > 400) {
    prompt_metin <- paste0(substr(prompt_metin, 1, 397), "...")
  }

  cikti_metin <- as.character(run_row$FinalOutput %||% "")[1]
  if (is.na(cikti_metin)) cikti_metin <- ""
  if (nchar(cikti_metin) > 700) {
    cikti_metin <- paste0(substr(cikti_metin, 1, 697), "...")
  }

  arac_sayisi <- 0L
  arac_json <- as.character(run_row$ToolUsesJson %||% "")[1]
  if (!is.na(arac_json) && nzchar(arac_json) && !identical(arac_json, "[]")) {
    arac_sayisi <- tryCatch(
      length(jsonlite::fromJSON(arac_json, simplifyVector = FALSE)),
      error = function(e) 0L
    )
  }

  dosya_json <- as.character(run_row$GeneratedDownloadsJson %||% "")[1]
  uretilen_dosyalar <- list()
  if (!is.na(dosya_json) && nzchar(dosya_json) && !identical(dosya_json, "[]")) {
    uretilen_dosyalar <- tryCatch(
      jsonlite::fromJSON(dosya_json, simplifyVector = FALSE),
      error = function(e) list()
    )
  }
  dosya_sayisi <- length(uretilen_dosyalar)

  # DurationSeconds sütunu eksikse as.numeric(NULL) -> numeric(0) ve if()
  # "argument is of length zero" ile detay modalını düşürüyordu.
  sure <- suppressWarnings(as.numeric(run_row$DurationSeconds %||% NA_real_)[1])

  # Üst bilgi: sessiz metin satırı (sıra, durum, süre, araç, dosya, zaman).
  meta <- function(metin) tags$span(class = "ccs-run-meta", metin)

  div(
    class = "ccs-run-item",
    div(
      class = "ccs-run-head",
      tags$span(class = "ccs-run-order", paste0("#", run_row$RunOrder %||% "?")),
      ccs_status_dot(rozet),
      if (!is.na(sure)) {
        # Türkçe ondalık ayırıcı
        meta(paste0(sub(".", ",", as.character(sure), fixed = TRUE), " sn"))
      },
      if (arac_sayisi > 0L) meta(paste0(arac_sayisi, " araç")),
      if (dosya_sayisi > 0L) meta(paste0(dosya_sayisi, " dosya")),
      meta(as.character(run_row$CreatedAt %||% ""))
    ),
    div(
      class = "ccs-run-block",
      tags$span(class = "ccs-run-label", "Komut"),
      div(class = "ccs-run-text", prompt_metin)
    ),
    if (nzchar(cikti_metin)) {
      div(
        class = "ccs-run-block",
        tags$span(class = "ccs-run-label", "Yanıt"),
        div(class = "ccs-run-text", cikti_metin)
      )
    },
    # Üretilen belgeler: kayıtlı oturum geri getirildiğinde oluşturulan
    # dosyalar ve bağlantıları görünür kalır. Ad kaçışlanır (XSS sınırı);
    # url uygulama tarafından üretilen kaynak yoludur (bilge_yolac_downloads).
    ccs_run_generated_files_ui(uretilen_dosyalar)
  )
}

# Bir çalıştırmanın ürettiği dosyaları indirilebilir bağlantı listesine çevirir
# (saf fonksiyon). Metin alanları htmlEscape'ten geçer; url zaten güvenli
# uygulama kaynak yoludur.
ccs_run_generated_files_ui <- function(files) {
  if (is.null(files) || !length(files)) {
    return(NULL)
  }

  ogeler <- lapply(files, function(dosya) {
    if (!is.list(dosya)) return(NULL)

    ad <- as.character(dosya$display_name %||% dosya$download_name %||% "")[1]
    if (is.na(ad) || !nzchar(ad)) ad <- "belge"
    boyut <- as.character(dosya$size_label %||% "")[1]
    url <- as.character(dosya$url %||% "")[1]

    etiket <- tagList(
      icon("file-arrow-down"),
      tags$span(class = "ccs-run-file-name", HTML(htmltools::htmlEscape(ad))),
      if (!is.na(boyut) && nzchar(boyut)) {
        tags$span(class = "ccs-run-file-size", HTML(htmltools::htmlEscape(boyut)))
      }
    )

    if (!is.na(url) && nzchar(url)) {
      tags$a(
        class = "ccs-run-file ccs-run-file-link",
        href = url,
        target = "_blank",
        rel = "noopener",
        download = NA,
        etiket
      )
    } else {
      tags$span(class = "ccs-run-file", etiket)
    }
  })

  div(
    class = "ccs-run-files",
    tags$span(class = "ccs-run-label", "Üretilen Belgeler"),
    div(class = "ccs-run-files-list", ogeler)
  )
}

# Oturum detayı modal içeriği (saf fonksiyon).
ccs_session_detail_content <- function(record, resume_ok = FALSE, project_ok = FALSE, checking = FALSE) {
  oturum <- record$session
  runs <- record$runs

  meta_satir <- function(etiket, deger) {
    deger <- as.character(deger %||% "")[1]
    if (is.na(deger) || !nzchar(deger)) return(NULL)
    div(
      class = "ccs-detail-meta-row",
      tags$dt(class = "ccs-detail-meta-label", etiket),
      tags$dd(class = "ccs-detail-meta-value", deger)
    )
  }

  tagList(
    if (isTRUE(checking)) {
      div(class = "ccs-detail-note", icon("circle-info"),
          tags$span("Dizinler doğrulanıyor. Şimdi yalnızca geçmişi yükleyebilirsiniz. Projeyi açmak için doğrulama bitince tekrar yükleyin."))
    } else if (isTRUE(resume_ok)) {
      div(
        class = "ccs-detail-note ccs-note-ok",
        icon("circle-check"),
        tags$span("Bu oturuma çalışma alanında devam edilebilir.")
      )
    } else {
      div(
        class = "ccs-detail-note ccs-note-warn",
        icon("circle-info"),
        tags$span(if (isTRUE(as.logical(oturum$IsDeleted))) {
          "Bu oturum arşivde. Yalnızca geçmiş görüntülenebilir."
        } else if (isTRUE(project_ok)) {
          "Geçmiş yüklenir. Takip soruları yeni bir CLI oturumu başlatır."
        } else {
          "Proje dizini doğrulanamadı. Yalnızca geçmiş görüntülenebilir."
        })
      )
    },
    tags$dl(
      class = "ccs-detail-meta",
      meta_satir("Proje dizini", oturum$SourceWorkdir %||% oturum$Workdir),
      meta_satir("Runtime dizini", oturum$RuntimeWorkdir),
      meta_satir("Model", oturum$ModelUsed),
      meta_satir("Çalışan model", oturum$RuntimeModel),
      meta_satir("Karakter", oturum$CharacterID),
      meta_satir("Oluşturma", oturum$CreatedAt),
      meta_satir("Son etkinlik", oturum$LastRunAt)
    ),
    h5(class = "ccs-detail-timeline-title", "Çalıştırmalar"),
    if (is.data.frame(runs) && nrow(runs) > 0L) {
      div(
        class = "ccs-run-timeline",
        lapply(seq_len(nrow(runs)), function(i) {
          ccs_run_timeline_item(as.list(runs[i, , drop = FALSE]))
        })
      )
    } else {
      p(class = "ccs-empty-text", "Bu oturumda kayıtlı çalıştırma yok.")
    }
  )
}
