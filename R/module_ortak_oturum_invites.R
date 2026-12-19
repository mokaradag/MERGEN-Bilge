# ==============================================================================
# Dosya Yolu: R/module_ortak_oturum_invites.R
# Açıklama: Ortak Oturum "Katılımcı Çağır" paneli bağlayıcısı: kullanıcı
#           arama/filtreleme, Mergen içi çağrı (bildirim), e-posta taslağı
#           hazırlama ve davet hız sınırı. Oda sunucu modülünden
#           (R/module_ortak_oturum_room.R) çağrılır; aynı modül input/output
#           bağlamını paylaşır.
#
# Sözleşmeler:
#   * Davet spam koruması: oturum başına 10 dakikada en çok 15 davet; aynı
#     kullanıcıya mevcut bekleyen davet varken ikinci davet üretilmez.
#   * E-posta OTOMATİK GÖNDERİLMEZ; yalnızca içerik sızdırmayan taslak
#     hazırlanır (helpers_ortak_oturum_email.R sözleşmesi).
#   * Davet yetkisi sunucu tarafında doğrulanır (davet_et; fail-closed).
# ==============================================================================

# Basit oturum-içi davet hız sınırı: pencere içinde kalan hak sayısını döner.
oo_davet_hiz_siniri_asildi_mi <- function(zaman_damgalari,
                                          simdi = Sys.time(),
                                          pencere_saniye = 600,
                                          en_fazla = 15L) {
  gecerli <- zaman_damgalari[
    as.numeric(difftime(simdi, zaman_damgalari, units = "secs")) <= pencere_saniye
  ]
  length(gecerli) >= en_fazla
}

ortakOturumInvitesBind <- function(input, output, session, ctx) {
  ns <- session$ns

  davet_zamanlari <- reactiveVal(as.POSIXct(character(0)))

  davet_gonderebilir_mi <- function() {
    zamanlar <- isolate(davet_zamanlari())
    if (oo_davet_hiz_siniri_asildi_mi(zamanlar)) {
      ctx$bildir("Davet hız sınırına ulaşıldı; lütfen birkaç dakika sonra tekrar deneyin.", tur = "warning")
      return(FALSE)
    }
    TRUE
  }

  davet_yetkili_mi <- function() {
    katilim <- ctx$benim_katilimim()
    !is.null(katilim) &&
      ortak_icerik_erisimi_var_mi(katilim$KatilimDurumu[1]) &&
      ortak_yetki_var_mi(katilim$Rol[1], "davet_et")
  }

  davet_kaydet_zaman <- function() {
    davet_zamanlari(c(isolate(davet_zamanlari()), Sys.time()))
  }

  # Aynı kullanıcıya bekleyen davet / mevcut katılım varken tekrar davet edilmez.
  yinelenen_davet_mi <- function(oturum_id, hedef_id) {
    mevcut <- ortak_db_katilimci_getir(oturum_id, hedef_id)
    if (is.null(mevcut)) {
      return(FALSE)
    }
    mevcut$KatilimDurumu[1] %in% c("DavetEdildi", "Katıldı")
  }

  davet_eden_adi <- function() {
    mevcutlar <- ctx$katilimcilar()
    if (is.data.frame(mevcutlar) && nrow(mevcutlar) > 0L) {
      benim <- mevcutlar[mevcutlar$KullaniciID == as.integer(ctx$current_user_id()), , drop = FALSE]
      if (nrow(benim) > 0L) {
        return(as.character(benim$KaynakAdi[1] %||% ""))
      }
    }
    ""
  }

  observeEvent(input$oda_katilimci_cagir, {
    if (!davet_yetkili_mi()) {
      ctx$bildir("Katılımcı çağırma yetkiniz yok.", tur = "error")
      return(invisible(NULL))
    }

    # Modal açılır açılmaz canlı durum anlık görüntüsünü tazele: çevrim içi
    # kullanıcılar ilk render'da (4 sn oda yoklamasını beklemeden) görünsün.
    ctx$yenile()

    showModal(modalDialog(
      title = "Katılımcı davet et",
      size = "l",
      easyClose = TRUE,
      div(
        class = "oo-davet-paneli",
        div(
          class = "oo-davet-arac-satiri",
          div(
            class = "mb-segmented",
            radioButtons(
              ns("davet_filtre"),
              label = "Kullanıcı süzgeci",
              choices = c(
                "Çevrim içi" = "Çevrim İçi Kullanıcılar",
                "Tümü" = "Tüm Kullanıcılar",
                "Davet edilenler" = "Davet Edilenler"
              ),
              selected = "Çevrim İçi Kullanıcılar",
              inline = TRUE
            )
          ),
          selectInput(
            ns("davet_rol"),
            label = "Rol",
            choices = ortak_rol_secenekleri(),
            selected = "Katılımcı",
            selectize = FALSE
          )
        ),
        textInput(
          ns("davet_arama"),
          label = NULL,
          placeholder = "Ad, kullanıcı adı, e-posta veya departman ara…"
        ),
        div(class = "oo-davet-listesi", uiOutput(ns("davet_kullanici_listesi")))
      ),
      footer = modalButton("Kapat")
    ))
  })

  output$davet_kullanici_listesi <- renderUI({
    ctx$yenile_sayaci()
    # Modal açıkken canlı liste kendi kendine tazelensin (davet paneli ana oda
    # 4 sn yoklamasına ek olarak; başka sekmedeki kullanıcılar hızlı görünür).
    invalidateLater(6000, session)

    oturum_id <- ctx$aktif_oturum()
    req(oturum_id)

    # P2 güvenlik sınırı: kullanıcı dizini, yalnızca gerçekten davet yetkisi olan
    # içerik erişimli katılımcılara render edilir. Modal açma kontrolüne güvenmek
    # yeterli değildir; output render yolu da fail-closed olmalıdır.
    if (!davet_yetkili_mi()) {
      return(div(
        class = "oo-bos-durum",
        icon("lock"),
        p("Katılımcı çağırma yetkiniz yok.")
      ))
    }

    filtre <- as.character(input$davet_filtre %||% "Çevrim İçi Kullanıcılar")[1]
    kullanicilar <- ortak_db_kullanici_arama(input$davet_arama %||% "")

    if (!is.data.frame(kullanicilar) || nrow(kullanicilar) == 0L) {
      return(div(class = "oo-bos-durum", p("Eşleşen kullanıcı bulunamadı.")))
    }

    # Canlı durum TAZE okunur (odanın önbelleğine değil DB'ye doğrudan): davet
    # panelinde çevrim içi kullanıcıların anlık ve doğru görünmesini garanti eder.
    # Aktif satırlarla (Katıldı/DavetEdildi) mevcut davet/katılım durumu; çıkarılan
    # kullanıcılar yeniden davet edilebilsin diye sadece_aktif = TRUE kullanılır.
    canli_durumlar <- ortak_db_canli_durumlar()
    mevcutlar <- ortak_db_katilimci_listesi(oturum_id)
    benim_id <- as.integer(ctx$current_user_id())

    adaylar <- ortak_davet_aday_kullanicilar(
      kullanicilar = kullanicilar,
      canli_durum_df = canli_durumlar,
      mevcut_katilimcilar = mevcutlar,
      benim_id = benim_id,
      filtre = filtre
    )

    satirlar <- lapply(seq_len(nrow(adaylar)), function(i) {
      satir <- adaylar[i, , drop = FALSE]
      oo_davet_kullanici_html(
        satir,
        canli_durum = as.character(satir$OoCanliDurum[1]),
        cagir_input_id = ns("davet_cagir"),
        eposta_input_id = ns("davet_eposta"),
        mevcut_durum = as.character(satir$OoMevcutDurum[1])
      )
    })

    if (length(satirlar) == 0L) {
      bos_mesaj <- switch(
        filtre,
        "Çevrim İçi Kullanıcılar" = "Şu an çevrim içi başka kullanıcı yok. “Tüm Kullanıcılar” sekmesinden davet edebilirsiniz.",
        "Davet Edilenler" = "Henüz bekleyen davet yok.",
        "Gösterilecek kullanıcı yok."
      )
      return(div(class = "oo-bos-durum", icon("user-group"), p(bos_mesaj)))
    }

    tagList(satirlar)
  })

  # Mergen içinden çağır: davet kaydı + uygulama içi bildirim.
  observeEvent(input$davet_cagir, {
    oturum_id <- ctx$aktif_oturum()
    req(oturum_id)

    hedef_id <- suppressWarnings(as.integer(input$davet_cagir$id))
    req(!is.na(hedef_id))

    if (!davet_yetkili_mi()) {
      ctx$bildir("Katılımcı çağırma yetkiniz yok.", tur = "error")
      return(invisible(NULL))
    }

    if (!davet_gonderebilir_mi()) {
      return(invisible(NULL))
    }

    if (yinelenen_davet_mi(oturum_id, hedef_id)) {
      ctx$bildir("Bu kullanıcı zaten davetli veya katılımcı.", tur = "warning")
      return(invisible(NULL))
    }

    davet_id <- ortak_db_davet_olustur(
      oturum_id = oturum_id,
      davet_eden_kullanici_id = ctx$current_user_id(),
      davet_edilen_kullanici_id = hedef_id,
      rol = as.character(input$davet_rol %||% "Katılımcı")[1],
      davet_yontemi = "Mergenİçi"
    )

    if (is.null(davet_id)) {
      ctx$bildir("Davet oluşturulamadı.", tur = "error")
      return(invisible(NULL))
    }

    davet_kaydet_zaman()
    bilgi <- ctx$oturum_bilgisi()
    ad <- davet_eden_adi()

    ortak_db_bildirim_ekle(
      alici_kullanici_id = hedef_id,
      bildirim_turu = "OrtakOturumÇağrı",
      baslik = sprintf(
        "%s sizi ortak oturuma çağırıyor.",
        if (nzchar(ad)) ad else "Bir katılımcı"
      ),
      mesaj = as.character(bilgi$Baslik[1] %||% "Ortak Çalışma"),
      gonderen_kullanici_id = ctx$current_user_id(),
      ilgili_oturum_id = oturum_id
    )

    ortak_db_olay_ekle(oturum_id, "DavetGönderildi", ctx$current_user_id())
    ctx$bildir("Davet gönderildi; kullanıcı Mergen içinden yanıtlayabilir.")
    ctx$yenile()
  })

  # E-posta taslağı: davet kaydı + güvenli (içeriksiz) mailto taslağı modalı.
  observeEvent(input$davet_eposta, {
    oturum_id <- ctx$aktif_oturum()
    req(oturum_id)

    hedef_id <- suppressWarnings(as.integer(input$davet_eposta$id))
    req(!is.na(hedef_id))

    if (!davet_yetkili_mi()) {
      ctx$bildir("Katılımcı çağırma yetkiniz yok.", tur = "error")
      return(invisible(NULL))
    }

    if (!davet_gonderebilir_mi()) {
      return(invisible(NULL))
    }

    if (yinelenen_davet_mi(oturum_id, hedef_id)) {
      ctx$bildir("Bu kullanıcı zaten davetli veya katılımcı.", tur = "warning")
      return(invisible(NULL))
    }

    kullanicilar <- ortak_db_kullanici_arama("")
    hedef <- kullanicilar[kullanicilar$UserID == hedef_id, , drop = FALSE]
    if (nrow(hedef) == 0L || !nzchar(as.character(hedef$Email[1] %||% ""))) {
      ctx$bildir("Kullanıcının kayıtlı e-posta adresi yok.", tur = "warning")
      return(invisible(NULL))
    }

    davet_id <- ortak_db_davet_olustur(
      oturum_id = oturum_id,
      davet_eden_kullanici_id = ctx$current_user_id(),
      davet_edilen_kullanici_id = hedef_id,
      rol = as.character(input$davet_rol %||% "Katılımcı")[1],
      davet_yontemi = "Eposta",
      davet_edilen_eposta = as.character(hedef$Email[1])
    )

    if (is.null(davet_id)) {
      ctx$bildir("Davet oluşturulamadı.", tur = "error")
      return(invisible(NULL))
    }

    davet_kaydet_zaman()
    bilgi <- ctx$oturum_bilgisi()
    ad <- davet_eden_adi()

    taslak <- ortak_davet_eposta_metni(ad, as.character(bilgi$Baslik[1] %||% ""))
    href <- ortak_davet_eposta_taslak_href(
      as.character(hedef$Email[1]),
      ad,
      as.character(bilgi$Baslik[1] %||% "")
    )

    ortak_db_davet_gonderim_isaretle(davet_id)
    ortak_db_olay_ekle(oturum_id, "DavetGönderildi", ctx$current_user_id())

    showModal(modalDialog(
      title = "E-posta Taslağı Hazır",
      p(class = "oo-eposta-notu", paste(
        "Taslak yalnızca davet bilgisini içerir; oturum içeriği, yapay zekâ",
        "yanıtı veya belge bağlantısı e-postaya EKLENMEZ. Gözden geçirip",
        "kendi e-posta istemcinizden gönderin."
      )),
      tags$pre(class = "oo-eposta-taslagi", htmltools::htmlEscape(taslak$govde)),
      footer = tagList(
        tags$a(
          href = href,
          class = "btn btn-primary oo-btn-eposta-ac",
          target = "_blank",
          rel = "noopener",
          "E-posta Taslağını Aç"
        ),
        modalButton("Kapat")
      )
    ))
  })

  invisible(TRUE)
}
