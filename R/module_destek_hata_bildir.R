# Dosya Yolu: R/module_destek_hata_bildir.R
# Açıklama: Hata Bildirimi alt modülü.
#            Hata konuları, kategoriler, öncelik seviyesi, açıklama ve
#            dosya ekleri (ekler) yönetimini sağlar.

# ==============================================================================
# HATA BİLDİR UI
# ==============================================================================

destekHataBildirUI <- function(id) {
  ns <- NS(id)
  tagList(
    div(
      class = "destek-form-card",

      # Konu (Zorunlu - Çoklu giriş) - Dinamik etiket JS ile güncellenir
      div(
        class = "destek-form-group",
        tags$label(
          class = "destek-form-label destek-label-required",
          id = ns("konu_label"),
          `for` = ns("konu_1"),
          "Konu"
        ),
        div(
          id = ns("konular_container"),
          class = "destek-konular-container",
          # İlk konu girişi
          div(
            class = "destek-konu-row",
            `data-index` = "1",
            tags$input(
              type = "text",
              class = "destek-text-input destek-konu-input",
              id = ns("konu_1"),
              placeholder = "Örn: Profil resmi yüklenmiyor",
              maxlength = "200",
              oninput = sprintf("destekCollectKonular('%s')", ns(""))
            )
          )
        ),
        # Yeni konu ekleme butonu
        div(
          class = "destek-add-btn-wrapper",
          tags$button(
            id = ns("konu_ekle_btn"),
            class = "destek-add-btn",
            type = "button",
            onclick = sprintf("destekAddKonu('%s')", ns("")),
            icon("plus"),
            "Konu ekle"
          )
        ),
        div(id = ns("hata_konular"), class = "destek-error-msg", style = "display:none;",
          icon("circle-exclamation"),
          "Lütfen en az bir konu girin."
        )
      ),

      # Kategori (Zorunlu - Çoklu seçim): sade seçim çipleri
      div(
        class = "destek-form-group",
        tags$label(
          class = "destek-form-label destek-label-required",
          id = ns("kategori_etiket"),
          "Kategori"
        ),
        div(
          class = "destek-category-container",
          id = ns("kategori_container"),
          role = "group",
          `aria-labelledby` = ns("kategori_etiket"),
          lapply(list(
            list(id = "arayuz", label = "Arayüz / Tasarım"),
            list(id = "fonksiyonellik", label = "Fonksiyonellik"),
            list(id = "performans", label = "Performans"),
            list(id = "cokme", label = "Çökme / Hata"),
            list(id = "diger", label = "Diğer")
          ), function(kat) {
            tags$button(
              type = "button",
              class = "destek-category-btn",
              `data-category` = kat$id,
              `aria-pressed` = "false",
              onclick = sprintf(
                "destekToggleCategory(this, '%s')",
                ns("secili_kategoriler")
              ),
              kat$label
            )
          })
        ),
        tags$input(
          type = "hidden",
          id = ns("secili_kategoriler"),
          name = ns("secili_kategoriler"),
          value = ""
        ),
        div(id = ns("hata_kategoriler"), class = "destek-error-msg", style = "display:none;",
          icon("circle-exclamation"),
          "Lütfen en az bir kategori seçin."
        )
      ),

      # Öncelik Seviyesi (Opsiyonel - seçim iptal edilebilir): sözel ölçek
      div(
        class = "destek-form-group",
        tags$label(class = "destek-form-label", id = ns("oncelik_etiket"), "Öncelik"),
        div(
          class = "destek-priority-container",
          id = ns("oncelik_container"),
          role = "group",
          `aria-labelledby` = ns("oncelik_etiket"),
          lapply(list(
            list(id = "dusuk", label = "Düşük"),
            list(id = "orta", label = "Orta"),
            list(id = "yuksek", label = "Yüksek"),
            list(id = "kritik", label = "Kritik")
          ), function(onc) {
            tags$button(
              type = "button",
              class = "destek-priority-btn",
              `data-priority` = onc$id,
              `aria-pressed` = "false",
              onclick = sprintf(
                "destekSelectPriority(this, '%s')",
                ns("secili_oncelik")
              ),
              onc$label
            )
          })
        ),
        tags$input(
          type = "hidden",
          id = ns("secili_oncelik"),
          name = ns("secili_oncelik"),
          value = ""
        )
      ),

      # Açıklama & Yeniden Üretme Adımları (Zorunlu)
      div(
        class = "destek-form-group",
        tags$label(
          class = "destek-form-label destek-label-required",
          `for` = ns("hata_aciklama"),
          "Açıklama ve yeniden üretme adımları"
        ),
        div(
          class = "destek-textarea-wrapper",
          tags$textarea(
            id = ns("hata_aciklama"),
            class = "destek-textarea destek-textarea-lg",
            placeholder = "Sorunu nasıl yaşadığınızı adım adım anlatın...",
            maxlength = "500",
            rows = 6,
            oninput = sprintf("destekUpdateCharCount(this, '%s')", ns("aciklama_counter"))
          ),
          span(id = ns("aciklama_counter"), class = "destek-char-counter", "0 / 500")
        ),
        div(id = ns("hata_aciklama_msg"), class = "destek-error-msg", style = "display:none;",
          icon("circle-exclamation"),
          "Lütfen açıklama alanını doldurun."
        )
      ),

      # Ekler (Opsiyonel - Sürükle-Bırak)
      div(
        class = "destek-form-group",
        tags$label(class = "destek-form-label", "Ekler"),
        div(
          id = ns("upload_zone"),
          class = "destek-upload-zone",
          role = "button",
          tabindex = "0",
          `aria-label` = "Dosya ekleyin: sürükleyip bırakın veya göz atın",
          onkeydown = sprintf(
            "if(!event.ctrlKey && !event.metaKey && !event.altKey && !event.repeat && (event.key === 'Enter' || event.key === ' ')) { event.preventDefault(); document.getElementById('%s').click(); }",
            ns("dosya_input")
          ),
          ondragover = "event.preventDefault(); this.classList.add('destek-drag-over');",
          ondragleave = "this.classList.remove('destek-drag-over');",
          ondrop = sprintf("destekHandleDrop(event, '%s')", ns("")),
          onclick = sprintf("document.getElementById('%s').click();", ns("dosya_input")),
          div(class = "destek-upload-content",
            icon("cloud-arrow-up", class = "destek-upload-icon"),
            p(class = "destek-upload-text",
              "Dosyaları sürükleyin veya ",
              tags$span(class = "destek-upload-link", "göz atın")
            ),
            p(class = "destek-upload-hint",
              "PNG, JPG, GIF, MP4 \U2022 Maks. 10MB")
          )
        ),
        # Gizli dosya girişi
        tags$input(
          type = "file",
          id = ns("dosya_input"),
          style = "display:none;",
          multiple = "multiple",
          accept = "image/png,image/jpeg,image/gif,video/mp4"
        ),
        # Yüklenen dosya listesi
        div(
          id = ns("dosya_listesi"),
          class = "destek-file-list"
        )
      ),

      # Gönder butonu
      div(
        class = "destek-form-actions",
        actionButton(
          ns("gonder_hata"),
          label = "Gönder",
          class = "btn-primary destek-submit-btn",
          title = "Ctrl + Enter ile gönder"
        )
      )
    )
  )
}

# ==============================================================================
# HATA BİLDİR SERVER
# ==============================================================================

destekHataBildirServer <- function(id, current_user_id) {
  moduleServer(id, function(input, output, session) {
    ns <- session$ns

    resolve_current_user_id <- function() {
      resolve_effective_user_id(
        session = session,
        current_user_id = current_user_id
      )
    }

    yuklenen_dosyalar <- reactiveVal(list())
    basarili_trigger <- reactiveVal(0)

    # Ek dosyaların fiziksel kökü sunucu tarafından belirlenir; istemciden gelen
    # hiçbir yol bu kökün dışını gösteremez.
    destek_ek_koku <- function() {
      kok <- tryCatch(
        normalizePath("destek_uploads", winslash = "/", mustWork = FALSE),
        error = function(e) "destek_uploads"
      )
      sub("/+$", "", gsub("\\\\", "/", kok))
    }

    # Tarayıcı dosya adına güvenilmez: yol ayırıcı/'..' içeren bir ad hedef yolu
    # destek_uploads kökünün dışına taşıyabilirdi. Yalnızca taban ad kullanılır.
    destek_ek_adi_temizle <- function(ad) {
      ad <- as.character(ad %||% "")[1]
      if (is.na(ad)) ad <- ""
      ad <- basename(gsub("\\\\", "/", ad))
      ad <- gsub("[/\\\\]", "_", ad)
      # Windows normal dosya adında `: * ? " < > |` kabul etmez; Windows DIŞI
      # bir istemciden gelen `log:1.png` gibi bir ad `file.copy()` çağrısını
      # sunucuda başarısız kılıyordu.
      # VİRGÜL de değiştirilir: kayıt akışı yolları `paste(..., collapse = ",")`
      # ile birleştirir, yönetici detay akışı `EkDosyaYollari` değerini virgülle
      # böler. `rapor,v2.png` gibi bir dosya İKİ yol olarak okunuyor ve
      # açılamıyordu.
      ad <- gsub("[:*?\"<>|,]", "_", ad, perl = TRUE)
      # Ad bileşeninin sonundaki nokta/boşluk da Windows'ta geçersizdir.
      ad <- sub("[ .]+$", "", ad)
      if (ad %in% c("", ".", "..")) ad <- "ek"
      ad
    }

    # Ek yolu YALNIZCA ETKİN KULLANICININ kendi alt klasöründe olabilir. Ortak
    # `destek_uploads` kökünü denetlemek yeterli değildi: aynı tarayıcı
    # oturumunda kimlik değişirse (token süresi dolup yeniden giriş) yeni
    # kullanıcı, eski kullanıcının ekini silebiliyor ya da kendi bildirimine
    # ekleyebiliyordu.
    destek_ek_yolu_guvenli <- function(yol, user_id = NULL) {
      yol <- as.character(yol %||% "")[1]
      if (is.na(yol) || !nzchar(yol)) return(FALSE)

      yol_slash <- sub("/+$", "", gsub("\\\\", "/", yol))
      if (!nzchar(yol_slash)) return(FALSE)
      if (grepl("(^|/)\\.\\.(/|$)", yol_slash, perl = TRUE)) return(FALSE)

      # HEDEF DOSYA HENÜZ VAR OLMAYABİLİR. POSIX'te
      # `normalizePath(yol, mustWork = FALSE)` var olmayan yolu OLDUĞU GİBİ
      # (göreli) döndürürken `destek_ek_koku()` MUTLAK yol üretiyor; önek kıyası
      # bu yüzden FALSE oluyor ve kimliği doğrulanmış HER yükleme `file.copy()`
      # çalışmadan reddediliyordu. ÜST DİZİN (çağrı anında zaten oluşturulmuştur)
      # normalize edilir ve hedef `basename()` ile yeniden kurulur.
      ust <- tryCatch(
        normalizePath(dirname(yol_slash), winslash = "/", mustWork = FALSE),
        error = function(e) dirname(yol_slash)
      )
      ust <- sub("/+$", "", gsub("\\\\", "/", ust))
      hedef <- paste0(ust, "/", basename(yol_slash))
      if (grepl("(^|/)\\.\\.(/|$)", hedef, perl = TRUE)) return(FALSE)

      uid <- suppressWarnings(as.integer(user_id %||% NA_integer_)[1])
      kok <- if (!is.na(uid) && uid > 0L) {
        paste0(destek_ek_koku(), "/", as.character(uid), "/")
      } else {
        paste0(destek_ek_koku(), "/")
      }

      startsWith(hedef, kok)
    }

    observeEvent(input$dosya_bilgisi, {
      dosya_verisi <- input$dosya_bilgisi
      if (is.null(dosya_verisi)) return()

      mevcut <- yuklenen_dosyalar()

      if (!is.null(dosya_verisi$size) && dosya_verisi$size > 10 * 1024 * 1024) {
        showToast(session, "Dosya boyutu 10MB'dan büyük olamaz.", "error")
        return()
      }

      # İstemciden gelen `path` alanına GÜVENİLMEZ: keyfi sunucu dosyasının
      # silinmesine veya eke iliştirilmesine yol açıyordu. Fiziksel yol yalnızca
      # gerçek fileInput yükleme yolunda sunucu tarafından üretilir.
      mevcut[[length(mevcut) + 1]] <- list(
        name = as.character(dosya_verisi$name %||% "")[1],
        size = suppressWarnings(as.numeric(dosya_verisi$size %||% NA_real_)[1]),
        path = NULL
      )
      yuklenen_dosyalar(mevcut)
    }, ignoreInit = TRUE)

    # Kimlik DEĞİŞİRSE ek durumu temizlenir: aksi hâlde yeni kullanıcı, önceki
    # kullanıcının ek listesini görmeye devam ediyordu.
    ek_sahibi_uid <- reactiveVal(NA_integer_)
    # Silinemeyen ekler yeniden denenmek üzere kuyrukta tutulur; yeni kullanıcıya
    # GÖRÜNMEZLER (liste her durumda temizlenir).
    #
    # Her öğe KENDİ sahibini taşır (`list(path=, owner=)`). Yalnızca yol
    # saklandığında, bir sonraki kimlik değişiminde TÜM kuyruk o turun `onceki`
    # sahibine göre doğrulanıyordu: A'nın silinemeyen dosyası A -> B geçişinde
    # kuyruğa giriyor, B -> C geçişinde A'nın yolu B kökünde olmadığı için
    # atlanıyor ve `kalan` listesine geri EKLENMEDİĞİ için dosya diskte kalıcı
    # olarak yetim kalıyor, bir daha hiç denenmiyordu.
    ek_silme_kuyrugu <- reactiveVal(list())

    observe({
      aktif <- suppressWarnings(as.integer(resolve_current_user_id())[1])
      onceki <- isolate(ek_sahibi_uid())
      if (identical(aktif, onceki)) return(invisible(NULL))

      ek_sahibi_uid(aktif)
      if (is.na(onceki)) return(invisible(NULL))

      # GÖNDERİLMEMİŞ ekler diskte KALMAMALIDIR: hiçbir modül/oturum yaşam
      # döngüsü `destek_uploads/<eski-uid>/...` dosyalarını kaldırmıyordu.
      # Bu turda gönderilmemiş ekler ÖNCEKİ sahibe aittir; kuyruktakiler ise
      # kendi sahiplerini zaten taşır.
      adaylar <- c(
        isolate(ek_silme_kuyrugu()),
        lapply(isolate(yuklenen_dosyalar()), function(e) {
          list(path = as.character(e$path %||% "")[1], owner = onceki)
        })
      )

      yollar <- vapply(adaylar, function(e) as.character(e$path %||% "")[1], character(1))
      anahtar <- paste0(
        vapply(adaylar, function(e) as.character(e$owner %||% NA_integer_)[1], character(1)),
        "|", yollar
      )
      adaylar <- adaylar[!is.na(yollar) & nzchar(yollar) & !duplicated(anahtar)]

      kalan <- list()
      for (ek in adaylar) {
        ek_yolu <- as.character(ek$path %||% "")[1]
        # Silme YALNIZCA ÖĞENİN KENDİ sahibinin alt klasöründe geçerlidir.
        # Sahip çözülemezse KAPALI-BAŞARISIZ: `destek_ek_yolu_guvenli()` NA
        # kimlikte ortak `destek_uploads` köküne düşer ve başka bir kullanıcının
        # alt klasöründeki yol da denetimi geçebilirdi.
        ek_sahibi <- suppressWarnings(as.integer(ek$owner %||% NA_integer_)[1])
        if (is.na(ek_sahibi) || ek_sahibi <= 0L) next
        if (!isTRUE(destek_ek_yolu_guvenli(ek_yolu, ek_sahibi))) next
        if (!isTRUE(file.exists(ek_yolu))) next
        silindi <- isTRUE(suppressWarnings(file.remove(ek_yolu))) &&
          !isTRUE(file.exists(ek_yolu))
        if (!silindi) kalan[[length(kalan) + 1L]] <- ek
      }
      ek_silme_kuyrugu(kalan)

      if (length(isolate(yuklenen_dosyalar())) > 0L) {
        yuklenen_dosyalar(list())
        shinyjs::runjs(sprintf("destekUpdateFileList('%s', []);", ns("")))
      }
    })

    observeEvent(input$dosya_sil, {
      idx <- as.integer(input$dosya_sil)
      if (is.null(idx) || is.na(idx)) return()

      mevcut <- yuklenen_dosyalar()
      if (idx >= 1 && idx <= length(mevcut)) {
        silinecek <- mevcut[[idx]]$path
        aktif_uid <- resolve_current_user_id()
        # Sahibi FARKLI olan ek silinemez: kayıt yalnızca sahibinin alt
        # klasöründe geçerlidir.
        if (!is.null(silinecek) &&
            !isTRUE(destek_ek_yolu_guvenli(silinecek, aktif_uid))) {
          showToast(session, "Bu ek bu oturuma ait değil.", "warning")
          return(invisible(NULL))
        }
        silme_tamam <- TRUE
        if (!is.null(silinecek) && destek_ek_yolu_guvenli(silinecek, aktif_uid) &&
            file.exists(silinecek)) {
          # file.remove() kilitli dosya / erişim hatasında FALSE döner. Ek
          # durumunu yine de kaldırmak, dosyayı destek_uploads altında bırakıp
          # kullanıcıyı ne silebilir ne gönderebilir hâle getiriyordu.
          silme_tamam <- isTRUE(suppressWarnings(file.remove(silinecek))) &&
            !isTRUE(file.exists(silinecek))
        }

        if (!isTRUE(silme_tamam)) {
          showToast(session, "Dosya silinemedi; lütfen tekrar deneyin.", "error")
          return(invisible(NULL))
        }

        mevcut[[idx]] <- NULL
        yuklenen_dosyalar(mevcut)

        shinyjs::runjs(sprintf(
          "destekUpdateFileList('%s', %s);",
          ns(""),
          jsonlite::toJSON(lapply(mevcut, function(d) {
            list(name = d$name, size = d$size)
          }), auto_unbox = TRUE)
        ))
      }
    }, ignoreInit = TRUE)

    observeEvent(input$dosya_input, {
      dosyalar <- input$dosya_input
      if (is.null(dosyalar)) return()

      effective_user_id <- resolve_current_user_id()
      if (effective_user_id <= 0) {
        showToast(session, "Kimlik doğrulama tamamlanmadan dosya yüklenemez.", "warning")
        return(invisible(NULL))
      }

      if (is.data.frame(dosyalar)) {
        for (i in seq_len(nrow(dosyalar))) {
          dosya <- dosyalar[i, ]
          if (dosya$size > 10 * 1024 * 1024) {
            showToast(session, paste0(dosya$name, " dosyası 10MB sınırını aşıyor."), "error")
            next
          }

          hedef_dir <- file.path("destek_uploads", as.character(effective_user_id))
          if (!dir.exists(hedef_dir)) dir.create(hedef_dir, recursive = TRUE)

          # ÇARPIŞMA GÜVENLİ AD: yalnızca saniye çözünürlüklü damga, aynı
          # saniyede yüklenen iki ekte aynı yolu üretiyor; `file.copy()`
          # varsayılan `overwrite = FALSE` ile FALSE dönüyor ve yeni ek ESKİ
          # dosyayı gösteriyordu.
          hedef_yol <- file.path(
            hedef_dir,
            paste0(
              format(Sys.time(), "%Y%m%d%H%M%S"), "_",
              basename(tempfile("")), "_",
              destek_ek_adi_temizle(dosya$name)
            )
          )

          if (!destek_ek_yolu_guvenli(hedef_yol, effective_user_id)) {
            showToast(session, paste0(dosya$name, " dosyası güvenli konuma yazılamadı."), "error")
            next
          }

          # KOPYA DOĞRULANIR: sonuç yok sayıldığında hiç kaydedilmemiş bir ek
          # arayüzde/DB'de kayıtlı görünüyordu.
          kopyalandi <- isTRUE(tryCatch(
            suppressWarnings(file.copy(dosya$datapath, hedef_yol)),
            error = function(e) FALSE
          ))
          if (!kopyalandi || !file.exists(hedef_yol)) {
            try(unlink(hedef_yol, force = TRUE), silent = TRUE)
            showToast(session, paste0(dosya$name, " dosyası kaydedilemedi."), "error")
            next
          }

          mevcut <- yuklenen_dosyalar()
          mevcut[[length(mevcut) + 1]] <- list(
            name = dosya$name,
            size = dosya$size,
            path = hedef_yol
          )
          yuklenen_dosyalar(mevcut)
        }

        mevcut <- yuklenen_dosyalar()
        shinyjs::runjs(sprintf(
          "destekUpdateFileList('%s', %s);",
          ns(""),
          jsonlite::toJSON(lapply(mevcut, function(d) {
            list(name = d$name, size = d$size)
          }), auto_unbox = TRUE)
        ))
      }
    }, ignoreInit = TRUE)

    observeEvent(input$gonder_hata, {
      hatalar <- FALSE

      konular_text <- input$konular_birlesik
      if (is.null(konular_text) || !nzchar(trimws(konular_text %||% ""))) {
        shinyjs::show("hata_konular")
        hatalar <- TRUE
      } else {
        shinyjs::hide("hata_konular")
      }

      kategoriler <- input$secili_kategoriler
      if (is.null(kategoriler) || kategoriler == "") {
        shinyjs::show("hata_kategoriler")
        hatalar <- TRUE
      } else {
        shinyjs::hide("hata_kategoriler")
      }

      aciklama <- input$hata_aciklama
      if (is.null(aciklama) || !nzchar(trimws(aciklama %||% ""))) {
        shinyjs::show("hata_aciklama_msg")
        hatalar <- TRUE
      } else {
        shinyjs::hide("hata_aciklama_msg")
      }

      if (hatalar) {
        showToast(session, "Lütfen zorunlu alanları doldurun: İşaretli alanları kontrol edin.", "error")
        return(invisible(NULL))
      }

      effective_user_id <- resolve_current_user_id()
      if (effective_user_id <= 0) {
        showToast(session, "Kimlik doğrulama tamamlanmadan hata bildirimi gönderilemez.", "warning")
        return(invisible(NULL))
      }

      dosyalar <- yuklenen_dosyalar()
      # Yalnızca ETKİN KULLANICININ kökü içindeki ve HÂLÂ VAR OLAN ek yolları
      # kaydedilir. Yükleme ile gönderim arasında silinen bir ek, var olmayan
      # yol olarak `ek_dosya_yollari` alanına yazılıyordu.
      gecerli_yollar <- Filter(
        function(yol) {
          isTRUE(destek_ek_yolu_guvenli(yol, effective_user_id)) &&
            isTRUE(file.exists(yol))
        },
        vapply(dosyalar, function(d) as.character(d$path %||% "")[1], character(1))
      )
      ek_yollari <- if (length(gecerli_yollar) > 0) {
        paste(gecerli_yollar, collapse = ",")
      } else {
        NULL
      }

      tryCatch({
        destek_hata_bildir_kaydet(
          user_id = effective_user_id,
          konular = konular_text,
          kategoriler = kategoriler,
          oncelik = if (!is.null(input$secili_oncelik) && nzchar(input$secili_oncelik)) input$secili_oncelik else "belirtilmedi",
          aciklama = aciklama,
          ek_dosya_yollari = ek_yollari
        )

        yuklenen_dosyalar(list())
        shinyjs::runjs(sprintf("destekResetBugForm('%s');", ns("")))
        basarili_trigger(basarili_trigger() + 1)

      }, error = function(e) {
        cat("[DESTEK] Hata bildirimi kaydedilemedi:", conditionMessage(e), "\n")
        showToast(session, "Hata bildirimi kaydedilemedi. Lütfen tekrar deneyin.", "error")
      })
    })

    return(list(
      basarili = reactive(basarili_trigger())
    ))
  })
}