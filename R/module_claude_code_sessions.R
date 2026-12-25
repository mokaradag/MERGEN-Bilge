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
      rv$owner_id <- NULL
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

      rv$tables_available <- mevcut
      if (!mevcut) {
        rv$sessions <- data.frame()
        rv$counts <- NULL
        return(invisible(FALSE))
      }

      durum <- as.character(input$filter_status %||% "")[1]
      tum_gorunumu <- !nzchar(durum)
      arsiv_gorunumu <- identical(durum, "archived")
      uygun_runtime <- if (exists("cc_list_eligible_runtime_dirs", mode = "function", inherits = TRUE)) {
        cc_list_eligible_runtime_dirs(user_check$user_id)
      } else {
        NULL
      }

      liste_oku <- function(conn, sayilar = NULL) {
        liste <- cc_db_list_sessions(
          user_id = user_check$user_id, limit = rv$limit,
          include_deleted = tum_gorunumu || arsiv_gorunumu,
          only_deleted = arsiv_gorunumu, query = input$filter_query,
          status = if (tum_gorunumu || arsiv_gorunumu) NULL else durum,
          model = input$filter_model, sort = input$filter_sort %||% "last_activity",
          conn = conn,
          eligible_runtime_dirs = uygun_runtime
        )
        if (!ncol(liste)) stop("Oturum görünümü okunamadı.")
        list(liste = liste, sayilar = sayilar)
      }
      # Sayaç işlemi bozduysa sonuçlarını kullanma. Yalnız listeyi yeni işlemde oku.
      sayac_hatasi <- FALSE
      sonuc <- tryCatch(with_db_transaction(function(conn) {
        sayilar <- tryCatch(cc_db_count_sessions(
          user_id = user_check$user_id, query = input$filter_query,
          model = input$filter_model, conn = conn,
          eligible_runtime_dirs = uygun_runtime
        ), error = function(e) NULL)
        if (is.null(sayilar)) {
          sayac_hatasi <<- TRUE
          stop("Oturum sayıları okunamadı.")
        }
        liste_oku(conn, sayilar)
      }), error = function(e) NULL)
      if (sayac_hatasi && refresh_guard$is_latest(refresh_id)) {
        sonuc <- tryCatch(with_db_transaction(liste_oku), error = function(e) NULL)
      }

      if (!refresh_guard$is_latest(refresh_id)) return(invisible(FALSE))
      if (is.null(sonuc)) {
        rv$sessions <- NULL
        rv$counts <- NULL
        return(invisible(FALSE))
      }

      liste <- sonuc$liste
      rv$sessions <- liste
      rv$counts <- sonuc$sayilar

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

      df <- rv$sessions
      if (is.null(df)) {
        if (isTRUE(rv$tables_available)) return(div(role = "alert", "Oturumlar okunamadı. Lütfen yenileyin."))
        return(div(
          class = "ccs-loading-state",
          icon("spinner", class = "fa-spin"),
          span("Oturumlar yükleniyor...")
        ))
      }

      if (!is.data.frame(df) || nrow(df) == 0L) {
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
            devam_ok <- if (exists("cc_session_row_resumable", mode = "function", inherits = TRUE)) {
              cc_session_row_resumable(satir, user_id = rv$owner_id)
            } else {
              NULL
            }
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

      plan <- cc_session_hydration_plan(kayit, user_id = user_check$user_id)
      silinmis <- identical(
        suppressWarnings(as.integer(kayit$session$IsDeleted %||% 0L)),
        1L
      )

      baslik <- as.character(kayit$session$SessionTitle %||% "Bilge Yolaç Oturumu")[1]

      showModal(modalDialog(
        title = baslik,
        div(
          class = "ccs-detail-modal-content",
          ccs_session_detail_content(kayit, resume_ok = isTRUE(plan$resume$ok))
        ),
        size = "l",
        easyClose = TRUE,
        # Sessiz Kapat solda, birincil eylem sağda (ortak pencere düzeni).
        footer = tagList(
          modalButton("Kapat"),
          if (!silinmis) {
            actionButton(
              ns("detail_resume"),
              label = tagList(
                icon(if (isTRUE(plan$resume$ok)) "play" else "history"),
                span(if (isTRUE(plan$resume$ok)) "Devam Et" else "Geçmişi Yükle")
              ),
              class = "btn-modern btn-primary"
            )
          }
        )
      ))

      rv$detail_record_id <- suppressWarnings(as.integer(input$session_open))
    })

    observeEvent(input$detail_resume, {
      removeModal()
      kayit_id <- rv$detail_record_id
      if (!is.null(kayit_id)) {
        .ccs_resume_session(kayit_id)
      }
    })

    # --- Devam Et (çalışma alanına hidrasyon) ----------------------------------
    .ccs_resume_session <- function(record_id) {
      if (is.null(workbench) || !is.function(workbench$load_persisted_session)) {
        showNotification(
          "Çalışma alanı modülü hazır değil; oturum yüklenemedi.",
          type = "error", duration = 5
        )
        return(invisible(FALSE))
      }

      basarili <- isTRUE(workbench$load_persisted_session(record_id))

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