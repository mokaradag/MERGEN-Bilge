# R/module_stt.R

sttUI <- function(id) {
  ns <- NS(id)
  tagList(
    uiOutput(ns("stt_modal_container"))
  )
}

sttServer <- function(id, parent_session, settings) {
  moduleServer(id, function(input, output, session) {
    ns <- session$ns

    set_stt_modal_active_js <- function(active) {
      active_js <- if (isTRUE(active)) "true" else "false"

      shinyjs::runjs(sprintf(
        "
        (function() {
          if (window.Shiny && typeof window.Shiny.setInputValue === 'function') {
            window.Shiny.setInputValue('stt_modal_active', %s, {priority: 'event'});
          } else {
            console.warn('[STT] Shiny.setInputValue hazır değil; stt_modal_active atlandı');
          }
        })();
        ",
        active_js
      ))
    }

    # Elle düzenleme senkronizasyonu, yalnızca son sunucu push'undan bu kadar
    # zaman geçtiyse uygulanır (bkz. flush_completed_stt_chunks). Bu, istemcinin
    # henüz yansıtmadığı KENDİ push'umuzu yanlışlıkla "elle düzenleme" sanıp
    # üzerine yazma riskini (ardışık hızlı parça birleştirme yarışını) önler;
    # gerçek elle düzenlemeler tipik olarak bundan çok daha uzun sürer.
    STT_EDIT_SYNC_GRACE_SEC <- 0.4
    # Onayla/Durdur sonrası kayıtçının stop() olayı TEK bir final ses parçası
    # daha gönderebilir (henüz dispatch edilmemiş bir segment); bu parçanın
    # kapıda (accept_chunks kapalıyken) sessizce düşmemesi için kısa, sınırlı
    # bir bekleme uygulanır.
    STT_FINAL_CHUNK_GRACE_MS <- 5000

    rv <- reactiveValues(
      transcription_history = "", # Sunucu otoriter biriktirilmiş metin (issue #3)
      transcribe_gen = 0L,        # Çeviri jetonu: bayat asenkron sonuçları eler
      is_recording = FALSE,
      accept_chunks = FALSE, # Kilit mekanizması
      next_chunk_seq = 1L,
      next_append_seq = 1L,
      pending_stt_chunks = 0L,
      completed_stt_chunks = list(),
      accept_after_pending = FALSE,
      expect_final_chunk = FALSE, # Kayıtçının stop() sonrası TEK final parçası için bütçe
      last_pushed_value = "",     # Sunucunun textarea'ya en son yazdığı değer
      last_push_time = NULL       # O son yazımın zamanı (elle düzenleme tespiti için)
    )

    final_text <- reactiveVal("")
    onceki_ret <- tekrar_jetonu <- NULL

    # YETKİ: istemcinin kayıt durumu (toggle/audio_chunk) yetki değildir. STT
    # yalnızca canlı, doğrulanmış oturum kimliğiyle açılır ve her gönderimden
    # önce yeniden denetlenir; kimlik süre dolumu/değişimiyle düşebilir.
    kimlik_oturumu <- parent_session %||% session
    stt_yetkili <- function() {
      ud <- tryCatch(kimlik_oturumu$userData, error = function(e) NULL)
      if (!is.environment(ud) || !isTRUE(ud$auth_initialized)) return(FALSE)
      uid <- suppressWarnings(as.integer(as.character(ud$user_id %||% 0L)[1]))
      isTRUE(!is.na(uid) && uid > 0L)
    }

    # Kimlik kaybında/değişiminde kabul kilitlenir, uçuştaki sonuçlar ve kuyruk
    # düşer, kayıt penceresi kapanır: sonraki yetkili deneme start_session()
    # ile tarayıcı kaydedicisini baştan kurar (yarım kalmış "Devam et" olmaz).
    # Gecikmeli initSTT yalnızca kendi açılışına aittir; kilit ya da yeni açılış
    # jetonu ilerletir, bayat geri çağrı başka sahibin modalında mikrofonu açmaz.
    stt_acilis_jetonu <- 0L
    temizleme_jetonu <- NULL
    mikrofon_bekliyor <- FALSE
    # Kilitten sonra yeni açılışa kadar kuyrukta bekleyen onay yayınlanmaz;
    # modal yalnızca STT açtıysa kapatılır (başka diyaloglara dokunulmaz).
    stt_kilitli <- FALSE
    stt_modal_acik <- FALSE
    # Kimlik dönemi iptal işareti: kilit, dönemin işaret dosyasını oluşturur;
    # o dönemde kuyruğa giren çeviri işi ses göndermeden biter.
    iptal_koku <- tempfile("stt_iptal_")
    kimlik_donemi <- 0L
    iptal_dosyasi <- function(donem) paste0(iptal_koku, "_", donem)
    # Oturum bitince kuyruktaki işler de iptal edilir; işaretler, onları
    # okuyabilecek son iş bittikten sonra silinir.
    ucustaki_is <- 0L
    oturum_bitti <- FALSE
    iptal_isaretlerini_temizle <- function() {
      if (isTRUE(oturum_bitti) && ucustaki_is == 0L) unlink(Sys.glob(paste0(iptal_koku, "_*")))
    }
    session$onSessionEnded(function() {
      oturum_bitti <<- TRUE
      if (ucustaki_is > 0L) try(file.create(iptal_dosyasi(kimlik_donemi)), silent = TRUE)
      iptal_isaretlerini_temizle()
    })
    stt_kilitle <- function() {
      # İşaret ve dönem yalnız kilide GİRİŞTE ilerler: kilitliyken yeni iş
      # gönderilmez, tekrarlanan red her seferinde yeni işaret dosyası açmaz.
      if (!isTRUE(stt_kilitli)) {
        try(file.create(iptal_dosyasi(kimlik_donemi)), silent = TRUE)
        kimlik_donemi <<- kimlik_donemi + 1L
      }
      stt_acilis_jetonu <<- stt_acilis_jetonu + 1L
      stt_kilitli <<- TRUE
      rv$is_recording <- FALSE
      rv$accept_chunks <- FALSE
      rv$transcribe_gen <- isolate(rv$transcribe_gen) + 1L
      # Önceki sahibin metni ve bekleyen onayı yeni kimliğe taşınmaz; kuyruk
      # sıfırlaması accept_after_pending'i de kapatır (gecikmeli onay yayınlamaz).
      rv$transcription_history <- ""
      onceki_ret <<- tekrar_jetonu <<- NULL
      final_text("")
      reset_stt_queue()
      try(shinyjs::runjs(sprintf("window.STT_Client && window.STT_Client.stopAndCleanup('%s');", id)),
          silent = TRUE)
      if (isTRUE(stt_modal_acik)) {
        stt_modal_acik <<- FALSE
        try(set_stt_modal_active_js(FALSE), silent = TRUE)
        try(removeModal(session = session), silent = TRUE)
      }
      invisible(NULL)
    }

    if (exists("mergen_session_on_owner_change", mode = "function", inherits = TRUE)) {
      kanca_kaldir <- mergen_session_on_owner_change(kimlik_oturumu, function(neden) {
        shiny::isolate(stt_kilitle())
      })
      session$onSessionEnded(kanca_kaldir)
    }

    # Biriktirilmiş metni metin alanına yazar (tek nokta).
    push_transcription <- function(value) {
      rv$transcription_history <- value
      rv$last_pushed_value <- value
      rv$last_push_time <- Sys.time()
      updateTextAreaInput(session, "transcribed_text", value = value)
    }

    reset_stt_queue <- function() {
      rv$next_chunk_seq <- 1L
      rv$next_append_seq <- 1L
      rv$pending_stt_chunks <- 0L
      rv$completed_stt_chunks <- list()
      rv$accept_after_pending <- FALSE
      rv$accept_failed <- FALSE
      rv$onay <- NULL
      rv$duraklama <- NULL
      rv$expect_final_chunk <- FALSE
      rv$last_pushed_value <- ""
      rv$last_push_time <- NULL
    }

    # Kullanıcı, sunucunun son gönderdiği metinden FARKLI bir değeri metin
    # alanına elle yazmış olabilir (ör. Durdur sırasında bir düzeltme
    # yaptıysa). Bir STT parçası biriktirilmiş metne eklenmeden ÖNCE bu elle
    # yapılan düzenleme sunucu geçmişine senkronize edilir; aksi halde geç
    # gelen bir parça bu düzeltmenin üzerine yazardı.
    sync_manual_edit_if_settled <- function() {
      live_text <- as.character(isolate(input$transcribed_text) %||% "")[1]
      last_pushed <- as.character(isolate(rv$last_pushed_value) %||% "")[1]
      if (is.na(live_text) || is.na(last_pushed) || identical(live_text, last_pushed)) {
        return(invisible(NULL))
      }

      last_push_time <- isolate(rv$last_push_time)
      grace_elapsed <- is.null(last_push_time) ||
        as.numeric(difftime(Sys.time(), last_push_time, units = "secs")) >= STT_EDIT_SYNC_GRACE_SEC
      if (!grace_elapsed) {
        return(invisible(NULL))
      }

      rv$transcription_history <- live_text
      rv$last_pushed_value <- live_text
      invisible(NULL)
    }

    flush_completed_stt_chunks <- function() {
      sync_manual_edit_if_settled()

      repeat {
        key <- as.character(isolate(rv$next_append_seq))
        completed <- isolate(rv$completed_stt_chunks)
        if (!key %in% names(completed)) break

        clean_text <- completed[[key]]
        completed[[key]] <- NULL
        rv$completed_stt_chunks <- completed
        rv$next_append_seq <- isolate(rv$next_append_seq) + 1L

        if (is.null(clean_text) || length(clean_text) == 0L) next
        clean_text <- as.character(clean_text)[1]
        if (is.na(clean_text) || !nzchar(clean_text)) next

        # BİRİKTİRME: taban her zaman sunucu otoriter geçmiştir; metin alanının
        # gecikmeli round-trip değeri değildir. Bu, konuşup durup tekrar
        # konuşulduğunda ilk parçanın silinmesini ve paralel STT dönüşlerinde
        # parça sırasının bozulmasını önler.
        base <- as.character(isolate(rv$transcription_history) %||% "")[1]
        if (is.na(base)) base <- ""
        sep <- if (nzchar(base) && !grepl("\\s$", base)) " " else ""
        push_transcription(paste0(base, sep, clean_text))
      }
    }

    finish_accept <- function(hata = FALSE) shiny::withReactiveDomain(session, {
      # Gönder'e basılmadan önceki kayıplar da ilk onayı durdurur.
      if (hata) rv$accept_failed <- TRUE
      if (!isTRUE(isolate(rv$accept_after_pending))) return(invisible(NULL))
      if (!is.null(isolate(rv$onay)) || isolate(rv$pending_stt_chunks) > 0L) return(invisible(NULL))
      rv$duraklama <- NULL
      if (isTRUE(isolate(rv$accept_failed))) {
        rv$accept_failed <- rv$accept_after_pending <- rv$expect_final_chunk <- FALSE
        rv$onay <- NULL
        shinyjs::enable("accept_btn")
        shinyjs::enable("onceki_btn")
        updateActionButton(session, "accept_btn", label = "Gönder", icon = character(0))
        mikrofon_bekliyor <<- TRUE
        duraklat()
        shinyjs::enable("toggle_record_btn")
        showNotification("Ses tamamlanamadı. Göndermeden önce metni kontrol edin.", type = "error")
        return(invisible(NULL))
      }
      # Onay akışında otoriter metin sunucu geçmişidir. Accept anında elle
      # düzenlenmiş metin bu geçmişe yazılır; beklenen STT callback'leri de aynı
      # geçmişe append eder. Böylece textarea round-trip'i gecikse bile beklenen
      # son parçalar gönderilen metinden düşmez.
      # Yayından hemen önce canlı kimlik yeniden denetlenir.
      if (!stt_yetkili() || isTRUE(stt_kilitli)) {
        stt_kilitle()
        return(invisible(NULL))
      }
      text_to_send <- trimws(as.character(isolate(rv$transcription_history) %||% "")[1])
      if (is.na(text_to_send)) text_to_send <- ""
      rv$accept_after_pending <- FALSE
      stt_modal_acik <<- FALSE
      set_stt_modal_active_js(FALSE)
      removeModal(session = session)
      if (nzchar(text_to_send)) {
        final_text(text_to_send)
      }
    })

    mikrofonu_baslat <- function() {
      if (!mikrofon_bekliyor || !stt_modal_acik || !isTRUE(isolate(rv$is_recording)) || !stt_yetkili()) return()
      mikrofon_bekliyor <<- FALSE
      session$sendCustomMessage("initSTT", list(
        barsId = ns("stt_bars"), timerId = ns("stt_timer"), nsPrefix = id
      ))
    }

    start_session <- function(reddedilen = NULL) {
      if (!stt_yetkili()) {
        stt_kilitle()
        showNotification("Sesli giriş için oturum kimliği doğrulanmalıdır.", type = "warning", duration = 6)
        return(invisible(FALSE))
      }
      stt_acilis_jetonu <<- stt_acilis_jetonu + 1L
      temizleme_jetonu <<- NULL
      acilis_jetonu <- stt_acilis_jetonu
      onceki_ret <<- reddedilen
      tekrar_jetonu <<- NULL
      final_text("")
      stt_kilitli <<- FALSE
      rv$transcription_history <- ""
      rv$transcribe_gen <- isolate(rv$transcribe_gen) + 1L
      rv$is_recording <- TRUE
      rv$accept_chunks <- TRUE
      reset_stt_queue()

      # 1. Ayarlardan persona bilgisini al (eski kimlikler normalleştirilir)
      chars <- tryCatch(get_characters_data(), error = function(e) NULL)
      selected_id <- normalize_character_id(settings$selected_character)

      char_info <- NULL
      if (!is.null(chars) && !is.null(chars$styles)) {
        for (c in chars$styles) {
          if (c$id == selected_id) {
            char_info <- c
            break
          }
        }
        if (is.null(char_info)) char_info <- chars$styles[[1]]
      } else {
        # Yedek: varsayılan persona (Emre) bilgisi
        char_info <- list(
          display_name = "EMRE ONAT",
          image = "characters/avatar/emre/avatar.png"
        )
      }

      # 2. Font Boyutu Sınıfını Belirle
      current_font <- settings$font_size %||% "medium"
      font_class <- switch(current_font,
                           "small" = "stt-font-small",
                           "medium" = "stt-font-medium",
                           "large" = "stt-font-large",
                           "xlarge" = "stt-font-xlarge",
                           "stt-font-medium")

      # Sade pencere: başlık + tek satır açıklama, persona ve ses çubuklu durum
      # satırı, metin alanı; alt satırda kayıt eylemleri solda, "İptal" ve
      # "Gönder" sağda. Ses düzeyi beş çubukla gösterilir (dalga çizimi yok).
      showModal(modalDialog(
        id = ns("stt_modal"),
        title = "Sesli giriş",
        footer = tagList(
          div(
            class = "modal-footer-aside stt-kayit-eylemleri",
            actionButton(ns("toggle_record_btn"), "Durdur", icon = icon("stop"), class = "btn-stt-record recording"),
            actionButton(ns("clear_btn"), "Temizle", class = "btn-stt-clear"),
            if (!is.null(onceki_ret)) actionButton(ns("onceki_btn"), "Önceki metni getir", class = "btn-stt-clear")
          ),
          actionButton(ns("dismiss_btn"), "İptal", class = "btn-stt-cancel"),
          actionButton(ns("accept_btn"), "Gönder", class = "btn-stt-confirm")
        ),
        size = "m",
        easyClose = FALSE,
        fade = TRUE,
        class = "stt-modal-dialog",

        tags$p(class = "modal-lead", "Konuşun; sözleriniz metne dönüşür. Göndermeden önce düzenleyebilirsiniz."),

        # Durum satırı: persona, ses çubukları, durum ve süre
        div(
          class = "stt-visualizer-wrapper",
          # Persona görseli yoksa kırık resim yerine yalnız ad görünür
          tags$img(src = char_info$image, class = "stt-avatar", alt = "",
                   onerror = "this.hidden = true;"),
          tags$span(class = "stt-char-name", char_info$display_name),
          tags$span(id = ns("stt_bars"), class = "stt-cubuklar", `aria-hidden` = "true",
                    tags$i(), tags$i(), tags$i(), tags$i(), tags$i()),
          tags$span(id = ns("stt_status"), class = "stt-status recording", role = "status", "Mikrofon açılıyor"),
          tags$span(id = ns("stt_timer"), class = "stt-sure", "00:00")
        ),

        div(
          class = "stt-editor-container",
          div(class = font_class, # Font sınıfı buraya uygulanır
              textAreaInput(
                ns("transcribed_text"),
                label = NULL,
                value = "",
                placeholder = "Konuşmanız burada metne dönüşecek…",
                width = "100%",
                rows = 6,
                resize = "vertical"
              )
          )
        )
      ))

      # STT modalının açık olduğunu uygulama geneline bildir
      stt_modal_acik <<- TRUE
      set_stt_modal_active_js(TRUE)

      # JS Client'ı başlat (yalnızca bu açılış hâlâ geçerli ve kimlik yetkiliyse)
      mikrofon_bekliyor <<- TRUE
      shinyjs::delay(500, {
        if (identical(acilis_jetonu, stt_acilis_jetonu)) mikrofonu_baslat()
      })
    }

    # Temizle Butonu: hem metin alanını hem de sunucu otoriter geçmişi sıfırla.
    # Jeton artırılır ki uçuşta olan (henüz dönmemiş) çeviriler temizlenen metne
    # geri eklenmesin.
    observeEvent(input$clear_btn, {
      if (isTRUE(rv$accept_after_pending)) return()
      tekrar_jetonu <<- NULL
      rv$transcribe_gen <- isolate(rv$transcribe_gen) + 1L
      reset_stt_queue()
      if (!mikrofon_bekliyor) {
        temizleme_jetonu <<- paste0("temiz-", rv$transcribe_gen)
        shinyjs::runjs(sprintf("window.STT_Client.clearRecording('%s', '%s');", id, temizleme_jetonu))
      }
      push_transcription("")
    })

    # Aynı sözleri içeren yeni kayıt bağımsızdır. Yalnız açık seçim eski kimliği taşır.
    observeEvent(input$onceki_btn, {
      if (isTRUE(rv$accept_after_pending)) return()
      if (!isTRUE(stt_modal_acik) || stt_kilitli || !stt_yetkili() || is.null(onceki_ret)) return()
      if (nzchar(input$transcribed_text %||% "") || nzchar(rv$transcription_history) ||
          rv$pending_stt_chunks > 0L) {
        showNotification("Önceki metin yalnız boş alana getirilebilir.", type = "warning")
        return()
      }
      tekrar_jetonu <<- onceki_ret$jeton
      push_transcription(onceki_ret$metin)
    })

    duraklat <- function(jeton = NULL) {
      # İstemcide aynı anda en fazla üç kayıt okunabilir. Her jeton tek kullanımlıktır.
      if (!mikrofon_bekliyor) rv$duraklama <- c(rv$duraklama, jeton)
      rv$is_recording <- FALSE
      rv$accept_chunks <- FALSE
      updateActionButton(session, "toggle_record_btn", label = "Devam et", icon = icon("microphone"))
      shinyjs::runjs(sprintf("$('#%s').removeClass('recording').addClass('paused');", ns("toggle_record_btn")))
      if (!mikrofon_bekliyor) shinyjs::runjs(sprintf("window.STT_Client.stopRecording('%s', %s);", id,
                             jsonlite::toJSON(jeton, auto_unbox = TRUE, null = "null")))
      shinyjs::runjs(sprintf("$('#%s').text('Duraklatıldı').removeClass('recording').addClass('paused');", ns("stt_status")))
      shinyjs::runjs(sprintf("$('.stt-visualizer-wrapper').addClass('paused-mode');"))
    }

    observeEvent(input$toggle_record_btn, {
      if (isTRUE(rv$accept_after_pending)) return()
      if (rv$is_recording) {
        # --- DURDURMA İŞLEMİ ---
        # Kayıtçının stop() sonrası tetiklenen 'stop' olayı, henüz dispatch
        # edilmemiş TEK bir final ses parçası daha gönderebilir (bkz.
        # observeEvent(input$audio_chunk) kapısı). Bu parçanın kapıda
        # sessizce düşmemesi için tek kullanımlık bir bütçe açılır.
        rv$expect_final_chunk <- !mikrofon_bekliyor
        # ÖNEMLİ: transcribe_gen VE kuyruk (next_chunk_seq/next_append_seq/
        # pending_stt_chunks/completed_stt_chunks) BİLEREK sıfırlanmaz.
        # Duraklatmadan önce dispatch edilmiş STT parçaları hâlâ AYNI kayıt
        # üretimine aittir; mergen_stt_transcribe_chunk() bir HTTP zaman
        # aşımıyla (MERGEN_STT_TIMEOUT_SEC) her zaman sonuçlanır, bu yüzden
        # kuyruk kilitlenme riski yoktur. Üretimi burada artırmak/kuyruğu
        # sıfırlamak, duraklatmadan hemen önce söylenen son parçanın veya tüm
        # cümlenin sessizce düşmesine yol açıyordu. Sıfırlama yalnızca
        # Temizle/İptal/Yeni Oturum akışlarında yapılır (kullanıcı bilerek
        # vazgeçtiği için).

        duraklat(paste("dur", stt_acilis_jetonu, as.integer(input$toggle_record_btn)[1], sep = "-"))
      } else {
        # --- BAŞLATMA İŞLEMİ (Devam et) ---
        if (!stt_yetkili()) {
          stt_kilitle()
          showNotification("Sesli giriş için oturum kimliği doğrulanmalıdır.", type = "warning", duration = 6)
          return(invisible(NULL))
        }
        # Kilitlenen açılış "Devam et" ile canlanmaz; yeni açılış start_session() ister.
        if (isTRUE(stt_kilitli)) return(invisible(NULL))
        # Okuma yeri açılmadan kayıtçı da yeni duraklama jetonu da oluşturma.
        if (length(rv$duraklama) >= 3L) {
          showNotification("Ses işleniyor. Biraz sonra devam edin.", type = "message")
          return(invisible(NULL))
        }
        # Duraklatma sırasında kullanıcı metin alanını elle düzenlemiş olabilir;
        # devam etmeden önce sunucu geçmişini görünen metinle eşitle. Duraklama
        # sırasında asenkron parça eklenmediği için metin alanı güvenilirdir.
        edited_text <- as.character(isolate(input$transcribed_text) %||% "")[1]
        if (is.na(edited_text)) edited_text <- ""
        rv$transcription_history <- edited_text
        rv$last_pushed_value <- edited_text
        rv$last_push_time <- Sys.time()

        rv$is_recording <- TRUE
        rv$accept_chunks <- TRUE # Kilidi aç

        updateActionButton(session, "toggle_record_btn", label = "Durdur", icon = icon("stop"))
        shinyjs::runjs(sprintf("$('#%s').removeClass('paused').addClass('recording');", ns("toggle_record_btn")))
        shinyjs::runjs(sprintf("$('#%s').text('Mikrofon açılıyor').removeClass('paused').addClass('recording');", ns("stt_status")))
        shinyjs::runjs(sprintf("$('.stt-visualizer-wrapper').removeClass('paused-mode');"))
        if (mikrofon_bekliyor) mikrofonu_baslat() else
          shinyjs::runjs(sprintf("window.STT_Client.startRecording('%s');", id))
      }
    })

    duraklama_paketi <- function(paket) {
      is.list(paket) && is.character(paket$token) && length(paket$token) == 1L &&
        paket$token %in% rv$duraklama
    }
    duraklamayi_tuket <- function(jeton) {
      kalan <- setdiff(rv$duraklama, jeton)
      rv$duraklama <- if (length(kalan)) kalan else NULL
      if (!length(kalan) && is.null(rv$onay)) rv$expect_final_chunk <- FALSE
    }

    observeEvent(input$audio_chunk, {
      req(input$audio_chunk)

      # Korumalı STT kimlik bilgisiyle gönderimden ÖNCE canlı kimlik şarttır.
      if (!stt_yetkili()) {
        stt_kilitle()
        return(NULL)
      }

      # Onaydan önce yola çıkmış tek düz paket, jetonlu son paketi tüketemez.
      paket <- input$audio_chunk
      # Önceki kodlama sürerken durdurulan kayıt kendi tek kullanımlık jetonuyla gelir.
      durdu <- duraklama_paketi(paket)
      olagan <- if (is.null(temizleme_jetonu)) !is.list(paket) else
        is.list(paket) && identical(paket$token, temizleme_jetonu)
      if (!is.list(paket) && !olagan) return(NULL)
      son <- !olagan && !durdu
      if (son) {
        if (!isTRUE(rv$accept_after_pending) || is.null(rv$onay) || !identical(paket$token, rv$onay)) return(NULL)
      } else if (!durdu && !isTRUE(rv$accept_chunks) && !isTRUE(rv$expect_final_chunk)) return(NULL)

      # Çeviri, gönderim anındaki üretim jetonu ile ilişkilendirilir; böylece
      # yeni oturum/temizle sonrası dönen bayat sonuçlar geçmişe eklenmez.
      chunk_b64 <- if (is.list(paket)) paket$veri else paket

      # SKALER ZORUNLU: istemci Shiny girdisi üzerinden DİZİ gönderebilir.
      # Boyut denetimi yalnızca ilk öğeyi ölçüyor, worker'a ise TÜM vektör
      # gidiyordu; sınır altındaki çok sayıda öğe MERGEN_STT_MAX_CHUNK_MB
      # sınırını aşabiliyordu.
      if (!is.character(chunk_b64) || length(chunk_b64) != 1L ||
          is.na(chunk_b64) || !nzchar(chunk_b64)) {
        showNotification("Geçersiz ses parçası.", type = "warning", duration = 6)
        return(NULL)
      }

      # Geçerli ve tek kullanımlık duruş, kesin ret halinde de tamamlanmıştır.
      if (durdu) duraklamayi_tuket(paket$token)
      api_url <- Sys.getenv("LOCAL_STT_ENDPOINT")
      api_model <- Sys.getenv("LOCAL_STT_MODEL")
      api_key <- trimws(Sys.getenv("LOCAL_STT_API_KEY", ""))
      if (!nzchar(api_key)) {
        api_key <- mb_api_key_get_effective_key_value(kimlik_oturumu, require_auth = TRUE)
      }
      if (!is.character(api_key) || length(api_key) != 1L ||
          is.na(api_key) || !nzchar(trimws(api_key))) {
        if (son) rv$onay <- NULL
        finish_accept(hata = TRUE)
        rv$expect_final_chunk <- FALSE
        if (isTRUE(rv$is_recording) && !isTRUE(rv$accept_after_pending)) duraklat()
        showNotification("Sesli giriş için geçerli bir API anahtarı bulunamadı.", type = "warning", duration = 6)
        return(NULL)
      }
      api_key <- trimws(api_key)

      # KABUL SINIRLARI: parça boyutu ve uçuştaki iş sayısı, worker'a
      # GÖNDERMEDEN ÖNCE denetlenir. Önceden her olay yeni bir future
      # başlatıyor ve boyut yalnızca worker base64'ü çözüp av_audio_convert
      # çalıştırdıktan SONRA denetleniyordu; büyük/sık parçalar gönderen bir
      # istemci future kuyruğunu, belleği ve ffmpeg süreçlerini tüketerek
      # Shiny worker havuzunu kilitleyebiliyordu.
      max_chunk_mb <- suppressWarnings(as.numeric(Sys.getenv("MERGEN_STT_MAX_CHUNK_MB", "8")))
      # `Inf` değeri `is.na()` denetimini geçiyor ve sonlu hiçbir parça sınırı
      # aşamıyordu: yapılandırılmış sınır tamamen devre dışı kalıyordu.
      if (!is.finite(max_chunk_mb) || max_chunk_mb <= 0) max_chunk_mb <- 8
      chunk_bytes <- nchar(chunk_b64, type = "bytes")
      if (is.na(chunk_bytes) || chunk_bytes > max_chunk_mb * 1024 * 1024) {
        if (son) rv$onay <- NULL
        finish_accept(hata = TRUE)
        cat("[STT] Parça boyut sınırını aştı; atlandı.\n")
        showNotification(
          "Ses parçası çok büyük olduğu için işlenmedi; konuşmanın bir bölümü eksik olabilir.",
          type = "warning",
          duration = 6
        )
        return(NULL)
      }

      max_pending <- suppressWarnings(as.integer(Sys.getenv("MERGEN_STT_MAX_PENDING_CHUNKS", "6")))
      if (is.na(max_pending) || max_pending <= 0L) max_pending <- 6L
      if (isolate(rv$pending_stt_chunks) >= max_pending) {
        if (son) rv$onay <- NULL
        finish_accept(hata = TRUE)
        cat("[STT] Uçuştaki parça sınırına ulaşıldı; parça atlandı.\n")
        showNotification(
          "Ses işleme kuyruğu dolu; bir parça atlandı ve metne eklenmedi.",
          type = "warning",
          duration = 6
        )
        return(NULL)
      }

      # BÜTÇE DOĞRULAMALARDAN SONRA TÜKETİLİR. Eskiden kapı geçildiği anda
      # sıfırlanıyordu: GEÇERSİZ bir `audio_chunk` (dizi/boş/çok büyük/kuyruk
      # dolu) erken dönerken bütçe zaten harcanmış oluyor, kayıtçının hemen
      # ardından gönderdiği GEÇERLİ final parça reddediliyor ve konuşmanın son
      # bölümü kayboluyordu.
      if (!durdu) rv$expect_final_chunk <- FALSE
      if (son) rv$onay <- rv$duraklama <- NULL
      if (is.list(paket) && identical(paket$ok, FALSE)) rv$accept_failed <- TRUE

      dispatch_gen <- isolate(rv$transcribe_gen)
      is_iptal_dosyasi <- iptal_dosyasi(kimlik_donemi)
      chunk_seq <- isolate(rv$next_chunk_seq)
      rv$next_chunk_seq <- chunk_seq + 1L
      rv$pending_stt_chunks <- isolate(rv$pending_stt_chunks) + 1L
      stt_timeout <- suppressWarnings(as.numeric(Sys.getenv("MERGEN_STT_TIMEOUT_SEC", "30")))
      if (is.na(stt_timeout) || stt_timeout <= 0) stt_timeout <- 30

      # AĞIR İŞ ARKA PLANDA: av dönüştürme + HTTP POST worker'a taşındı. Böylece
      # ana olay döngüsü bloklanmaz ve İptal/Onayla/Temizle/Durdur butonları
      # her zaman anında yanıt verir (issue #1).
      # tracked_future_promise() gönderim anında SENKRON hata verebilir (worker
      # havuzu yok). Yakalanmazsa artırılmış `pending_stt_chunks` sayacı hiç
      # azalmıyor ve tekrarlanan hatalar tüm slotları kalıcı olarak tüketiyordu.
      promise <- tryCatch(
      tracked_future_promise(
        task_fn = function() {
          mergen_stt_transcribe_chunk(chunk_b64, api_url, api_model, api_key, stt_timeout,
                                      iptal_dosyasi = is_iptal_dosyasi)
        },
        task_type = "stt_transcribe",
        session_token = session$token,
        dependency_mode = "explicit",
        globals = list(
          mergen_stt_transcribe_chunk = mergen_stt_transcribe_chunk,
          chunk_b64 = chunk_b64,
          api_url = api_url,
          api_model = api_model,
          api_key = api_key,
          stt_timeout = stt_timeout,
          is_iptal_dosyasi = is_iptal_dosyasi
        )
      ),
      error = function(e) {
        cat("[STT] Parça gönderimi başarısız:", conditionMessage(e), "\n")
        # Sessiz kayıp yerine görünür uyarı: kullanıcı aksi hâlde eksik metni
        # fark etmeden "Gönder" diyebiliyordu.
        showNotification(
          "Ses işleme başlatılamadı; bir parça metne eklenmedi.",
          type = "warning",
          duration = 6
        )
        NULL
      })

      if (is.null(promise)) {
        # Sıra boşluğu bırakılmaz: bu seq için BOŞ tamamlama kaydedilir.
        # Aksi hâlde flush_completed_stt_chunks() beklediği anahtarı hiç
        # göremiyor, next_append_seq o numarada kilitleniyor ve sonraki tüm
        # parçalar metin alanına hiç yazılmıyordu (kullanıcı konuşmaya devam
        # ediyor, hiçbir metin görmüyor, "Gönder" boş metin üretiyor).
        if (identical(dispatch_gen, isolate(rv$transcribe_gen))) {
          completed <- isolate(rv$completed_stt_chunks)
          completed[[as.character(chunk_seq)]] <- ""
          rv$completed_stt_chunks <- completed
          flush_completed_stt_chunks()
        }

        rv$pending_stt_chunks <- max(0L, isolate(rv$pending_stt_chunks) - 1L)
        finish_accept(hata = TRUE)
        return(NULL)
      }

      # Uçuştaki iş sayılır: oturum bittiyse iptal işaretlerini son iş siler.
      ucustaki_is <<- ucustaki_is + 1L
      promise <- promises::finally(promise, function() {
        ucustaki_is <<- ucustaki_is - 1L
        iptal_isaretlerini_temizle()
      })

      promise %...>% (function(clean_text) {
        # Yalnızca üretim (transcribe_gen) hâlâ aynıysa tamamlanma/sayaç
        # güncelle. Stale callback'ler (Temizle/İptal/Yeni Oturum ile
        # üretim artırılmış) yeni oturumun bekleyen sayacını azaltamaz.
        # NOT: Durdur (duraklatma) artık üretimi artırmaz/kuyruğu sıfırlamaz;
        # bu yüzden duraklatmadan önce dispatch edilmiş bir parça, sonuç
        # duraklatma sırasında/sonrasında gelse bile burada üretim eşleştiği
        # için METİN HER ZAMAN eklenir (canlı `accept_chunks` durumuna göre
        # boşaltılmaz). Bu, "Durdur"a basar basmaz uçuştaki son parçanın
        # sessizce kaybolmasını önler.
        if (identical(dispatch_gen, isolate(rv$transcribe_gen))) {
          clean_text <- as.character(clean_text %||% "")[1]
          if (is.na(clean_text)) clean_text <- ""
          completed <- isolate(rv$completed_stt_chunks)
          completed[[as.character(chunk_seq)]] <- clean_text
          rv$completed_stt_chunks <- completed
          flush_completed_stt_chunks()

          rv$pending_stt_chunks <- max(0L, isolate(rv$pending_stt_chunks) - 1L)
          finish_accept()
        }
        invisible(NULL)
      }) %...!% (function(e) {
        cat("[STT Error]", conditionMessage(e), "\n")
        if (identical(dispatch_gen, isolate(rv$transcribe_gen))) {
          completed <- isolate(rv$completed_stt_chunks)
          completed[[as.character(chunk_seq)]] <- ""
          rv$completed_stt_chunks <- completed
          flush_completed_stt_chunks()

          rv$pending_stt_chunks <- max(0L, isolate(rv$pending_stt_chunks) - 1L)
          finish_accept(hata = TRUE)
        }
        invisible(NULL)
      })

      invisible(NULL)
    })

    # Sessizlikte parça gelmez. Yalnız aynı onayın açık bitiş bildirimi geçerlidir.
    observeEvent(input$audio_final, {
      sonuc <- input$audio_final
      if (duraklama_paketi(sonuc)) {
        duraklamayi_tuket(sonuc$token)
        if (!isTRUE(sonuc$ok)) rv$accept_failed <- TRUE
      } else if (isTRUE(rv$accept_after_pending) && is.list(sonuc) && !is.null(rv$onay) && identical(sonuc$token, rv$onay)) {
        rv$onay <- NULL
        rv$expect_final_chunk <- FALSE
        finish_accept(hata = !isTRUE(sonuc$ok))
      }
    })

    observeEvent(input$accept_btn, {
      if (!stt_modal_acik || isTRUE(rv$accept_after_pending)) return()
      # Önceki sahibin kuyruktaki onayı kilitten sonra yeni kimlikle yayınlanmaz.
      if (!stt_yetkili() || isTRUE(stt_kilitli)) {
        stt_kilitle()
        return(invisible(NULL))
      }
      mikrofon_bekliyor <<- FALSE
      kabul_jetonu <- paste(stt_acilis_jetonu, as.integer(input$accept_btn)[1], sep = "-")
      accepted_text <- as.character(isolate(input$transcribed_text) %||% "")[1]
      if (is.na(accepted_text)) accepted_text <- ""
      rv$transcription_history <- accepted_text
      rv$last_pushed_value <- accepted_text
      rv$last_push_time <- Sys.time()
      rv$accept_chunks <- FALSE
      rv$accept_after_pending <- TRUE
      rv$expect_final_chunk <- isTRUE(rv$is_recording) || isTRUE(rv$expect_final_chunk) || !is.null(rv$duraklama)
      rv$is_recording <- FALSE
      updateActionButton(session, "accept_btn", label = "Metin hazırlanıyor...", icon = icon("spinner"))
      shinyjs::disable("accept_btn")
      shinyjs::disable("onceki_btn")
      flush_completed_stt_chunks()
      rv$onay <- if (rv$expect_final_chunk) kabul_jetonu else NULL
      if (rv$expect_final_chunk) {
        shinyjs::runjs(sprintf("window.STT_Client.finalize('%s', %s);", id, jsonlite::toJSON(kabul_jetonu, auto_unbox = TRUE)))
        shinyjs::delay(STT_FINAL_CHUNK_GRACE_MS, {
          if (identical(kabul_jetonu, isolate(rv$onay)) &&
              isTRUE(isolate(rv$accept_after_pending))) {
            shinyjs::runjs(sprintf("window.STT_Client.stopAndCleanup('%s');", id))
            rv$onay <- NULL
            finish_accept(hata = TRUE)
          }
        })
      } else {
        shinyjs::runjs(sprintf("window.STT_Client.stopAndCleanup('%s');", id))
        finish_accept()
      }
    })

    observeEvent(input$dismiss_btn, {
      # İptal bekleyen gecikmeli initSTT'yi de geçersiz kılar.
      stt_acilis_jetonu <<- stt_acilis_jetonu + 1L
      stt_modal_acik <<- FALSE
      rv$accept_chunks <- rv$is_recording <- FALSE
      set_stt_modal_active_js(FALSE)
      rv$transcribe_gen <- isolate(rv$transcribe_gen) + 1L
      reset_stt_queue()
      shinyjs::runjs(sprintf("window.STT_Client.stopAndCleanup('%s');", id))
      removeModal()
    })

    return(list(
      start_session = start_session,
      final_text = final_text,
      oturum_jetonu = function() tekrar_jetonu %||% stt_acilis_jetonu
    ))
  })
}
