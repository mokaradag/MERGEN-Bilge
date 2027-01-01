# ==============================================================================
# Dosya Yolu: R/helpers_pk_query_selection_seed.R
# Açıklama: Faz 5 (§5.2) — Geçiş A aday bütçesi, önceki sorgu tohumu ve takip
#           sorusunun konuşma bağlamı.
# ==============================================================================

#' Geçiş A adaylarını önceki kararlı sorguyla tohumla
#'
#' `recall_n`, Geçiş A'nın taze recall bütçesidir. Önceki kararlı sorgu bu
#' bütçenin dışında konuşma-bağlamı tohumu olarak korunur: taze recall kümesi
#' eksilmez, ancak eksiltili bir takip de tek konuşma-derived adayını kaybetmez.
#' @param library_ids YÜKLÜ kütüphanenin kimlik kümesi. Verildiğinde tohum bu
#'   kümeye karşı DOĞRULANIR; verilmezse eski davranış korunur.
pk_select_seed_candidates <- function(recalled_ids, prior_query_id, cfg,
                                      library_ids = NULL) {
  aday <- as.character(recalled_ids)
  aday <- unique(aday[!is.na(aday) & nzchar(aday)])

  sinir <- suppressWarnings(as.integer(cfg$recall_n)[1])
  if (!length(sinir) || is.na(sinir) || sinir < 1L) return(character(0))

  aday <- utils::head(aday, sinir)
  if (is.null(prior_query_id) || !length(prior_query_id) || is.na(prior_query_id[1])) {
    return(aday)
  }

  onceki <- trimws(as.character(prior_query_id)[1])
  if (!nzchar(onceki) || onceki %in% aday) return(aday)

  # TOHUM DA KÜTÜPHANEDE OLMAK ZORUNDADIR.
  #
  # `recalled_ids` Geçiş A ayrıştırıcısında kütüphaneye karşı doğrulanır, ama
  # oturum durumundan gelen bu tohum doğrulanmıyordu. Kütüphane yeniden
  # üretildiğinde / bir sorgu emekliye ayrıldığında / kimlik kayıtlı bir
  # söyleşiden geri yüklendiğinde `library_index[[kimlik]]` NULL bir aday kaydı
  # üretiyor, Geçiş B ise kaydı OLMAYAN bir kimlikle çalışıyordu: seçilen
  # kimlik var olmayan bir sorguya işaret edebilirdi.
  if (!is.null(library_ids) && !(onceki %in% trimws(as.character(library_ids)))) {
    return(aday)
  }

  c(onceki, aday)
}

#' Sınırlı takip bağlamı zarfı (§5.2)
#'
#' Son N konuşma turu + hâlâ kütüphanede var olan ÖNCEKİ kararlı sorgu kimliği.
#' Kimlik artık kütüphanede yoksa taşınmaz: silinmiş bir sorguyu tohumlamak,
#' Geçiş B'nin var olmayan bir adayı doğrulamasına yol açardı.
#'
#' GÖNDERİM YOLU GEÇMİŞE MEVCUT SORUYU EKLER (Faz 4 varlık-geçmişi yardımcısı
#' bunu açıkça telafi eder). Kuyruk ham alınırsa, eksiltili bir "peki 2024
#' icin?" sorusu iki turluk zarfın bir yuvasını KENDİSİ tüketir ve sorgu
#' bağlamını taşıyan ÖNCEKİ kullanıcı sorusu düşer. Bu yüzden mevcut istek
#' kuyruktan ÖNCE ayıklanır.
pk_select_follow_up_context <- function(chat_history, prior_query_id, library_ids, cfg,
                                        user_prompt = NULL) {
  onceki <- NA_character_
  if (!is.null(prior_query_id) && length(prior_query_id) && !is.na(prior_query_id[1])) {
    aday <- trimws(as.character(prior_query_id)[1])
    if (nzchar(aday) && aday %in% library_ids) onceki <- aday
  }
  baglam <- list(turns = list(), prior_query_id = onceki, truncated_user = FALSE, source_filter = character())

  # Bozuk pencere ayarı geçmişi devre dışı bırakır.
  tur_sayisi <- suppressWarnings(as.integer(cfg$history_turns %||% 0L)[1])
  if (!is.list(chat_history) || !length(chat_history) || !isTRUE(tur_sayisi > 0L)) return(baglam)

  gecmis <- .pk_select_drop_current_turn(Filter(function(m) is.list(m) && !identical(m$include_in_context, FALSE) &&
    length(m$content) && !is.na(m$content[1]) && nzchar(trimws(as.character(m$content)[1])), chat_history), user_prompt)
  if (!length(gecmis)) return(baglam)
  kapsam <- attr(chat_history, "pk_scope", exact = TRUE)
  roller <- vapply(gecmis, .pk_select_turn_role, character(1))
  metinler <- vapply(gecmis, function(m) as.character(m$content)[1], character(1))
  # Ret ve hata iletisi yanıt değildir. Son teslim edilen yanıtın kapsamı sürer, araya
  # giren soru ve ret ayrıca gösterilir.
  yanitlar <- which(roller == "assistant")
  teslim <- Filter(function(i) !isTRUE(gecmis[[i]]$pk_yanitsiz) || length(.pk_scope_of_answer(metinler[i], kapsam)), yanitlar)
  son_yanit <- tail(c(yanitlar, teslim), 1L)
  tek_satir <- function(metin) stringi::stri_replace_all_charclass(metin, "[\\r\\n\\t]", " ", merge = TRUE)
  kirp <- function(metin) tek_satir(.pk_select_clip(trimws(.pk_select_remove_download(metin)), cfg$history_chars))
  if (length(son_yanit)) {
    kayit <- .pk_select_answer_scope(metinler[son_yanit], kapsam)
    soru <- if (length(kayit$question)) kayit$question else
      if (tur_sayisi > 1L && son_yanit > 1L && roller[son_yanit - 1L] == "user") metinler[son_yanit - 1L] else ""
    if (nzchar(soru) && son_yanit > 1L && roller[son_yanit - 1L] == "user") metinler[son_yanit - 1L] <- soru
    baglam$question <- kirp(soru)
    baglam$truncated_user <- nchar(trimws(.pk_select_remove_download(soru))) > cfg$history_chars
    baglam[c("source_filter", "answer_body", "records", "topic", "scope_known", "roles")] <-
      kayit[c("filter", "body", "records", "topic", "known", "roles")]
  }

  sira <- seq_along(gecmis)
  sonra <- sira > max(son_yanit, 0L)
  ara <- tail(sira[sonra], max(tur_sayisi, 2L))
  for (i in c(tail(sira[!sonra], tur_sayisi), ara)) {
    metin <- if (roller[i] != "assistant") kirp(metinler[i]) else .pk_select_last_answer_text(metinler[i],
      if (identical(i, son_yanit) && grepl("|", metinler[i], fixed = TRUE)) cfg$answer_chars else cfg$history_chars)
    if (!nzchar(trimws(metin))) next
    baglam$turns[[length(baglam$turns) + 1L]] <- list(
      role = if (roller[i] == "assistant") "assistant" else "user",
      content = tek_satir(metin))
  }
  # Aynı sorunun yeniden gönderilmesi konuya eklenmez.
  sorular <- vapply(metinler[ara[roller[ara] == "user"]], kirp, character(1), USE.NAMES = FALSE)
  baglam$unanswered <- if (length(son_yanit)) sorular[!vapply(sorular, .pk_select_same_text, NA, y = user_prompt %||% "")]
  baglam
}

# Son teslim edilen yanıtın sorusu. Pencere tek iletiyse oturum kaydından gelir.
.pk_select_prior_question <- function(context) {
  if (!is.null(context$question)) return(context$question)
  son <- tail(context$turns, 2L)
  if (length(son) == 2L && identical(son[[1]]$role, "user")) son[[1]]$content else ""
}

# Konu zinciri: ilk konu ve bütçeye sığan en yeni sorular. Ölçü ara soruda gelmiş olabilir.
.pk_scope_topic <- function(topic) {
  topic <- topic[!is.na(topic) & nzchar(topic)]
  topic <- topic[!duplicated(topic, fromLast = TRUE)]
  if (length(topic) < 2L) return(topic)
  son <- rev(topic[-1L])
  sigan <- cumsum(nchar(son)) <= .PK_SELECT_TOPIC_CHARS - nchar(topic[1L])
  c(topic[1L], rev(son[sigan | seq_along(son) == 1L]))
}

#' Sözlüksel uyum metni — takip bağlamını İÇERİR
#'
#' Seçim bağlam farkındadır ama uyum sinyali yalın soruyu puanlıyordu.
#' "peki 2024 için?" gibi bir devam sorusunda doğru sorgu bu jenerik ifadede
#' ilk-N dışına düşüyor, cezayı yiyor ve geçerli bir devam `low_confidence`e
#' dönüyordu.
#'
#' Önceki sorudan gelen söz bir sorguyu ancak tam soruda da sürüyorsa dışlar.
#' "Planlanan bütçe"den sonra gerçekleşen maliyet sorulabilir. Dışlama denetiminin
#' metni bu yüzden `dislama` özniteliğinde ayrıca taşınır.
.pk_select_agreement_text <- function(user_prompt, context, full_question = NULL) {
  onceki <- c(context$topic, .pk_select_prior_question(context), context$unanswered)
  onceki <- onceki[!is.na(onceki)]
  dislama <- c(user_prompt, intersect(.pk_retrieval_tokens(onceki), .pk_retrieval_tokens(full_question)))
  yeni <- .pk_select_years(user_prompt)
  eski <- setdiff(.pk_select_years(.pk_select_prior_question(context)), yeni)
  if (length(yeni) && length(eski)) onceki <- if (length(yeni) == 1L && length(eski) == 1L)
    vapply(onceki, .pk_scope_forget_values, "", eski, USE.NAMES = FALSE)
  structure(paste(c(user_prompt, onceki), collapse = " "), dislama = paste(dislama, collapse = " "))
}

# Yeniden oluşturmada geçmiş yine teklif iletisiyle biter. Yalnız o durumda teklif geri açılır.
pk_select_reopen_offer <- function(session, chat_key, chat_history, prompt) {
  durum <- .pk_select_state_read(session)
  kayit <- durum[[chat_key]]
  son <- utils::tail(.pk_select_drop_current_turn(chat_history, prompt), 1L)
  if (!is.list(kayit) || length(kayit$offer) || !length(kayit$closed_offer) || !length(son) ||
      !identical(as.character(son[[1]]$id), as.character(kayit$closed_offer$offer_message))) return(invisible(FALSE))
  kayit[names(kayit$closed_offer)] <- kayit$closed_offer
  durum[[chat_key]] <- kayit
  .pk_select_state_write(session, durum, touched = chat_key)
}

# Ret ve hata iletisi yanıt sayılmaz. Takip sorusu son teslim edilen yanıta bağlı kalır.
pk_select_mark_unanswered <- function(values, message) {
  kimlik <- if (is.list(message)) message$id else message
  try(for (i in rev(seq_along(values$messages))) {
    if (!identical(values$messages[[i]]$id, kimlik)) next
    values$messages[[i]]$pk_yanitsiz <- TRUE
    break
  }, silent = TRUE)
  invisible(message)
}
