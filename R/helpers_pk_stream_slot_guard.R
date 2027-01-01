# ==============================================================================
# Dosya Yolu: R/helpers_pk_stream_slot_guard.R
# Açıklama: Canlı akışta ÇÖZÜLMEMİŞ olgu yuvası (`{{fact:...}}`) koruyucuları
#           (master plan §5.11).
#
#           Erteleme kararı yalnızca bekleyen köken kaydına dayanıyordu; v2
#           kaydı saklanamadığında (bayat istek, depo yok) ham yuva delta'ları
#           istemciye, düşünce paneline ve kalıcı düşünce arşivine gidiyordu.
#           Bu dosya yuva söz diziminin KENDİSİNE bakar: görünür metin ilk yuva
#           açıcısından itibaren tamponlanır, düşünce metni nötrlenerek
#           gönderilir. Olgu kaydı elde olan yanıtta tampon beklenmez: yuvalar
#           akarken R'nin değerleriyle doldurulur (`mergen_pk_stream_preview_step`).
#           Tüketici: R/server_handler_true_streaming.R.
#
#           NEDEN AYRI DOSYA: `R/helpers_pk_provenance_peek.R` bakım ratchet'i
#           (fonksiyon yoğunluğu / büyük dosya) sınırındadır.
#           Dosya saftır: Shiny/DB/ağ bağımlılığı yoktur; nötrleyici
#           (`pk_fact_reference_neutralize`) çağrı anında çözülür.
# ==============================================================================

# Sonlandırma metni nötrler ama gönderilmiş delta geri alınamaz. Açıcı iki
# parçaya bölünebildiği için sondaki olası yarım açıcı (`{`, `{{fa`) bir sonraki
# parçaya kadar tutulur.
.PK_STREAM_SLOT_OPENER <- "\\{\\{[[:space:]]*fact[[:space:]]*:"
.PK_STREAM_PARTIAL_OPENER <- "\\{(\\{[[:space:]]*(f(a(c(t[[:space:]]*)?)?)?)?)?$"

#' Görünür yanıt metninin akış planı
#'
#' @return `list(defer = TRUE)` metinde yuva açıcısı varsa (kalan metin
#'   sonlandırmaya kadar tamponlanır); aksi hâlde `list(defer = FALSE,
#'   send_until = n)` — gönderilebilecek son karakter konumu.
mergen_pk_stream_visible_plan <- function(text) {
  metin <- suppressWarnings(as.character(text %||% "")[1])
  if (length(metin) != 1L || is.na(metin)) metin <- ""
  if (grepl(.PK_STREAM_SLOT_OPENER, metin, ignore.case = TRUE, perl = TRUE)) {
    return(list(defer = TRUE, send_until = 0L))
  }
  yarim <- regexpr(.PK_STREAM_PARTIAL_OPENER, metin, ignore.case = TRUE, perl = TRUE)
  list(defer = FALSE,
       send_until = if (yarim > 0L) as.integer(yarim) - 1L else nchar(metin))
}

#' Düşünce akışının yayımlanabilir yeni parçası (nötrlenmiş)
#'
#' Düşünce metni ertelenmez (canlı panel korunur); bunun yerine KAPANMAMIŞ `{{`
#' açıcısından itibaren tutulur, yalnızca tamamlanmış kısım nötrlenerek gönderilir.
#' `final = TRUE` kalan her şeyi yayımlar. 200 karakteri aşan kapanmamış açıcı
#' tutulmaz (nötrleyici onu bozuk yuva olarak ele alır).
#'
#' @return `list(delta = <nötr metin>, sent = <ham metinde gönderilen son konum>)`
mergen_pk_stream_reasoning_release <- function(raw_text, sent_chars = 0L, final = FALSE) {
  ham <- suppressWarnings(as.character(raw_text %||% "")[1])
  if (length(ham) != 1L || is.na(ham)) ham <- ""
  gonderilen <- max(0L, as.integer(sent_chars %||% 0L)[1])
  n <- nchar(ham)
  if (gonderilen >= n) return(list(delta = "", sent = gonderilen))

  son <- n
  if (!isTRUE(final)) {
    kalan <- substr(ham, gonderilen + 1L, n)
    acik <- gregexpr("\\{\\{", kalan, perl = TRUE)[[1]]
    for (konum in rev(as.integer(acik[acik > 0L]))) {
      sonrasi <- substr(kalan, konum, nchar(kalan))
      if (!grepl("}}", sonrasi, fixed = TRUE) && nchar(sonrasi) <= 200L) {
        son <- gonderilen + konum - 1L
      }
    }
    yarim <- regexpr("\\{$", substr(ham, gonderilen + 1L, son), perl = TRUE)
    if (yarim > 0L) son <- gonderilen + as.integer(yarim) - 1L
  }
  if (son <= gonderilen) return(list(delta = "", sent = gonderilen))

  list(delta = mergen_pk_neutral_text(substr(ham, gonderilen + 1L, son)), sent = son)
}

#' Ham yuva sözdizimini nötrler (yalnızca `fact` önekli biçimler; yardımcı
#' yüklenmemişse metin aynen döner). Kalıcı düşünce arşivi de bunu kullanır.
mergen_pk_neutral_text <- function(text) {
  if (!exists("pk_fact_reference_neutralize", mode = "function", inherits = TRUE)) return(text)
  pk_fact_reference_neutralize(text)
}

#' Gerçek akış işleyicisinin görünür metin adımı (`stream_env` durumunu günceller)
#'
#' @return Gönderilecek `list(delta=, text=)`; tampon aktifse ya da yayımlanacak
#'   yeni metin yoksa `NULL`. `delta = NULL` metnin yeniden yazıldığını söyler.
mergen_pk_stream_visible_step <- function(stream_env) {
  metin <- stream_env$accumulated_text %||% ""
  if (isTRUE(stream_env$defer_visible_text)) return(mergen_pk_stream_preview_step(stream_env))
  plan <- mergen_pk_stream_visible_plan(metin)
  if (isTRUE(plan$defer)) stream_env$defer_visible_text <- TRUE
  if (isTRUE(stream_env$defer_visible_text)) return(mergen_pk_stream_preview_step(stream_env))
  bas <- as.integer(stream_env$visible_sent_chars %||% 0L)
  if (plan$send_until <= bas) return(NULL)
  stream_env$visible_sent_chars <- plan$send_until
  list(delta = substr(metin, bas + 1L, plan$send_until),
       text = substr(metin, 1L, plan$send_until))
}

#' Akarken doldurulacak olgular
#'
#' `block` kipinde ve kaydı okunamayan istekte `NULL` döner: metin eskisi gibi
#' doğrulanana kadar tamponda kalır.
mergen_pk_stream_preview_facts <- function(session, request_id, block_mode) {
  if (!identical(block_mode, FALSE)) return(NULL)
  tryCatch({
    kayit <- pk_provenance_peek(session, request_id = request_id)
    if (identical(kayit$mode, "warn")) return(NULL)
    kayit$facts
  }, error = function(e) NULL)
}

.pk_son_konum <- function(aranan, metin) max(gregexpr(aranan, metin, fixed = TRUE)[[1]])

#' Metnin sonunda kapanmamış yuvayı keser
mergen_pk_stream_open_slot_cut <- function(text) {
  acik <- .pk_son_konum("{{", text)
  if (acik > 0L && .pk_son_konum("}}", text) < acik) return(substr(text, 1L, acik - 1L))
  if (endsWith(text, "{")) substr(text, 1L, nchar(text) - 1L) else text
}

# Yarım kalan son sözcük ve kapanmamış yuva bir sonraki parçaya bırakılır.
mergen_pk_stream_preview_cut <- function(text) {
  text <- mergen_pk_stream_open_slot_cut(text)
  kes <- max(.pk_son_konum(" ", text), .pk_son_konum("\n", text), .pk_son_konum("}}", text) + 1L)
  text <- substr(text, 1L, kes)
  # Sondaki yüzde ya da para simgesi izleyen yuvanın birimi olabilir, yuvayla birlikte çözülür.
  dolu <- stringi::stri_trim_right(text)
  if (stringi::stri_detect_charclass(stringi::stri_sub(dolu, -1L), "[%\\p{Sc}]")) stringi::stri_sub(dolu, 1L, -2L) else text
}

#' Yuvalı yanıtın canlı önizlemesi
#'
#' Yuvalar sonlandırmadaki çözümleyiciyle doldurulur. Biten satırlar bir kez
#' çözülür, her adımda yalnızca yazılmakta olan satır yeniden işlenir.
#' Sonlandırma tam metni doğrulayıp önizlemenin yerine koyar.
mergen_pk_stream_preview_step <- function(stream_env) {
  olgular <- stream_env$pk_preview_facts
  if (is.null(olgular)) return(NULL)
  tryCatch({
    onceki <- stream_env$pk_preview_text %||% ""
    if (is.null(stream_env$pk_preview_index)) {
      stream_env$pk_preview_index <- pk_facts_index(olgular)
      stream_env$pk_preview_keys <- pk_fact_trusted_input_keys(olgular)
    }
    biten <- stream_env$pk_preview_done %||% list(chars = 0L, text = "")
    metin <- stream_env$accumulated_text %||% ""
    # Uzun, kesintisiz bir parçada yeniden tarama maliyetini sınırla.
    # Her yoklamada en çok bir sınırlı pencereyi doğrula.
    birimler <- unique(unlist(lapply(olgular, function(o) as.character(o$unit %||% "")[1])))
    birim_payi <- max(0L, nchar(birimler), na.rm = TRUE) + 40L
    yarim_birim <- function(kalan) {
      son <- max(gregexpr("}}", kalan, fixed = TRUE)[[1]])
      ek <- if (son > 0L) substring(kalan, son + 2L) else ""
      nzchar(trimws(ek)) && trimws(ek, "left") != ek && trimws(ek, "right") != ek &&
        any(startsWith(birimler, paste0(trimws(ek), " ")), na.rm = TRUE)
    }
    # Yuva ya da birimi pencere sınırında bölünürse sınırlı ek okunur.
    for (adim in 0:8) {
      kalan <- mergen_pk_stream_preview_cut(substr(metin, biten$chars + 1L, biten$chars + 4096L + adim * 256L))
      if (!yarim_birim(kalan) && !identical(kalan, stream_env$pk_preview_tail)) break
    }
    if (!nzchar(kalan) || identical(kalan, stream_env$pk_preview_tail) || yarim_birim(kalan)) return(NULL)
    stream_env$pk_preview_tail <- kalan
    # Son sayının birimi ve izleyen yuva aynı iddiaya ait olabilir.
    if (stringi::stri_detect_charclass(kalan, "[0-9]") && !endsWith(trimws(kalan), "}}")) {
      tarama <- pk_fact_literal_scan(kalan, stream_env$pk_preview_keys)
      for (j in c(tarama$tokens, tarama$trusted)) {
        if (!stringi::stri_detect_charclass(substring(kalan, .pk_fact_ref_literal_end(j) + 1L), "[^\\p{White_Space}*_~`]")) {
          kalan <- substr(kalan, 1L, j$start - 1L)
          break
        }
      }
    }
    # İmleç ham karakterleri sayar. Hem önizleme hem sabitlenen önek aynı temizliği görür.
    goster <- function(ham) {
      if (!biten$chars && exists("strip_planner_text", mode = "function")) {
        temiz <- strip_planner_text(ham)
        if (!nzchar(temiz)) return("")
        ham <- paste0(temiz, substring(ham, nchar(trimws(ham, which = "right")) + 1L))
      }
      pk_numeric_provenance_validate(ham, olgular, stream_env$pk_preview_index, stream_env$pk_preview_keys)$kept
    }
    if (!nzchar(kalan)) return(NULL)
    yeni <- paste0(biten$text, goster(kalan))
    if (exists("mergen_stream_text_char_limit", mode = "function")) {
      sinir <- mergen_stream_text_char_limit("text")
      if (sinir > 0 && nchar(yeni) > sinir) return(NULL)
    }
    # Tam bir sözcük veya yuva geride kalsın. Birimi sonraki parçadan
    # silinen bir yuvanın ortasında imleç sabitlenemez.
    adaylar <- list(stream_env$pk_preview_line)
    if (nchar(kalan) >= 512L) {
      kes <- stringi::stri_locate_last_charclass(trimws(kalan, "right"), "[\\u0020\\t\\n\\r]")[1L, 1L]
      if (isTRUE(kes > 1L)) {
        on <- substr(kalan, 1L, kes)
        if (identical(mergen_pk_stream_preview_cut(on), on)) {
          adaylar <- list(list(chars = biten$chars + kes, text = paste0(biten$text, goster(on))), adaylar[[1]])
        }
      }
    }
    for (aday in adaylar) if (!is.null(aday) && aday$chars > biten$chars && startsWith(yeni, aday$text)) {
      kalan_son <- substring(kalan, aday$chars - biten$chars + 1L)
      son_yuva <- max(gregexpr("}}", substr(kalan, 1L, aday$chars - biten$chars), fixed = TRUE)[[1]])
      # Son yuvanın birimi sığacak kadar metin geldiyse sonraki parça onu değiştiremez.
      if (son_yuva < 1L || grepl("}}", kalan_son, fixed = TRUE) ||
          nchar(kalan) - son_yuva > birim_payi) {
        ek <- pk_numeric_provenance_validate(kalan_son, olgular, stream_env$pk_preview_index, stream_env$pk_preview_keys)$kept
        if (identical(yeni, paste0(aday$text, ek))) {
          stream_env$pk_preview_done <- aday
          stream_env$pk_preview_tail <- NULL
          break
        }
      }
    }
    if (endsWith(kalan, "\n") || (nchar(kalan) > 512L && endsWith(kalan, " ")))
      stream_env$pk_preview_line <- list(chars = biten$chars + nchar(kalan), text = yeni)
    if (!stringi::stri_detect_charclass(yeni, "[\\p{L}\\p{N}]") || identical(yeni, onceki)) return(NULL)
    stream_env$pk_preview_text <- yeni
    list(text = yeni, delta = if (startsWith(yeni, onceki)) substr(yeni, nchar(onceki) + 1L, nchar(yeni)))
  }, error = function(e) {
    stream_env$pk_preview_facts <- NULL  # hata: önizleme durur, tampon sürer
    NULL
  })
}

#' Gerçek akış işleyicisinin düşünce adımı: nötrlenmiş yeni parça (yoksa "")
mergen_pk_stream_reasoning_step <- function(stream_env, final = FALSE) {
  r <- mergen_pk_stream_reasoning_release(stream_env$accumulated_reasoning,
                                          stream_env$reasoning_sent_chars %||% 0L, final)
  stream_env$reasoning_sent_chars <- r$sent
  r$delta
}
