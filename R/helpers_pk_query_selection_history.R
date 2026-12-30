# ==============================================================================
# Dosya Yolu: R/helpers_pk_query_selection_history.R
# Açıklama: Faz 5 (§5.2) — dönen geçmiş pencereleri için söyleşi kimliği ve
#           takip sorusunun önceki cevaba bağlanması.
# ==============================================================================

# Metinde tek başına duran dört haneli yıllar (1900-2099).
.pk_select_years <- function(x) {
  sozcuk <- unique(stringi::stri_extract_all_charclass(x, "[\\p{L}\\p{N}_]", merge = TRUE)[[1]])
  sozcuk[!is.na(sozcuk) & sozcuk %in% as.character(1900:2099)]
}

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
  text <- .pk_select_remove_download(text)
  if (nchar(text) > limit) {
    parcalar <- strsplit(text, .PK_SELECT_SOURCE_MARK, fixed = TRUE)[[1]]
    satirlar <- strsplit(parcalar[1], "\n", fixed = TRUE)[[1]]
    tablo <- grepl("|", satirlar, fixed = TRUE)
    kaynak <- ""
    if (length(parcalar) > 1L) {
      satir <- strsplit(tail(parcalar, 1L), "\n", fixed = TRUE)[[1]]
      kaynak <- paste(unique(c(satir[startsWith(satir, "Filtre: ")], satir)), collapse = " ")
      kaynak <- .pk_select_clip(kaynak, floor(limit / 3))
    }
    pay <- max(1L, limit - nchar(kaynak) - 1L)
    if (any(tablo) && !tablo[1]) {
      ilk <- .pk_select_clip(satirlar[1], floor(pay / 2))
      satirlar <- c(ilk, satirlar[tablo], satirlar[!tablo][-1])
    }
    text <- paste(.pk_select_clip(paste(satirlar, collapse = " "), pay), kaynak)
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
    "cevapta yaziyorsa ILGILI KAYDIN ve KISININ adlarini birlikte, kayit once gelecek sekilde yaz. Ad yoksa ya da yeni konu acildiysa [].\n",
    "8. standalone_question: son sorunun, onceki konusma OKUNMADAN anlasilan TAM hali. ",
    "Onceki cevaba dayaniyorsa context_names adlariyla ve suren donem/kapsam kosullariyla yaz; ",
    "varlik ondan fazlaysa adlari yerine onceki olcutu yaz. context_names kayit ve kisi ise istenen ",
    "\"baska\" kayitlar O KISININ kayitlaridir: cevapta \"R1 riskinin sorumlusu B\" yaziyorsa ",
    "\"sorumlusu kim, baska hangi riskleri var?\" -> \"R1 riskinin sorumlusu kim ve B, R1 disinda hangi risklerden sorumlu?\". ",
    "Yeni konuda soruyu aynen kopyala. Kullanicinin istemedigi kosulu ",
    "EKLEME. Isteklerin tamamini, donemi ve dislamalari koru. Tek satir yaz.\n",
    if (length(.pk_scope_leaves(context$source_filter))) paste0(
      "9. dropped_columns: ONCEKI YANITIN KAPSAMI icindeki kosullardan son sorunun DEGISTIRDIGI ya da ",
      "KALDIRDIGI kosullarin 'column' degerleri, aynen. Baska donem ya da butun donemler istenirse ",
      "donemi tasiyan sutunu yaz. Suren kosulu yazma; proje numarasi donem degildir. Hepsi suruyorsa [].\n"
    ),
    "\n"
  )
}

# Önceki yanıtın yürütülen koşulları. Okunamayan kapsamda bırakılabilecek yaprak yoktur.
.pk_scope_leaves <- function(filter) {
  if (length(filter) != 1L || is.na(filter)) return(list())
  yapraklar <- tryCatch(jsonlite::fromJSON(sub("Filtre: ", "", filter, fixed = TRUE), simplifyVector = FALSE),
                        error = function(e) NULL)
  Filter(function(f) is.list(f) && is.character(f$column), if (is.list(yapraklar)) yapraklar)
}

# Artık geçerli olmayan koşul değerini önceki sorudan çıkarır. Değer, yürütülen yapraktan gelir.
.pk_scope_forget_values <- function(text, values) {
  for (v in unique(as.character(unlist(values)))) {
    if (is.na(v) || !nzchar(trimws(v))) next
    yer <- .pk_tam_gecisler(text, enc2utf8(v))
    for (i in rev(seq_len(nrow(yer)))) stringi::stri_sub(text, yer[i, 1L], yer[i, 2L]) <- "…"
  }
  text
}

# Yazım farkı (harf büyüklüğü, Türkçe karakter, boşluk) soruyu takip sorusu yapmaz.
.pk_select_same_text <- function(x, y) {
  sade <- function(s) {
    s <- stringi::stri_trans_general(pk_tr_fold(stringi::stri_trans_nfc(s)), "Latin-ASCII")
    s <- stringi::stri_replace_all_charclass(trimws(s), "\\p{White_Space}", " ", merge = TRUE)
    stringi::stri_trim_right(s, "[^\\p{P}\\p{S}\\p{White_Space}]")
  }
  identical(sade(x), sade(y))
}

.pk_select_remove_download <- function(text) {
  repeat {
    yer <- stringi::stri_locate_first_fixed(text, .PK_SELECT_DOWNLOAD_PATH)[1L, ]
    if (is.na(yer[1L])) return(text)
    on <- substr(text, 1L, yer[1L] - 1L)
    arka <- substring(text, yer[2L] + 1L)
    # Markdown bağlantısı etiketiyle birlikte, yalın adres boşluğa kadar silinir.
    ac <- stringi::stri_locate_last_fixed(on, "](")[1L, 1L]
    kapa <- stringi::stri_locate_first_fixed(arka, ")")[1L, 1L]
    bas <- if (is.na(ac)) NA else stringi::stri_locate_last_fixed(substr(on, 1L, ac - 1L), "[")[1L, 1L]
    if (!is.na(bas) && !is.na(kapa) &&
        !stringi::stri_detect_charclass(paste0(substring(on, ac + 2L), substr(arka, 1L, kapa - 1L)), "[)\\n]")) {
      text <- paste0(substr(on, 1L, bas - 1L), substring(arka, kapa + 1L))
    } else {
      sol <- stringi::stri_locate_last_charclass(on, "\\p{White_Space}")[1L, 1L]
      sag <- stringi::stri_locate_first_charclass(arka, "\\p{White_Space}")[1L, 1L]
      text <- paste0(if (is.na(sol)) "" else substr(on, 1L, sol), if (is.na(sag)) "" else substring(arka, sag))
    }
  }
}

# Markdown kaçışını çözer: noktalama önündeki ters bölü düşer. Ardışık ters
# bölüler ikişer ikişer eşlenir.
.pk_kacis_coz <- function(metin) {
  k <- utf8ToInt(metin)
  bolu <- k == 92L
  noktalama <- c(33:47, 58:64, 91:96, 123:126)
  kacis <- bolu & sequence(rle(bolu)$lengths) %% 2L == 1L & c(k[-1L], 0L) %in% noktalama
  intToUtf8(k[!kacis])
}

#' Doğrulanmış kapsam, bağımsız soru için NULL, belirsiz gönderme için NA
#'
#' Alan yalnızca takip bağlamı varken geçerlidir. Boş, aşırı uzun ya da istemdeki
#' örneğin aynısı olan değer yok sayılır; kullanıcının mesajı aynen kullanılır.
pk_select_full_question <- function(value, context, user_prompt, references = NULL, dropped = NULL) {
  if (!length(context$turns)) return(NULL)
  if (!length(references) && is.character(value) && identical(value, user_prompt)) return(NULL)
  ret <- NA_character_
  if (!is.character(value) || length(value) != 1L ||
      is.na(value) || stringi::stri_detect_charclass(value, "\\p{Cc}") ||
      any(stringi::stri_detect_fixed(value, c("http://", "https://", "```"), case_insensitive = TRUE))) return(ret)
  soru <- pk_select_scalar_string(value)
  if (is.na(soru)) return(ret)
  soru <- trimws(soru)
  if (!nzchar(soru) || nchar(soru) > .PK_SELECT_FULL_QUESTION_CHARS) return(ret)
  if (soru == .PK_SELECT_FULL_QUESTION_SAMPLE) return(ret)
  bagimsiz <- .pk_select_same_text(soru, user_prompt)
  if (!length(references) && bagimsiz) return(NULL)
  if (length(references) > 10L || !is.null(names(references))) return(NA_character_)
  son <- tail(context$turns, 2L)
  cevap <- son[[length(son)]]
  if (!identical(cevap$role, "assistant")) return(ret)
  onceki <- if (length(son) == 2L && identical(son[[1]]$role, "user")) son[[1]]$content else ""
  if (!length(references) && !nzchar(onceki)) return(NA_character_)
  if (isTRUE(context$truncated_user)) return(NA_character_)
  govde <- context$answer_body %||% cevap$content
  metin <- .pk_kacis_coz(govde)
  metin <- stringi::stri_replace_all_fixed(metin,
    c("&#123;", "&#125;", "&#91;", "&#93;", "&#35;", "&#160;", "&lt;", "&gt;", "&amp;"),
    c("{", "}", "[", "]", "#", " ", "<", ">", "&"), vectorize_all = FALSE)
  metin <- stringi::stri_trans_nfc(metin)
  soru <- stringi::stri_trans_nfc(soru)
  dogrula <- function(ad) {
    if (!is.character(ad) || length(ad) != 1L || is.na(ad) || !nzchar(trimws(ad)) ||
        stringi::stri_detect_charclass(ad, "\\p{Cc}") || any(stringi::stri_detect_fixed(ad, c("...", "…", "{{")))) return(FALSE)
    ad <- stringi::stri_trans_nfc(ad)
    if (!is.null(context$records) && !.pk_etiket_gosterimi(ad) %in% stringi::stri_trans_nfc(context$records)) return(FALSE)
    if (stringi::stri_detect_charclass(ad, "[<>{}]") && !isTRUE(grepl(.pk_etiket_gosterimi(ad), govde, fixed = TRUE))) return(FALSE)
    nrow(.pk_tam_gecisler(metin, ad, "…")) > 0L && (bagimsiz || nrow(.pk_tam_gecisler(soru, ad, "…")) > 0L)
  }
  if (!all(vapply(references, dogrula, logical(1)))) return(NA_character_)
  kalan <- soru
  for (ad in references) kalan <- gsub(stringi::stri_trans_nfc(ad), "", kalan, fixed = TRUE)
  etiket <- strsplit(kalan, "<", fixed = TRUE)[[1]][-1]
  if (stringi::stri_detect_charclass(kalan, "[{}]") ||
      any(stringi::stri_detect_charclass(substr(etiket, 1L, 1L), "[\\p{L}/!]") & grepl(">", etiket, fixed = TRUE))) return(NA_character_)
  # Model metninden koşul kopyalama. Kapsamı kullanıcının kendi sözleriyle taşı.
  etkin <- user_prompt
  if (length(references)) {
    adlar <- unique(unlist(references, use.names = FALSE))
    if (any(stringi::stri_detect_charclass(adlar, "[,\"\\\\]"))) adlar <- encodeString(adlar, quote = '"')
    etkin <- paste(etkin, "İlgili kayıtlar:", paste(adlar, collapse = ", "))
  }
  if (length(references) == 2L && length(names(context$records))) {
    satir <- function(ad) names(context$records)[which(stringi::stri_trans_nfc(context$records) ==
      .pk_etiket_gosterimi(stringi::stri_trans_nfc(ad)))]
    ortak <- setdiff(intersect(satir(references[[1]]), satir(references[[2]])), "")
    # Yalnız doğrulanan ilişki yazılır. Modelin cümlesindeki başka koşullar taşınmaz.
    if (length(ortak)) etkin <- paste(etkin, "(aynı kayıtta)")
  }
  filtre <- context$source_filter
  if (anyNA(filtre)) return(NA_character_)
  yapraklar <- .pk_scope_leaves(filtre)
  birakilan <- character()
  if (length(yapraklar)) {
    # Hangi koşulun sürdüğünü model bildirir. Ad, yürütülen koşullarda birebir aranır.
    sutunlar <- vapply(yapraklar, function(f) f$column, character(1))
    if (is.null(dropped) || !all(vapply(dropped, function(x)
      is.character(x) && length(x) == 1L && x %in% sutunlar, logical(1)))) return(NA_character_)
    birakilan <- unique(unlist(dropped, use.names = FALSE))
    if (length(birakilan)) {
      kalkan <- sutunlar %in% birakilan
      onceki <- .pk_scope_forget_values(onceki, lapply(yapraklar[kalkan], function(f) f$values))
      filtre <- if (!all(kalkan)) paste("Filtre:", jsonlite::toJSON(yapraklar[!kalkan], auto_unbox = TRUE, null = "null"))
    }
  }
  # Yeni istekte dönem yokken modelin eklediği yıl doğrulanamaz.
  eski <- .pk_select_years(paste(c(onceki, context$topic, filtre), collapse = " "))
  if (!length(.pk_select_years(user_prompt)) && !length(birakilan) && length(eski) &&
      length(setdiff(.pk_select_years(kalan), eski))) return(NA_character_)
  konu <- c(context$topic, onceki[nzchar(onceki)])
  if (length(konu)) etkin <- paste(etkin, if (isTRUE(context$scope_known))
    "Önceki soru (yalnızca konu ve ölçü; koşul olarak yalnız Filtre geçerlidir):" else
    "Önceki soru (yalnızca devam eden kapsam):", paste(konu, collapse = " "))
  if (length(birakilan)) etkin <- paste(etkin, "Önceki koşulu kalkan sütunlar:", paste(birakilan, collapse = ", "))
  if (length(filtre)) etkin <- paste(etkin, filtre)
  else if (length(konu) && isTRUE(context$scope_known)) etkin <- paste(etkin, "Filtre: yok")
  if (!nzchar(onceki) && length(setdiff(.pk_select_years(soru), .pk_select_years(etkin))) &&
      length(intersect(.pk_select_years(metin), .pk_select_years(soru)))) return(NA_character_)
  if (nchar(etkin) > .PK_SELECT_FULL_QUESTION_CHARS) return(NA_character_)
  # Zincirin ilk konusu ve son sorusu yeterlidir. Aradaki kısa sorular birikmez.
  if (length(konu)) attr(etkin, "konu") <- unique(konu[c(1L, length(konu))])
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
  son <- tail(context$turns, 2L)
  onceki <- if (length(son) == 2L && identical(son[[1]]$role, "user")) son[[1]]$content else ""
  yeni <- .pk_select_years(user_prompt)
  eski <- setdiff(.pk_select_years(onceki), yeni)
  if (length(yeni) && length(eski)) {
    if (length(yeni) != 1L || length(eski) != 1L) return(user_prompt)
    # Dönem değişse de sorunun konusu dışlama denetiminde kalır.
    onceki <- .pk_scope_forget_values(onceki, eski)
  }
  parcalar <- c(user_prompt, context$topic, onceki)
  paste(parcalar[!is.na(parcalar)], collapse = " ")
}

# Görsel kısaltma veya kaçış uygulamadan yalnızca yürütülen yaprakları taşı.
.pk_scope_filter <- function(filters) {
  if (!length(filters)) return(character())
  if (isTRUE(attr(filters, "nested"))) return(NA_character_)
  kosullar <- lapply(filters, function(f) {
    v <- f[["values"]] %||% f[["value"]]
    if (is.null(f[["values"]])) v <- v[1L]
    list(column = f$column, operation = f$operation, logic = f$logic %||% "and",
         values = as.list(as.character(v)))
  })
  metin <- paste("Filtre:", jsonlite::toJSON(kosullar, auto_unbox = TRUE, null = "null"))
  if (nchar(metin) > 600L) NA_character_ else metin
}

.pk_select_answer_scope <- function(text, scope) {
  parcalar <- strsplit(text, .PK_SELECT_SOURCE_MARK, fixed = TRUE)[[1]]
  kayit <- list(body = .pk_select_remove_download(parcalar[1]), filter = character())
  if (length(parcalar) > 1L && grepl("\nFiltre: ", tail(parcalar, 1L), fixed = TRUE))
    kayit$filter <- NA_character_
  if (length(scope$answer) && identical(scope$answer, digest::digest(enc2utf8(trimws(text)), serialize = FALSE))) {
    if (length(scope$filter)) kayit$filter <- scope$filter
    kayit$question <- .pk_scope_forget_values(scope$question, scope$dropped)
    kayit$topic <- scope$topic
    kayit$known <- TRUE
    kayit$records <- scope$records
  }
  kayit
}

#' Geçmişin sonundaki MEVCUT isteği ayıkla
.pk_select_drop_current_turn <- function(chat_history, user_prompt) {
  if (is.null(user_prompt) || !length(user_prompt)) return(chat_history)
  istek <- trimws(as.character(user_prompt)[1])
  if (is.na(istek) || !nzchar(istek)) return(chat_history)

  n <- length(chat_history)
  if (!n) return(chat_history)

  son <- chat_history[[n]]
  if (!is.list(son)) return(chat_history)

  icerik <- trimws(as.character(son$content %||% "")[1])
  if (identical(.pk_select_turn_role(son), "user") && !is.na(icerik) && identical(icerik, istek)) return(chat_history[seq_len(n - 1L)])
  chat_history
}
