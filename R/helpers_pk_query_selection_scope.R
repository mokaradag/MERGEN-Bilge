# ==============================================================================
# Dosya Yolu: R/helpers_pk_query_selection_scope.R
# Açıklama: Teslim edilen yanıtın kapsamı: yürütülen koşullar, görünen adlar ve
#           takip sorusunda hangi koşulun sürdüğünün doğrulanması.
#
# Kapsam yalnız R'nin yürüttüğü koşullardan gelir. Künye metni ve model cümlesi
# kanıt değildir. Kullanıcının sözü kelime listesiyle yorumlanmaz.
# ==============================================================================

# R'nin kurduğu etkin soru önceki koşulları ve kayıt adlarını da taşır. Çok
# değerli bir filtre geçerli takip sorusunu tek başına reddettirmemelidir.
.PK_SELECT_SCOPE_CHARS <- 4000L
.PK_SELECT_EFFECTIVE_CHARS <- 6000L

# Önceki yanıtın yürütülen koşulları. Okunamayan kapsamda bırakılabilecek yaprak yoktur.
.pk_scope_leaves <- function(filter) {
  if (length(filter) != 1L || is.na(filter)) return(list())
  yapraklar <- tryCatch(jsonlite::fromJSON(sub("Filtre: ", "", filter, fixed = TRUE), simplifyVector = FALSE),
                        error = function(e) NULL)
  Filter(function(f) is.list(f) && is.character(f$column), if (is.list(yapraklar)) yapraklar)
}

# Modelin kalktığını bildirdiği koşulların sırası. Her bildirim, kullanıcının son
# sorusunda aynen yazan bir söze dayanmalıdır. Doğrulanamayan bildirimde `NULL`.
.pk_scope_dropped <- function(dropped, leaves, user_prompt, question) {
  if (!is.list(dropped) || !is.null(names(dropped))) return(NULL)
  degerler <- lapply(leaves, function(f) stringi::stri_trans_nfc(as.character(unlist(f$values))))
  istek <- stringi::stri_trans_nfc(user_prompt)
  gecer <- function(metin, aranan) nzchar(trimws(aranan)) && nrow(.pk_tam_gecisler(metin, aranan)) > 0L
  sira <- integer()
  for (d in dropped) {
    no <- if (is.list(d)) pk_select_scalar_integer(d$no, min = 1L, max = length(leaves)) else NA
    dayanak <- if (is.list(d)) stringi::stri_trans_nfc(trimws(pk_select_scalar_string(d$evidence))) else NA
    if (is.na(no) || is.na(dayanak) || !gecer(istek, dayanak)) return(NULL)
    # Yalnız dönem değiştiren söz, dönem taşımayan koşulu kaldıramaz. Yıla benzeyen
    # sayının o koşulun yeni değeri olduğunu model ayrıca bildirmelidir.
    yeni <- if (is.numeric(d$new_value)) format(d$new_value, scientific = FALSE, trim = TRUE, digits = 15L) else d$new_value
    yeni <- stringi::stri_trans_nfc(pk_select_scalar_string(yeni))
    if (length(.pk_select_years(dayanak)) && !length(.pk_select_years(paste(degerler[[no]], collapse = " "))) &&
        (is.na(yeni) || !gecer(dayanak, yeni))) return(NULL)
    sira <- c(sira, no)
  }
  # Tam soruda hâlâ geçen değerin koşulu kalkmış sayılmaz.
  for (v in setdiff(unlist(degerler[sira]), unlist(degerler[setdiff(seq_along(leaves), sira)])))
    if (gecer(question, v) && !gecer(istek, v)) return(NULL)
  unique(sira)
}

# Artık geçerli olmayan koşul değerini önceki sorudan çıkarır. Değer, yürütülen yapraktan gelir.
.pk_scope_forget_values <- function(text, values) {
  if (!is.character(text) || length(text) != 1L || is.na(text) || !nzchar(text)) return(text)
  for (v in unique(as.character(unlist(values)))) {
    if (is.na(v) || !nzchar(trimws(v))) next
    yer <- .pk_tam_gecisler(text, enc2utf8(v))
    for (i in rev(seq_len(nrow(yer)))) stringi::stri_sub(text, yer[i, 1L], yer[i, 2L]) <- "…"
  }
  text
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
  if (nchar(metin) > .PK_SELECT_SCOPE_CHARS) NA_character_ else metin
}

.pk_select_answer_scope <- function(text, scope) {
  parcalar <- strsplit(text, .PK_SELECT_SOURCE_MARK, fixed = TRUE)[[1]]
  kayit <- list(body = .pk_select_remove_download(parcalar[1]), filter = character())
  if (length(parcalar) > 1L && grepl("\nFiltre: ", tail(parcalar, 1L), fixed = TRUE))
    kayit$filter <- NA_character_
  if (length(scope$answer) && identical(scope$answer, pk_select_answer_digest(text))) {
    # Kayıtlı kapsam boşsa koşul yoktur. Künyedeki satır ayrıca kanıt sayılmaz.
    kayit$filter <- scope$filter %||% character()
    kayit$question <- .pk_scope_forget_values(scope$question, scope$dropped)
    kayit$topic <- unlist(lapply(scope$topic, .pk_scope_forget_values, scope$dropped))
    kayit$known <- TRUE
    kayit$records <- scope$records
  }
  kayit
}

#' Teslim edilen yanıtın özeti. Kayıt ve geri yükleme aynı biçimi kullanır.
pk_select_answer_digest <- function(text) digest::digest(enc2utf8(trimws(text)), serialize = FALSE)

#' Bekleyen kapsamı yürütülen koşullar ve görünen adlarla tamamla
#'
#' `answer` verilirse kapsam oturumda o yanıta bağlanır. Her durumda bekleyen
#' kayıt tüketilir; önceki yanıtın kapsamı yalnız tam teslimde değişir.
pk_select_take_scope <- function(session, pending, answer = NULL) {
  istek <- pending$request_id
  if (!length(istek) || !isTRUE(nzchar(istek))) return(NULL)
  durum <- .pk_select_state_read(session)
  for (k in names(durum)) {
    kapsam <- durum[[k]]$pending_scope
    if (!identical(kapsam$request, istek)) next
    kapsam$filter <- pending$scope_filter
    kapsam$dropped <- pending$scope_dropped
    if (length(pending$facts)) {
      adlar <- Filter(function(f) is.list(f) && identical(f$aggregation, "record_name"), pending$facts)
      kapsam$records <- vapply(adlar, function(f) f$display %||% "", character(1), USE.NAMES = FALSE)
      if (!isTRUE(grepl(",", pending$query_id, fixed = TRUE))) {
        names(kapsam$records) <- vapply(adlar, function(f) {
          if (length(f$group_keys) == 3L) paste(f$group_keys[1:2], collapse = "/") else ""
        }, character(1), USE.NAMES = FALSE)
      }
    }
    durum[[k]]$pending_scope <- NULL
    if (!is.null(answer)) {
      kapsam$answer <- pk_select_answer_digest(answer)
      durum[[k]]$scope <- kapsam
    }
    .pk_select_state_write(session, durum, touched = k)
    return(kapsam)
  }
  NULL
}
