# ==============================================================================
# Dosya Yolu: R/helpers_markdown_safety.R
# Açıklama: Markdown -> HTML dönüşümünde ham HTML/script geçişini engelleyen
#           küçük güvenlik yardımcıları.
# ==============================================================================

mergen_escape_raw_html_for_markdown <- function(text) {
  if (is.null(text) || length(text) == 0L || is.na(text[1])) {
    return("")
  }

  safe_text <- enc2utf8(as.character(text[1]))
  safe_text <- gsub("<", "&lt;", safe_text, fixed = TRUE)
  safe_text <- gsub(">", "&gt;", safe_text, fixed = TRUE)
  safe_text
}

mergen_sanitize_markdown_links <- function(html) {
  if (is.null(html) || length(html) == 0L || is.na(html[1])) {
    return("")
  }

  safe_html <- enc2utf8(as.character(html[1]))

  # Markdown linkleri üzerinden tehlikeli protokoller (javascript:, vbscript:,
  # data:text/html) üretilirse tıklanamaz hale getir. Bu protokoller tarayıcıda
  # betik yürütebilir; bu nedenle href "#" ile etkisizleştirilir. Güvenli
  # data:image/... (görsel) ve normal http/https/göreli linkler etkilenmez.
  tehlikeli_protokol <- "(?:(?:javascript|vbscript):|data:text/html)"

  safe_html <- gsub(
    sprintf("href\\s*=\\s*\"\\s*%s[^\"]*\"", tehlikeli_protokol),
    "href=\"#\" data-mergen-unsafe-href=\"removed\"",
    safe_html,
    ignore.case = TRUE,
    perl = TRUE
  )

  safe_html <- gsub(
    sprintf("href\\s*=\\s*'\\s*%s[^']*'", tehlikeli_protokol),
    "href=\"#\" data-mergen-unsafe-href=\"removed\"",
    safe_html,
    ignore.case = TRUE,
    perl = TRUE
  )

  safe_html
}

render_safe_markdown_html <- function(content,
                                      hardbreaks = TRUE,
                                      extensions = c("strikethrough", "table")) {
  # Ham HTML oluşamaz: < ve > CommonMark'a özel kullanım alanı işaretleriyle
  # verilir ve çıktının HER yerinde &lt;/&gt; olur. Varlık ön-kaçışından farklı
  # olarak kod bölgelerinde çift kaçış (`x &amp;lt;- 1`) oluşmaz.
  ac <- intToUtf8(0xE000L)
  kapa <- intToUtf8(0xE001L)
  safe_input <- if (is.null(content) || length(content) == 0L || is.na(content[1])) {
    ""
  } else {
    enc2utf8(as.character(content[1]))
  }
  safe_input <- gsub(ac, "", gsub(kapa, "", safe_input, fixed = TRUE), fixed = TRUE)
  safe_input <- gsub(">", kapa, gsub("<", ac, safe_input, fixed = TRUE), fixed = TRUE)

  html <- commonmark::markdown_html(
    safe_input,
    hardbreaks = hardbreaks,
    extensions = extensions
  )
  html <- gsub(kapa, "&gt;", gsub(ac, "&lt;", html, fixed = TRUE), fixed = TRUE)

  mergen_sanitize_markdown_links(html)
}

# ------------------------------------------------------------------------------
# Oluşturulan görsel kartı için kanonik güvenli HTML üretir.
# Aynı kart işaretlemesi (filigran + indir/kopyala/yazdır butonları + isteğe
# bağlı açıklama) görsel oluşturma ve sohbet mesajı biçimlendirme yollarında
# tekrarlanıyordu. Tek kaynak burada toplanır; böylece XSS kaçış sınırı tek bir
# yerde korunur.
#
# Güvenlik sözleşmesi:
#   - message_id ve description HTML kaçışına tabi tutulur (XSS koruması).
#   - img_src çağıran tarafça güvenli kabul edilen URL/data-URI'dir ve src
#     içine olduğu gibi yerleştirilir (mevcut davranışla aynıdır).
# ------------------------------------------------------------------------------
mergen_generated_image_card_html <- function(message_id, img_src, description = NULL) {
  description_html <- if (!is.null(description) && nzchar(description)) {
    sprintf(
      '<div class="image-description"><p>%s</p></div>',
      htmltools::htmlEscape(description)
    )
  } else {
    ""
  }

  sprintf(
    '<div class="generated-image-container" data-message-id="%s">
       <div class="image-wrapper">
         <img src="%s" alt="Oluşturulan görsel" class="generated-image" loading="lazy" />
         <div class="image-watermark">MERGEN Bilge</div>
       </div>
       <div class="image-actions">
         <button class="image-action-btn-modern" onclick="window.downloadGeneratedImage(this)" title="İndir">
           <i class="fas fa-download"></i>
         </button>
         <button class="image-action-btn-modern" onclick="window.copyGeneratedImage(this)" title="Kopyala">
           <i class="fas fa-copy"></i>
         </button>
         <button class="image-action-btn-modern" onclick="window.printGeneratedImage(this)" title="Yazdır">
           <i class="fas fa-print"></i>
         </button>
       </div>
       %s
     </div>',
    htmltools::htmlEscape(as.character(message_id)),
    img_src,
    description_html
  )
}

# ------------------------------------------------------------------------------
# Görseli oturum-kapsamlı (session-scoped) bir URL üzerinden sunar.
#
# Eski yol her görseli satır içi base64 data-URI olarak gömüyordu; bu, uzun
# görsel söyleşilerinde çok megabaytlık metni Shiny websocket'i üzerinden
# göndererek belirgin gecikme yaratıyordu. Bunun yerine dosya, session$registerDataObj
# ile yalnızca o oturuma ait (tahmin edilemez, kullanıcı izolasyonunu koruyan)
# bir URL üzerinden sunulur; tarayıcı görseli doğrudan/tembel ve paralel çeker.
#
# Aynı oturumda aynı dosya için tek bir kayıt yapılır (URL yeniden kullanılır),
# böylece tekrarlı render'larda handler birikmesi önlenir. Kayıtlı filtre dosyayı
# her istekte taze okuduğu için dosya içeriği değişse bile doğru bayt sunulur.
# ------------------------------------------------------------------------------
# Oturumun o anki sahibi (kanonik kullanıcı kimliği). Görsel kaydı bu sahibe
# bağlanır ve her istekte yeniden doğrulanır.
.mergen_image_session_owner <- function(session) {
  # Yalnızca kanonik çözümleyici kullanılır; yokluğu çözülmemiş sahip sayılır.
  # Yerel sayısal dönüşüm `TRUE` ve `c(1L, 2L)` girdilerini "1" sahibine
  # çeviriyor, 1 numaralı kullanıcının görselini 403 yerine sunabiliyordu.
  if (!exists("resolve_effective_user_id", mode = "function", inherits = TRUE)) {
    return(NA_character_)
  }
  uid <- tryCatch(resolve_effective_user_id(session = session), error = function(e) 0L)
  # Kapalı-başarısız: çözülmemiş kimlik (NULL/NA/0/negatif/sayısal olmayan)
  # geçerli görünen "0" ya da "NA" sahibine dönüşmez; NA kalır ve her istek 403 alır.
  if (!is.numeric(uid) || length(uid) != 1L || is.na(uid) || uid <= 0) return(NA_character_)
  format(uid, scientific = FALSE, trim = TRUE)
}

# Kayıtlı URL'nin istek filtresi. Ayrı fabrikada üretilir: filtre yalnızca
# `session`'ı yakalar. Kayıt fonksiyonunun çerçevesinde üretilen kapanış o anki
# URL önbelleğini de tutuyor, N görsel kaydı 1..N uzunluğunda önbellek
# kopyalarını oturum boyunca bellekte bırakıyordu.
.mergen_image_filter_factory <- function(session) {
  force(session)
  function(data, req) {
    # Aynı Shiny oturumunda sahip değiştiyse (SSO kimlik geçişi) ya da oturum
    # kimliğini yitirdiyse önceki sahibin kayıtlı URL'leri artık sunulmaz.
    if (is.na(data$owner) || !identical(.mergen_image_session_owner(session), data$owner)) {
      return(shiny::httpResponse(
        status = 403L,
        content_type = "text/plain; charset=UTF-8",
        content = "Erisim reddedildi"
      ))
    }
    fpath <- data$path
    raw_bytes <- tryCatch({
      size <- suppressWarnings(file.info(fpath)$size)
      if (length(size) == 1L && is.finite(size)) suppressWarnings(readBin(fpath, "raw", size)) else NULL
    }, error = function(e) NULL)
    if (is.null(raw_bytes)) {
      return(shiny::httpResponse(
        status = 404L,
        content_type = "text/plain; charset=UTF-8",
        content = "Gorsel bulunamadi"
      ))
    }
    shiny::httpResponse(
      status = 200L,
      content_type = data$ctype,
      content = raw_bytes
    )
  }
}

.mergen_register_image_data_obj <- function(session, local_path) {
  norm_path <- normalizePath(local_path, winslash = "/", mustWork = FALSE)
  # Önbellek anahtarı sahip + yoldur: sahip değişince eski URL yeniden kullanılmaz.
  sahip <- .mergen_image_session_owner(session)
  cache_key <- paste0(sahip, "|", norm_path)

  cache <- session$userData$mergen_image_url_cache
  if (is.null(cache)) cache <- list()
  if (!is.null(cache[[cache_key]]) && nzchar(cache[[cache_key]])) {
    return(cache[[cache_key]])
  }

  ext <- tolower(tools::file_ext(local_path))
  content_type <- switch(
    ext,
    "jpg" = , "jpeg" = "image/jpeg",
    "png"  = "image/png",
    "gif"  = "image/gif",
    "webp" = "image/webp",
    "bmp"  = "image/bmp",
    "svg"  = "image/svg+xml",
    "image/png"
  )

  # Kayıt adı oturum içinde hem benzersiz hem tahmin edilemezdir. Ardışık adlar
  # aynı oturumun başka görsellerinin tahmin edilmesine yol açabileceğinden
  # kriptografik rastgele belirteç kullanılır.
  rastgele <- if (requireNamespace("openssl", quietly = TRUE)) {
    paste(sprintf("%02x", as.integer(openssl::rand_bytes(16L))), collapse = "")
  } else if (requireNamespace("uuid", quietly = TRUE)) {
    gsub("-", "", uuid::UUIDgenerate(), fixed = TRUE)
  } else {
    sprintf("%08x%08x", sample.int(.Machine$integer.max, 1L), sample.int(.Machine$integer.max, 1L))
  }
  obj_name <- paste0("mergen_img_", rastgele)

  url <- session$registerDataObj(
    name = obj_name,
    data = list(path = norm_path, ctype = content_type, owner = sahip),
    filterFunc = .mergen_image_filter_factory(session)
  )

  cache[[cache_key]] <- url
  session$userData$mergen_image_url_cache <- cache
  url
}

# Görsel için sunulabilir bir kaynak döndürür. Aktif bir Shiny oturumu varsa
# session-scoped URL üretir; oturum yoksa (test/oturumsuz bağlam) veya kayıt
# başarısız olursa eski base64 data-URI davranışına güvenli biçimde düşer.
mergen_serve_image_data_url <- function(local_path,
                                        session = shiny::getDefaultReactiveDomain()) {
  if (is.null(local_path) || length(local_path) != 1L || !nzchar(local_path) ||
      !file.exists(local_path)) {
    return(NULL)
  }

  if (!is.null(session) && !is.null(session$registerDataObj)) {
    served <- tryCatch(
      .mergen_register_image_data_obj(session, local_path),
      error = function(e) NULL
    )
    if (!is.null(served) && nzchar(served)) {
      return(served)
    }
  }

  ext <- tolower(tools::file_ext(local_path))
  content_type <- switch(
    ext,
    "jpg" = , "jpeg" = "image/jpeg",
    "png"  = "image/png",
    "gif"  = "image/gif",
    "webp" = "image/webp",
    "bmp"  = "image/bmp",
    "svg"  = "image/svg+xml",
    "image/png"
  )

  # base64 yedeği (oturumsuz/hata durumu) doğru dosya MIME türünü korur.
  tryCatch(
    paste0("data:", content_type, ";base64,", base64enc::base64encode(local_path)),
    error = function(e) NULL
  )
}