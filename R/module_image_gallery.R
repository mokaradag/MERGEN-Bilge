# Dosya Yolu: R/module_image_gallery.R
# Görsel Galerisi modülü - kullanıcının oluşturduğu görselleri görüntülemek, yönetmek ve silmek için

#' Görsel Galerisi UI
#' @param id Modül ID
#' @return Shiny UI tagList
imageGalleryUI <- function(id) {
  ns <- NS(id)

  mb_liste_sayfasi(
    "Görsel Galerisi",
    div(
      class = "mb-liste-araclar",
      mb_liste_arama(textInput(
        ns("search_images"),
        label = tags$span(class = "sr-only", "Görsellerde ara"),
        placeholder = "Açıklama, tarih veya söyleşi ara"
      )),
      div(
        class = "mb-liste-araclar-son",
        mb_ikon_dugmesi(ns("refresh_gallery"), "arrows-rotate", "Yenile"),
        actionButton(ns("clear_all_images"), "Tümünü temizle",
                     class = "mb-sessiz-btn mb-sessiz-btn-tehlike")
      )
    ),
    mb_sayfalama_ui(ns),
    uiOutput(ns("gallery_content"))
  )
}

#' Görsel Galerisi Server
#' @param id Modül ID
#' @param current_user_id Mevcut kullanıcı ID
#' @return Reaktif değerler listesi
imageGalleryServer <- function(id, current_user_id) {
  moduleServer(id, function(input, output, session) {
    ns <- session$ns
    coerce_user_id <- function(x) suppressWarnings(as.integer(x %||% 0L))

    resolve_current_user_id <- function() {
      resolve_effective_user_id(
        session = session,
        current_user_id = current_user_id
      )
    }

    empty_images_df <- function() {
      data.frame(
        file_path = character(), chat_id = character(), filename = character(),
        created_at = as.POSIXct(character()), file_size = numeric(),
        month_key = character(), month_label = character(),
        description = character(), chat_title = character(),
        stringsAsFactors = FALSE
      )
    }

    images_per_page <- 24
    current_page <- reactiveVal(1)
    refresh_trigger <- reactiveVal(0)
    gallery_revision <- reactiveVal(0)
    effective_user_id <- reactiveVal(coerce_user_id(resolve_current_user_id()))
    cached_images <- reactiveVal(empty_images_df())
    # Önbellekteki satırların sahibi: kartlar (ve URL kayıtları) yalnızca bu sahip
    # oturumun güncel sahibiyle aynıysa çizilir; A'nın yolları B'ye bağlanmaz.
    galeri_sahibi <- new.env(parent = emptyenv())
    galeri_sahibi$uid <- NA_integer_
    # Görsel URL sahibi oturum kimliğinden çözülür; kimlik sonradan
    # yayımlanınca (0 -> A) kartlar yeniden çizilip URL'ler o sahiple kaydedilir.
    kimlik_sinyali <- if (exists("mergen_session_identity_signal", mode = "function", inherits = TRUE)) {
      mergen_session_identity_signal(session)
    } else {
      function() 0L
    }

    # TEMBEL galeri: görsel tarama + açıklama DB sorguları soğuk açılışta
    # ÇALIŞMAZ. Galeri, kullanıcı sayfayı ilk açtığında (navigasyon gözlemcisi
    # refresh_gallery girdisini gönderir) etkinleşir; o ana kadar tarama atlanır.
    gallery_activated <- reactiveVal(FALSE)

    # Tarama sürerken kullanıcıya yükleme durumu gösterilir. Tarama bir "tick"
    # ertelenir ki yükleme animasyonu taramadan ÖNCE ekrana çizilebilsin; aksi
    # halde senkron tarama ilk render'ı blokluyor ve sayfa saniyelerce boş
    # görünüyordu.
    gallery_loading <- reactiveVal(FALSE)

    delete_image_trigger <- reactiveVal(NULL)
    clear_all_trigger <- reactiveVal(NULL)
    navigate_to_chat_trigger <- reactiveVal(NULL)

    # İki galeri tarama sonucunun aynı görselleri içerip içermediğini karşılaştır
    gallery_images_same <- function(a, b) {
      is.data.frame(a) && is.data.frame(b) && identical(as.list(a), as.list(b))
    }

    # Gerçek (senkron) tarama gövdesi; yalnızca ertelenmiş geri çağrıdan koşar.
    gallery_do_scan <- function(force = FALSE) {
      uid <- coerce_user_id(resolve_current_user_id())
      effective_user_id(uid)

      if (is.na(uid) || uid <= 0) {
        galeri_sahibi$uid <- NA_integer_
        cached_images(empty_images_df())
        # Kimlik yokken galeri hazırlanamaz; açılış bekletilmez, durum "kısmen"dir.
        isaretle <- session$userData$mergen_yonetim_hazir
        if (is.function(isaretle)) {
          isaretle("gallery_index_ready", "Görsel galerisi kullanılamıyor (kimlik yok)",
                   detail = list(count = 0L, available = FALSE))
        }
        return(invisible(NULL))
      }

      # Sahip değiştiyse önceki sahibin satırları taramadan ÖNCE düşer; tarama
      # başarısız olsa da yeni sahibe eski sahibin görselleri gösterilmez.
      if (!identical(galeri_sahibi$uid, uid)) {
        cached_images(empty_images_df())
        galeri_sahibi$uid <- uid
      }
      tarama_baslangici <- Sys.time()
      scanned <- scan_user_images(uid)
      eksik <- attr(scanned, "okunamayan_alanlar")
      if (length(eksik)) {
        onceki <- cached_images()
        konum <- match(scanned$file_path, onceki$file_path)
        eslesen <- which(!is.na(konum))
        ayni <- eslesen[which(scanned$created_at[eslesen] == onceki$created_at[konum[eslesen]] &
                              scanned$file_size[eslesen] == onceki$file_size[konum[eslesen]])]
        for (alan in eksik) scanned[[alan]][ayni] <- onceki[[alan]][konum[ayni]]
        attr(scanned, "okunamayan_alanlar") <- NULL
      }
      cat(sprintf(
        "[IMAGE_GALLERY] tarama tamamlandı: %d görsel, %.0f ms\n",
        nrow(scanned),
        as.numeric(difftime(Sys.time(), tarama_baslangici, units = "secs")) * 1000
      ))

      # Tarama sonucu mevcut önbellekle aynıysa reaktif güncelleme yapma.
      # Galeri zaten önbellekten anında görünür; sekme geçişlerinde gereksiz
      # yeniden render ve titreme bu sayede önlenir. Yeni veya silinen görsel
      # olduğunda tarama farklı olur ve önbellek güncellenir.
      if (isTRUE(force) || !gallery_images_same(isolate(cached_images()), scanned)) {
        cached_images(scanned)
      }
      if (isTRUE(force)) {
        gallery_revision(gallery_revision() + 1)
      }
      isaretle <- session$userData$mergen_yonetim_hazir
      if (is.function(isaretle)) {
        isaretle("gallery_index_ready", "Görsel galerisi dizini hazır", detail = list(count = nrow(scanned)))
      }
      invisible(NULL)
    }

    refresh_gallery_cache <- function(force = FALSE) {
      # Galeri hiç açılmadıysa tarama yapma: açılıştaki auth-sonrası refresh
      # tetikleri (SSO refreshable-module kancası dahil) burada güvenle atlanır.
      # İlk gerçek sayfa açılışı gallery_activated'ı TRUE yapar ve tarar.
      if (!isTRUE(gallery_activated())) {
        return(invisible(NULL))
      }
      if (isTRUE(isolate(gallery_loading()))) {
        return(invisible(NULL))
      }

      gallery_loading(TRUE)
      later::later(function() {
        # Oturum kapandıysa (testServer/oturum sonu) yok edilmiş modül
        # reaktiflerine dokunma; bayat geri çağrı sessizce düşer.
        kapali <- tryCatch(isTRUE(session$isClosed()), error = function(e) TRUE)
        if (kapali) return(invisible(NULL))
        shiny::withReactiveDomain(session, {
          shiny::isolate({
            tryCatch(
              gallery_do_scan(force = force),
              error = function(e) {
                cat(sprintf("[IMAGE_GALLERY] tarama hatası: %s\n", conditionMessage(e)))
                # Başarısız tarama "hazır" sayılmaz ama açılışı da bekletmez:
                # kontrol noktası "kısmen" (degraded) olarak bir kez bildirilir.
                isaretle <- session$userData$mergen_yonetim_hazir
                if (is.function(isaretle)) {
                  isaretle("gallery_index_ready", "Görsel galerisi taranamadı; Yenile ile yeniden denenebilir",
                           detail = list(count = 0L, degraded = TRUE))
                }
              }
            )
            gallery_loading(FALSE)
          })
        })
      }, delay = 0.05)
      invisible(NULL)
    }

    observe({
      refresh_trigger()
      refresh_gallery_cache()
    })

    # Açık silme onay penceresi (tür başına tek örnek): açan sahip, tek kullanımlık
    # belirteç ve (tekil silmede) açılıştaki görsel. Sahip değişiminde düşer.
    onay_sahibi <- new.env(parent = emptyenv())
    onay_sahibi$sayac <- 0L

    # Aynı oturumda sahip değişince önceki sahibin kartları hemen kalkar; galeri
    # etkinse yeni sahip için yeniden taranır.
    if (exists("mergen_session_on_owner_change", mode = "function", inherits = TRUE)) {
      mergen_session_on_owner_change(session, function(neden) {
        galeri_sahibi$uid <- NA_integer_
        if (!is.null(onay_sahibi$tekil) || !is.null(onay_sahibi$tumu)) {
          shinyjs::runjs(sprintf("if(document.getElementById('%s')) $('#shiny-modal').modal('hide');", ns("gallery_confirmation")))
        }
        if (!identical(neden, "yetki_degisti")) onay_sahibi$bekleyen <- NULL
        onay_sahibi$tekil <- NULL
        onay_sahibi$tumu <- NULL
        cached_images(empty_images_df())
        refresh_trigger(shiny::isolate(refresh_trigger()) + 1)
      })
    }

    # Kimlik sonradan yayımlanırsa (0 -> A) sahip kancası çalışmaz; etkin galeride
    # önbellek bu sahibe ait değilse yeni sahip için tarama istenir.
    observeEvent(kimlik_sinyali(), {
      uid <- coerce_user_id(resolve_current_user_id())
      if (isTRUE(gallery_activated()) && !is.na(uid) && uid > 0 && !identical(galeri_sahibi$uid, uid)) {
        refresh_trigger(shiny::isolate(refresh_trigger()) + 1)
      }
    }, ignoreInit = TRUE)

    # Silme onayı anındaki sahip: oturumun güncel sahibi, görüntülenen satırların
    # sahibiyle aynı olmalıdır. Sahip değiştiyse (henüz yeniden taranmadıysa)
    # önceki sahibin kimliğiyle silme yapılmaz (kapalı-başarısız).
    silme_sahibi <- function() {
      uid <- coerce_user_id(resolve_current_user_id())
      if (is.na(uid) || uid <= 0 || !identical(galeri_sahibi$uid, uid)) return(NA_integer_)
      uid
    }
    silme_reddedildi <- function() {
      showToast(session, "Oturum kimliği değişti; galeri yenileniyor. Lütfen yeniden deneyin.", "warning")
      refresh_trigger(shiny::isolate(refresh_trigger()) + 1)
    }
    # Onay yalnızca O AN açık pencerenin belirteciyle gelirse işlenir: değiştirilen
    # ya da sahip değişiminde geçersizleşen pencereden gelen (zaten yolda olan
    # dahil) onay hiçbir şey silmez ve açık pencereyi kapatmaz.
    onay_penceresi_ac <- function(tur, sahip, bilgi = NULL) {
      onay_sahibi$sayac <- onay_sahibi$sayac + 1L
      # Tek modal açıktır: yeni pencere (diğer türde olsa da) önceki pencerenin
      # belirtecini geçersiz kılar; yolda kalan eski onay açık pencereyi etkilemez.
      onay_sahibi$tekil <- NULL
      onay_sahibi$tumu <- NULL
      belirtec <- sprintf("%s-%d", tur, onay_sahibi$sayac)
      onay_sahibi[[tur]] <- list(sahip = sahip, belirtec = belirtec, bilgi = bilgi)
      tags$button(if (identical(tur, "tumu")) "Tümünü sil" else "Sil",
                  id = ns("gallery_confirmation"), type = "button", class = "btn btn-danger",
                  onclick = sprintf("Shiny.setInputValue('%s', '%s', {priority: 'event'});",
                                    ns(paste0("confirm_", if (identical(tur, "tumu")) "clear_all_images" else "delete_image")),
                                    belirtec))
    }
    onay_penceresini_tuket <- function(tur, gelen) {
      kayit <- onay_sahibi[[tur]]
      if (!is.list(kayit) || !identical(as.character(gelen %||% "")[1], kayit$belirtec)) return(NULL)
      onay_sahibi[[tur]] <- NULL
      kayit
    }

    # Görsel silme mesaj metnini yerinde değiştirir (zaman/sayı damgası aynı
    # kalır); Söyleşi Geçmişi önbelleğindeki ilgili kayıt düşürülür.
    gecmis_onbellegini_dusur <- function(chat_ids = NULL) {
      dusur <- session$userData$mergen_gecmis_onbellek_dusur
      if (is.function(dusur)) try(dusur(chat_ids), silent = TRUE)
    }

    # Arama terimi olay güdümlü 300 ms debounce ile uygulanır; her oturumda
    # 300 ms'de bir sonsuza dek çalışan örnekleme zamanlayıcısı kaldırıldı.
    search_term_debounced <- shiny::debounce(shiny::reactive(input$search_images %||% ""), 300)

    observeEvent(input$search_images, {
      current_page(1)
    })

    # Arama: açıklama, dosya adı, ay etiketi ve sohbet başlığı üzerinden filtrele
    filtered_images <- reactive({
      # Normal sekme geçişlerinde önbellek değişmedikçe render tetiklenmez;
      # kullanıcının açık Yenile tıklaması ise gallery_revision üzerinden
      # aynı dosya listesinde bile ekranı bilinçli olarak tazeler.
      gallery_revision()
      kimlik_sinyali()
      imgs <- cached_images()
      if (!identical(galeri_sahibi$uid, coerce_user_id(resolve_current_user_id()))) {
        imgs <- empty_images_df()
      }
      term <- search_term_debounced()

      if (nrow(imgs) == 0) return(imgs)

	  if (nzchar(term)) {
        term_lower <- tolower(term)
        # Dosya adı, ay etiketi, açıklama ve söyleşi başlığı üzerinden ara
        matches <- grepl(term_lower, tolower(imgs$filename), fixed = TRUE) |
                   grepl(term_lower, tolower(imgs$month_label), fixed = TRUE) |
                   grepl(term_lower, tolower(imgs$description), fixed = TRUE) |
                   grepl(term_lower, tolower(imgs$chat_title), fixed = TRUE)
        imgs <- imgs[matches, , drop = FALSE]
      }

      imgs
    })

    total_pages <- reactive({
      n <- nrow(filtered_images())
      if (n == 0) return(0L)
      ceiling(n / images_per_page)
    })

    paginated_images <- reactive({
      imgs <- filtered_images()
      if (nrow(imgs) == 0) return(imgs)

      start_idx <- (current_page() - 1) * images_per_page + 1
      start_idx <- max(1, start_idx)
      end_idx <- min(start_idx + images_per_page - 1, nrow(imgs))

      imgs[start_idx:end_idx, , drop = FALSE]
    })

    observeEvent(filtered_images(), {
      total <- total_pages()
      if (total == 0) {
        current_page(1)
      } else if (current_page() > total) {
        current_page(total)
      }
    })

    observeEvent(input$first_page, { current_page(1) })
    observeEvent(input$last_page, { if (total_pages() > 0) current_page(total_pages()) })
    observeEvent(input$prev_page, { if (current_page() > 1) current_page(current_page() - 1) })
    observeEvent(input$next_page, { if (current_page() < total_pages()) current_page(current_page() + 1) })

    output$page_info <- renderText({
      if (total_pages() == 0) "" else sprintf("Sayfa %d / %d", current_page(), total_pages())
    })
    outputOptions(output, "page_info", suspendWhenHidden = FALSE)
    observe(mb_sayfalama_guncelle(current_page(), total_pages()))

    # Karo: görselin kendisi söyleşiyi açar; açıklama ve sil düğmesi altta belirir.
    gorsel_karosu <- function(row) {
      # Oturum kapsamlı URL: tam çözünürlüklü base64 gövdesi websocket'e
      # gömülmez; tarayıcı görseli tembel ve paralel çeker.
      kaynak <- mergen_serve_image_data_url(row$file_path, session = session)
      aciklama <- if (nzchar(row$description)) row$description else row$filename
      soylesi <- row$chat_title %||% ""
      tarih <- format(row$created_at, "%d.%m.%Y %H:%M")
      boyut <- paste(round(row$file_size / 1024, 1), "KB")
      bilgi <- paste(c(
        aciklama,
        paste0("Tarih: ", tarih),
        paste0("Boyut: ", boyut),
        paste0("Söyleşi: ", if (nzchar(soylesi)) soylesi else "Bilinmeyen söyleşi")
      ), collapse = " | ")
      kimlik <- list(chat_id = as.character(row$chat_id), file_path = as.character(row$file_path))
      soylesi_var <- !is.na(suppressWarnings(as.integer(row$chat_id)))

      tags$li(
        class = "gallery-card",
        id = paste0("img_card_", gsub("[^a-zA-Z0-9]", "_", row$filename)),
        tags$button(
          type = "button", class = "gallery-card-ac", title = bilgi,
          `aria-label` = paste("Söyleşiye git:", aciklama),
          onclick = if (soylesi_var) {
            mb_girdi_olayi(ns("navigate_to_chat"), kimlik)
          } else {
            "showToast('Bu görselin ait olduğu söyleşi bilgisi bulunamadı.', 'warning');"
          },
          if (is.null(kaynak)) {
            span(class = "gallery-card-placeholder", icon("image"))
          } else {
            tags$img(src = kaynak, alt = "", class = "gallery-card-image",
                     loading = "lazy", decoding = "async")
          }
        ),
        div(
          class = "gallery-card-serit",
          div(class = "gallery-card-bilgi",
              span(class = "gallery-card-aciklama", aciklama),
              span(paste(tarih, boyut, sep = " · "))),
          tags$button(
            type = "button", class = "mb-ikon-btn gallery-delete-btn",
            title = "Görseli sil", `aria-label` = paste("Görseli sil:", aciklama),
            onclick = mb_girdi_olayi(ns("delete_image_request"),
                                     c(kimlik, list(filename = as.character(row$filename)))),
            icon("trash-can")
          )
        )
      )
    }

    output$gallery_content <- renderUI({
      imgs <- paginated_images()

      # İlk tarama sürerken kullanıcı boş ekran yerine yükleme durumu görür.
      # Yükleme bayrağı yalnızca liste boşken okunur; aksi halde her sekme
      # ziyaretindeki tarama tüm ızgarayı yeniden render ettiriyordu.
      if (nrow(imgs) == 0 && isTRUE(gallery_loading())) {
        return(div(class = "mergen-loading-state", role = "status",
                   div(class = "mergen-loading-spinner"), p("Görseller yükleniyor")))
      }
      if (nrow(imgs) == 0) {
        if (nzchar(input$search_images %||% "")) {
          return(mb_bos_durum("magnifying-glass", "Sonuç bulunamadı", "Aramanızla eşleşen görsel yok."))
        }
        return(mb_bos_durum("image", "Henüz görsel yok",
                            "Görsel Uzmanı aracıyla oluşturduğunuz görseller burada toplanır."))
      }

      tum_aylar <- filtered_images()$month_key
      tagList(lapply(unique(imgs$month_key), function(ay) {
        sira <- which(imgs$month_key == ay)
        tagList(
          mb_liste_grup_basligi(imgs$month_label[sira[1]], paste(sum(tum_aylar == ay, na.rm = TRUE), "görsel")),
          tags$ul(class = "gallery-grid", lapply(sira, function(i) gorsel_karosu(imgs[i, ])))
        )
      }))
    })

    # NOT: gallery_content bilinçli olarak suspendWhenHidden varsayılanında
    # (TRUE) bırakılır. Aksi halde tüm galeri kartları (her görselin base64
    # gövdesi dahil) galeri sayfası hiç açılmadan soğuk açılışta render edilip
    # websocket üzerinden gönderiliyordu; bu, açılıştaki en büyük gizli
    # maliyetlerden biriydi. Sekme ilk açıldığında Shiny render'ı otomatik başlatır.

    observeEvent(input$delete_image_request, {
      req(input$delete_image_request)
      acan_sahip <- silme_sahibi()
      if (is.na(acan_sahip)) return(silme_reddedildi())
      info <- input$delete_image_request
      fname <- info$filename %||% "Bu görsel"

      # Sade onay: soru başlığı, tek satır sonuç; önce İptal, sonra kırmızı Sil.
      showModal(modalDialog(
        title = "Görsel silinsin mi?",
        tags$p(class = "modal-lead", paste0("'", fname, "' kalıcı olarak silinir. İlgili söyleşideki mesajda görselin silindiği belirtilir.")),
        footer = tagList(
          modalButton("İptal"),
          onay_penceresi_ac("tekil", acan_sahip, info)
        ),
        size = "s",
        easyClose = TRUE
      ))
    })

    observeEvent(input$confirm_delete_image, {
      kayit <- onay_penceresini_tuket("tekil", input$confirm_delete_image)
      if (is.null(kayit)) return(invisible(NULL))
      removeModal()
      # Silinecek görsel onay penceresinin açıldığı istekten alınır.
      info <- kayit$bilgi
      req(info$file_path)
      sahip <- silme_sahibi()
      if (is.na(sahip) || !identical(sahip, kayit$sahip)) return(silme_reddedildi())

      success <- delete_single_image(info$file_path, sahip, info$chat_id)
      if (success) {
        showToast(session, "Görsel silindi.", "warning")
        delete_image_trigger(list(file_path = info$file_path, chat_id = info$chat_id))
        # Yalnızca bir söyleşiye bağlı görsel silindiyse o söyleşinin geçmiş
        # önbelleği düşürülür; bağımsız görselde tüm önbellek sıfırlanmaz.
        silinen_cid <- as.character(info$chat_id %||% "")[1]
        if (!is.na(silinen_cid) && nzchar(silinen_cid)) {
          gecmis_onbellegini_dusur(silinen_cid)
        }
        refresh_trigger(refresh_trigger() + 1)
      } else {
        showToast(session, "Görsel silinemedi.", "error")
      }
    })

    observeEvent(input$clear_all_images, {
      imgs <- cached_images()
      if (nrow(imgs) > 0 || length(onay_sahibi$bekleyen)) {
        acan_sahip <- silme_sahibi()
        if (is.na(acan_sahip)) return(silme_reddedildi())
        showModal(modalDialog(
          title = "Tüm görseller silinsin mi?",
          tags$p(class = "modal-lead", sprintf("%d görselin tümü kalıcı olarak silinir; bu işlem geri alınamaz. İlgili söyleşilerdeki mesajlarda görsellerin silindiği belirtilir.", nrow(imgs))),
          footer = tagList(
            modalButton("İptal"),
            onay_penceresi_ac("tumu", acan_sahip, as.character(imgs$file_path))
          ),
          size = "s",
          easyClose = TRUE
        ))
      } else {
        showToast(session, "Silinecek görsel yok.", "info")
      }
    })

    observeEvent(input$confirm_clear_all_images, {
      kayit <- onay_penceresini_tuket("tumu", input$confirm_clear_all_images)
      if (is.null(kayit)) return(invisible(NULL))
      removeModal()
      sahip <- silme_sahibi()
      if (is.na(sahip) || !identical(sahip, kayit$sahip)) return(silme_reddedildi())
      deleted_count <- delete_all_user_images(sahip, onay_sahibi$bekleyen,
                                               onayli_yollar = kayit$bilgi)
      onay_sahibi$bekleyen <- attr(deleted_count, "incomplete")
      # Yalnızca mesajı değişen söyleşilerin geçmiş kaydı düşer; hiçbiri
      # değişmediyse önbellek korunur (ilgisiz söyleşiler yeniden okunmaz).
      etkilenen <- as.character(attr(deleted_count, "chat_ids") %||% character())
      if (length(etkilenen)) {
        gecmis_onbellegini_dusur(etkilenen)
        clear_all_trigger(list(chat_ids = etkilenen, onay = kayit$belirtec))
      }
      refresh_trigger(refresh_trigger() + 1)
      current_page(1)
      bildirim <- sprintf("%d görsel silindi.", deleted_count)
      if (length(onay_sahibi$bekleyen)) bildirim <- paste(bildirim, "Bazı söyleşi kayıtları güncellenemedi. Tümünü Temizle ile yeniden deneyin.")
      showToast(session, bildirim, "warning")
    })

    observeEvent(input$navigate_to_chat, {
      req(input$navigate_to_chat)
      # Aynı karta yeniden tıklama da yeni olaydır (reactiveVal aynı değeri yutar).
      navigate_to_chat_trigger(NULL)
      navigate_to_chat_trigger(input$navigate_to_chat)
    })

    observeEvent(input$refresh_gallery, {
      # Navigasyon gözlemcisi bu input'a Unix zaman damgası gönderir; bu durumda
      # başlangıç/sekme geçişinde görünür zorunlu re-render yapma. Kullanıcının
      # gerçek Yenile düğmesi ise actionButton sayacı (küçük integer) olarak gelir
      # ve bilinçli bir ekran tazelemesi ister.
      from_navigation <- is.numeric(input$refresh_gallery) &&
        length(input$refresh_gallery) == 1L &&
        is.finite(input$refresh_gallery) &&
        input$refresh_gallery > 1000000000

      # Sayfa açılışı veya manuel yenileme: tembel galeri artık etkin.
      gallery_activated(TRUE)

      if (isTRUE(from_navigation)) {
        refresh_trigger(refresh_trigger() + 1)
      } else {
        refresh_gallery_cache(force = TRUE)
        showToast(session, "Galeri yenileniyor...", "info")
      }
    })

    return(list(
      delete_image = delete_image_trigger,
      clear_all_images = clear_all_trigger,
      navigate_to_chat = navigate_to_chat_trigger,
      refresh = function() refresh_trigger(refresh_trigger() + 1)
    ))
  })
}