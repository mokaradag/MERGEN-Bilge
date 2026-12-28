# R/module_startup_screen_ui.R
# Dosya Yolu: R/module_startup_screen_ui.R
# Açıklama: Zengin Deneyim açılışındaki deneyim modu ekranının UI tanımı
#            ("Nasıl çalışmak istersiniz?"). Solda tek çerçeveli mod listesi
#            (Bütünleşik satırında persona avatarları), Görünüm (Koyu/Açık)
#            ve "Başla"; sağda seçime ve temaya göre değişen küçük Ana Söyleşi
#            önizlemesi bulunur. Ekran yalnız ilk Zengin Deneyim
#            açılışında gösterilir (www/js/startup_mode_screen.js); sunucu
#            mantığı R/module_startup_screen.R içindedir.

#' Deneyim modlarının ayar karşılıkları
#' @description Her modun açtığı/kapattığı ayarların tek kaynağıdır;
#'   apply_experience_mode() ve açılış ekranındaki özellik listesi bunu okur.
#' @return Adlandırılmış liste (odak/denge/kesif)
mb_deneyim_modu_ayarlari <- function() {
  list(
    odak = list(enable_followups = FALSE, enable_background_music = FALSE,
                enable_tts_audio = FALSE, enable_ai_expert = FALSE),
    denge = list(enable_followups = TRUE, enable_background_music = TRUE,
                 enable_tts_audio = FALSE, enable_ai_expert = FALSE),
    kesif = list(enable_followups = TRUE, enable_background_music = TRUE,
                 enable_tts_audio = TRUE, enable_ai_expert = TRUE)
  )
}

#' Açılış ekranındaki mod seçenekleri
#' @return Liste (her biri mod/ad/slogan)
.startup_mod_secenekleri <- function() {
  list(
    list(mod = "odak", ad = "Odak", slogan = "Yalnızca siz ve yanıtlar."),
    list(mod = "denge", ad = "Dinamik", slogan = "Akışta kalın."),
    list(mod = "kesif", ad = "Bütünleşik", slogan = "Hepsi bir arada.")
  )
}

#' Önizlemede gösterilen özellikler ve ayar anahtarları
#' @return Liste (her biri anahtar/ayar/ad)
.startup_mod_ozellikleri <- function() {
  list(
    list(anahtar = "takip", ayar = "enable_followups", ad = "Takip soruları"),
    list(anahtar = "muzik", ayar = "enable_background_music", ad = "Arka plan müziği"),
    list(anahtar = "ses", ayar = "enable_tts_audio", ad = "Sesli yanıtlar"),
    list(anahtar = "uzman", ayar = "enable_ai_expert", ad = "Proaktif uzman")
  )
}

#' Bir modun özellik durumunu ekran okuyucu için tek cümleye çevir
#' @param mod Mod anahtarı
#' @return Karakter
.startup_mod_ozet <- function(mod) {
  ayar <- mb_deneyim_modu_ayarlari()[[mod]]
  ozellikler <- .startup_mod_ozellikleri()
  acik <- vapply(ozellikler, function(o) isTRUE(ayar[[o$ayar]]), logical(1))
  adlar <- vapply(ozellikler, function(o) o$ad, character(1))
  if (all(acik)) return("Tüm özellikler açık.")
  if (!any(acik)) return("Tüm ek özellikler kapalı.")
  # "A, b ve c" biçiminde birleştirir.
  birlestir <- function(x) {
    x <- c(x[1], tolower(x[-1]))
    if (length(x) < 2) return(x)
    paste(paste(x[-length(x)], collapse = ", "), "ve", x[length(x)])
  }
  paste0(birlestir(adlar[acik]), " açık; ", tolower(birlestir(adlar[!acik])), " kapalı.")
}

#' Tek bir mod seçeneği (role="radio")
#' @param secenek .startup_mod_secenekleri() öğesi
#' @return tags$button
.startup_mod_secenegi <- function(secenek) {
  ozet_id <- paste0("mb-mod-ozet-", secenek$mod)
  tags$button(
    type = "button",
    class = "mb-mod-secenek",
    role = "radio",
    `aria-checked` = "false",
    tabindex = "-1",
    `data-mode` = secenek$mod,
    `aria-describedby` = ozet_id,
    tags$span(class = "mb-mod-radyo", `aria-hidden` = "true"),
    tags$span(
      class = "mb-mod-secenek-metin",
      tags$span(class = "mb-mod-secenek-ad", secenek$ad),
      tags$span(class = "mb-mod-secenek-slogan", secenek$slogan)
    ),
    tags$span(id = ozet_id, class = "sr-only", .startup_mod_ozet(secenek$mod))
  )
}

#' Bütünleşik mod için persona satırı
#' @description Persona verisi yapılandırmadan okunur; okunamazsa satır
#'   üretilmez ve varsayılan persona kullanılır. Avatar görseli yüklenemezse
#'   baş harf görünür (Ayarlar > Persona ile aynı desen).
#' @return tags$div veya NULL
.startup_persona_satiri <- function() {
  veri <- tryCatch(get_characters_data(), error = function(e) NULL)
  if (is.null(veri) || length(veri$styles) == 0) return(NULL)

  dugmeler <- lapply(veri$styles, function(ch) {
    tam_ad <- ch$full_name %||% ch$label
    avatar <- tryCatch(get_character_asset_paths(ch$id)$avatar, error = function(e) "")
    tags$button(
      type = "button",
      class = "mb-mod-persona",
      role = "radio",
      `aria-checked` = "false",
      tabindex = "-1",
      `aria-label` = tam_ad,
      title = tam_ad,
      `data-character` = ch$id,
      `data-ad` = tam_ad,
      `data-aciklama` = ch$selection_card_tr %||% "",
      tags$span(
        class = "mb-mod-persona-avatar", `aria-hidden` = "true",
        toupper(substr(ch$label, 1, 1)),
        if (nzchar(avatar)) tags$img(src = avatar, alt = "", onerror = "this.remove();")
      )
    )
  })

  tags$div(
    class = "mb-mod-persona-kap",
    tags$div(
      class = "mb-mod-persona-ic",
      tags$div(class = "mb-mod-personalar", role = "radiogroup",
               `aria-label` = "Asistan", dugmeler),
      tags$p(
        class = "mb-mod-persona-bilgi", `aria-live` = "polite",
        tags$strong(class = "mb-mod-persona-bilgi-ad"),
        tags$span(class = "mb-mod-persona-bilgi-metin")
      )
    )
  )
}

#' Görünüm seçimi (Koyu/Açık)
#' @description Seçim uygulamanın gerçek temasını değiştirir; lacivert sahne
#'   iki temada da aynı kaldığı için yalnız sağdaki önizleme değişir.
#' @return tags$div
.startup_gorunum_secimi <- function() {
  tema_dugmesi <- function(tema, ad) {
    tags$button(
      type = "button",
      class = "mb-mod-tema",
      role = "radio",
      `aria-checked` = "false",
      tabindex = "-1",
      `data-tema` = tema,
      tags$span(class = "mb-mod-tema-ornek", `aria-hidden` = "true", tags$i(), tags$b()),
      ad
    )
  }
  tags$div(
    class = "mb-mod-gorunum", role = "radiogroup", `aria-labelledby` = "mb-mod-gorunum-ad",
    tags$span(id = "mb-mod-gorunum-ad", class = "mb-mod-gorunum-ad", "Görünüm"),
    tema_dugmesi("dark", "Koyu"),
    tema_dugmesi("light", "Açık")
  )
}

#' Sağdaki Ana Söyleşi önizlemesi (dekoratif, ekran okuyucudan gizli)
#' @return tags$div
.startup_onizleme <- function() {
  ozellikler <- .startup_mod_ozellikleri()
  dalga <- lapply(seq_len(24), function(i) tags$i(style = sprintf("--i:%d", i %% 7)))

  tags$div(
    class = "mb-mod-sag",
    tags$div(
      class = "mb-mod-pencere", `aria-hidden` = "true",
      tags$div(
        class = "mb-mod-pencere-ust",
        tags$span(class = "mb-mod-pencere-isaret"),
        tags$span(class = "mb-mod-pencere-ad", "MERGEN Bilge"),
        tags$span(class = "mb-mod-onizleme-muzik", `data-ozellik` = "muzik",
                  icon("music"), "Arka plan müziği")
      ),
      tags$div(
        class = "mb-mod-pencere-govde",
        tags$div(class = "mb-mod-onizleme-soru", "Geçen çeyreğin satış özetini çıkarır mısın?"),
        tags$div(
          class = "mb-mod-onizleme-yanit",
          # Uygulamadaki gibi: personasız modlarda marka işareti, Bütünleşik'te
          # seçili personanın baş harfi görünür.
          tags$span(
            class = "mb-mod-onizleme-avatar",
            if (exists("mb_brand_mark_svg", mode = "function")) {
              tags$span(class = "mb-mod-onizleme-avatar-isaret", mb_brand_mark_svg())
            },
            tags$span(class = "mb-mod-onizleme-avatar-harf", "E")
          ),
          tags$div(
            class = "mb-mod-onizleme-satirlar",
            tags$i(), tags$i(), tags$i(), tags$i(),
            tags$div(class = "mb-mod-onizleme-dalga", `data-ozellik` = "ses", dalga)
          )
        ),
        tags$div(
          class = "mb-mod-onizleme-oneriler", `data-ozellik` = "takip",
          tags$span("Bölgelere göre ayır"), tags$span("Grafikle göster"),
          tags$span("Önceki yılla karşılaştır")
        ),
        tags$div(
          class = "mb-mod-onizleme-uzman", `data-ozellik` = "uzman",
          tags$b(class = "mb-mod-onizleme-uzman-ad", "UZMAN · EMRE"),
          "İsterseniz en çok büyüyen üç ürünü de ayrıca inceleyebilirim."
        ),
        tags$div(class = "mb-mod-onizleme-yazma")
      )
    ),
    tags$ul(
      class = "mb-mod-ozellikler", `aria-hidden` = "true",
      lapply(ozellikler, function(o) tags$li(`data-ozellik` = o$anahtar, o$ad))
    )
  )
}

#' Giriş Ekranı UI Oluşturma
#' @description Deneyim modu ekranının HTML yapısını üretir. Varsayılan
#'   gizlidir; görünürlüğü ve seçimi www/js/startup_mode_screen.js yönetir.
#' @return tags$div
createStartupScreenUI <- function() {
  ayarlar <- mb_deneyim_modu_ayarlari()
  # Her modun açtığı özellik anahtarları (önizleme bu haritayla güncellenir).
  ozellik_haritasi <- lapply(ayarlar, function(a) {
    as.character(unlist(lapply(.startup_mod_ozellikleri(), function(o) {
      if (isTRUE(a[[o$ayar]])) o$anahtar
    })))
  })

  tags$div(
    id = "mb-mod-ekrani",
    class = "mb-mod-ekrani mb-lacivert-yuzey",
    hidden = "hidden",
    role = "dialog", tabindex = "-1",
    `aria-modal` = "true",
    `aria-labelledby` = "mb-mod-baslik",
    `data-ozellikler` = jsonlite::toJSON(ozellik_haritasi, auto_unbox = FALSE),
    if (exists("mb_hept_contour", mode = "function")) {
      tags$div(class = "mb-sahne-motif", `aria-hidden` = "true", mb_hept_contour("sidebar"))
    },
    # Şirket logosu yalnız kurum sunucusunda bulunur; yoksa alan gizlenir.
    tags$div(
      class = "mb-sahne-sirket",
      tags$img(src = "img/company_logo.svg", alt = "Şirket Logosu",
               onerror = "this.parentNode.hidden = true;")
    ),
    tags$div(
      class = "mb-mod-duzen",
      tags$div(
        class = "mb-mod-sol",
        if (exists("mb_brand_mark_svg", mode = "function")) {
          tags$span(class = "mb-mod-isaret", `aria-hidden` = "true", mb_brand_mark_svg())
        },
        tags$h2(id = "mb-mod-baslik", class = "mb-mod-baslik", "Nasıl çalışmak istersiniz?"),
        # Tek çerçeveli liste: persona avatarları Bütünleşik satırının altında
        # aynı çerçevenin içinde açılır.
        tags$div(
          class = "mb-mod-liste",
          tags$div(
            class = "mb-mod-secenekler", role = "radiogroup",
            `aria-labelledby` = "mb-mod-baslik",
            lapply(.startup_mod_secenekleri(), .startup_mod_secenegi)
          ),
          .startup_persona_satiri()
        ),
        .startup_gorunum_secimi(),
        tags$div(
          class = "mb-mod-eylem",
          tags$button(type = "button", class = "mb-mod-basla", "Başla"),
          tags$button(type = "button", class = "mb-mod-gec", hidden = "hidden", "Kaydetmeden devam et"),
          tags$p(class = "mb-mod-not", role = "status", "Ayarlar'dan dilediğinizde değiştirebilirsiniz.")
        )
      ),
      .startup_onizleme()
    )
  )
}
