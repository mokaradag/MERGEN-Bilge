# ==============================================================================
# Dosya Yolu: R/helpers_pk_query_selection_history.R
# Açıklama: Faz 5 (§5.2) — dönen geçmiş pencereleri için söyleşi kimliği ve
#           takip sorusunun önceki cevaba bağlanması.
# ==============================================================================

# Takip soruları ("bunların bütçesi", "ilk ikisi") son cevabın İÇERİĞİNE dayanır:
# varlık adları, tablo ve kaynak bölümü. Diğer turların kısa bütçesi yetmez.
.PK_SELECT_LAST_ANSWER_CHARS <- 3000L
# Modelin yazdığı tam soru bir cümledir; bundan uzunu soru değildir.
.PK_SELECT_FULL_QUESTION_CHARS <- 1000L
.PK_SELECT_FULL_QUESTION_SAMPLE <- "Sorunun tek basina anlasilan tam hali"
.PK_SELECT_CONTEXT_NAME_SAMPLE <- "Onceki cevapta yazan ad"
.PK_SELECT_SOURCE_MARK <- "\n\n---\n**Analiz Kaynağı"
# Shiny'nin kayıtlı dosya adresindeki sabit yol parçası.
.PK_SELECT_DOWNLOAD_PATH <- "/dataobj/"

#' İletinin kanonik rolü
#'
#' Senkron geçmiş `type = "ai"`, asenkron anlık görüntü `role = "assistant"`
#' taşır; ikisi aynı role iner. İlk BOŞ OLMAYAN tekil değer geçerlidir
#' (`role` -> `type` -> `"user"`): `%||%` yalnızca `NULL` atlar. Rol bir makine
#' belirtecidir; `tolower()` Türkçe yerelde "AI" için noktasız `aı` ürettiğinden
#' ASCII katlama kullanılır.
.pk_select_turn_role <- function(m) {
  rol <- "user"
  for (ham in list(m$role, m$type)) {
    v <- suppressWarnings(trimws(as.character(ham)[1]))
    if (length(v) == 1L && !is.na(v) && nzchar(v)) {
      rol <- v
      break
    }
  }
  rol <- if (exists("pk_ascii_lower", mode = "function", inherits = TRUE)) {
    pk_ascii_lower(rol)
  } else {
    chartr("ABCDEFGHIJKLMNOPQRSTUVWXYZ", "abcdefghijklmnopqrstuvwxyz", rol)
  }
  switch(rol,
    "ai" = "assistant", "assistant" = "assistant", "bot" = "assistant",
    "human" = "user", "user" = "user",
    rol
  )
}

#' Son cevabı bütçeye sığdır; kaynak bölümü (analiz adı, filtre) korunur
#'
#' Dosya indirme satırı oturuma özel bir adres taşır; seçim modeline gönderilmez.
.pk_select_last_answer_text <- function(text, limit = .PK_SELECT_LAST_ANSWER_CHARS) {
  limit <- min(limit %||% .PK_SELECT_LAST_ANSWER_CHARS, .PK_SELECT_LAST_ANSWER_CHARS)
  satirlar <- strsplit(text, "\n", fixed = TRUE)[[1]]
  text <- paste(satirlar[!grepl(.PK_SELECT_DOWNLOAD_PATH, satirlar, fixed = TRUE)], collapse = "\n")
  if (nchar(text) > limit) {
    parcalar <- strsplit(text, .PK_SELECT_SOURCE_MARK, fixed = TRUE)[[1]]
    govde <- if (length(parcalar) > 1L) paste(parcalar[-length(parcalar)], collapse = .PK_SELECT_SOURCE_MARK) else text
    satirlar <- strsplit(govde, "\n", fixed = TRUE)[[1]]
    tablo <- grepl("|", satirlar, fixed = TRUE)
    if (any(tablo)) govde <- paste(c(satirlar[tablo], satirlar[!tablo]), collapse = " ")
    kaynak <- if (length(parcalar) > 1L) .pk_select_clip(tail(parcalar, 1L), floor(limit / 3)) else ""
    text <- paste(.pk_select_clip(govde, max(1L, limit - nchar(kaynak) - 1L)), kaynak)
  }
  .pk_select_clip(text, limit)
}

#' Takip bağlamı varken Geçiş B'den istenen iki ek alan (kural + örnek satırı)
#'
#' Yalnızca gönderilen yanıtta doğrulanan adlar kullanılabilir.
.pk_select_full_question_rule <- function(context) {
  if (!length(context$turns)) return("")
  paste0(
    "7. context_names: son sorudaki \"bunlar\", \"onun\", \"ilki\", \"sorumlusu\" gibi sozlerle ",
    "KASTEDILEN varliklarin onceki cevapta YAZAN adlari. Soru birini \"kim\" diye sorup adi onceki ",
    "cevapta yaziyorsa YALNIZCA O KISININ ADINI yaz. Ad yoksa ya da yeni konu acildiysa [].\n",
    "8. standalone_question: son sorunun, onceki konusma OKUNMADAN anlasilan TAM hali. ",
    "Onceki cevaba dayaniyorsa context_names adlariyla ve suren donem/kapsam kosullariyla yaz; ",
    "varlik ondan fazlaysa adlari yerine onceki olcutu yaz. context_names bir KISI ise istenen ",
    "\"baska\" kayitlar O KISININ kayitlaridir: cevapta \"R1 riskinin sorumlusu B\" yaziyorsa ",
    "\"sorumlusu kim, baska hangi riskleri var?\" -> \"R1 riskinin sorumlusu kim ve B, R1 disinda hangi risklerden sorumlu?\". ",
    "Yeni konuda soruyu aynen kopyala. Kullanicinin istemedigi kosulu ",
    "EKLEME. Isteklerin tamamini, donemi ve dislamalari koru. Tek satir yaz.\n\n"
  )
}

.pk_select_source_filter <- function(icerik, metin) {
  kaynak <- strsplit(icerik, .PK_SELECT_SOURCE_MARK, fixed = TRUE)[[1]]
  if (length(kaynak) < 2L) return(character())
  satir <- strsplit(tail(kaynak, 1L), "\n", fixed = TRUE)[[1]]
  filtre <- satir[startsWith(satir, "Filtre: ")]
  if (!length(filtre)) return(character())
  if (length(filtre) != 1L || !grepl(.pk_select_inline(filtre), metin, fixed = TRUE) ||
      grepl(.PK_SELECT_DOWNLOAD_PATH, filtre, fixed = TRUE)) return(NA_character_)
  filtre
}

#' Doğrulanmış kapsam, bağımsız soru için NULL, belirsiz gönderme için NA
#'
#' Alan yalnızca takip bağlamı varken geçerlidir. Boş, aşırı uzun ya da istemdeki
#' örneğin aynısı olan değer yok sayılır; kullanıcının mesajı aynen kullanılır.
pk_select_full_question <- function(value, context, user_prompt, references = NULL) {
  if (!length(context$turns)) return(NULL)
  ret <- if (length(references)) NA_character_ else NULL
  if (!is.character(value) || length(value) != 1L ||
      is.na(value) || grepl("[[:cntrl:]]|https?://|[{}]|<[/!]?[[:alpha:]][^>]*>|```", value, ignore.case = TRUE)) return(ret)
  soru <- pk_select_scalar_string(value)
  if (is.na(soru)) return(ret)
  soru <- trimws(soru)
  if (!nzchar(soru) || nchar(soru) > .PK_SELECT_FULL_QUESTION_CHARS) return(ret)
  if (soru == .PK_SELECT_FULL_QUESTION_SAMPLE) return(ret)
  if (!length(references) && identical(soru, trimws(user_prompt))) return(NULL)
  if (length(references) > 10L || !is.null(names(references))) return(NA_character_)
  son <- tail(context$turns, 2L)
  cevap <- son[[length(son)]]
  if (!identical(cevap$role, "assistant")) return(ret)
  onceki <- if (length(son) == 2L && identical(son[[1]]$role, "user")) son[[1]]$content else ""
  if (!length(references) && !nzchar(onceki)) return(NA_character_)
  if (isTRUE(context$truncated_user)) return(NA_character_)
  metin <- gsub("\\\\([[:punct:]])", "\\1", cevap$content, perl = TRUE)
  metin <- stringi::stri_replace_all_fixed(metin,
    c("&#123;", "&#125;", "&#91;", "&#93;", "&#35;", "&#160;", "&lt;", "&gt;", "&amp;"),
    c("{", "}", "[", "]", "#", " ", "<", ">", "&"), vectorize_all = FALSE)
  dogrula <- function(ad) {
    if (!is.character(ad) || length(ad) != 1L || is.na(ad) || !nzchar(trimws(ad)) ||
        grepl("[[:cntrl:]]|[{}]|\\\\E", ad)) return(FALSE)
    desen <- paste0("(?<![\\p{L}\\p{N}_])\\Q", ad, "\\E(?![\\p{L}\\p{N}_])")
    grepl(desen, metin, perl = TRUE) || grepl(desen, cevap$content, perl = TRUE)
  }
  if (!all(vapply(references, dogrula, logical(1)))) return(NA_character_)
  # Model metninden koşul kopyalama. Kapsamı kullanıcının kendi sözleriyle taşı.
  etkin <- user_prompt
  if (length(references)) {
    adlar <- unique(unlist(references, use.names = FALSE))
    if (any(grepl('[,"\\\\]', adlar))) adlar <- encodeString(adlar, quote = '"')
    etkin <- paste(etkin, "İlgili kayıtlar:", paste(adlar, collapse = ", "))
  }
  if (nzchar(onceki)) etkin <- paste(etkin, "Önceki soru (yalnızca devam eden kapsam):", onceki)
  # Kaynak satırı dışında serbest cevap metnini yeni talimat olarak aktarma.
  filtre <- context$source_filter
  if (length(filtre)) {
    if (anyNA(filtre) || any(endsWith(filtre, "…"))) return(NA_character_)
    etkin <- paste(etkin, filtre)
  }
  # Tek başına geçen yıl yalnızca cevap ve yeniden yazımda ortaksa taşınır.
  yillar <- function(x) unique(regmatches(x, gregexpr(
    "(?<![\\p{L}\\p{N}_])(?:19|20)[0-9]{2}(?![\\p{L}\\p{N}_])", x, perl = TRUE))[[1]])
  if (length(references) && !length(yillar(etkin)) && length(yillar(metin)) &&
      !length(intersect(yillar(soru), yillar(metin)))) return(NA_character_)
  eksik <- setdiff(intersect(yillar(soru), yillar(metin)), yillar(etkin))
  if (length(eksik)) {
    if (length(yillar(metin)) != 1L || length(yillar(etkin))) return(NA_character_)
    etkin <- paste(etkin, "Dönem:", eksik)
  }
  if (nchar(etkin) > .PK_SELECT_FULL_QUESTION_CHARS) return(NA_character_)
  etkin
}

.pk_select_history_signatures <- function(chat_history) {
  if (!is.list(chat_history) || !length(chat_history)) return(character(0))

  imzalar <- vapply(chat_history, function(m) {
    if (!is.list(m)) return("")
    rol <- .pk_select_turn_role(m)
    icerik <- trimws(as.character(m$content %||% "")[1])
    if (is.na(icerik) || !nzchar(icerik)) return("")

    # Normal sohbet çalışma zamanında her ileti kalıcı/oturum-yerel benzersiz bir
    # kimlik taşır. Akış sırasında `id` geçici kalabilir; DB'ye yazıldıktan sonra
    # `db_id` kalıcı kimliği taşır ve kaydedilmiş söyleşi yeniden yüklendiğinde
    # `id` bu DB kimliğinden kurulur. Bu yüzden varsa `db_id` tercih edilmelidir;
    # aksi halde yeniden yükleme aynı ileti için farklı imza üretebilir.
    db_kimligi <- trimws(as.character(m$db_id %||% "")[1])
    if (is.na(db_kimligi)) db_kimligi <- ""
    gecici_kimlik <- trimws(as.character(m$id %||% "")[1])
    if (is.na(gecici_kimlik)) gecici_kimlik <- ""
    kimlik <- if (nzchar(db_kimligi)) db_kimligi else gecici_kimlik
    kimlik_parcasi <- if (nzchar(kimlik)) {
      paste0("id=", substr(kimlik, 1L, 120L), "|")
    } else {
      ""
    }

    paste0(rol, "|", kimlik_parcasi, substr(icerik, 1L, 300L))
  }, character(1), USE.NAMES = FALSE)

  imzalar[!is.na(imzalar) & nzchar(imzalar)]
}

# Önceki pencerenin SONU ile yeni pencerenin BAŞI arasındaki en uzun sıralı
# örtüşmeyi bulur. Genel durumda tek bir ortak metin söyleşi kimliği sayılmaz.
# Ancak dönen kısa pencereler yalnızca bir ortak ileti bırakabilir; bu durumda
# tek örtüşme ancak imza kararlı bir `id=` kimliği taşıyorsa kabul edilir.
.pk_select_history_overlap <- function(previous, current) {
  onceki <- as.character(previous %||% character(0))
  simdiki <- as.character(current %||% character(0))
  ust <- min(length(onceki), length(simdiki))
  if (ust < 1L) return(0L)

  for (k in seq.int(ust, 1L, by = -1L)) {
    if (!identical(utils::tail(onceki, k), utils::head(simdiki, k))) next
    if (k >= 2L) return(k)

    tek <- utils::tail(onceki, 1L)
    if (length(tek) == 1L &&
        grepl("^[^|]+\\|id=[^|]+\\|", tek, perl = TRUE)) {
      return(1L)
    }
  }
  0L
}

# İlk seçim çağrısı, sunucu ilk kullanıcı iletisini ekledikten hemen sonra
# çalışır; dolayısıyla saklanan ilk pencere yalnızca bir `user|...` imzası
# taşıyabilir. Bir sonraki çağrıda iki-iletilik örtüşme henüz mümkün değildir.
# Kimliksiz tek-ileti başlangıç eşleşmesi yalnızca hâlâ "ilk takip için uygun"
# işaretli kayıtlarla kabul edilir. Normal çalışma zamanında ileti kimliği varsa
# bu eşleşme zaten `.pk_select_history_overlap()` tarafından güvenle yakalanır.
.pk_select_first_follow_up_match <- function(previous, current) {
  onceki <- as.character(previous %||% character(0))
  simdiki <- as.character(current %||% character(0))

  length(onceki) == 1L &&
    length(simdiki) >= 2L &&
    startsWith(onceki[1], "user|") &&
    identical(onceki[1], simdiki[1])
}

.pk_select_new_chat_key <- function(signatures, state) {
  taban <- substr(paste0("__chat__:", signatures[1]), 1L, 220L)
  if (!(taban %in% names(state))) return(taban)

  i <- 2L
  repeat {
    aday <- substr(paste0(taban, ":", i), 1L, 240L)
    if (!(aday %in% names(state))) return(aday)
    i <- i + 1L
  }
}

#' Söyleşi anahtarı — durum bu anahtarla İZOLE edilir
#'
#' Dönen son-N geçmiş pencereleri aynı söyleşi sayılır. Genel durumda bunun
#' için en az iki iletilik SIRALI suffix/prefix örtüşmesi gerekir; dönen pencere
#' yalnızca bir ortak ileti bıraktığında ise o imzanın kararlı `id=` kimliği
#' taşıması yeterlidir. İlk takipte kimliksiz tek ileti ayrıca kabul edilir;
#' birden çok aynı-açılış kaydı varsa seçim yapılmaz ve yeni durum açılır.
pk_select_chat_key <- function(chat_history, session = NULL) {
  imzalar <- .pk_select_history_signatures(chat_history)
  if (!length(imzalar)) return("__yeni__")

  if (is.null(session)) return(substr(imzalar[1], 1L, 220L))

  durum <- .pk_select_state_read(session)
  eslesme <- character(0)
  eslesme_sayisi <- integer(0)
  ilk_takip <- character(0)

  for (anahtar in names(durum)) {
    kayit <- durum[[anahtar]]
    onceki <- if (is.list(kayit)) kayit$history_signatures else NULL
    ortak <- .pk_select_history_overlap(onceki, imzalar)
    if (ortak >= 1L) {
      eslesme <- c(eslesme, anahtar)
      eslesme_sayisi <- c(eslesme_sayisi, ortak)
    } else if (is.list(kayit) &&
               !identical(kayit$first_follow_up_eligible, FALSE) &&
               .pk_select_first_follow_up_match(onceki, imzalar)) {
      ilk_takip <- c(ilk_takip, anahtar)
    }
  }

  yeni_anahtar <- FALSE
  if (length(eslesme)) {
    en_iyi <- max(eslesme_sayisi)
    anahtar <- sort(eslesme[eslesme_sayisi == en_iyi], method = "radix")[1]
  } else if (length(ilk_takip) == 1L) {
    anahtar <- ilk_takip[1]
  } else {
    anahtar <- .pk_select_new_chat_key(imzalar, durum)
    yeni_anahtar <- TRUE
  }

  kayit <- if (is.list(durum[[anahtar]])) durum[[anahtar]] else list()
  kayit$history_signatures <- utils::tail(imzalar, .PK_SELECT_STATE_MAX_SIGNATURES)
  if (isTRUE(yeni_anahtar) && length(imzalar) == 1L) {
    kayit$first_follow_up_eligible <- TRUE
  } else if (length(imzalar) >= 2L) {
    kayit$first_follow_up_eligible <- FALSE
  }
  durum[[anahtar]] <- kayit
  # `touched` VERİLİR: `.pk_select_state_write()` bir anahtarı listenin SONUNA yalnızca `touched` ile taşır ve AYNI çağrıda `utils::tail(state, .PK_SELECT_STATE_MAX_CHATS)` ile budar. Kullanıcının İÇİNDE OLDUĞU söyleşinin kaydı `touched` olmadan yazıldığında tazelik yenilenmiyor; sonraki bir büyüme olayı tam da az önce kullanılan söyleşiyi tahliye edip imzalarını, hatırlanan sorgu kimliğini ve bekleyen teklifini DÜŞÜRÜYORDU.
  .pk_select_state_write(session, durum, touched = anahtar)
  anahtar
}

#' Sözlüksel uyum metni — takip bağlamını İÇERİR
#'
#' Seçim bağlam farkındadır ama uyum sinyali yalın soruyu puanlıyordu.
#' "peki 2024 için?" gibi bir devam sorusunda doğru sorgu bu jenerik ifadede
#' ilk-N dışına düşüyor, cezayı yiyor ve geçerli bir devam `low_confidence`e
#' dönüyordu.
.pk_select_agreement_text <- function(user_prompt, context) {
  parcalar <- as.character(user_prompt)[1]
  for (tur in context$turns %||% list()) {
    if (identical(tur$role, "user")) parcalar <- c(parcalar, tur$content)
  }
  paste(parcalar[!is.na(parcalar)], collapse = " ")
}
