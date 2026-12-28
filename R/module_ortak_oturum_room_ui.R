# ==============================================================================
# Dosya Yolu: R/module_ortak_oturum_room_ui.R
# Açıklama: Ortak Oturum odası UI iskeleti ve SAF HTML üreticileri: mesaj
#           balonu, katılımcı satırı, belge kartı ve davet satırı. Sunucu
#           mantığı R/module_ortak_oturum_room.R içindedir.
#
# Tasarım sözleşmesi: tüm yüzeyler tema token'larıyla stillendirilir
# (www/css/ortak_oturumlar.css; koyu tema varsayılan, açık tema
# html[data-theme="light"] kapsamında). Kullanıcı ve yapay zekâ kontrollü tüm
# metinler htmlEscape'ten geçer (XSS sınırı).
# ==============================================================================

ortakOturumRoomUI <- function(id, oturum_id = NULL) {
  ns <- NS(id)

  div(
    class = "oo-oda-yerlesim",
    `data-oo-role` = "oda",
    `data-oo-oda` = as.character(oturum_id %||% ""),

    # Oda başlığı (Odak oda): geri, başlık + kısa meta, katılımcı yığını,
    # çekmece düğmesi, "Davet et" ve sessiz üç nokta menüsü.
    div(
      class = "oo-oda-baslik",
      actionButton(
        ns("oda_kapat"),
        label = icon("arrow-left"),
        class = "oo-oda-ikon-btn oo-btn-kapat",
        title = "Ortak oturum listesine dön",
        `aria-label` = "Odayı kapat ve listeye dön"
      ),
      div(
        class = "oo-oda-baslik-sol",
        uiOutput(ns("oda_baslik_alani"))
      ),
      div(
        class = "oo-oda-baslik-aksiyonlar",
        uiOutput(ns("oda_cekmece_dugmesi_alani"), inline = TRUE),
        tags$button(
          type = "button",
          class = "oo-avatar-yigini",
          `data-oo-cekmece-ac` = "katilimcilar",
          `aria-controls` = ns("oda_cekmece"),
          `aria-expanded` = "false",
          title = "Katılımcılar",
          `aria-label` = "Katılımcıları göster",
          uiOutput(ns("oda_katilimci_yigini"), inline = TRUE)
        ),
        actionButton(
          ns("oda_katilimci_cagir"),
          label = tagList(icon("plus"), span("Davet et")),
          class = "oo-oda-btn oo-btn-cagir",
          title = "Ortak oturuma yeni katılımcı çağır",
          `aria-label` = "Ortak oturuma katılımcı davet et"
        ),
        # Menü görünmezken bile (visibility) çıktılar askıya alınmaz: indirme
        # bağlantısı ve yetkiye bağlı arşiv düğmesi hazır kalır.
        div(
          class = "oo-oda-menu",
          tags$button(
            type = "button",
            class = "oo-oda-ikon-btn",
            `data-oo-menu-ac` = "1",
            `aria-haspopup` = "true",
            `aria-expanded` = "false",
            title = "Diğer eylemler",
            `aria-label` = "Oda eylemleri",
            icon("ellipsis")
          ),
          div(
            class = "oo-oda-menu-liste",
            downloadButton(
              ns("oda_disa_aktar"),
              label = "Tutanağı indir",
              icon = NULL,
              class = "oo-oda-menu-oge oo-btn-disa-aktar",
              title = "Oturum tutanağını UTF-8 metin dosyası olarak indir",
              `aria-label` = "Ortak oturum tutanağını UTF-8 metin olarak indir"
            ),
            uiOutput(ns("oda_yonetim_aksiyonlari")),
            actionButton(
              ns("oda_ayril"),
              label = "Odadan ayrıl",
              class = "oo-oda-menu-oge oo-oda-menu-tehlike oo-btn-ayril",
              title = "Ortak oturumdan ayrıl",
              `aria-label` = "Ortak oturumdan ayrıl"
            )
          )
        )
      )
    ),

    div(
      class = "oo-oda-govde",

      # Ana sütun: mesaj akışı + üretim durumu + yazma alanı (ortalanmış).
      div(
        class = "oo-oda-ana-panel",
        div(
          class = "oo-mesaj-akisi",
          id = ns("mesaj_akisi"),
          role = "log",
          `aria-live` = "polite",
          `aria-label` = "Ortak oturum mesaj akışı",
          uiOutput(ns("mesajlar_alani"))
        ),
        div(
          class = "oo-oda-alt",
          uiOutput(ns("uretim_durumu_alani")),

          # "Odaya Yaz" ile "Yapay Zekâya Sor" AYRI eylemler olarak kalır; bölümlü
          # seçici yalnızca hangi gönder düğmesinin görüneceğini seçer (istemci).
          div(
            class = "oo-composer",
            `data-oo-mod` = "yz",
            uiOutput(ns("composer_uyari_alani")),
            div(
              class = "oo-composer-arac-satiri",
              uiOutput(ns("oda_arac_rozet_alani"), inline = TRUE),
              uiOutput(ns("oda_arac_ayar_paneli"), inline = TRUE)
            ),
            tags$textarea(
              id = ns("oda_mesaj_metni"),
              class = "oo-composer-girdi",
              rows = "2",
              placeholder = "Yapay zekâya sorun…",
              `aria-label` = "Ortak oturum mesajı"
            ),
            div(
              class = "oo-composer-aksiyonlar",
              div(
                class = "mb-segmented oo-gonderim-modu",
                role = "radiogroup",
                `aria-label` = "Gönderim türü",
                div(
                  class = "shiny-options-group",
                  tags$label(
                    class = "radio-inline",
                    tags$input(
                      type = "radio", name = ns("gonderim_modu"), value = "yz",
                      checked = NA, `data-oo-mod-sec` = "yz",
                      `data-oo-yer-tutucu` = "Yapay zekâya sorun…"
                    ),
                    tags$span("Yapay zekâya sor")
                  ),
                  tags$label(
                    class = "radio-inline",
                    tags$input(
                      type = "radio", name = ns("gonderim_modu"), value = "oda",
                      `data-oo-mod-sec` = "oda",
                      `data-oo-yer-tutucu` = "Odaya yazın…"
                    ),
                    tags$span("Odaya yaz")
                  )
                )
              ),
              div(
                class = "oo-composer-secimler",
                uiOutput(ns("oda_model_secim_alani"), inline = TRUE),
                uiOutput(ns("oda_persona_secim_alani"), inline = TRUE),
                uiOutput(ns("oda_arac_secim_alani"), inline = TRUE)
              ),
              div(
                class = "oo-composer-butonlar",
                actionButton(
                  ns("oda_baglam_temizle"),
                  label = icon("wand-magic-sparkles"),
                  class = "oo-oda-ikon-btn oo-btn-baglam-temizle",
                  title = "Yeni bağlam başlat: bundan sonraki sorular önceki yazışmaları bağlam olarak kullanmaz (transkript korunur)",
                  `aria-label` = "Yeni yapay zekâ bağlamı başlat"
                ),
                uiOutput(ns("oda_sohbet_temizle_alani"), inline = TRUE),
                tags$button(
                  type = "button", id = ns("odaya_yaz"),
                  icon("arrow-up"),
                  class = "oo-gonder-btn oo-btn-odaya-yaz",
                  title = "Mesajı yalnızca katılımcılara gönder; yapay zekâya GİTMEZ",
                  `aria-label` = "Odaya Yaz: mesaj yalnızca katılımcılara gider, yapay zekâya gönderilmez"
                ),
                tags$button(
                  type = "button", id = ns("yapay_zekaya_sor"),
                  icon("arrow-up"),
                  class = "oo-gonder-btn oo-btn-yz-sor",
                  title = "Bu mesaj yapay zekâya gönderilecek ve yanıt tüm katılımcılar tarafından görülecek.",
                  `aria-label` = "Yapay Zekâya Sor: yanıtı tüm katılımcılar görür"
                )
              )
            )
          )
        )
      ),

      # Çekmece: Bilge Yolaç çalışma alanı (yalnızca BY odasında), katılımcılar
      # ve ortak belgeler. Kapalıyken görünmezdir ama çıktılar askıya alınmaz.
      tags$aside(
        id = ns("oda_cekmece"),
        class = "oo-cekmece",
        `data-oo-cekmece` = "1",
        `aria-label` = "Oda ayrıntıları",
        div(
          class = "oo-cekmece-baslik",
          tags$h4("Oda ayrıntıları"),
          tags$button(
            type = "button",
            class = "oo-oda-ikon-btn",
            `data-oo-cekmece-kapat` = "1",
            title = "Kapat",
            `aria-label` = "Oda ayrıntılarını kapat",
            icon("xmark")
          )
        ),
        div(
          class = "oo-cekmece-icerik",
          uiOutput(ns("by_alani")),
          div(
            class = "oo-cekmece-bolum oo-katilimcilar",
            h5(class = "oo-bolum-baslik", "Katılımcılar"),
            div(class = "oo-katilimci-listesi", uiOutput(ns("katilimcilar_alani")))
          ),
          div(
            class = "oo-cekmece-bolum oo-belgeler",
            h5(class = "oo-bolum-baslik", "Ortak belgeler"),
            uiOutput(ns("belge_yukleme_alani")),
            div(class = "oo-belgeler-listesi", uiOutput(ns("belgeler_alani")))
          )
        )
      )
    )
  )
}

# --- SAF HTML üreticileri (tüm metinler escape edilir) ---------------------------

# Tek mesaj balonu. Mesaj türüne göre stil sınıfı seçilir; yapay zekâ yanıtı
# güvenli markdown render'ından geçer (render_safe_markdown_html), diğer tüm
# metinler düz metin olarak escape edilir.
oo_mesaj_persona_id <- function(satir) {
  meta <- as.character(satir$MetaJson %||% "")[1]
  if (!nzchar(meta) || is.na(meta) || !requireNamespace("jsonlite", quietly = TRUE)) {
    return("")
  }
  parsed <- tryCatch(jsonlite::fromJSON(meta, simplifyVector = TRUE), error = function(e) NULL)
  if (!is.list(parsed)) {
    return("")
  }

  persona_id <- as.character(parsed$persona_id %||% "")[1]
  if (is.na(persona_id)) "" else trimws(persona_id)
}

# icerik_html: çağıranın önceden ürettiği GÜVENLİ zengin içerik (kod blokları
# + grafikler + Kaynakça; bkz. oo_mesaj_yz_icerigi). Verildiğinde yalnızca
# YapayZekaYanıtı gövdesinin yerine geçer; NULL ise eski render yolu korunur.
oo_mesaj_html <- function(satir, aktif_kullanici_id = NULL, persona = NULL,
                          icerik_html = NULL) {
  tur <- as.character(satir$MesajTuru %||% "OdaMesajı")[1]
  metin <- as.character(satir$MesajMetni %||% "")[1]
  gonderen <- as.character(satir$GonderenAdi %||% "")[1]
  zaman <- oo_mesaj_zaman_etiketi(satir$OlusturmaZamani %||% "")

  # Sistem / belge bildirimleri: ortalanmış tek satırlık sessiz not.
  if (tur %in% c("SistemMesajı", "BelgeBildirimi")) {
    return(div(
      class = paste("oo-mesaj", if (identical(tur, "BelgeBildirimi")) "oo-mesaj-belge" else "oo-mesaj-sistem"),
      icon(if (identical(tur, "BelgeBildirimi")) "file-lines" else "circle-info"),
      tags$span(class = "oo-mesaj-metin", HTML(htmltools::htmlEscape(metin))),
      tags$span(class = "oo-mesaj-zaman", HTML(htmltools::htmlEscape(zaman)))
    ))
  }

  # Yapay zekâ yanıtı yalnızca kendi metadata'sındaki persona_id ile etiketlenir.
  # Metadata yoksa room-level/current persona kullanılmaz; eski ya da içe aktarılan
  # yanıtlar güvenli biçimde genel "Yapay Zekâ" etiketiyle kalır.
  yz_yanit <- identical(tur, "YapayZekaYanıtı")
  mesaj_persona_id <- oo_mesaj_persona_id(satir)
  if (yz_yanit) {
    persona <- if (nzchar(mesaj_persona_id)) {
      ortak_oturum_persona_gorunumu(mesaj_persona_id)
    } else {
      NULL
    }
  }
  yz_persona_ad <- if (is.list(persona)) as.character(persona$ad %||% "")[1] else ""

  benim <- !is.null(aktif_kullanici_id) &&
    identical(
      suppressWarnings(as.integer(satir$GonderenKullaniciID %||% NA_integer_)[1]),
      suppressWarnings(as.integer(aktif_kullanici_id)[1])
    )

  gonderen_etiket <- if (yz_yanit) {
    if (nzchar(yz_persona_ad)) yz_persona_ad else "Yapay Zekâ"
  } else if (nzchar(gonderen)) {
    gonderen
  } else {
    "Katılımcı"
  }

  # Tür yalnızca renge dayanmaz: gönderen adının yanında sessiz metin etiketi.
  tur_etiketi <- switch(
    tur,
    "YapayZekaSorusu" = "yapay zekâya sordu",
    "YapayZekaYanıtı" = "yapay zekâ",
    NULL
  )

  # Avatar: baş harfler (yapay zekâda marka işareti) her zaman yerindedir;
  # görsel üstte durur ve yüklenemezse kaldırılır (kırık görsel kalmaz).
  temiz_ad <- trimws(gonderen_etiket)
  bas_harf <- if (nzchar(temiz_ad)) toupper(substr(temiz_ad, 1L, 1L)) else "?"
  yedek <- if (yz_yanit && exists("mb_brand_mark_svg", mode = "function", inherits = TRUE)) {
    tags$span(class = "oo-mesaj-avatar-isaret", mb_brand_mark_svg())
  } else {
    tags$span(class = "oo-mesaj-avatar-harf", bas_harf)
  }

  avatar_url <- ""
  if (yz_yanit && nzchar(mesaj_persona_id) &&
      exists("get_character_asset_paths", mode = "function", inherits = TRUE)) {
    varliklar <- tryCatch(get_character_asset_paths(mesaj_persona_id), error = function(e) NULL)
    avatar_url <- as.character((varliklar$avatar %||% "")[1])
  } else if (!yz_yanit && exists("mb_sidebar_user_avatar_url", mode = "function", inherits = TRUE)) {
    sicil <- as.character(satir$GonderenSicil %||% "")[1]
    if (!is.na(sicil) && nzchar(sicil)) {
      avatar_url <- tryCatch(mb_sidebar_user_avatar_url(sicil), error = function(e) "")
    }
  }
  if (is.na(avatar_url)) {
    avatar_url <- ""
  }

  # Yapay zekâ yanıtı: güvenli markdown; diğerleri düz metin (escape).
  # Süreç/Uygulama Uzmanı (Langflow) yanıtları sonunda belge kaynak işaretleyici
  # bloğu ("[KAYNAK n] ... | kod=<hash>") taşıyabilir. Blok, bütünlük kodu
  # doğrulanarak ayrılır, düzyazı güvenli markdown'dan geçer ve kaynaklar
  # tıklanabilir Kaynakça HTML'ine yükseltilir. ORTAK odada kapsam
  # "model_bases"tır: tıklama yalnızca kurumsal model taban klasörlerinde
  # çözümlenir, kişisel kova taranmaz (çapraz-kullanıcı sızıntısı önlenir).
  # Model tarafından uydurulmuş sahte marker geçerli bütünlük kodu taşımadığından
  # yükseltilmez; ham metin olarak kalır.
  metin_html <- if (yz_yanit && !is.null(icerik_html)) {
    HTML(as.character(icerik_html))
  } else if (yz_yanit &&
                    exists("render_safe_markdown_html", mode = "function", inherits = TRUE)) {
    kaynak_split <- if (exists("mergen_kaynakca_marker_split", mode = "function", inherits = TRUE) &&
                        exists("mergen_kaynakca_marker_html", mode = "function", inherits = TRUE)) {
      tryCatch(mergen_kaynakca_marker_split(metin), error = function(e) NULL)
    } else {
      NULL
    }
    if (!is.null(kaynak_split) && length(kaynak_split$entries) > 0) {
      kaynak_html <- tryCatch(
        mergen_kaynakca_marker_html(kaynak_split$entries, scope = "model_bases"),
        error = function(e) ""
      )
      HTML(paste0(render_safe_markdown_html(kaynak_split$prose), kaynak_html))
    } else {
      HTML(render_safe_markdown_html(metin))
    }
  } else {
    tags$span(HTML(htmltools::htmlEscape(metin)))
  }

  div(
    class = paste(
      "oo-mesaj",
      switch(tur, "YapayZekaSorusu" = "oo-mesaj-yz-soru", "YapayZekaYanıtı" = "oo-mesaj-yz-yanit", "oo-mesaj-oda"),
      if (benim) "oo-mesaj-benim" else NULL
    ),
    div(
      class = paste("oo-mesaj-avatar", if (yz_yanit) "oo-mesaj-avatar-yz" else "oo-mesaj-avatar-kullanici"),
      `aria-hidden` = "true",
      yedek,
      if (nzchar(avatar_url)) {
        tags$img(src = avatar_url, class = "oo-mesaj-avatar-img", alt = "", onerror = "this.remove();")
      } else {
        NULL
      }
    ),
    div(
      class = "oo-mesaj-govde",
      div(
        class = "oo-mesaj-ust",
        tags$span(class = "oo-mesaj-gonderen", HTML(htmltools::htmlEscape(gonderen_etiket))),
        if (!is.null(tur_etiketi)) tags$span(class = "oo-mesaj-tur", tur_etiketi) else NULL,
        tags$span(class = "oo-mesaj-zaman", HTML(htmltools::htmlEscape(zaman)))
      ),
      div(class = "oo-mesaj-metin", metin_html),
      # Yanıt eylemi: istemci tarafı kopyalama (sunucuya istek göndermez).
      if (yz_yanit) {
        div(
          class = "oo-mesaj-eylemler",
          tags$button(
            type = "button",
            class = "oo-mesaj-eylem",
            `data-oo-kopyala` = "1",
            `aria-label` = "Yanıtı kopyala",
            icon("copy"),
            tags$span("Kopyala")
          )
        )
      } else {
        NULL
      }
    )
  )
}

# Kuyruk (bekleyen yapay zekâ soruları) listesi (SAF HTML). En fazla 5 satır;
# soran adı ve soru metni escape edilir, uzun sorular kırpılır. Bekleyen yoksa
# NULL döner.
oo_uretim_kuyruk_html <- function(bekleyenler) {
  if (!is.data.frame(bekleyenler) || nrow(bekleyenler) == 0L) {
    return(NULL)
  }

  div(
    class = "oo-kuyruk-listesi",
    tags$span(
      class = "oo-kuyruk-baslik",
      sprintf("Sırada %d soru bekliyor:", nrow(bekleyenler))
    ),
    tagList(lapply(seq_len(min(nrow(bekleyenler), 5L)), function(i) {
      soran <- as.character(bekleyenler$SoranAdi[i] %||% "Katılımcı")
      soru <- as.character(bekleyenler$MesajMetni[i] %||% "")
      if (nchar(soru) > 90L) {
        soru <- paste0(substr(soru, 1L, 90L), "…")
      }
      div(
        class = "oo-kuyruk-satiri",
        tags$span(class = "oo-kuyruk-sira", sprintf("%d.", i)),
        tags$span(class = "oo-kuyruk-soran", HTML(htmltools::htmlEscape(soran))),
        tags$span(class = "oo-kuyruk-soru", HTML(htmltools::htmlEscape(soru)))
      )
    }))
  )
}

# Süren üretim canlı ön izleme balonu (SAF HTML). Metin escape edilir; boşsa
# NULL döner. by_odasi terminal-dili stil sınıfı ekler.
oo_uretim_kismi_html <- function(kismi, by_odasi = FALSE) {
  kismi <- as.character(kismi %||% "")[1]
  if (is.na(kismi) || !nzchar(kismi)) {
    return(NULL)
  }
  div(
    class = paste("oo-kismi-yanit", if (isTRUE(by_odasi)) "oo-kismi-yanit-by" else NULL),
    `aria-label` = "Üretilmekte olan yanıtın canlı ön izlemesi",
    tags$span(class = "oo-kismi-yanit-metin", HTML(htmltools::htmlEscape(kismi))),
    tags$span(class = "oo-kismi-imlec", HTML("&#9612;"))
  )
}

# Katılımcı satırı: baş harf avatarı + canlı durum noktası + ad + rol/durum
# metni. Durum göstergesi saf ortak_sunum_rozeti() ile üretilir: yalnızca renge
# dayanmaz, title/aria-label ve görünür metin taşır.
oo_katilimci_html <- function(satir, canli_durum = "ÇevrimDışı", ayni_odada = FALSE) {
  ad <- oo_gorunen_metin(satir$KaynakAdi, oo_gorunen_metin(satir$KullaniciAdi, "Kullanıcı"))
  rol <- as.character(satir$Rol %||% "")[1]
  katilim <- as.character(satir$KatilimDurumu %||% "")[1]

  bekliyor <- identical(katilim, "DavetEdildi")
  rozet <- ortak_sunum_rozeti(canli_durum, ayni_odada = ayni_odada, davet_bekliyor = bekliyor)
  rol_etiket <- ortak_rol_gorunen_ad(rol)

  div(
    class = paste("oo-katilimci", if (bekliyor) "oo-katilimci-bekliyor" else NULL),
    tags$span(
      class = "oo-katilimci-avatar",
      `aria-hidden` = "true",
      oo_bas_harfler(ad),
      tags$span(class = paste("oo-canli-nokta", rozet$sinif))
    ),
    div(
      class = "oo-katilimci-kimlik",
      tags$span(class = "oo-katilimci-ad", HTML(htmltools::htmlEscape(ad))),
      tags$span(
        class = "oo-katilimci-durum",
        HTML(htmltools::htmlEscape(paste(Filter(nzchar, c(rol_etiket, rozet$etiket)), collapse = " · ")))
      )
    )
  )
}

# Ad soyaddan en fazla iki baş harf (SAF): "Selin Sezgin" -> "SS".
oo_bas_harfler <- function(ad) {
  parcalar <- strsplit(trimws(as.character(ad %||% "")[1]), "\\s+")[[1]]
  parcalar <- parcalar[!is.na(parcalar) & nzchar(parcalar)]
  if (length(parcalar) == 0L) {
    return("?")
  }
  secilen <- if (length(parcalar) == 1L) parcalar[1] else parcalar[c(1L, length(parcalar))]
  toupper(paste(substr(secilen, 1L, 1L), collapse = ""))
}

# Başlıktaki katılımcı yığını (SAF): ilk dört katılımcının baş harfleri ve
# canlı durum noktaları; fazlası "+N" ile özetlenir. katilimcilar: ad + rozet
# listesi (list(ad, sinif, etiket)).
oo_katilimci_yigini_html <- function(katilimcilar, en_fazla = 4L, toplam = length(katilimcilar)) {
  if (length(katilimcilar) == 0L) {
    return(NULL)
  }
  gorunen <- utils::head(katilimcilar, en_fazla)
  toplam_sayi <- max(length(katilimcilar), as.integer(toplam)[1])
  tagList(
    lapply(gorunen, function(k) {
      tags$span(
        class = "oo-yigin-avatar",
        title = paste0(k$ad, " · ", k$etiket),
        oo_bas_harfler(k$ad),
        tags$span(class = paste("oo-canli-nokta", k$sinif))
      )
    }),
    if (toplam_sayi > en_fazla) {
      tags$span(class = "oo-yigin-avatar oo-yigin-fazla", sprintf("+%d", toplam_sayi - en_fazla))
    } else {
      NULL
    }
  )
}

# NOT: Ortak belge kartı üreticisi (oo_dosya_karti_html) belge paneli
# bağlayıcısına taşındı: R/module_ortak_oturum_belge_paneli.R ("Kendi
# Dosyalarıma Kaydet" + bağlam seçimi + kaldırma eylemleriyle birlikte).

# Davet paneli kullanıcı satırı: ad/kullanıcı adı/e-posta/departman + canlı
# durum + eylem butonları (Mergen içi çağrı / e-posta taslağı).
oo_davet_kullanici_html <- function(satir,
                                    canli_durum,
                                    cagir_input_id,
                                    eposta_input_id,
                                    mevcut_durum = "") {
  ad <- oo_gorunen_metin(satir$KaynakAdi, oo_gorunen_metin(satir$KullaniciAdi, "Kullanıcı"))
  kullanici_adi <- oo_gorunen_metin(satir$KullaniciAdi)
  eposta <- as.character(satir$Email %||% "")[1]
  departman <- as.character(satir$Departman %||% "")[1]
  kullanici_id <- suppressWarnings(as.integer(satir$UserID %||% NA_integer_)[1])

  durum <- as.character(canli_durum %||% "")[1]
  cevrimici_ya_da_bosta <- durum %in% c("Çevrimİçi", "Boşta")

  davetli <- identical(mevcut_durum, "DavetEdildi")
  katildi <- identical(mevcut_durum, "Katıldı")
  rozet_bilgi <- ortak_sunum_rozeti(canli_durum, davet_bekliyor = davetli)

  mevcut_rozet <- if (katildi) {
    tags$span(class = "oo-rozet oo-rozet-kopyalandi",
              tagList(icon("check"), span("Katıldı")))
  } else if (davetli) {
    tags$span(class = "oo-rozet oo-rozet-bekliyor",
              tagList(icon("hourglass-half"), span("Davet edildi")))
  } else {
    NULL
  }

  # Zaten katılmış kullanıcıya davet eylemi sunulmaz.
  aksiyonlar <- if (katildi) {
    NULL
  } else {
    tagList(
      # Çevrim içi/boşta kullanıcı için birincil eylem: Mergen içi çağrı.
      if (cevrimici_ya_da_bosta) {
        tags$button(
          type = "button",
          class = "oo-oda-btn oo-oda-btn-birincil oo-btn-mergen-cagir",
          `data-oo-kullanici-id` = as.character(kullanici_id),
          `data-oo-hedef-input` = cagir_input_id,
          `aria-label` = paste("Mergen içinden çağır:", ad),
          tagList(icon("bell"), span(if (davetli) "Tekrar Çağır" else "Mergen İçinden Çağır"))
        )
      } else {
        NULL
      },
      if (nzchar(eposta)) {
        tags$button(
          type = "button",
          class = "oo-oda-btn oo-oda-btn-notr oo-btn-eposta-taslak",
          `data-oo-kullanici-id` = as.character(kullanici_id),
          `data-oo-hedef-input` = eposta_input_id,
          `aria-label` = paste("E-posta taslağı hazırla:", ad),
          tagList(icon("envelope"), span("E-posta Taslağı Hazırla"))
        )
      } else {
        NULL
      }
    )
  }

  div(
    class = "oo-davet-satiri",
    `data-oo-kullanici-id` = as.character(kullanici_id),
    tags$span(
      class = paste("oo-canli-nokta", rozet_bilgi$sinif),
      title = rozet_bilgi$etiket,
      `aria-label` = rozet_bilgi$etiket
    ),
    div(
      class = "oo-davet-kimlik",
      tags$span(class = "oo-davet-ad", HTML(htmltools::htmlEscape(ad))),
      tags$span(
        class = "oo-davet-detay",
        HTML(htmltools::htmlEscape(paste(
          Filter(nzchar, c(kullanici_adi, eposta, departman)),
          collapse = " · "
        )))
      )
    ),
    mevcut_rozet,
    div(class = "oo-davet-aksiyonlar", aksiyonlar)
  )
}

# Model seçici (SAF): ana söyleşi "Model Değiştir" bileşeniyle (shinyWidgets
# dropdown) aynı dil. Model çözümü (api_config) çağıran sunucuda yapılır; burası
# yalnızca çözülmüş listeyi HTML'e dönüştürür. Seçim onclick ile secim_input_id'ye
# yazılır (namespaceli). Tüm görünen metin escape edilir.
oo_model_secici_html <- function(modeller, adlar, aciklamalar, secili,
                                 dropdown_id, secim_input_id) {
  if (length(modeller) == 0L) {
    return(tags$span(class = "oo-composer-model-yok", "Varsayılan model"))
  }
  aciklamalar <- if (is.list(aciklamalar)) aciklamalar else list()

  ogeler <- lapply(seq_along(modeller), function(i) {
    m_id <- modeller[i]
    m_ad <- if (!is.null(adlar)) adlar[i] else m_id
    aktif <- identical(as.character(m_id), as.character(secili))
    aciklama <- as.character(aciklamalar[[m_id]] %||% m_ad)[1]
    tags$li(tags$a(
      class = paste0("dropdown-item model-option", if (aktif) " active" else ""),
      href = "#",
      title = aciklama,
      # Model id ve girdi adı, inline onclick JS'ine ham gömülmez; tek tırnak veya
      # ters bölü içeren katalog değerleri handler'ı bozabilir veya script
      # enjekte edebilir. Ana söyleşi "Model Değiştir" yolundaki gibi JS string
      # literaline (jsonlite::toJSON, çift tırnaklı) kodlanır.
      onclick = sprintf(
        "Shiny.setInputValue(%s, %s, {priority:'event'}); return false;",
        jsonlite::toJSON(as.character(secim_input_id), auto_unbox = TRUE),
        jsonlite::toJSON(as.character(m_id), auto_unbox = TRUE)
      ),
      div(
        class = "model-item-content",
        span(class = "model-name", HTML(htmltools::htmlEscape(m_ad))),
        if (aktif) icon("check", class = "selected-icon") else NULL
      )
    ))
  })

  secili_ad <- if (!is.null(adlar)) {
    idx <- match(secili, modeller)
    if (!is.na(idx)) adlar[idx] else secili
  } else {
    secili
  }

  div(
    class = "oo-secici oo-secici-model",
    title = "Yanıt üretiminde kullanılacak modeli değiştir",
    shinyWidgets::dropdown(
      inputId = dropdown_id,
      style = "minimal",
      icon = icon("microchip"),
      status = "default",
      # Kompozer görünüm alanının en altındadır; menü YUKARI açılır ki tüm
      # seçenekler ekran içinde kalsın (bileşenin desteklediği dropup yolu).
      up = TRUE,
      width = "260px",
      div(class = "dropdown-menu-header", icon("layer-group"), tags$span("Model Kataloğu")),
      tags$ul(class = "dropdown-menu-custom-list", ogeler)
    ),
    tags$span(
      class = "oo-secici-etiket",
      `aria-label` = "Seçili model",
      HTML(htmltools::htmlEscape(secili_ad))
    )
  )
}

# Persona seçici (SAF): "Model Değiştir" diliyle aynı açılır liste; 5 persona
# aksan noktası + ad ile listelenir. Yetkisi olmayan katılımcı için salt-okunur
# rozet döner. Seçim onclick ile secim_input_id'ye yazılır.
oo_persona_secici_html <- function(secili, yetkili, dropdown_id, secim_input_id) {
  gorunum <- ortak_oturum_persona_gorunumu(secili)

  if (!isTRUE(yetkili)) {
    return(tags$span(
      class = "oo-composer-persona-rozet",
      title = "Odanın yapay zekâ personası",
      tags$span(
        class = "oo-composer-persona-nokta",
        style = sprintf("background:%s;", gorunum$accent),
        `aria-hidden` = "true"
      ),
      span(as.character(gorunum$ad))
    ))
  }

  personalar <- c("emre", "selin", "deniz", "can", "ipek")
  ogeler <- lapply(personalar, function(pid) {
    g <- ortak_oturum_persona_gorunumu(pid)
    aktif <- identical(as.character(pid), as.character(secili))
    alt <- if (exists("get_character_record", mode = "function", inherits = TRUE)) {
      rec <- tryCatch(get_character_record(pid), error = function(e) NULL)
      as.character((rec$subtitle %||% "")[1])
    } else {
      ""
    }
    tags$li(tags$a(
      class = paste0("dropdown-item model-option oo-persona-option", if (aktif) " active" else ""),
      href = "#",
      title = if (nzchar(alt)) alt else as.character(g$ad),
      # Persona id'leri sabit ASCII olsa da, girdi adı ve değer inline onclick
      # JS'ine model seçicideki gibi JS string literaline kodlanır (tutarlılık +
      # savunma amaçlı).
      onclick = sprintf(
        "Shiny.setInputValue(%s, %s, {priority:'event'}); return false;",
        jsonlite::toJSON(as.character(secim_input_id), auto_unbox = TRUE),
        jsonlite::toJSON(as.character(pid), auto_unbox = TRUE)
      ),
      div(
        class = "model-item-content",
        div(
          class = "oo-persona-oge",
          tags$span(class = "oo-persona-nokta", style = sprintf("background:%s;", g$accent), `aria-hidden` = "true"),
          div(
            class = "oo-persona-metin",
            span(class = "model-name", HTML(htmltools::htmlEscape(as.character(g$ad)))),
            if (nzchar(alt)) tags$small(class = "oo-persona-alt", HTML(htmltools::htmlEscape(alt))) else NULL
          )
        ),
        if (aktif) icon("check", class = "selected-icon") else NULL
      )
    ))
  })

  div(
    class = "oo-secici oo-secici-persona",
    title = "Odanın yapay zekâ personasını değiştir",
    shinyWidgets::dropdown(
      inputId = dropdown_id,
      style = "minimal",
      icon = icon("masks-theater"),
      status = "default",
      # Kompozer altındaki persona menüsü de yukarı açılır (model seçiciyle
      # aynı yerleşim sözleşmesi).
      up = TRUE,
      width = "280px",
      div(class = "dropdown-menu-header", icon("user-astronaut"), tags$span("Yapay Zekâ Personası")),
      tags$ul(class = "dropdown-menu-custom-list", ogeler)
    ),
    tags$span(
      class = "oo-secici-etiket",
      `aria-label` = "Seçili persona",
      tags$span(
        class = "oo-persona-nokta oo-persona-nokta-kucuk",
        style = sprintf("background:%s;", gorunum$accent),
        `aria-hidden` = "true"
      ),
      HTML(htmltools::htmlEscape(as.character(gorunum$ad)))
    )
  )
}