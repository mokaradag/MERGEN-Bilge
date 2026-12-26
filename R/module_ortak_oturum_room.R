# ==============================================================================
# Dosya Yolu: R/module_ortak_oturum_room.R
# Açıklama: Ortak Oturum odası sunucu modülü: mesaj akışı yoklama, oda içi
#           yazışma ("Odaya Yaz"), yapay zekâ sorusu ("Yapay Zekâya Sor"),
#           katılımcı çağırma paneli, katılımcı yönetimi, ortak belge
#           kopyalama ve odadan ayrılma/arşivleme eylemleri.
#
# Sözleşmeler:
#   * OdaMesajı ASLA LLM tetiklemez; tek LLM yolu "Yapay Zekâya Sor" eylemidir.
#   * Oda başına TEK aktif yanıt üretimi: kilit DB'dedir
#     (ortak_db_uretim_kilidi_al); kilit doluysa kullanıcıya açık
#     "Yanıt üretimi sürüyor" mesajı gösterilir.
#   * Tüm yazma eylemleri sunucu tarafında rol/erişim doğrulamasından geçer
#     (DB katmanı fail-closed); UI gizlemesi tek başına güvenlik değildir.
#   * Yapay zekâ çağrısı worker'da koşar (tracked_future_promise); DB
#     kalıcılığı ana süreçteki promise callback'inde yapılır.
# ==============================================================================

ortakOturumRoomServer <- function(id,
                                  current_user_id,
                                  aktif_oturum,
                                  on_close = function() NULL,
                                  parent_session = NULL) {
  moduleServer(id, function(input, output, session) {
    ns <- session$ns

    yenile_sayaci <- reactiveVal(0L)
    by_yenile_sayaci <- reactiveVal(0L)
    yonetilen_kullanici <- reactiveVal(NULL)
    secili_model <- reactiveVal("")
    secili_persona <- reactiveVal("")
    # Kompakt rol sinyali: model/persona açılır menüleri yalnızca ROL değişince
    # yeniden çizilsin diye (4 sn yoklamada değil); menü seçimi/odaklanması bozulmaz.
    oda_rol <- reactiveVal("")

    # Değişime duyarlı veri deposu: 4 sn yoklama DB'den çeker ama bu reactiveVal'lar
    # yalnızca içerik GERÇEKTEN değiştiğinde (identical değilse) invalide olur.
    # Böylece hiçbir değişiklik yokken gereksiz yeniden render + Shiny.bindAll
    # tetiklenmez; oda açık kaldıkça biriken "Duplicate input IDs" uyarısı önlenir.
    oturum_rv <- reactiveVal(NULL)
    katilim_rv <- reactiveVal(NULL)
    mesajlar_rv <- reactiveVal(data.frame())
    katilimcilar_rv <- reactiveVal(data.frame())
    belgeler_rv <- reactiveVal(data.frame())
    canli_rv <- reactiveVal(data.frame())
    uretim_rv <- reactiveVal(NULL)
    kuyruk_rv <- reactiveVal(data.frame())
    fetch_tetik <- reactiveVal(0L)

    oo_bildir <- function(mesaj, tur = "message") {
      shiny::showNotification(mesaj, type = tur, duration = 6)
    }

    # Tek DB çekme noktası: tüm oda verisini reactiveVal'lara yazar. reactiveVal
    # identical değeri atandığında invalide etmediği için yeniden render değişime
    # duyarlı olur. Hem periyodik yoklama hem manuel tazeleme buradan geçer.
    fetch_now <- function() {
      oturum_id <- isolate(aktif_oturum())
      if (is.null(oturum_id)) {
        oturum_rv(NULL); katilim_rv(NULL)
        mesajlar_rv(data.frame()); katilimcilar_rv(data.frame())
        belgeler_rv(data.frame()); canli_rv(data.frame())
        uretim_rv(NULL); kuyruk_rv(data.frame())
        return(invisible(NULL))
      }
      uid <- isolate(current_user_id())

      oturum_rv(ortak_db_oturum_getir(oturum_id))
      katilim <- ortak_db_katilimci_getir(oturum_id, uid)
      katilim_rv(katilim)
      mesajlar_rv(ortak_db_mesajlari_getir(oturum_id, uid))
      belgeler_rv(ortak_db_dosyalar(oturum_id, uid))
      uretim_rv(ortak_db_aktif_uretim_detay(oturum_id))
      kuyruk_rv(ortak_db_kuyruk_bekleyenler(oturum_id))

      # Canlı durum: yalnızca sınıflandırma + oda görünürlüğü tutulur; ham kalp
      # atışı zaman damgası dışlanır ki her kalp atışı yazımında (20-30 sn) frame
      # değişmesin ve katılımcı listesi gereksiz yere yeniden çizilmesin.
      canli <- ortak_db_canli_durumlar()
      if (is.data.frame(canli) && nrow(canli) > 0L) {
        tutulacak <- intersect(
          c("KullaniciID", "CanliDurum", "SonGorulenOrtakOturumID"),
          names(canli)
        )
        canli <- canli[, tutulacak, drop = FALSE]
      }
      canli_rv(canli)

      if (!is.null(katilim) && ortak_icerik_erisimi_var_mi(katilim$KatilimDurumu[1])) {
        katilimcilar_rv(ortak_db_katilimci_listesi(oturum_id))
      } else {
        katilimcilar_rv(data.frame())
      }
      invisible(NULL)
    }

    # Manuel tazeleme: eylem sonrası (mesaj gönderme, davet, arşiv vb.) anında
    # yeniden çekme + eski davranış için yenile_sayaci bumped (invites paneli
    # ctx$yenile_sayaci'ye bağlı).
    oo_yenile <- function() {
      fetch_tetik(isolate(fetch_tetik()) + 1L)
      yenile_sayaci(isolate(yenile_sayaci()) + 1L)
    }

    # Periyodik yoklama: yalnızca oda açıkken; tek zamanlayıcı zinciri.
    # UYARLANIR KADANS: aktif yanıt üretimi/kuyruk varken 1,5 sn'ye iner —
    # kısmi yanıt ve canlı ajan ilerlemesi tüm katılımcılara neredeyse gerçek
    # zamanlı ulaşır; boşta 4 sn'lik sakin kadansa döner (değişime duyarlı
    # reactiveVal deposu sayesinde boş turlar yeniden render tetiklemez).
    observe({
      req(aktif_oturum())

      detay <- isolate(uretim_rv())
      calisiyor <- !is.null(detay) &&
        identical(as.character(detay$KilitDurumu[1] %||% ""), "Çalışıyor")
      bekleyen <- isolate(kuyruk_rv())
      bekleyen_var <- is.data.frame(bekleyen) && nrow(bekleyen) > 0L

      invalidateLater(if (calisiyor || bekleyen_var) 1500 else 4000, session)
      fetch_now()
      by_yenile_sayaci(isolate(by_yenile_sayaci()) + 1L)
    })

    # Manuel tazeleme tetikleyicisi (anında yeniden çekme).
    observeEvent(fetch_tetik(), {
      fetch_now()
    }, ignoreInit = TRUE)

    # Oda değiştiğinde model ve persona seçimini oturum kaydından çöz (varsa).
    observeEvent(aktif_oturum(), {
      oturum_id <- aktif_oturum()
      secili_model("")
      secili_persona("")
      if (is.null(oturum_id)) {
        fetch_now()
        return(invisible(NULL))
      }
      fetch_now()
      # Persona odanın kaydından okunur; yoksa oturum kimliğinden deterministik
      # varsayılana düşer (persona metadata'sı olmayan eski oturumlar için).
      bilgi <- isolate(oturum_rv())
      persona_secim <- if (!is.null(bilgi)) as.character(bilgi$SecilenPersona[1] %||% "") else ""
      secili_persona(ortak_oturum_persona_kimligi(persona_secim, oturum_id))
    }, ignoreNULL = FALSE)

    # Rol sinyalini yalnızca gerçekten değiştiğinde güncelle (menü stabilitesi).
    observe({
      katilim <- benim_katilimim()
      yeni <- if (is.null(katilim)) "" else as.character(katilim$Rol[1] %||% "")
      if (!identical(isolate(oda_rol()), yeni)) {
        oda_rol(yeni)
      }
    })

    # Odanın etkin personası: mesaj avatarları/adları tüm katılımcılarda güncel
    # kalsın diye oturum kaydından çözülür (değişime duyarlı veri deposundan).
    etkin_persona <- reactive({
      oturum_id <- aktif_oturum()
      if (is.null(oturum_id)) {
        return(ortak_oturum_persona_gorunumu(NULL))
      }
      bilgi <- oturum_rv()
      persona_secim <- if (!is.null(bilgi)) as.character(bilgi$SecilenPersona[1] %||% "") else ""
      ortak_oturum_persona_gorunumu(persona_secim, oturum_id)
    })

    oturum_bilgisi <- reactive(oturum_rv())
    benim_katilimim <- reactive(katilim_rv())
    mesajlar <- reactive(mesajlar_rv())
    katilimcilar <- reactive(katilimcilar_rv())
    belgeler <- reactive(belgeler_rv())
    canli_durumlar <- reactive(canli_rv())

    kullanici_canli_durumu <- function(kullanici_id) {
      durumlar <- canli_durumlar()
      if (!is.data.frame(durumlar) || nrow(durumlar) == 0L) {
        return("ÇevrimDışı")
      }
      satir <- durumlar[durumlar$KullaniciID == kullanici_id, , drop = FALSE]
      if (nrow(satir) == 0L) {
        return("ÇevrimDışı")
      }
      as.character(satir$CanliDurum[1])
    }

    # Kullanıcı şu an BU odaya mı bakıyor? (yeşil "bu odada" göstergesi için)
    kullanici_bu_odada_mi <- function(kullanici_id) {
      durumlar <- canli_durumlar()
      oturum_id <- aktif_oturum()
      if (is.null(oturum_id) || !is.data.frame(durumlar) || nrow(durumlar) == 0L ||
          !"SonGorulenOrtakOturumID" %in% names(durumlar)) {
        return(FALSE)
      }
      satir <- durumlar[durumlar$KullaniciID == kullanici_id, , drop = FALSE]
      if (nrow(satir) == 0L) {
        return(FALSE)
      }
      identical(
        suppressWarnings(as.integer(satir$SonGorulenOrtakOturumID[1])),
        suppressWarnings(as.integer(oturum_id))
      ) && identical(as.character(satir$CanliDurum[1]), "Çevrimİçi")
    }

    baslik_katilimcilari <- reactive(oo_katilanlar(katilimcilar()))

    output$oda_baslik_alani <- renderUI({
      bilgi <- oturum_bilgisi()
      req(bilgi)

      by_odasi <- identical(bilgi$KaynakTuru[1], "BilgeYolaç")
      durum <- oo_gorunen_metin(bilgi$OturumDurumu, "")
      kisi_sayisi <- nrow(baslik_katilimcilari())
      belge_df <- belgeler()
      belge_sayisi <- if (is.data.frame(belge_df)) nrow(belge_df) else 0L

      # Kısa meta satırı: tür · katılımcı · belge (etkin değilse durum da).
      meta <- c(
        if (by_odasi) "Ortak Bilge Yolaç" else "Ortak söyleşi",
        sprintf("%d katılımcı", kisi_sayisi),
        if (!by_odasi) sprintf("%d belge", belge_sayisi) else NULL,
        if (nzchar(durum) && !identical(durum, "Aktif")) durum else NULL
      )

      tagList(
        h3(class = "oo-oda-baslik-metin", HTML(htmltools::htmlEscape(
          oo_gorunen_metin(bilgi$Baslik, "Ortak Oturum")
        ))),
        tags$p(class = "oo-oda-meta", HTML(htmltools::htmlEscape(paste(meta, collapse = " · "))))
      )
    })

    # Çekmece düğmesi: söyleşi odasında "Belgeler N", Bilge Yolaç odasında
    # "Çalışma alanı" (aynı çekmeceyi açar).
    output$oda_cekmece_dugmesi_alani <- renderUI({
      bilgi <- oturum_bilgisi()
      req(bilgi)
      by_odasi <- identical(bilgi$KaynakTuru[1], "BilgeYolaç")
      belge_df <- belgeler()
      sayi <- if (is.data.frame(belge_df)) nrow(belge_df) else 0L

      tags$button(
        type = "button",
        class = "oo-oda-btn oo-oda-btn-sessiz oo-btn-cekmece",
        `data-oo-cekmece-ac` = if (by_odasi) "calisma" else "belgeler",
        `aria-controls` = ns("oda_cekmece"),
        `aria-expanded` = "false",
        `aria-label` = if (by_odasi) "Çalışma alanını ve katılımcıları göster" else "Ortak belgeleri ve katılımcıları göster",
        icon(if (by_odasi) "folder-tree" else "file-lines"),
        span(if (by_odasi) "Çalışma alanı" else "Belgeler"),
        if (!by_odasi) tags$span(class = "oo-btn-sayi", sayi) else NULL
      )
    })

    output$oda_katilimci_yigini <- renderUI({
      df <- baslik_katilimcilari()
      if (!nrow(df)) {
        return(NULL)
      }
      gorunen_n <- min(nrow(df), 4L)
      kisiler <- lapply(seq_len(gorunen_n), function(i) {
        kid <- as.integer(df$KullaniciID[i])
        rozet <- ortak_sunum_rozeti(
          kullanici_canli_durumu(kid),
          ayni_odada = kullanici_bu_odada_mi(kid)
        )
        list(
          ad = oo_gorunen_metin(df$KaynakAdi[i], oo_gorunen_metin(df$KullaniciAdi[i], "Kullanıcı")),
          sinif = rozet$sinif,
          etiket = rozet$etiket
        )
      })
      oo_katilimci_yigini_html(kisiler, toplam = nrow(df))
    })

    # --- Mesaj akışı / katılımcılar / belgeler -------------------------------

    output$mesajlar_alani <- renderUI({
      df <- mesajlar()
      katilim <- benim_katilimim()

      if (is.null(katilim) || !ortak_icerik_erisimi_var_mi(katilim$KatilimDurumu[1])) {
        return(div(
          class = "oo-bos-durum",
          icon("lock"),
          p("Bu odanın içeriğini görmek için daveti kabul etmeniz gerekir.")
        ))
      }

      if (!is.data.frame(df) || nrow(df) == 0L) {
        return(div(
          class = "oo-bos-durum",
          icon("comments"),
          p("Henüz mesaj yok. İlk mesajı odaya yazın ya da yapay zekâya sorun.")
        ))
      }

      benim_id <- current_user_id()
      persona <- etkin_persona()
      div(
        class = "oo-mesaj-listesi",
        lapply(seq_len(nrow(df)), function(i) {
          satir <- df[i, , drop = FALSE]

          # Yapay zekâ yanıtları zengin içerik yolundan geçer: kod blokları
          # tekil oturumla aynı .code-container yapısını alır, ```chartlab
          # blokları highcharter çıktısına bağlanır (grafikler her katılımcının
          # kendi oturumunda render edilir; veri mesaj metnine gömülüdür).
          icerik_html <- NULL
          if (identical(as.character(satir$MesajTuru %||% "")[1], "YapayZekaYanıtı") &&
              exists("oo_mesaj_yz_icerigi", mode = "function", inherits = TRUE)) {
            zengin <- tryCatch(
              oo_mesaj_yz_icerigi(
                as.character(satir$MesajMetni %||% "")[1],
                mesaj_id = as.character(satir$OrtakMesajID %||% i)[1],
                ns_fn = ns
              ),
              error = function(e) NULL
            )
            if (!is.null(zengin)) {
              icerik_html <- zengin$html
              oo_yanit_grafikleri_bagla(output, zengin$grafikler)
            }
          }

          oo_mesaj_html(
            satir,
            aktif_kullanici_id = benim_id,
            persona = persona,
            icerik_html = icerik_html
          )
        })
      )
    })

    output$katilimcilar_alani <- renderUI({
      df <- katilimcilar()

      if (!is.data.frame(df) || nrow(df) == 0L) {
        return(div(class = "oo-bos-durum", p("Katılımcı bilgisi yok.")))
      }

      katilim <- benim_katilimim()
      yonetebilir <- !is.null(katilim) &&
        ortak_yetki_var_mi(katilim$Rol[1], "katilimci_yonet")
      benim_id <- current_user_id()

      tagList(lapply(seq_len(nrow(df)), function(i) {
        satir <- df[i, , drop = FALSE]
        durum <- kullanici_canli_durumu(as.integer(satir$KullaniciID[1]))

        yonet_dugmesi <- NULL
        if (yonetebilir &&
            !identical(as.integer(satir$KullaniciID[1]), as.integer(benim_id)) &&
            ortak_katilimci_yonetilebilir_mi(katilim$Rol[1], satir$Rol[1])) {
          yonet_dugmesi <- tags$button(
            type = "button",
            class = "oo-oda-ikon-btn oo-btn-katilimci-yonet",
            `data-oo-kullanici-id` = as.character(satir$KullaniciID[1]),
            `data-oo-hedef-input` = ns("katilimci_yonet"),
            `aria-label` = "Katılımcıyı yönet",
            title = "Katılımcıyı yönet",
            icon("ellipsis")
          )
        }

        div(
          class = "oo-katilimci-satir",
          oo_katilimci_html(
            satir,
            canli_durum = durum,
            ayni_odada = kullanici_bu_odada_mi(as.integer(satir$KullaniciID[1]))
          ),
          yonet_dugmesi
        )
      }))
    })

    # NOT: oda_model_secim_alani çıktısının tek sahibi araç bağlayıcısıdır
    # (R/module_ortak_oturum_arac.R): araç kilidi + BilgeYolaç odasında model
    # katmanı delegasyonu orada yönetilir. Seçim DOĞRULAMASI burada kalır.
    observeEvent(input$oda_model_secimi, {
      secim <- as.character(input$oda_model_secimi %||% "")[1]
      modeller <- if (exists("api_config", inherits = TRUE)) {
        as.character(api_config$local_models %||% character())
      } else {
        character()
      }
      if (nzchar(secim) && (length(modeller) == 0L || secim %in% modeller)) {
        secili_model(secim)
      } else {
        oo_bildir("Seçilen model bu ortamda kullanılamaz.", tur = "warning")
      }
    }, ignoreInit = TRUE)

    # Persona açılır menüsü: yalnızca katilimci_yonet yetkisi olan rol (Sahip /
    # Oturum Yöneticisi) personayı değiştirebilir. Rol değişince yeniden çizilir.
    # BilgeYolaç odalarında da SUNULUR (Ortak Söyleşi ile eşdeğer): ajan yanıtı
    # ve çalışma özeti seçili persona talimatıyla üretilir; ajan bağlamı
    # (model katmanı / proje dizini) ayrı kontrollerde kalır.
    output$oda_persona_secim_alani <- renderUI({
      rol <- oda_rol()
      oturum_id <- aktif_oturum()
      bilgi <- oturum_bilgisi()
      persona_secim <- if (!is.null(bilgi)) as.character(bilgi$SecilenPersona[1] %||% "") else ""
      secili <- ortak_oturum_persona_kimligi(persona_secim, oturum_id)
      if (!identical(isolate(secili_persona()), secili)) {
        secili_persona(secili)
      }

      oo_persona_secici_html(
        secili,
        yetkili = ortak_yetki_var_mi(rol, "katilimci_yonet"),
        dropdown_id = ns("oda_persona_dropdown"),
        secim_input_id = ns("oda_persona_secimi")
      )
    })

    observeEvent(input$oda_persona_secimi, {
      deger <- ortak_oturum_persona_kimligi(input$oda_persona_secimi, aktif_oturum())
      oturum_id <- aktif_oturum()
      req(oturum_id)

      bilgi <- oturum_bilgisi()
      mevcut <- if (!is.null(bilgi)) as.character(bilgi$SecilenPersona[1] %||% "") else ""
      mevcut <- ortak_oturum_persona_kimligi(mevcut, oturum_id)
      if (identical(deger, mevcut)) {
        secili_persona(deger)
        return(invisible(NULL))
      }

      if (isTRUE(ortak_db_persona_guncelle(oturum_id, current_user_id(), deger))) {
        secili_persona(deger)
        gorunum <- ortak_oturum_persona_gorunumu(deger)
        oo_bildir(sprintf("Yapay zekâ personası değiştirildi: %s", gorunum$ad))
        oo_yenile()
      } else {
        oo_bildir("Persona değiştirilemedi: yetkiniz yok veya bu özellik henüz kurulmadı.", tur = "warning")
      }
    }, ignoreInit = TRUE)

    # NOT: belgeler_alani + belge yükleme/seçim/kaldırma/kopyalama eylemleri
    # belge paneli bağlayıcısına taşındı: R/module_ortak_oturum_belge_paneli.R.

    # NOT: uretim_durumu_alani çıktısı (süren üretim + kısmi yanıt + kuyruk)
    # yapay zekâ üretim motoruna (ortakOturumYzBind) taşınmıştır.

    output$composer_uyari_alani <- renderUI({
      katilim <- benim_katilimim()
      if (is.null(katilim)) {
        return(NULL)
      }

      if (!ortak_yetki_var_mi(katilim$Rol[1], "oda_yaz")) {
        return(div(
          class = "oo-composer-uyari",
          icon("eye"),
          span("İzleyici rolündesiniz: odayı okuyabilirsiniz ancak mesaj yazamaz ve yapay zekâya soramazsınız.")
        ))
      }
      NULL
    })

    # --- Mesaj gönderme eylemleri --------------------------------------------

    # Onay yalnızca gönderilen taslağı temizler. Yeni metin ve oda korunur.
    gonderimi_bildir <- function(eylem, kabul) {
      onay <- list(ooGonderim = eylem$nonce, kabul = isTRUE(kabul))
      if (identical(kabul, NA)) onay$tekrarOnayi <- TRUE
      session$sendInputMessage("oda_mesaj_metni", onay)
    }

    # Shiny yeniden bağlanırken eski iki eylemi ilk girdi paketiyle taşıyabilir.
    observeEvent(input$odaya_yaz, {
      oturum_id <- aktif_oturum()
      req(oturum_id)

      eylem <- input$odaya_yaz
      metin <- oo_gonderim_metni(eylem, oturum_id)
      req(metin)

      mesaj_id <- ortak_db_mesaj_ekle(
        oturum_id = oturum_id,
        gonderen_kullanici_id = current_user_id(),
        mesaj_turu = "OdaMesajı",
        mesaj_metni = metin
      )

      gonderimi_bildir(eylem, !is.null(mesaj_id))
      if (is.null(mesaj_id)) {
        oo_bildir("Mesaj gönderilemedi: bu odada yazma yetkiniz yok.", tur = "error")
        return(invisible(NULL))
      }

      ortak_db_olay_ekle(oturum_id, "MesajEklendi", current_user_id())
      oo_yenile()
    }, ignoreInit = TRUE)

    # Yeni bağlam başlat: odadan ayrılmadan yapay zekâ bağlamını sıfırlar.
    # Görünür transkript KORUNUR; yalnızca eklenen sistem işaretinden sonraki
    # sorular bağlama girer (ortak_yz_sohbet_gecmisi). İşaret bir SistemMesajı
    # olduğu için tüm katılımcılar tutarlı biçimde görür.
    observeEvent(input$oda_baglam_temizle, {
      oturum_id <- aktif_oturum()
      req(oturum_id)

      katilim <- ortak_db_katilimci_getir(oturum_id, current_user_id())
      if (is.null(katilim) ||
          !ortak_icerik_erisimi_var_mi(katilim$KatilimDurumu[1]) ||
          !ortak_yetki_var_mi(katilim$Rol[1], "yapay_zeka_sor")) {
        oo_bildir("Yeni bağlam başlatma yetkiniz yok.", tur = "error")
        fetch_now()
        return(invisible(NULL))
      }

      mesaj_id <- ortak_db_mesaj_ekle(
        oturum_id = oturum_id,
        gonderen_kullanici_id = NULL,
        mesaj_turu = "SistemMesajı",
        mesaj_metni = ortak_baglam_sifirlama_notu()
      )

      if (is.null(mesaj_id)) {
        oo_bildir("Yeni bağlam başlatılamadı.", tur = "error")
        return(invisible(NULL))
      }

      ortak_db_olay_ekle(oturum_id, "BağlamSıfırlandı", current_user_id())
      oo_bildir("Yeni yapay zekâ bağlamı başlatıldı; önceki yazışmalar bağlamdan çıkarıldı.")
      oo_yenile()
    })

    # Yapay zekâ üretim motoru (soru gönderme + kuyruk + artımlı yayın +
    # BilgeYolaç köprüsü) ayrı bağlayıcıdadır; motor nesnesi paylaşılan
    # eylem yüzeyidir. yapay_zekaya_sor eylemi soruyu motora devreder.
    motor <- new.env(parent = emptyenv())

    oda_ctx <- list(
      aktif_oturum = aktif_oturum,
      current_user_id = current_user_id,
      oturum_bilgisi = oturum_bilgisi,
      benim_katilimim = benim_katilimim,
      katilimcilar = katilimcilar,
      belgeler = belgeler,
      oda_rol = oda_rol,
      kullanici_canli_durumu = kullanici_canli_durumu,
      yenile_sayaci = yenile_sayaci,
      by_yenile_sayaci = by_yenile_sayaci,
      secili_model = secili_model,
      etkin_persona = etkin_persona,
      aktif_uretim = reactive(uretim_rv()),
      bekleyenler = reactive(kuyruk_rv()),
      parent_session = parent_session,
      bildir = oo_bildir,
      yenile = oo_yenile
    )

    ortakOturumAracBind(input, output, session, ctx = oda_ctx, motor = motor)
    ortakOturumBelgePaneliBind(input, output, session, ctx = oda_ctx)
    ortakOturumSohbetTemizleBind(input, output, session, ctx = oda_ctx)
    ortakOturumYzBind(input, output, session, ctx = oda_ctx, motor = motor)
    ortakOturumBilgeYolacBind(input, output, session, ctx = oda_ctx, motor = motor)

    observeEvent(input$yapay_zekaya_sor, {
      oturum_id <- aktif_oturum()
      req(oturum_id)

      eylem <- input$yapay_zekaya_sor
      metin <- oo_gonderim_metni(eylem, oturum_id)
      req(metin)
      kabul <- motor$soru_gonder(oturum_id, current_user_id(), metin)
      gonderimi_bildir(eylem, kabul)
    }, ignoreInit = TRUE)

    # --- Katılımcı çağırma paneli (ayrı bağlayıcı dosyada) ---------------------

    ortakOturumInvitesBind(input, output, session, ctx = oda_ctx)

    # --- Oda yönetim eylemleri: tutanak indirme + herkes için arşivleme ----------

    # Tutanak dışa aktarma: yalnızca içerik erişimli katılımcıya gerçek içerik.
    output$oda_disa_aktar <- downloadHandler(
      filename = function() {
        sprintf("ortak_oturum_%s_tutanak.txt", as.character(aktif_oturum() %||% "0"))
      },
      content = function(file) {
        katilim <- isolate(benim_katilimim())
        oturum_id <- isolate(aktif_oturum())

        if (is.null(katilim) || is.null(oturum_id) ||
            !ortak_icerik_erisimi_var_mi(katilim$KatilimDurumu[1])) {
          # Yetkisiz indirme girişimi içerik sızdırmaz.
          ortak_tutanak_dosyaya_yaz("Bu tutanağı indirme yetkiniz yok.", file)
          return(invisible(NULL))
        }

        metin <- ortak_tutanak_metni(
          isolate(oturum_bilgisi()),
          ortak_db_mesajlari_getir(oturum_id, current_user_id()),
          ortak_db_dosyalar(oturum_id, current_user_id())
        )
        ortak_tutanak_dosyaya_yaz(metin, file)
      },
      contentType = "text/plain; charset=UTF-8"
    )

    # Oda düzeyi arşiv yalnızca oturum_kapat yetkisine (Sahip) görünür.
    output$oda_yonetim_aksiyonlari <- renderUI({
      katilim <- benim_katilimim()
      if (is.null(katilim) || !ortak_yetki_var_mi(katilim$Rol[1], "oturum_kapat")) {
        return(NULL)
      }

      actionButton(
        ns("oda_arsivle_herkes"),
        label = "Herkes için arşivle",
        class = "oo-oda-menu-oge oo-btn-arsivle-herkes",
        `aria-label` = "Ortak oturumu tüm katılımcılar için arşivle"
      )
    })

    observeEvent(input$oda_arsivle_herkes, {
      oturum_id <- aktif_oturum()
      req(oturum_id)

      if (isTRUE(ortak_db_oturum_durum_guncelle(oturum_id, current_user_id(), "Arşivlendi"))) {
        ortak_db_olay_ekle(oturum_id, "OturumArşivlendi", current_user_id())
        oo_bildir("Ortak oturum tüm katılımcılar için arşivlendi.")
        on_close()
      } else {
        oo_bildir("Oturum arşivlenemedi: yalnızca Sahip herkes için arşivleyebilir.", tur = "error")
      }
    })

    # --- Katılımcı yönetimi -----------------------------------------------------

    observeEvent(input$katilimci_yonet, {
      hedef_id <- suppressWarnings(as.integer(input$katilimci_yonet$id))
      req(!is.na(hedef_id))

      yonetilen_kullanici(hedef_id)

      katilim <- benim_katilimim()
      sahibim <- !is.null(katilim) &&
        identical(katilim$Rol[1], ortak_oturum_rolleri()[1])

      katilim_listesi <- katilimcilar()
      hedef_ad <- if (is.data.frame(katilim_listesi) && nrow(katilim_listesi) > 0L) {
        eslesen <- katilim_listesi[katilim_listesi$KullaniciID == hedef_id, , drop = FALSE]
        if (nrow(eslesen) > 0L) oo_gorunen_metin(eslesen$KaynakAdi) else ""
      } else {
        ""
      }

      showModal(modalDialog(
        title = "Katılımcıyı yönet",
        size = "m",
        div(
          class = "oo-katilimci-yonet-modal",
          if (nzchar(hedef_ad)) {
            p(class = "oo-yonet-hedef", tags$strong(HTML(htmltools::htmlEscape(hedef_ad))))
          } else {
            NULL
          },
          selectInput(
            ns("yeni_rol"),
            label = "Rol",
            choices = ortak_rol_secenekleri(),
            selectize = FALSE
          ),
          p(class = "oo-yonet-notu",
            "Rol değişikliği veya çıkarma işlemi anında uygulanır.")
        ),
        # Yan eylemler solda; İptal ve Rolü kaydet sağda (ortak pencere düzeni).
        footer = tagList(
          div(
            class = "modal-footer-aside oo-yonet-yan-eylemler",
            actionButton(ns("katilimci_cikar"), "Odadan çıkar", class = "oo-oda-btn oo-oda-btn-tehlike"),
            if (sahibim) {
              actionButton(ns("sahiplik_devret"), "Sahipliği devret", class = "oo-oda-btn oo-oda-btn-sessiz")
            } else {
              NULL
            }
          ),
          modalButton("İptal"),
          actionButton(ns("rol_kaydet"), "Rolü kaydet", class = "oo-oda-btn oo-oda-btn-birincil")
        )
      ))
    })

    observeEvent(input$sahiplik_devret, {
      oturum_id <- aktif_oturum()
      hedef_id <- yonetilen_kullanici()
      req(oturum_id, hedef_id)

      if (isTRUE(ortak_db_sahiplik_devret(oturum_id, current_user_id(), hedef_id))) {
        ortak_db_olay_ekle(oturum_id, "SahiplikDevredildi", current_user_id())
        oo_bildir("Sahiplik devredildi; yeni rolünüz: Oturum Yöneticisi.")
      } else {
        oo_bildir("Sahiplik devredilemedi: hedef katılımcı içerik erişimli olmalıdır.", tur = "error")
      }

      removeModal()
      oo_yenile()
    })

    observeEvent(input$rol_kaydet, {
      oturum_id <- aktif_oturum()
      hedef_id <- yonetilen_kullanici()
      req(oturum_id, hedef_id)

      basarili <- ortak_db_katilimci_rol_guncelle(
        oturum_id = oturum_id,
        yoneten_kullanici_id = current_user_id(),
        hedef_kullanici_id = hedef_id,
        yeni_rol = as.character(input$yeni_rol %||% "Katılımcı")[1]
      )

      if (isTRUE(basarili)) {
        ortak_db_olay_ekle(oturum_id, "RolDeğişti", current_user_id())
        oo_bildir("Katılımcı rolü güncellendi.")
      } else {
        oo_bildir("Rol güncellenemedi: yetkiniz yok veya katılımcı Sahip.", tur = "error")
      }

      removeModal()
      oo_yenile()
    })

    observeEvent(input$katilimci_cikar, {
      oturum_id <- aktif_oturum()
      hedef_id <- yonetilen_kullanici()
      req(oturum_id, hedef_id)

      katilim <- benim_katilimim()
      hedef_satir <- ortak_db_katilimci_getir(oturum_id, hedef_id)

      if (is.null(katilim) || is.null(hedef_satir) ||
          !ortak_icerik_erisimi_var_mi(katilim$KatilimDurumu[1]) ||
          !ortak_katilimci_yonetilebilir_mi(katilim$Rol[1], hedef_satir$Rol[1])) {
        oo_bildir("Katılımcı çıkarılamadı: yetkiniz yok.", tur = "error")
      } else {
        ortak_db_katilim_durumu_guncelle(oturum_id, hedef_id, "Çıkarıldı")
        ortak_db_olay_ekle(oturum_id, "KullanıcıAyrıldı", current_user_id())
        oo_bildir("Katılımcı odadan çıkarıldı.")
      }

      removeModal()
      oo_yenile()
    })

    # --- Oda kapatma / ayrılma ----------------------------------------------------
    # NOT: "Kendi Dosyalarıma Kaydet" (belge_kopyala) gözlemcisi belge paneli
    # bağlayıcısına taşındı: R/module_ortak_oturum_belge_paneli.R.

    observeEvent(input$oda_kapat, {
      on_close()
    })

    observeEvent(input$oda_ayril, {
      oturum_id <- aktif_oturum()
      req(oturum_id)

      # Sahiplik kuralı: odada her zaman en az bir Sahip kalmalıdır.
      katilim <- benim_katilimim()
      if (!is.null(katilim) && identical(katilim$Rol[1], ortak_oturum_rolleri()[1])) {
        oo_bildir(
          paste(
            "Sahip odadan ayrılamaz. Önce “Katılımcıyı Yönet > Sahipliği Devret”",
            "ile sahipliği devredin ya da odayı herkes için arşivleyin."
          ),
          tur = "warning"
        )
        return(invisible(NULL))
      }

      ortak_db_katilim_durumu_guncelle(oturum_id, current_user_id(), "Ayrıldı")
      ortak_db_olay_ekle(oturum_id, "KullanıcıAyrıldı", current_user_id())
      oo_bildir("Ortak oturumdan ayrıldınız.")
      on_close()
    })

    list(yenile = oo_yenile)
  })
}