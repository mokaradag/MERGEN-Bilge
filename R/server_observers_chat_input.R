# R/server_observers_chat_input.R
# Dosya Yolu: R/server_observers_chat_input.R
# Açıklama: Ana sohbet giriş alanı observer'ları.
# Mesaj gönderme, durdurma butonu, dosya yükleme, sesli giriş ve STT entegrasyonu burada işlenir.

#' Sohbet Giriş Gözlemcilerini Başlat
#' @description Ana sohbet giriş alanı observer'larını kurar
#' @param input Shiny input nesnesi
#' @param session Shiny session nesnesi
#' @param values Ana reaktif değerler
#' @param settings_data Ayarlar modülünden dönen reaktif ayarlar
#' @param stop_generation Durdurma sinyali reaktif değeri
#' @param active_request_id Aktif istek ID reaktif değeri
#' @param reset_chat_state Sohbet durumunu sıfırlama fonksiyonu
#' @param send_message Mesaj gönderme fonksiyonu
#' @param current_user_id Mevcut kullanıcı ID'si veya bunu döndüren provider fonksiyonu
#' @param file_manager_data Dosya yöneticisi modül verisi
#' @param session_files Oturum dosyaları reaktif değeri
#' @param file_to_add Dosya ekleme reaktif değeri
#' @param stt_data STT modül verisi
chatInputObserversInit <- function(input, session, values, settings_data,
                                    stop_generation, active_request_id,
                                    reset_chat_state, send_message,
                                    current_user_id, file_manager_data,
                                    session_files, file_to_add, stt_data, quick_action_skip_mcp = NULL) {

  # current_user_id parametresi artık sabit değer veya provider fonksiyonu olabilir.
  # Bu yardımcı her iki durumu da güvenli şekilde çözümler.
  resolve_chat_input_user_id <- function() {
    uid <- resolve_effective_user_id(
      session = session,
      current_user_id = current_user_id
    )
    if (is.na(uid)) uid <- 0L
    uid
  }

  # Etkin isteği durdurur (Durdur düğmesi ve etkin söyleşi silindiğinde aynı yol):
  # istek kimliği döner, stop_generation gözlemcisi gönderme durumunu bırakır.
  etkin_istegi_durdur <- function(dugmeden = FALSE) {
    if (isTRUE(values$is_sending) || isTRUE(values$typing)) {
      kimlik <- isolate(active_request_id())
      if (!is.null(kimlik) && identical(kimlik, session$userData$son_tamamlanan_akis)) {
        # Üretim bitti. Gezinme kilidi bırakır, Durdur ise yazı sırasını bozmaz.
        if (dugmeden) showToast(session, "Yanıt tamamlandı, kayıt sürüyor.", "info")
        else mergen_clear_request_state(session, active_request_id, kimlik, reset_chat_state, values)
        return(invisible(NULL))
      }
      cat("[STOP_BUTTON] Etkin istek durduruluyor\n")

      # Faz 6 (§5.10): İPTAL İŞÇİYE ULAŞMALIDIR. Geri çağrıyı atmak (aşağıdaki
      # active_request_id değişimi) işçiyi ÇALIŞMAYA DEVAM ETTİRİR; DB
      # bağlantısını ve işçi yuvasını tutar. Jeton artık OTURUM + istek kimliği
      # ile adlandırılır; başka bir oturumun aynı request_1 sayacına dokunamaz.
      #
      # Jeton YALNIZCA gerçekten bir PK isteği sahipse yazılır. Bu gözlemci her
      # gönderen/yazan istek için çalışır; normal sohbet/görsel isteklerinde
      # jetonun sahibi olan bir dağıtıcı YOKTUR ve hiçbir tamamlanma yolu onu
      # temizlemez — art arda durdurmalar süreç ömrü boyunca birer dosya
      # sızdırırdı.
      if (exists("mergen_pk_signal_cancel", mode = "function", inherits = TRUE) &&
          exists("mergen_pk_request_has_cancel_token", mode = "function", inherits = TRUE)) {
        # ARAMA HATASI TÜM DURDURMA AKIŞINI KİLİTLEMEZ. Yüklem sarmalanmamıştı;
        # hata yükseltirse gözlemci `stop_generation(TRUE)` ve istek kimliği
        # döndürmesine ULAŞMADAN düşüyor ve Durdur düğmesi o tıklamada ölü
        # görünüyordu — PK olmayan istekler dâhil.
        sahip_mi <- tryCatch(
          isTRUE(mergen_pk_request_has_cancel_token(session, kimlik)),
          error = function(e) FALSE
        )
        if (isTRUE(sahip_mi)) {
          try(mergen_pk_signal_cancel(kimlik, session = session), silent = TRUE)
        }
      }

      stop_generation(TRUE)
      active_request_id(paste0("cancelled_", as.numeric(Sys.time())))
    }
    invisible(NULL)
  }
  session$userData$mergen_etkin_istegi_durdur <- etkin_istegi_durdur

  observeEvent(input$send_stop_btn, {
    session$sendCustomMessage("stopTTSPlayback", list(reason = "stop_button"))
    etkin_istegi_durdur(dugmeden = TRUE)
  }, ignoreInit = TRUE)

  # İstemcinin iyimser (bekleyen) balonu yalnızca sunumdur; kabul/ret kararı
  # burada verilir. Sonuç, işleyicinin HER çıkış yolunda (erken ret, hata,
  # normal dönüş) tam bir kez bildirilir. Kabul ölçütü bu çağrının kullanıcı
  # mesajını gerçekten eklemesidir: mesaj eklendikten sonraki bir hata "ret"
  # sayılmaz (aksi halde istemci metni geri yükler ve yeniden gönderim mesajı
  # çoğaltır). Kabulde eklenen mesajın kimliği döner; istemci bekleyen balonu
  # metinle değil bu kimlikle eşler.
  # Aynı istemci kimliğiyle yeniden teslim edilen istem ikinci kez işlenmez;
  # ilk sonucu yeniden bildirilir. Oturum kapsamlı ve sınırlıdır (son 32 kimlik).
  islenen_istemler <- list()
  sesli_ret <- NULL
  sesli_sira <- 0L
  # Aynı oturumda sahip değişince (ya da kimlik/yetki düşünce) önceki sahibin
  # sonuçlanmamış istemleri istemcide metni geri yüklenmeden düşer; yeni
  # sahibin girdisine eski sahibin istemi taşınmaz. Kimlik önbelleği sıfırlanır.
  # Sıfırlama bildirimi yeni kimlik neslini taşır; istemci sonraki istemlere
  # bu nesli ekler. Nesli eski olan istem (önceki sahip altında yazılıp
  # sıfırlamadan önce yola çıkmış) send_message'a ulaşmadan reddedilir.
  kimlik_nesli <- function() {
    n <- suppressWarnings(as.integer(tryCatch(session$userData$kimlik_nesli, error = function(e) NULL) %||% 0L)[1])
    if (is.na(n)) 0L else n
  }
  if (exists("mergen_session_on_owner_change", mode = "function", inherits = TRUE)) {
    mergen_session_on_owner_change(session, function(neden) {
      islenen_istemler <<- list()
      sesli_ret <<- NULL
      try(session$sendCustomMessage("mergenBekleyenIstemSifirla", list(neden = neden, nesil = kimlik_nesli())), silent = TRUE)
    })
  }
  sonucu_sakla <- function(kimlik, sonuc) {
    islenen_istemler[[kimlik]] <<- sonuc
    if (length(islenen_istemler) > 32L) {
      bitenler <- vapply(islenen_istemler, is.list, logical(1))
      islenen_istemler[[which(bitenler)[1]]] <<- NULL
    }
  }
  istemi_isle <- function(istem) {
    # Nesne (adlandırılmış liste) olmayan yük alan erişiminde hata verip oturumu
    # kapatabilirdi; reddedilir. Boş metinli nesne (yalnız dosya istemi) geçerlidir.
    if (!is.list(istem) || is.null(names(istem))) return(invisible(NULL))
    # Alanlar TAM adla okunur: `$` kısmi eşleşmesi (ör. client_id_hint) başka
    # bir istemin önbellekteki sonucunu yinelemesin. Yalnız tek, eksiksiz metin
    # kimlik sayılır.
    istem_kimligi <- istem[["client_id", exact = TRUE]]
    if (!is.character(istem_kimligi) || length(istem_kimligi) != 1L || is.na(istem_kimligi) ||
        !grepl("^[A-Za-z0-9_-]{1,64}$", istem_kimligi)) istem_kimligi <- ""

    # Önceki sahibin nesliyle yazılmış istem yeni sahip adına işlenmez ve
    # sonuç önbelleğine HİÇ dokunmaz: nesil, önbellek yinelemesinden ÖNCE
    # denetlenir. Eski istemin reddi güncel neslin önbelleğine yazılmaz (aynı
    # kimliği yeniden kullanan güncel istem bu redle yanıtlanmaz) ve güncel
    # neslin önbellekteki kabulü eski isteme yinelenmez.
    # Eski istemcinin nesilsiz isteği yalnız başlangıç neslinde geçerlidir.
    nesil <- istem[["sahip_nesli", exact = TRUE]] %||% 0L
    if (!is.numeric(nesil) || length(nesil) != 1L || !isTRUE(nesil == kimlik_nesli())) {
      if (nzchar(istem_kimligi)) {
        try(session$sendCustomMessage("mergenIstemSonucu", list(client_id = istem_kimligi, durum = "ret")),
            silent = TRUE)
      }
      return(invisible(NULL))
    }

    if (nzchar(istem_kimligi) && istem_kimligi %in% names(islenen_istemler)) {
      if (is.list(islenen_istemler[[istem_kimligi]]))
        try(session$sendCustomMessage("mergenIstemSonucu", islenen_istemler[[istem_kimligi]]), silent = TRUE)
      return(invisible(NULL))
    }
    # Kullanıcı son yanıt kaydedilirken Gönder'e basarsa aynı görünümde tek
    # istem bekler. Değişen bağlama veya başka söyleşiye kendiliğinden gönderilmez.
    kayit <- session$userData$son_akis_kaydi
    if (nzchar(istem_kimligi) && !is.null(kayit) && identical(kayit$id, active_request_id()) &&
        kayit$gecerli() && !isTRUE(values$is_sending)) {
      if (is.null(kayit$bekleyen)) {
        kayit$bekleyen <- istem_kimligi
        # Görünüm değişse de kimlik yalnız bu makbuzun devam çağrısına aittir.
        islenen_istemler[[istem_kimligi]] <<- FALSE
        baglam <- function() {
          ekler <- session_files()
          adlar <- vapply(ekler, function(ek) if (is.list(ek)) ek$name %||% "" else as.character(ek)[1], character(1))
          # Liste yenilenirken arayüz kimliği değişebilir. Kayıtlı yol aynı dosyada sabittir.
          kayitlar <- session$userData$current_session_files[adlar]
          atla <- is.function(quick_action_skip_mcp) && isTRUE(quick_action_skip_mcp())
          arac <- mergen_determine_tool_family(settings_data, length(ekler), atla, list())$tool_family
          rota <- switch(arac,
            process = list(input$chat_process_flow, settings_data$process_flow_selection),
            coding = list(settings_data$coding_deep_thinking, settings_data$coding_deep_level,
                          input$chat_coding_deep_thinking, input$chat_coding_deep_level),
            mcp_excel = list(settings_data$excel_deep_thinking, settings_data$excel_deep_level,
                             input$chat_excel_deep_thinking, input$chat_excel_deep_level))
          list(settings_data$model_selection, arac, rota, ekler, kayitlar)
        }
        ilk_baglam <- baglam()
        bitti <- FALSE
        devam <- function(ok) shiny::isolate({
          if (bitti) return(invisible(NULL))
          bitti <<- TRUE
          iptal()
          if (!isTRUE(nesil == kimlik_nesli()) || (is.function(session$isClosed) && session$isClosed()))
            return(invisible(NULL))
          if (isTRUE(ok) && kayit$gecerli() && is.null(active_request_id()) &&
              identical(ilk_baglam, baglam())) {
            islenen_istemler[[istem_kimligi]] <<- NULL
            istemi_isle(istem)
          } else {
            ret <- list(client_id = istem_kimligi, durum = "ret")
            sonucu_sakla(istem_kimligi, ret)
            session$sendCustomMessage("mergenIstemSonucu", ret)
            showToast(session, "Bekleyen istem gönderilmedi. İstemi ve dosya seçimini kontrol edip yeniden deneyin.", "warning")
          }
          invisible(NULL)
        })
        # Uzayan kayıtta taslağı geri ver. Geç makbuz yeniden gönderim başlatamaz.
        iptal <- later::later(function() devam(FALSE), delay = 10)
        promises::then(kayit$makbuz, devam, onRejected = function(e) devam(FALSE))
        return(invisible(NULL))
      }
    }
    # Kaydı başarısız mesajın kimliği character(0)/NA olabilir: "" sayılır ki
    # iki eksik kimlik eşleşip eklenen mesaj "ret" sanılmasın; konuma düşülür.
    kimlik <- function(m) {
      id <- as.character(m$id %||% "")[1]
      if (is.na(id)) "" else id
    }
    onceki <- isolate(values$messages)
    onceki_kimlikler <- vapply(onceki, kimlik, character(1))
    # ERKEN KABUL: send_message kullanıcı mesajını ekleyip durdurma kipine geçince
    # bu kanca çağrılır ve "kabul" HEMEN iletilir (özel mesaj websocket'e flush
    # beklemeden yazılır). Böylece uzun süren eşzamanlı analiz istemci zaman
    # aşımını tetikleyip kayıtlı istemi girdiye geri yüklemez. Kabul kesindir;
    # çıkıştaki bildirim yinelenmez.
    sesli_kopya <- FALSE
    erken_kabul <- NULL
    if (nzchar(istem_kimligi)) {
      session$userData$mergen_istem_kabul_bildir <- function(mesaj) {
        if (!is.null(erken_kabul)) return(invisible(NULL))
        sonuc <- list(client_id = istem_kimligi, durum = "kabul")
        mid <- if (is.list(mesaj)) kimlik(mesaj) else ""
        if (nzchar(mid)) sonuc$mesaj_id <- mid
        erken_kabul <<- sonuc
        try(session$sendCustomMessage("mergenIstemSonucu", sonuc), silent = TRUE)
        invisible(NULL)
      }
    }
    on.exit(if (nzchar(istem_kimligi)) {
      session$userData$mergen_istem_kabul_bildir <- NULL
      sonuc <- erken_kabul
      if (is.null(sonuc)) {
        simdiki <- isolate(values$messages)
        # Kimlik tabanlı tespit; kimliksiz mesajlarda (eski/sahte yollar) konuma düşülür.
        # Kimlikler bir kez çıkarılır ve tek vektörel üyelik testi yapılır: uzun
        # söyleşide mesaj başına önceki kimlik kümesinin yeniden taranması önlenir.
        simdiki_kimlikler <- vapply(simdiki, kimlik, character(1))
        kullanici <- vapply(simdiki, function(m) identical(m$type, "user"), logical(1))
        eklenen <- simdiki[kullanici & nzchar(simdiki_kimlikler) & !(simdiki_kimlikler %in% onceki_kimlikler)]
        if (!length(eklenen) && length(simdiki) > length(onceki)) {
          eklenen <- Filter(function(m) identical(m$type, "user") && !nzchar(kimlik(m)),
                            simdiki[seq.int(length(onceki) + 1L, length(simdiki))])
        }
        sonuc <- list(client_id = istem_kimligi, durum = if (length(eklenen)) "kabul" else "ret")
        son_kimlik <- if (length(eklenen)) kimlik(eklenen[[length(eklenen)]]) else ""
        if (nzchar(son_kimlik)) sonuc$mesaj_id <- son_kimlik
      }
      if (sesli_kopya && identical(sonuc$durum, "kabul")) sesli_ret <<- NULL
      sonucu_sakla(istem_kimligi, sonuc)
      if (is.null(erken_kabul)) {
        try(session$sendCustomMessage("mergenIstemSonucu", sonuc), silent = TRUE)
      }
    }, add = TRUE)

    if (!check_rate_limit(resolve_chat_input_user_id())) {
      showToast(session, "Çok fazla istek gönderdiniz. Lütfen biraz bekleyin.", "warning")
      return(invisible(NULL))
    }

    global_check <- check_global_rate_limit()
    if (!global_check$allowed) {
      showToast(session, global_check$message, "warning")
      return(invisible(NULL))
    }

    # Sınır kırpılmamış ham metne uygulanır: boşlukla şişirilmiş girdi sınırı
    # aşamaz; send_message aynı doğrulanmış tek değeri alır.
    ham_metin <- as.character(istem[["text", exact = TRUE]] %||% "")[1]
    if (is.na(ham_metin)) ham_metin <- ""
    if (mergen_user_prompt_too_long(ham_metin)) {
      showToast(session, "Mesaj çok uzun. Lütfen 20.000 karakterle sınırlayın.", "warning")
      return(invisible(NULL))
    }

    # Kullanıcı gerçek bir prompt gönderdiğinde araç bağlamlı arka plan
    # animasyonu temizlenir. Animasyonlar yalnızca hızlı eylem tanıtım
    # mesajı görünürken (henüz prompt gönderilmemişken) gösterilmelidir.
    # Bu sunucu otoriter sinyaldir; tool_backgrounds.js bunu alır almaz
    # snippet/heptagon katmanlarını gizler.
    tryCatch(
      session$sendCustomMessage("setToolBackgroundFamily", list(
        clear = TRUE,
        reason = "user_prompt"
      )),
      error = function(e) invisible(NULL)
    )

    # Balonsuz gönderimde de yalnız kesin kabul, geri alınan dökümü tüketir.
    sesli_kopya <- !is.null(sesli_ret) && identical(trimws(ham_metin), trimws(sesli_ret$metin))
    if (!nzchar(istem_kimligi) && sesli_kopya) {
      session$userData$mergen_istem_kabul_bildir <- function(mesaj) sesli_ret <<- NULL
      on.exit(session$userData$mergen_istem_kabul_bildir <- NULL, add = TRUE)
    }
    durum <- tryCatch(send_message(ham_metin), error = function(e) {
      if (is.null(erken_kabul)) stop(e)
      # Kabul bildirildi; istemi geri yükleme, ama oturumu da kilitli bırakma.
      active_request_id(NULL)
      if (exists("mergen_send_message_release_values_token", mode = "function", inherits = TRUE)) {
        mergen_send_message_release_values_token(values)
      }
      reset_chat_state()
      if (exists("log_error", mode = "function", inherits = TRUE)) {
        log_error("[CHAT_INPUT] Kabul edilen istemin yanıtı başlatılamadı ({class(e)[1]}).")
      }
      showToast(session, "Mesajınız alındı ancak yanıt başlatılamadı.", "error")
    })
    # Balon yoksa istem kimliği ve istemci tarafında saklanan kopya da yoktur.
    if (!nzchar(istem_kimligi) && is.character(durum) && isTRUE(durum %in% c("bekleyen_yanit", "kayit_reddi"))) {
      session$sendCustomMessage("mergenIstemSonucu",
        list(durum = "ret", text = ham_metin, sahip_nesli = nesil))
    }
    invisible(NULL)
  }

  observeEvent(input$send_prompt_from_js, {
    req(input$send_prompt_from_js)
    istemi_isle(input$send_prompt_from_js)
  })

  observeEvent(stop_generation(), {
    if (isTRUE(stop_generation()) && (isTRUE(values$is_sending) || isTRUE(values$typing))) {
      reset_chat_state()
      showToast(session, "Yanıt oluşturma durduruldu.", "warning")
    }
  }, ignoreInit = TRUE)

  observeEvent(input$file_upload, {
    req(input$file_upload)
    # Yalnızca Shiny'nin bu oturuma verdiği yükleme kaynakları alınır.
    yuklemeler <- file_ingestion_session_uploads(input$file_upload, session)
    req(nrow(yuklemeler) > 0L)
    handle_file_upload_batch(
      uploads_df             = yuklemeler,
      current_user_id        = resolve_chat_input_user_id(),
      session                = session,
      settings_data          = settings_data,
      file_manager_data      = file_manager_data,
      session_files_reactive = session_files,
      file_to_add_reactive   = file_to_add
    )
  }, ignoreInit = TRUE)

  observeEvent(input$voice_btn, {
    if (is.null(sesli_ret)) stt_data$start_session() else stt_data$start_session(sesli_ret)
  }, ignoreInit = TRUE)

  observeEvent(stt_data$final_text(), {
    txt <- stt_data$final_text()
    if (nzchar(txt)) {
      # Yalnız aynı jetonla geri alınan değişmemiş döküm yeniden deneniyor.
      jeton <- if (is.function(stt_data$oturum_jetonu)) stt_data$oturum_jetonu()
      if (!is.null(jeton) && !is.null(sesli_ret) && identical(jeton, sesli_ret$jeton) && identical(txt, sesli_ret$metin)) {
        session$userData$mergen_istem_kabul_bildir <- function(mesaj) {
          if (is.null(sesli_ret)) return(invisible(NULL))
          session$sendCustomMessage("mergenIstemSonucu",
            list(durum = "kabul", ses_id = sesli_sira, sahip_nesli = kimlik_nesli()))
          sesli_ret <<- NULL
        }
        on.exit(session$userData$mergen_istem_kabul_bildir <- NULL, add = TRUE)
      } else sesli_ret <<- NULL
      durum <- send_message(txt, sesli_istem = TRUE)
      if (is.character(durum) && isTRUE(durum %in% c("bekleyen_yanit", "kayit_reddi"))) {
        if (is.null(sesli_ret)) sesli_sira <<- sesli_sira + 1L
        sesli_ret <<- list(jeton = jeton, metin = txt)
        session$sendCustomMessage("mergenIstemSonucu",
          list(durum = "ret", sesli_metin = txt, ses_id = sesli_sira, sahip_nesli = kimlik_nesli()))
        # Aynı döküm sonraki onayda yeniden olay üretebilsin.
        stt_data$final_text("")
      }
    }
  })

  invisible(NULL)
}
