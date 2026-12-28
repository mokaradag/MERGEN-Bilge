# R/module_saved_chats.R
# Kayıtlı Söyleşiler: başlıkta arama, gün/ay grupları, sayfalama ve silme.

savedChatsUI <- function(id) {
  ns <- NS(id)

  mb_liste_sayfasi(
    "Kayıtlı Söyleşiler",
    div(
      class = "mb-liste-araclar",
      mb_liste_arama(textInput(
        ns("search_chats"),
        label = tags$span(class = "sr-only", "Başlıklarda ara"),
        placeholder = "Başlıklarda ara"
      )),
      tags$button(
        type = "button",
        class = "btn mb-sessiz-btn mb-arama-ac",
        title = "Tüm söyleşi içeriklerinde tam metin araması yapar",
        onclick = "if(window.openChatSearchModal) window.openChatSearchModal();",
        "İçerikte ara"
      ),
      div(
        class = "mb-liste-araclar-son",
        mb_ikon_dugmesi(ns("refresh_saved_chats"), "arrows-rotate", "Yenile"),
        actionButton(ns("clear_all_chats"), "Tümünü temizle",
                     class = "mb-sessiz-btn mb-sessiz-btn-tehlike")
      )
    ),
    mb_sayfalama_ui(ns),
    uiOutput(ns("saved_chats_list"))
  )
}

savedChatsServer <- function(id, saved_chats) {
  moduleServer(id, function(input, output, session) {
    
    ns <- session$ns
    
    chats_per_page <- 30
    current_page <- reactiveVal(1)
    
    # Reactive values
    load_chat_trigger <- reactiveVal()
    delete_chat_trigger <- reactiveVal()
    clear_all_trigger <- reactiveVal(0)
    refresh_trigger <- reactiveVal(0)

    observeEvent(input$load_chat_id, {
      # Sohbet kartı tıklamasını doğrudan reactiveVal'e aktar.
      # eventReactive gecikmesi/önceki değer riski olmadan güncel ID taşınır.
      # Her tıklama yeni bir olaydır: reactiveVal aynı değeri yuttuğu için önce
      # sıfırlanır; aynı karta yeniden tıklamak (ör. başarısız okuma sonrası)
      # yeni bir yükleme başlatır.
      load_chat_trigger(NULL)
      load_chat_trigger(input$load_chat_id)
    }, ignoreInit = TRUE)

	
	    empty_meta <- function() {
      data.frame(
        chat_id = character(),
        title = character(),
        title_lower = character(),
        timestamp = as.POSIXct(character()),
        message_count = integer(),
        month_key = character(),
        month_label = character(),
        stringsAsFactors = FALSE
      )
    }

    cached_meta <- reactiveVal(empty_meta())
    zaman_onbellegi <- new.env(hash = TRUE, parent = emptyenv())

    # Saat dilimi sabiti - DB'deki zaman damgaları Istanbul zamanında saklanır
    TARGET_TZ <- "Europe/Istanbul"

    parse_timestamp <- function(value) {
      if (inherits(value, "POSIXt")) {
        # Ortak etkinlik dönüştürücüsü: ODBC'nin UTC etiketli değeri İstanbul
        # duvar saati olarak yeniden yorumlanır; yerel Sys.time() gerçek andır ve
        # olduğu gibi kalır (sıralama anahtarı tüm ekranlarla aynı düzlemde).
        sn <- if (exists("mergen_chat_activity_seconds", mode = "function", inherits = TRUE)) {
          mergen_chat_activity_seconds(value)
        } else as.numeric(as.POSIXct(format(value, "%Y-%m-%d %H:%M:%S"), tz = TARGET_TZ))
        # Eksik (NA) an önceki gibi NA kalır (Sys.time() geri dönüşüne düşmez).
        return(if (is.finite(sn)) as.POSIXct(sn, origin = "1970-01-01", tz = TARGET_TZ) else as.POSIXct(NA_character_, tz = TARGET_TZ))
      }
      if (is.numeric(value)) {
        return(as.POSIXct(value, origin = "1970-01-01", tz = TARGET_TZ))
      }
      if (is.character(value) && nzchar(value)) {
        parsed <- suppressWarnings(as.POSIXct(value, tz = TARGET_TZ))
        if (is.na(parsed)) {
          parsed <- suppressWarnings(as.POSIXct(value, format = "%d.%m.%Y - %H:%M", tz = TARGET_TZ))
        }
        if (is.na(parsed)) {
          parsed <- suppressWarnings(as.POSIXct(value, format = "%Y-%m-%d %H:%M:%S", tz = TARGET_TZ))
        }
        if (!is.na(parsed)) {
          return(parsed)
        }
      }
      Sys.time()
    }

    month_map <- c(
      "January" = "Ocak",
      "February" = "Şubat",
      "March" = "Mart",
      "April" = "Nisan",
      "May" = "Mayıs",
      "June" = "Haziran",
      "July" = "Temmuz",
      "August" = "Ağustos",
      "September" = "Eylül",
      "October" = "Ekim",
      "November" = "Kasım",
      "December" = "Aralık"
    )

    # Ay etiketini locale farklarından etkilenmeden üret
    build_month_labels <- function(timestamps) {
      raw_month_names <- format(timestamps, "%B")
      translated_month_names <- unname(month_map[raw_month_names])

      fallback_idx <- is.na(translated_month_names) | !nzchar(translated_month_names)
      translated_month_names[fallback_idx] <- raw_month_names[fallback_idx]

      paste0(translated_month_names, " ", format(timestamps, "%Y"))
    }

    # Arama doğrudan input$search_chats ile süzülür. Kullanılmayan bir değeri
    # 300 ms'de bir örnekleyen sürekli zamanlayıcı (her oturumda boşta CPU) kaldırıldı.
    observeEvent(input$search_chats, {
      current_page(1)  # Reset to first page on search
    })
    
	    observeEvent(saved_chats(), {
      chats <- saved_chats()

      if (is.null(chats) || length(chats) == 0) {
        zaman_onbellegi <<- new.env(hash = TRUE, parent = emptyenv())
        cached_meta(empty_meta())
        return()
      }

      ids <- names(chats)
      titles <- vapply(chats, function(chat) chat$title %||% "Söyleşi", character(1))
      # Zaman damgası söyleşi başına önbellekten okunur: arka planda yayımlanan
      # binlerce söyleşilik listede tek bir mesaj (sayfa gizliyken de) tüm
      # damgaları yeniden ayrıştırmaz; yalnızca ham değeri değişen söyleşi
      # ayrıştırılır. Silinen söyleşilerin kayıtları yeni önbelleğe taşınmaz.
      onceki <- zaman_onbellegi
      yeni_onbellek <- new.env(hash = TRUE, parent = emptyenv())
      timestamps <- vapply(seq_along(chats), function(i) {
        raw <- chats[[i]]$last_message_timestamp
        if (!length(raw) || is.na(raw[1]) || (is.character(raw) && !nzchar(trimws(raw[1])))) {
          raw <- chats[[i]]$timestamp
        }
        if (!length(raw) || is.na(raw[1])) return(as.numeric(parse_timestamp(NULL)))
        anahtar <- ids[[i]]
        gecerli_anahtar <- !is.na(anahtar) && nzchar(anahtar)
        kayit <- if (gecerli_anahtar) get0(anahtar, envir = onceki, inherits = FALSE) else NULL
        if (is.null(kayit) || !identical(kayit$ham, raw)) {
          kayit <- list(ham = raw, sayi = as.numeric(parse_timestamp(raw)))
        }
        if (gecerli_anahtar) assign(anahtar, kayit, envir = yeni_onbellek)
        kayit$sayi
      }, numeric(1))
      zaman_onbellegi <<- yeni_onbellek

      timestamps <- as.POSIXct(timestamps, origin = "1970-01-01", tz = TARGET_TZ)

      message_counts <- vapply(chats, function(chat) as.integer(chat$message_count %||% 0L), integer(1))

      month_keys <- format(timestamps, "%Y-%m")
      month_labels <- build_month_labels(timestamps)

      meta <- data.frame(
        chat_id = ids,
        title = titles,
        title_lower = tolower(titles),
        timestamp = timestamps,
        message_count = message_counts,
        month_key = month_keys,
        month_label = month_labels,
        stringsAsFactors = FALSE
      )

      meta <- meta[order(meta$timestamp, decreasing = TRUE), , drop = FALSE]
      rownames(meta) <- NULL
      cached_meta(meta)
    }, ignoreNULL = FALSE)
	
    # FIX #2: Escape regex special characters in search
    escape_regex <- function(string) {
      gsub("([\\[\\]\\{\\}\\(\\)\\*\\+\\?\\.\\^\\$\\|\\\\])", "\\\\\\1", string)
    }
    
    # FIX #2: Search from entire list, not just paginated
	filtered_saved_chats <- reactive({
        meta <- cached_meta()
        refresh_trigger()
        search_term <- input$search_chats

        if (nrow(meta) == 0) {
          return(meta)
        }

        if (!is.null(search_term) && nchar(search_term) > 0) {
          escaped_term <- escape_regex(search_term)
          matches <- tryCatch({
            grepl(escaped_term, meta$title, ignore.case = TRUE, perl = TRUE)
          }, error = function(e) {
            rep(FALSE, nrow(meta))
          })

          if (!any(matches)) {
            # `fixed = TRUE` iken `ignore.case` YOK SAYILIR (R uyarı verir ve arama
            # sessizce büyük/küçük harf duyarlı olur); düz eşleşme küçültülerek yapılır.
            matches <- grepl(tolower(search_term), tolower(meta$title), fixed = TRUE)
          }

          meta <- meta[matches, , drop = FALSE]
        }

        meta
	})

    # Paginated chats
	paginated_chats <- reactive({
        meta <- filtered_saved_chats()
        if (nrow(meta) == 0) return(meta)

        start_idx <- (current_page() - 1) * chats_per_page + 1
        start_idx <- max(1, start_idx)
        end_idx <- min(start_idx + chats_per_page - 1, nrow(meta))

        meta[start_idx:end_idx, , drop = FALSE]
	})
    
    total_pages <- reactive({
      meta <- filtered_saved_chats()
      if (nrow(meta) == 0) {
        return(0L)
      }
      ceiling(nrow(meta) / chats_per_page)
    })

    observeEvent(filtered_saved_chats(), {
      meta <- filtered_saved_chats()
      total <- if (nrow(meta) == 0) 0L else ceiling(nrow(meta) / chats_per_page)
      if (total == 0) {
        current_page(1)
      } else if (current_page() > total) {
        current_page(total)
      }
    })
    
    observeEvent(input$first_page, {
      current_page(1)
    })
    
    observeEvent(input$last_page, {
      if (total_pages() > 0) {
        current_page(total_pages())
      }
    })
    
    observeEvent(input$prev_page, {
      if (current_page() > 1) {
        current_page(current_page() - 1)
      }
    })
    
    observeEvent(input$next_page, {
      if (current_page() < total_pages()) {
        current_page(current_page() + 1)
      }
    })
    
    output$page_info <- renderText({
      if (total_pages() == 0) "" else sprintf("Sayfa %d / %d", current_page(), total_pages())
    })
    outputOptions(output, "page_info", suspendWhenHidden = FALSE)
    observe(mb_sayfalama_guncelle(current_page(), total_pages()))

    # Bugünün söyleşileri ayrı grupta, geri kalanı ay grubunda gösterilir.
    istanbul_gun <- mb_istanbul_gun_reaktif(session, simdi_fn = Sys.time)
    grup_anahtari <- function(meta, bugun) {
      gun_str <- format(meta$timestamp, "%Y-%m-%d", tz = TARGET_TZ)
      ay <- ifelse(is.na(meta$month_key) | !nzchar(meta$month_key), "diger", meta$month_key)
      ifelse(!is.na(gun_str) & gun_str == bugun, "bugun", ay)
    }

    soylesi_satiri <- function(satir, tarih) {
      baslik <- satir$title
      tags$li(
        class = "mb-liste-satir saved-chat-card",
        `data-chat-id` = satir$chat_id,
        tags$button(
          type = "button", class = "mb-liste-ac", title = baslik,
          onclick = mb_girdi_olayi(ns("load_chat_id"), satir$chat_id),
          baslik
        ),
        span(class = "mb-liste-bilgi", paste(satir$message_count, "mesaj")),
        span(class = "mb-liste-bilgi", tarih),
        tags$button(
          type = "button", class = "mb-ikon-btn mb-ikon-btn-sil",
          title = "Söyleşiyi sil", `aria-label` = paste("Söyleşiyi sil:", baslik),
          onclick = mb_girdi_olayi(ns("delete_chat_request"), satir$chat_id),
          icon("trash-can")
        )
      )
    }

    output$saved_chats_list <- renderUI({
      chats_meta <- paginated_chats()
      filtered_meta <- filtered_saved_chats()

      if (nrow(chats_meta) == 0) {
        if (nzchar(input$search_chats %||% "")) {
          return(mb_bos_durum("magnifying-glass", "Sonuç bulunamadı",
                              "Başlığında bu ifade geçen kayıtlı söyleşi yok. İçerikte ara ile mesaj metinlerine de bakabilirsiniz."))
        }
        return(mb_bos_durum("comments", "Henüz kayıtlı söyleşi yok",
                            "Yeni bir söyleşi başlattığınızda mevcut söyleşiniz otomatik olarak kaydedilir."))
      }

      gruplar <- grup_anahtari(chats_meta, istanbul_gun())
      tum_gruplar <- grup_anahtari(filtered_meta, istanbul_gun())
      tarihler <- mb_kisa_tarih(chats_meta$timestamp, simdi = Sys.time())

      tagList(lapply(unique(gruplar), function(grup) {
        sira <- which(gruplar == grup)
        if (length(sira) == 0L) return(NULL)
        baslik <- if (identical(grup, "bugun")) {
          "Bugün"
        } else if (identical(grup, "diger")) {
          "Diğer"
        } else {
          etiket <- chats_meta$month_label[sira[1]]
          if (is.na(etiket) || !nzchar(etiket)) "Diğer" else etiket
        }
        tagList(
          mb_liste_grup_basligi(baslik, sum(tum_gruplar == grup, na.rm = TRUE)),
          tags$ul(
            class = "mb-liste",
            lapply(sira, function(i) soylesi_satiri(chats_meta[i, ], tarihler[i]))
          )
        )
      }))
    })

    outputOptions(output, "saved_chats_list", suspendWhenHidden = FALSE)
    
    # Handle delete request
    observeEvent(input$delete_chat_request, {
      req(input$delete_chat_request)
      chat_id <- input$delete_chat_request
      
      meta <- cached_meta()
      match_idx <- match(chat_id, meta$chat_id)
      chat_title <- if (!is.na(match_idx)) meta$title[match_idx] else "Bu söyleşi"
      
      # Sade onay: soru başlığı, tek satır sonuç; önce İptal, sonra kırmızı Sil.
      showModal(modalDialog(
        title = "Söyleşi silinsin mi?",
        tags$p(class = "modal-lead", paste0("'", chat_title, "' kalıcı olarak silinir.")),
        footer = tagList(
          modalButton("İptal"),
          actionButton(ns("confirm_delete_chat"), "Sil", class = "btn-danger",
                      `data-chat-id` = chat_id)
        ),
        size = "s",
        easyClose = TRUE
      ))
    })
    
    observeEvent(input$confirm_delete_chat, {
      chat_id <- input$delete_chat_request
      removeModal()
      # Her onay yeni bir olaydır: doğrulanamayan silmenin aynı kimlikle yeniden
      # denenmesi, özdeş reactiveVal yazımı yutulmasın diye önce sıfırlanır.
      delete_chat_trigger(NULL)
      delete_chat_trigger(chat_id)
      # Başarı bildirimi silme doğrulandıktan sonra sunucu gözlemcisinden gelir.
    })
    
    observeEvent(input$clear_all_chats, {
      if (nrow(filtered_saved_chats()) > 0) {
        showModal(modalDialog(
          title = "Tüm söyleşiler silinsin mi?",
          tags$p(class = "modal-lead", "Kayıtlı tüm söyleşileriniz kalıcı olarak silinir. Bu işlem geri alınamaz."),
          footer = tagList(
            modalButton("İptal"),
            actionButton(ns("confirm_clear_all_chats"), "Tümünü sil", class = "btn-danger")
          ),
          size = "s",
          easyClose = TRUE
        ))
      } else {
        showToast(session, "Temizlenecek söyleşi yok.", "info")
      }
    })
    
    observeEvent(input$confirm_clear_all_chats, {
      removeModal()
      clear_all_trigger(clear_all_trigger() + 1)
      current_page(1)  # Reset to first page
    })
    
    observeEvent(input$refresh_saved_chats, {
      tam_listeyi_iste <- session$userData$mergen_saved_chats_full_request
      if (is.function(tam_listeyi_iste) && !isTRUE(session$userData$saved_chats_full_loaded)) {
        tam_listeyi_iste("saved_chats")
        showToast(session, "Söyleşi listesi yükleniyor.", "info")
        return()
      }
      refresh_trigger(refresh_trigger() + 1)
      showToast(session, "Söyleşiler yenilendi.", "info")
    })
    
    # Public refresh method
    refresh <- function() {
      refresh_trigger(refresh_trigger() + 1)
    }
    
    return(
      list(
        load_chat_id = load_chat_trigger,
        delete_chat_id = delete_chat_trigger,
        clear_all_chats_trigger = clear_all_trigger,
        refresh = refresh
      )
    )

  })
}