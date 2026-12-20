# ==============================================================================
# Dosya Yolu: R/module_api_key_choice_modal.R
# Açıklama:   Kişisel API anahtarı olmayan, kimliği doğrulanmış kullanıcıya
#             gösterilen "API Anahtarı Seçimi" onboarding modalının
#             saf UI yardımcıları. Tek çerçeveli listede iki yol sunar:
#               1) Varsayılan kurum anahtarıyla devam et (sunucu yönetimli)
#               2) Kişisel API anahtarı gir (mevcut güvenli kayıt akışı)
#             İlk açılışta aynı içerik kurulum adımı olarak tam ekran,
#             sonraki girişlerde küçük pencere olarak görünür (istemci sınıfı).
#
#             Bu dosya yalnızca UI üretir ve modalı gösterir. Hiçbir API
#             anahtarı (kişisel veya varsayılan) burada saklanmaz, yazılmaz,
#             loglanmaz veya istemciye gönderilmez. Sahiplik/doğrulama/kayıt
#             mantığı R/module_api_key.R ve R/helpers_api_key_identity.R
#             içinde kalır.
# ==============================================================================

# Servis masası API anahtarı talep bağlantısını güvenle çözer.
# Bağlantı yoksa boş döner; çağıran taraf talep düğmesini gizler.
api_key_choice_request_url <- function(service_desk = NULL) {
  if (is.null(service_desk)) {
    return("")
  }

  url <- tryCatch(service_desk$api_key_request_url, error = function(e) NULL)
  url <- as.character(url %||% "")[1]

  if (is.na(url) || !nzchar(url)) {
    return("")
  }

  url
}

# Kişisel anahtar giriş alanı: satırın altında açılır. Anahtar giriş alanı
# (passwordInput) her zaman DOM'dadır; R/module_api_key.R içindeki kaydetme
# observer'ı aynı namespace'li input kimliğine bağlanır. Görünürlük radyo
# seçimiyle yalnız CSS'le yönetilir (JS'e bağımlı değildir).
.api_key_choice_key_entry <- function(ns, request_url = "") {
  talep <- if (nzchar(request_url)) {
    tags$a(
      href   = request_url,
      target = "_blank",
      rel    = "noopener noreferrer",
      class  = "akc-link",
      "Talep edin",
      icon("external-link-alt")
    )
  }
  div(
    class = "akc-key-entry",
    `data-akc-entry` = "personal",
    tags$form(
      class = "akc-key-form",
      autocomplete = "off",
      novalidate = "novalidate",
      onsubmit = "return false;",
      `data-akc-password-form` = "1",
      tags$input(
        type = "text",
        name = "api_key_username",
        autocomplete = "username",
        value = "",
        hidden = "hidden",
        tabindex = "-1",
        `aria-hidden` = "true"
      ),
      api_key_password_input_with_toggle(
        ns,
        input_id = "api_key_plain_input",
        label = "Kişisel API anahtarınız",
        width = "100%",
        wrapper_class = "api-key-password-field--choice"
      )
    ),
    div(
      class = "akc-mini",
      tags$p(
        class = "akc-secure-note",
        icon("lock"),
        tags$span("Şifrelenerek saklanır; ekranda gösterilmez.")
      ),
      talep
    )
  )
}

# Seçim satırı: görünür etiket, gizli yerel radyo düğmesine bağlıdır; böylece
# ok tuşlarıyla gezinme ve ekran okuyucu duyurusu tarayıcıdan gelir.
# Sınıf adları açıkça yazılır (CSS kardeş seçicileri bunlara bağlıdır).
.api_key_choice_row <- function(ns, secim, ad, slogan) {
  secim <- match.arg(secim, c("kurum", "kisisel"))
  tags$label(
    class = switch(secim, kurum = "akc-satir akc-satir--kurum", kisisel = "akc-satir akc-satir--kisisel"),
    `for` = ns(paste0("akc_secim_", secim)),
    tags$span(class = "akc-radyo", `aria-hidden` = "true"),
    tags$span(
      class = "akc-metin",
      tags$span(class = "akc-ad", ad),
      tags$span(class = "akc-slogan", slogan)
    )
  )
}

# Yalnız seçim radyosu; Shiny girdisi değildir (sunucuya gitmez).
.api_key_choice_radio <- function(ns, secim, checked = FALSE) {
  secim <- match.arg(secim, c("kurum", "kisisel"))
  tags$input(
    type = "radio",
    class = switch(secim, kurum = "akc-secim akc-secim--kurum", kisisel = "akc-secim akc-secim--kisisel"),
    id = ns(paste0("akc_secim_", secim)),
    name = ns("akc_secim"),
    value = secim,
    checked = if (isTRUE(checked)) "checked"
  )
}

# Modal içeriğini üretir. Saf UI; yan etkisi yoktur. Kurum anahtarı varken iki
# satır (Kurum / Kişisel) sunulur ve kurum satırı önceden seçilidir; yoksa
# yalnız kişisel anahtar alanı gösterilir ve kurum seçeneği sunulmaz.
api_key_choice_modal_dialog <- function(ns,
                                        service_desk = NULL,
                                        default_available = FALSE,
                                        title = NULL) {
  default_available <- isTRUE(default_available)
  request_url <- api_key_choice_request_url(service_desk)

  if (default_available) {
    title_text <- "Hangi anahtarla başlayalım?"
    subtitle <- NULL
    close_label <- "Daha sonra"
  } else {
    title_text <- "API anahtarınızı ekleyin"
    subtitle <- tags$p(
      class = "akc-subtitle",
      "Devam etmek için kişisel API anahtarınızı girin."
    )
    close_label <- "Kapat"
  }
  # Çağıranın başlığı (ör. Ayarlar'dan "API Anahtarı Güncelleme") korunur.
  baslik <- trimws(as.character(title %||% "")[1])
  cagiran_basligi <- !is.na(baslik) && nzchar(baslik)
  if (cagiran_basligi) title_text <- baslik

  marka <- if (exists("mb_brand_mark_svg", mode = "function")) {
    span(class = "akc-mark", `aria-hidden` = "true", mb_brand_mark_svg())
  }

  # Radyolar liste ve alt satırla kardeştir: seçili satır, açılan anahtar
  # alanı ve doğru "Devam" düğmesi yalnız CSS kardeş seçicileriyle gösterilir.
  shell <- div(
    class = "akc-shell",
    # Kurulum adımının lacivert sahne öğeleri (köşe kesiti, şirket logosu);
    # küçük pencerede CSS ile gizlidir. Şirket logosu yalnız kurum
    # sunucusunda bulunur; yoksa alan gizlenir.
    tags$div(
      class = "akc-sahne", `aria-hidden` = "true",
      if (exists("mb_hept_contour", mode = "function")) {
        tags$div(class = "mb-sahne-motif", mb_hept_contour("sidebar"))
      },
      tags$div(
        class = "mb-sahne-sirket",
        tags$img(src = "img/company_logo.svg", alt = "", onerror = "this.parentNode.hidden = true;")
      )
    ),
    tags$header(
      class = "akc-header",
      marka,
      # İlk açılış kurulumunda adım sayacı istemcide doldurulur.
      tags$p(class = "akc-adim", hidden = "hidden"),
      tags$h2(id = ns("api_key_choice_title"), class = "akc-title", title_text),
      subtitle
    ),
    if (default_available) .api_key_choice_radio(ns, "kurum", checked = TRUE),
    .api_key_choice_radio(ns, "kisisel", checked = !default_available),
    div(
      class = "akc-liste",
      role = "radiogroup",
      `aria-labelledby` = ns("api_key_choice_title"),
      if (default_available) {
        .api_key_choice_row(ns, "kurum", "Kurum anahtarı", "Hemen başlayın; kota paylaşımlı.")
      },
      .api_key_choice_row(ns, "kisisel", "Kişisel anahtar", "Size özel kota ve izlenebilirlik."),
      .api_key_choice_key_entry(ns, request_url)
    ),
    div(
      class = "akc-foot",
      # "Bir daha sorma" yalnız kurum anahtarı varken ve kurum satırı seçiliyken
      # görünür; aksi halde modalı bastırmak kullanıcıyı anahtarsız bırakır.
      # İşaret beklemede kalır ve yalnız kurum anahtarı seçilince o kullanıcı
      # için kalıcılaşır; "Daha sonra" hiçbir şey yazmaz (yalnızca bayrak;
      # ANAHTAR DEĞİL).
      if (default_available) {
        tags$label(
          class = "akc-dontshow",
          tags$input(
            type = "checkbox",
            class = "akc-dontshow-input",
            `data-akc-dontshow` = "1",
            `aria-label` = "Bir daha sorma"
          ),
          tags$span(class = "akc-dontshow-box", `aria-hidden` = "true", icon("check")),
          tags$span(class = "akc-dontshow-text", "Bir daha sorma")
        )
      },
      div(
        class = "akc-foot-end",
        tags$button(
          type = "button",
          class = "akc-btn akc-btn--text",
          `data-dismiss` = "modal",
          close_label
        ),
        if (default_available) {
          actionButton(
            ns("api_key_use_default_btn"),
            label = "Devam",
            class = "akc-btn akc-btn--primary akc-devam akc-devam--kurum"
          )
        },
        # Küçük pencerede anahtar kaydedilir ("Kaydet"); ilk açılış kurulum
        # adımında istemci aynı düğmeyi "Devam" olarak adlandırır.
        actionButton(
          ns("api_key_save_btn"),
          label = "Kaydet",
          class = "akc-btn akc-btn--primary akc-devam akc-devam--kisisel"
        )
      )
    )
  )

  # showModal argümanı bir div ile sarılır; böylece kök sınıf .modal-content
  # atasında yer alır ve CSS hedeflemesi güvenli olur (feedback modalıyla
  # aynı desen).
  tags$div(
    class = "api-key-choice-modal-root",
    `data-akc-default` = if (default_available) "1" else "0",
    # Yalnız başlangıç onboarding penceresi ilk açılışta kurulum adımı olabilir;
    # Ayarlar'dan açılan pencere (çağıran başlığı) her zaman küçük penceredir.
    `data-akc-onboarding` = if (cagiran_basligi) "0" else "1",
    modalDialog(
      id = ns("api_key_choice_dialog"),
      title = NULL,
      footer = NULL,
      size = "m",
      easyClose = FALSE,
      shell
    )
  )
}

# Modalı gösterir ve istemci tarafı geliştirmeleri (odak yönetimi, anahtar
# giriş çekmecesi açma, yerel tercih hatırlama) tetikleyen güvenli mesajı
# yollar. Mesaj yalnızca davranışsal bayrak taşır; anahtar içermez.
show_api_key_choice_modal <- function(session,
                                      default_available = FALSE,
                                      service_desk = NULL,
                                      nonce = "",
                                      user_tag = "",
                                      title = NULL) {
  if (is.null(session)) {
    return(invisible(FALSE))
  }

  ns <- session$ns
  default_available <- isTRUE(default_available)

  showModal(
    api_key_choice_modal_dialog(
      ns = ns,
      service_desk = service_desk,
      default_available = default_available,
      title = title
    )
  )

  session$sendCustomMessage(
    "mergenApiKeyChoiceInit",
    list(
      defaultAvailable = default_available,
      # Tercih yalnızca bayraktır (ASLA API anahtarı değeri değil). Onay
      # kutusunun bekleyen durumu bu girdiye bildirilir.
      settingsKey = "api_key_onboarding_suppressed",
      dontShowInputId = ns("api_key_dontshow"),
      # Bekleyen kutu değeri bu modal jetonu ve kullanıcı etiketiyle bildirilir.
      nonce = as.character(nonce %||% "")[1],
      userTag = as.character(user_tag %||% "")[1]
    )
  )

  invisible(TRUE)
}

# Tercih etiketi: kanonik kullanıcı adının kısaltılmış SHA-256 özeti. Bastırma
# bayrağı tarayıcıda bu etiket altında tutulur; aynı tarayıcı profilini
# kullanan başka kullanıcı önceki kullanıcının tercihini devralmaz. Özet
# üretilemezse NULL döner ve tercih uygulanmaz (seçim ekranı gösterilir).
api_key_pref_user_tag <- function(username) {
  ad <- enc2utf8(as.character(username %||% "")[1])
  if (is.na(ad) || !nzchar(trimws(ad))) {
    return(NULL)
  }
  metin <- paste0("mergen-api-key-pref:", ad)
  if (requireNamespace("openssl", quietly = TRUE)) {
    return(substr(paste(as.character(openssl::sha256(charToRaw(metin))), collapse = ""), 1L, 24L))
  }
  if (requireNamespace("digest", quietly = TRUE)) {
    return(substr(digest::digest(metin, algo = "sha256", serialize = FALSE), 1L, 24L))
  }
  NULL
}

# Tarayıcıya tercih yazım mesajı: yalnızca bastırma bayrağı, kullanıcı etiketi
# ve kaynak gönderilir; anahtar değeri gönderilmez. result_input verilirse
# tarayıcı kaydın gerçekten yazılıp yazılmadığını ({ok, tag, nonce}) bu girdiye
# bildirir; sunucu onayı yalnız bu yazımın jetonu ve etiketiyle kabul eder.
# `base`, tarayıcının bildirdiği son kayıt sürümüdür (saat değil sayaç): kayıt
# o zamandan beri başka sekmede değiştiyse geç gelen yazım uygulanmaz.
.api_key_choice_write_pref <- function(session, username, source, result_input = NULL, nonce = "",
                                       base = NULL) {
  etiket <- api_key_pref_user_tag(username)
  if (is.null(session) || is.null(etiket)) {
    return(invisible(FALSE))
  }
  mesaj <- list(settingsKey = "api_key_onboarding_suppressed", userTag = etiket, source = source,
                nonce = as.character(nonce %||% "")[1])
  taban <- suppressWarnings(as.numeric(base %||% NA)[1])
  if (isTRUE(is.finite(taban))) mesaj$base <- taban
  if (is.character(result_input) && length(result_input) == 1L && nzchar(result_input)) {
    mesaj$resultInputId <- result_input
  }
  session$sendCustomMessage("mergenApiKeyChoiceRemember", mesaj)
  invisible(TRUE)
}

# Kurum anahtarı seçimini tarayıcıda o kullanıcı için hatırlatır.
remember_api_key_choice_default <- function(session, username = NULL, result_input = NULL, nonce = "",
                                            base = NULL) {
  .api_key_choice_write_pref(session, username, "default", result_input, nonce, base)
}

# Kullanıcı kişisel anahtar kaydedince tarayıcıda hatırlanan kurum seçimi
# kaldırılır (bastırma korunur); aksi halde sonraki girişte kurum anahtarı
# kişisel anahtarın önüne geçerdi.
forget_api_key_choice_default <- function(session, username = NULL, result_input = NULL, nonce = "",
                                          base = NULL) {
  .api_key_choice_write_pref(session, username, "personal", result_input, nonce, base)
}

# Kurum anahtarı "bir daha gösterme" işaretsiz seçildiğinde o kullanıcının
# önceki tercihi (bastırma ya da kurum seçimi) silinir; seçim ekranı sonraki
# girişte yeniden gösterilir.
clear_api_key_choice_pref <- function(session, username = NULL, result_input = NULL, nonce = "",
                                      base = NULL) {
  .api_key_choice_write_pref(session, username, "clear", result_input, nonce, base)
}
