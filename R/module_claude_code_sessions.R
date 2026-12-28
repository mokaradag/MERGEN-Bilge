# ==============================================================================
# Dosya Yolu: R/module_claude_code_sessions.R
# Açıklama: Bilge Yolaç Oturumları sayfasının sunucu modülü. Kalıcı oturum
#           listesini (MB_ClaudeCode_Sessions) kullanıcı-izole olarak yükler,
#           durum sekmesi sayılarını/filtreleri yönetir, detay modali gösterir ve
#           "Devam Et" akışında çalışma alanı modülüne hidrasyon delege eder.
#
# Sözleşmeler:
#   * Kullanıcı kimliği canlı sağlayıcıdan çözülür; SSO hazır olmadan
#     (user_id <= 0) DB'ye kullanıcı-kapsamlı sorgu atılmaz.
#   * Tablolar yoksa sayfa açık bir kurulum yönergesi gösterir; hata atmaz.
#   * Arşivleme yumuşak silmedir (IsDeleted = 1) ve onay modalı ister.
#   * Eski/stale yenileme sonuçları refresh guard ile yok sayılır.
# ==============================================================================

claudeCodeSessionsServer <- function(id,
                                     current_user_id,
                                     workbench = NULL,
                                     parent_session = NULL) {
  moduleServer(id, function(input, output, session) {
    ns <- session$ns

    rv <- reactiveValues(
      owner_id = NULL,
      sessions = NULL,          # Son başarılı liste sonucu (data.frame)
      tables_available = NULL,  # NULL: henüz bakılmadı, TRUE/FALSE: sonuç
      checking = FALSE,
      auth_pending = FALSE,     # Kimlik hazır değilken açıklayıcı durum
      limit = 24L,              # Sayfalama: kart sayısı sınırı
      pending_archive_id = NULL,# Onay bekleyen arşivleme kaydı
      pending_delete_id = NULL, # Onay bekleyen kalıcı silme kaydı
      counts = NULL,            # Durum sekmesi sayıları (NULL: gösterilmez)
      known_models = character(0) # Model filtresi için birikimli kararlı liste
    )

    refresh_guard <- cc_create_dir_refresh_guard()

    resolve_user <- function() {
      cc_require_ready_user_id(
        session = session,
        current_user_id = current_user_id,
        sso_enabled = SSO_ENABLED,
        action_label = "oturum listeleme"
      )
    }

    oturumu_temizle <- function(...) {
      refresh_guard$next_id()
      rv$verified_network <- rv$detail_session <- rv$detail_record_id <- rv$detail_network <- NULL
      rv$owner_id <- NULL
      rv$checking <- FALSE
      rv$auth_pending <- TRUE
      rv$sessions <- NULL
      rv$counts <- NULL
      rv$known_models <- character()
      rv$limit <- 24L
      rv$pending_archive_id <- NULL
      rv$pending_delete_id <- NULL
      updateSelectInput(session, "filter_model", choices = c("Tüm modeller" = ""), selected = "")
    }
    session$onSessionEnded(mergen_session_on_owner_change(session, oturumu_temizle))

    # Kimlik geçici olarak düşüp tekrar hazır olduğunda veya kullanıcı değiştiğinde
    # görünür Oturumlar sekmesini otomatik yenile (gizli sekmede DB sorgusu atma).
    if (exists("mergen_session_identity_signal", mode = "function", inherits = TRUE)) {
      kimlik_sinyali <- mergen_session_identity_signal(session)
      observeEvent(kimlik_sinyali(), {
        gorunur <- is.null(parent_session) ||
          identical(isolate(parent_session$input$tabs), "claude_code_sessions")
        if (!isTRUE(gorunur)) return()
        if (isTRUE(resolve_user()$ok)) {
          refresh_sessions("identity")
        }
      }, ignoreInit = TRUE)
    }

    # --- Liste yenileme (stale sonuç korumalı) --------------------------------
    refresh_sessions <- function(trigger = "manual") {
      user_check <- resolve_user()
      if (!isTRUE(user_check$ok)) {
        oturumu_temizle()
        return(invisible(FALSE))
      }
      if (!is.null(rv$owner_id) && !identical(rv$owner_id, user_check$user_id)) {
        oturumu_temizle()
      }
      refresh_id <- refresh_guard$next_id()
      rv$owner_id <- user_check$user_id
      rv$auth_pending <- FALSE

      mevcut <- isTRUE(tryCatch(
        cc_db_claude_tables_available(),
        error = function(e) FALSE
      ))

      if (!refresh_guard$is_latest(refresh_id)) return(invisible(FALSE))

      rv$checking <- FALSE
      rv$tables_available <- mevcut
      if (!mevcut) {
        rv$sessions <- data.frame()
        rv$counts <- NULL
        return(invisible(FALSE))
      }

      durum <- as.character(input$filter_status %||% "")[1]
      tum_gorunumu <- !nzchar(durum)
      arsiv_gorunumu <- identical(durum, "archived")
      uid <- user_check$user_id
      arama <- input$filter_query
      model <- input$filter_model
      sirala <- input$filter_sort %||% "last_activity"
      sinir <- rv$limit
      guncel <- function() {
        if (session$isClosed() || !refresh_guard$is_latest(refresh_id) ||
            !identical(isolate(input$filter_query), arama)) return(FALSE)
        kimlik <- isolate(resolve_user())
        isTRUE(kimlik$ok) && identical(kimlik$user_id, uid)
      }

      sayfayi_yaz <- function(uygun, gecici = FALSE) {
        if (!guncel()) return(invisible(FALSE))
        oku <- function(sayac) {
          listeyi_oku <- function(conn) {
            # İşçi beklerken bağlantı tutma. Son kısa işlemde doğrulanan
            # alanları karşılaştırıp liste okunana dek değişmelerini önle.
            if (!gecici &&
                !identical(aday, .cc_db_session_candidates(conn, uid, arama, model, sabitle = TRUE))) {
              return(FALSE)
            }
            sayfa <- cc_db_list_sessions(
              user_id = uid, limit = sinir, query = arama,
              status = if (tum_gorunumu || (!sayac && arsiv_gorunumu)) NULL else durum,
              include_deleted = tum_gorunumu || arsiv_gorunumu, only_deleted = arsiv_gorunumu,
              model = model, sort = sirala, conn = conn, eligible_session_ids = uygun$ids,
              with_counts = sayac
            )
            if (gecici || !ncol(sayfa)) return(sayfa)
            if (sayac && nrow(sayfa) && sayfa$AdaySayisi[1] != nrow(aday)) return(FALSE)
            # Yalnız gösterilecek etkin kayıtları, işçiye giden aynı yol ve kimlikle eşleştir.
            gorunen <- sayfa$IsDeleted == 0
            if (sayac) gorunen <- gorunen & sayfa$Eslesme == 1L
            if (!any(gorunen)) return(sayfa)
            satir <- sayfa[which(gorunen), names(denetim), drop = FALSE]
            satir$ClaudeSessionRecordID <- as.character(satir$ClaudeSessionRecordID)
            sira <- match(satir$ClaudeSessionRecordID, denetim$ClaudeSessionRecordID)
            if (anyNA(sira) || !all(vapply(names(denetim), function(ad) {
              identical(satir[[ad]], denetim[[ad]][sira])
            }, logical(1)))) return(FALSE)
            sayfa
          }
          # Geçmiş tek salt okunur sorgudur. Devam kanıtı yalnız işlemden yayımlanır.
          if (gecici) listeyi_oku(NULL) else with_db_transaction(listeyi_oku)
        }
        liste <- tryCatch(oku(!gecici), error = function(e) NULL)
        if (identical(liste, FALSE)) {
          if (!identical(trigger, "retry")) return(refresh_sessions("retry"))
          return(hata(NULL))
        }
        sayilar <- NULL
        if (gecici) {
          if (is.null(liste) || !ncol(liste)) liste <- NULL
        } else if (is.null(liste) || !ncol(liste)) {
          # Sayımlı sorgu başarısızsa ayrı bağlantıda yalnız listeyi kurtar.
          liste <- tryCatch(oku(FALSE), error = function(e) NULL)
          if (identical(liste, FALSE) || is.null(liste) || !ncol(liste)) return(hata(NULL))
        } else {
          sayi <- function(ad) if (nrow(liste)) as.integer(liste[[ad]][1]) else 0L
          sayilar <- list(all = sayi("Tumu"), resumable = sayi("DevamEdilebilir"),
                          failed = sayi("Basarisiz"), archived = sayi("Arsiv"))
          liste <- liste[liste$Eslesme == 1L, , drop = FALSE]
        }
        if (!guncel()) return(invisible(FALSE))
        rv$checking <- FALSE
        rv$verified_network <- uygun$ag
        # Açık ayrıntının kanıtını yalnız bu yenilemede incelenen kayıt için değiştir.
        if (!gecici && !is.null(rv$detail_record_id) &&
            rv$detail_record_id %in% denetim$ClaudeSessionRecordID) {
          rv$detail_network <- uygun$ag[uygun$ag$ClaudeSessionRecordID %in% rv$detail_record_id, , drop = FALSE]
        }
        rv$sessions <- liste
        rv$counts <- sayilar

        # Model filtresi seçenekleri BİRİKİMLİ tutulur: liste bir modele göre
        # filtrelendiğinde sonuç kümesi daralsa bile daha önce görülen modeller
        # açılır listede kalır ve "Tüm modeller" her zaman erişilebilir olur. Böylece
        # kullanıcı filtresiz duruma veya başka bir modele dönmek için sayfayı
        # yenilemek/tekrar giriş yapmak zorunda kalmaz.
        if (is.data.frame(liste) && nrow(liste) > 0L) {
          modeller <- unique(stats::na.omit(c(
            as.character(liste$RuntimeModel),
            as.character(liste$ModelUsed)
          )))
          modeller <- modeller[nzchar(modeller)]

          birlesik <- sort(unique(c(rv$known_models, modeller)))

          if (!identical(birlesik, rv$known_models)) {
            rv$known_models <- birlesik
            secili <- isolate(input$filter_model %||% "")
            updateSelectInput(
              session,
              "filter_model",
              choices = c("Tüm modeller" = "", birlesik),
              selected = secili
            )
          }
        }

        invisible(TRUE)
      }

      aday <- tryCatch(with_db_transaction(function(conn) {
        .cc_db_session_candidates(conn, uid, arama, model)
      }), error = function(e) NULL)
      bos <- list(ids = character(), ag = data.frame())
      hata <- function(e) isolate({
        if (guncel()) {
          rv$checking <- FALSE
          if (identical(durum, "resumable")) {
            rv$verification_failed <- TRUE
          } else if (is.null(rv$sessions)) sayfayi_yaz(bos, TRUE)
          showNotification("Dizinler doğrulanamadı. Geçmişi açabilir veya listeyi yenileyebilirsiniz.", type = "warning", session = session)
        }
        invisible(FALSE)
      })
      rv$verification_failed <- FALSE
      rv$sessions <- rv$counts <- NULL
      rv$verified_network <- bos$ag
      if (is.null(aday)) return(hata(NULL))
      # CLI kimliği olmayan projeleri tüm geçmişte arama. Yalnız görünür
      # sayfanın kaynak dizinlerini doğrula, bunlara devam yetkisi verme.
      denetim <- aday
      if (!arsiv_gorunumu && !identical(durum, "resumable") && "ClaudeCliSessionID" %in% names(aday)) {
        sayfayi_yaz(bos, TRUE)
        sayfa <- rv$sessions
        if (is.data.frame(sayfa) && all(names(aday) %in% names(sayfa))) {
          ek <- sayfa[which(sayfa$IsDeleted == 0 &
            (is.na(sayfa$ClaudeCliSessionID) | !nzchar(trimws(sayfa$ClaudeCliSessionID)))), names(aday), drop = FALSE]
          ek$ClaudeSessionRecordID <- as.character(ek$ClaudeSessionRecordID)
          denetim <- rbind(aday, ek)
        }
      }
      if (!nrow(denetim)) return(sayfayi_yaz(bos))
      if (!is.null(rv$detail_record_id) && rv$detail_record_id %in% denetim$ClaudeSessionRecordID)
        rv$detail_network <- bos$ag
      yerel <- tryCatch(cc_session_eligible_ids(denetim, uid, kok = NULL), error = function(e) NULL)
      if (!is.null(yerel)) return(sayfayi_yaz(yerel))
      # DB bağlantısı işçi boyunca tutulmaz. İşçi ana sürecin güven kökünü alır.
      if (arsiv_gorunumu) sayfayi_yaz(bos, TRUE)
      rv$checking <- TRUE
      sure <- min(15, cc_runtime_limit("prepare_timeout_sec", 180))
      tryCatch({
        tracked_future_promise(
          task_fn = function() cc_session_eligible_ids(denetim, uid, kok),
          task_type = "claude_code_dir_listing", dependency_mode = "explicit",
          session_token = session$token, cancel_check = guncel,
          execution_timeout = sure, queue_timeout = sure,
          globals = c(list(denetim = denetim, uid = uid, kok = cc_runtime_base_dir(),
                           cc_session_local_exists = cc_session_local_exists,
                           cc_session_runtime_ready = cc_session_runtime_ready,
                           cc_dogrudan_dizin = cc_dogrudan_dizin,
                           cc_session_eligible_ids = cc_session_eligible_ids),
                      cc_run_prepare_worker_globals()),
          packages = c("tools", "utils", "fs", "ps")
        ) |> promises::then(function(x) isolate(sayfayi_yaz(x))) |> promises::catch(hata)
      }, error = hata)
      invisible(TRUE)
    }

    # --- Başlık eylemleri ------------------------------------------------------
    observeEvent(input$refresh_sessions, {
      refresh_sessions("manual")
    })

    observeEvent(input$goto_workbench, {
      if (!is.null(parent_session)) {
        shinydashboard::updateTabItems(parent_session, "tabs", "claude_code")
      }
    })

    observeEvent(input$new_session, {
      basarili <- TRUE
      if (!is.null(workbench) && is.function(workbench$start_new_session)) {
        basarili <- isTRUE(workbench$start_new_session())
      }

      if (!basarili) {
        showNotification(
          "Aktif bir çalıştırma sürerken yeni oturum başlatılamaz.",
          type = "warning", duration = 5
        )
        return()
      }

      if (!is.null(parent_session)) {
        shinydashboard::updateTabItems(parent_session, "tabs", "claude_code")
      }
    })

    # --- Filtre değişimlerinde yenile ------------------------------------------
    # Yalnız serbest metin araması debounce'lıdır; sekme ve seçim değişimleri
    # gecikmesiz yenilenir (sekme tıklaması anında yanıt verir).
    arama_debounced <- debounce(reactive(input$filter_query), 400)

    observeEvent(list(
      arama_debounced(),
      input$filter_status,
      input$filter_model,
      input$filter_sort
    ), {
      refresh_sessions("filter")
    }, ignoreInit = TRUE)

    # --- Sayfalama --------------------------------------------------------------
    observeEvent(input$load_more, {
      rv$limit <- min(rv$limit + 24L, 500L)
      refresh_sessions("load_more")
    })

    # --- Durum sekmesi sayıları -------------------------------------------------
    # Sayı yoksa (tablo yok / hata) boş metin döner; sekmede sayı gösterilmez.
    sayi_ciktisi <- function(anahtar) {
      renderText({
        sayi <- rv$counts[[anahtar]]
        if (is.null(sayi) || is.na(sayi)) "" else as.character(sayi)
      })
    }
    output$count_all <- sayi_ciktisi("all")
    output$count_resumable <- sayi_ciktisi("resumable")
    output$count_failed <- sayi_ciktisi("failed")
    output$count_archived <- sayi_ciktisi("archived")
    # Boş sayı CSS ile gizlenir; gizli çıktı askıya alınırsa hiç dolmaz.
    for (sayi_id in c("count_all", "count_resumable", "count_failed", "count_archived")) {
      outputOptions(output, sayi_id, suspendWhenHidden = FALSE)
    }

    # --- Oturum listesi ---------------------------------------------------------
    output$sessions_list <- renderUI({
      if (isTRUE(rv$auth_pending)) {
        return(ccs_sessions_empty_state("auth"))
      }

      if (identical(rv$tables_available, FALSE)) {
        return(ccs_sessions_empty_state("unavailable"))
      }

      if (identical(input$filter_status, "resumable") && isTRUE(rv$verification_failed)) {
        return(div(role = "alert", "Devam edilebilir oturumlar doğrulanamadı. Lütfen yenileyin."))
      }
      df <- rv$sessions
      if (is.null(df)) {
        if (!rv$checking && isTRUE(rv$tables_available)) return(div(role = "alert", "Oturumlar okunamadı. Lütfen yenileyin."))
        return(div(
          class = "ccs-loading-state",
          icon("spinner", class = "fa-spin"),
          span("Oturumlar yükleniyor...")
        ))
      }

      if (!is.data.frame(df) || nrow(df) == 0L) {
        if (identical(input$filter_status, "resumable")) {
          return(div(role = "status", "Devam edilebilir oturum bulunamadı."))
        }
        return(ccs_sessions_empty_state("empty"))
      }

      # Sütun başlıkları görseldir (aria-hidden); her satır kendi metnini taşır.
      div(
        class = "ccs-session-table",
        div(
          class = "ccs-list-head",
          `aria-hidden` = "true",
          tags$span("Oturum"),
          tags$span("Durum"),
          tags$span("Çalıştırma"),
          tags$span("Son etkinlik"),
          tags$span()
        ),
        div(
          class = "ccs-session-list",
          role = "list",
          `aria-label` = "Bilge Yolaç oturum listesi",
          lapply(seq_len(nrow(df)), function(i) {
            satir <- as.list(df[i, , drop = FALSE])
            devam_ok <- isTRUE(satir$Devam == 1L)
            ccs_session_row(satir, ns = ns, resumable = devam_ok)
          })
        )
      )
    })

    output$load_more_ui <- renderUI({
      df <- rv$sessions
      if (!is.data.frame(df) || nrow(df) < rv$limit) return(NULL)

      actionButton(
        ns("load_more"),
        label = span("Daha fazla göster"),
        class = "btn-modern ccs-load-more-btn"
      )
    })

    # --- Detay modali -----------------------------------------------------------
    # Yalnız açık kaydın üst bilgisini değerlendir. Zaman çizelgesi ve
    # odaktaki düğme doğrulama tamamlandığında yeniden oluşturulmaz.
    ayrinti <- reactive({
      oturum <- req(rv$detail_session)
      req(identical(as.character(oturum$ClaudeSessionRecordID), as.character(rv$detail_record_id)))
      plan <- cc_session_hydration_plan(list(session = oturum), user_id = rv$owner_id,
                                        verified_network = rv$detail_network)
      silindi <- isTRUE(as.logical(oturum$IsDeleted))
      list(devam = isTRUE(plan$resume$ok), proje = !is.null(plan$workdir_restore) && !silindi,
           bekliyor = isTRUE(rv$checking) && !silindi && is.null(plan$workdir_restore))
    })
    output$detail_note <- renderUI({
      durum <- ayrinti()
      ccs_detail_note(rv$detail_session, durum$devam, durum$proje, durum$bekliyor)
    })
    output$detail_label <- renderUI({
      if (ayrinti()$devam) tagList(icon("play"), span("Devam Et")) else
        tagList(icon("history"), span("Geçmişi Yükle"))
    })

    observeEvent(input$session_open, {
      user_check <- resolve_user()
      if (!isTRUE(user_check$ok)) {
        showNotification(user_check$message, type = "warning", duration = 5)
        return()
      }

      kayit <- cc_db_load_session(
        user_id = user_check$user_id,
        session_record_id = input$session_open,
        max_runs = 50L
      )

      if (is.null(kayit)) {
        showNotification(
          "Oturum bulunamadı veya bu oturuma erişim yetkiniz yok.",
          type = "error", duration = 5
        )
        return()
      }

      silinmis <- identical(
        suppressWarnings(as.integer(kayit$session$IsDeleted %||% 0L)),
        1L
      )

      baslik <- as.character(kayit$session$SessionTitle %||% "Bilge Yolaç Oturumu")[1]

      showModal(modalDialog(
        title = baslik,
        div(
          class = "ccs-detail-modal-content",
          uiOutput(ns("detail_note")),
          ccs_session_detail_content(kayit)
        ),
        size = "l",
        easyClose = TRUE,
        # Sessiz Kapat solda, birincil eylem sağda (ortak pencere düzeni).
        footer = tagList(
          modalButton("Kapat"),
          if (!silinmis) {
            actionButton(
              ns("detail_resume"),
              label = uiOutput(ns("detail_label"), inline = TRUE),
              class = "btn-modern btn-primary"
            )
          }
        )
      ))

      rv$detail_session <- kayit$session
      rv$detail_record_id <- input$session_open
      kanit <- if (identical(rv$owner_id, user_check$user_id)) rv$verified_network
      rv$detail_network <- if (is.data.frame(kanit)) kanit[kanit$ClaudeSessionRecordID %in% input$session_open, , drop = FALSE] else data.frame()
    })

    observeEvent(input$detail_resume, {
      removeModal()
      kayit_id <- rv$detail_record_id
      if (!is.null(kayit_id)) {
        .ccs_resume_session(kayit_id, rv$detail_network)
      }
    })

    # --- Devam Et (çalışma alanına hidrasyon) ----------------------------------
    .ccs_resume_session <- function(record_id, dogrulama = rv$verified_network) {
      if (is.null(workbench) || !is.function(workbench$load_persisted_session)) {
        showNotification(
          "Çalışma alanı modülü hazır değil; oturum yüklenemedi.",
          type = "error", duration = 5
        )
        return(invisible(FALSE))
      }

      kimlik <- resolve_user()
      if (!isTRUE(kimlik$ok) || !identical(rv$owner_id, kimlik$user_id)) return(invisible(FALSE))
      if (isTRUE(rv$checking) && !record_id %in% dogrulama$ClaudeSessionRecordID) {
        showNotification(paste("Şu anda yalnızca geçmiş yükleniyor.",
          "Projeyi açmak için doğrulama bitince Oturumlar listesinden tekrar yükleyin."), type = "message")
      }
      basarili <- isTRUE(workbench$load_persisted_session(record_id, verified_network = dogrulama))

      if (basarili && !is.null(parent_session)) {
        shinydashboard::updateTabItems(parent_session, "tabs", "claude_code")
      }

      invisible(basarili)
    }

    observeEvent(input$session_resume, {
      .ccs_resume_session(input$session_resume)
    })

    # --- Arşivleme (yumuşak silme; onaylı) --------------------------------------
    observeEvent(input$session_archive, {
      rv$pending_archive_id <- suppressWarnings(as.integer(input$session_archive))

      # Sade onay: arşiv geri alınabilir olduğu için birincil (kırmızı değil) eylem.
      showModal(modalDialog(
        title = "Oturum arşivlensin mi?",
        tags$p(class = "modal-lead", paste(
          "Kalıcı geçmiş silinmez; oturum 'Arşiv' sekmesinde görünmeye",
          "devam eder."
        )),
        size = "s",
        easyClose = TRUE,
        footer = tagList(
          modalButton("İptal"),
          actionButton(ns("archive_confirm"), "Arşivle", class = "btn-modern btn-primary")
        )
      ))
    })

    observeEvent(input$archive_confirm, {
      removeModal()

      kayit_id <- rv$pending_archive_id
      rv$pending_archive_id <- NULL
      if (is.null(kayit_id) || is.na(kayit_id)) return()

      user_check <- resolve_user()
      if (!isTRUE(user_check$ok)) {
        showNotification(user_check$message, type = "warning", duration = 5)
        return()
      }

      if (!is.null(workbench) && is.function(workbench$detach_archived_session) &&
          !isTRUE(workbench$detach_archived_session(kayit_id, detach = FALSE))) {
        return()
      }

      basarili <- cc_db_soft_delete_session(user_check$user_id, kayit_id)

      if (isTRUE(basarili)) {
        if (!is.null(workbench) && is.function(workbench$detach_archived_session)) {
          workbench$detach_archived_session(kayit_id, detach = TRUE)
        }
        showNotification("Oturum arşivlendi.", type = "message", duration = 4)
        refresh_sessions("archive")
      } else {
        showNotification(
          "Oturum arşivlenemedi. Lütfen tekrar deneyin.",
          type = "error", duration = 5
        )
      }
    })

    # --- Arşivden çıkarma (geri yükleme; onay gerektirmez) ---------------------
    observeEvent(input$session_restore, {
      kayit_id <- suppressWarnings(as.integer(input$session_restore))
      if (is.na(kayit_id)) return()

      user_check <- resolve_user()
      if (!isTRUE(user_check$ok)) {
        showNotification(user_check$message, type = "warning", duration = 5)
        return()
      }

      basarili <- cc_db_restore_session(user_check$user_id, kayit_id)

      if (isTRUE(basarili)) {
        showNotification("Oturum arşivden çıkarıldı.", type = "message", duration = 4)
        refresh_sessions("restore")
      } else {
        showNotification(
          "Oturum geri yüklenemedi. Lütfen tekrar deneyin.",
          type = "error", duration = 5
        )
      }
    })

    # --- Kalıcı silme (geri alınamaz; ikinci onay adımı ister) ----------------
    observeEvent(input$session_delete, {
      rv$pending_delete_id <- suppressWarnings(as.integer(input$session_delete))

      showModal(modalDialog(
        title = "Oturum kalıcı olarak silinsin mi?",
        tags$p(class = "modal-lead", paste(
          "Oturum ve tüm çalıştırma geçmişi silinir. Bu işlem geri",
          "alınamaz."
        )),
        size = "s",
        easyClose = TRUE,
        footer = tagList(
          modalButton("İptal"),
          actionButton(ns("delete_confirm"), "Kalıcı olarak sil", class = "btn-danger")
        )
      ))
    })

    observeEvent(input$delete_confirm, {
      removeModal()

      kayit_id <- rv$pending_delete_id
      rv$pending_delete_id <- NULL
      if (is.null(kayit_id) || is.na(kayit_id)) return()

      user_check <- resolve_user()
      if (!isTRUE(user_check$ok)) {
        showNotification(user_check$message, type = "warning", duration = 5)
        return()
      }

      # Silinecek oturum çalışma alanında aktifse önce güvenli biçimde bağı
      # kopar; aktif çalıştırma sürüyorsa detach FALSE döner ve silme durur.
      if (!is.null(workbench) && is.function(workbench$detach_archived_session) &&
          !isTRUE(workbench$detach_archived_session(kayit_id, detach = TRUE))) {
        return()
      }

      basarili <- cc_db_hard_delete_session(user_check$user_id, kayit_id)

      if (isTRUE(basarili)) {
        showNotification("Oturum kalıcı olarak silindi.", type = "message", duration = 4)
        refresh_sessions("delete")
      } else {
        showNotification(
          "Oturum silinemedi. Lütfen tekrar deneyin.",
          type = "error", duration = 5
        )
      }
    })

    list(
      refresh = refresh_sessions
    )
  })
}