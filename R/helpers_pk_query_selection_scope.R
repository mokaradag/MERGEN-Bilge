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
# Konu zincirinin bütçesi ve yeniden oluşturma için saklanan eski yanıt sayısı.
.PK_SELECT_TOPIC_CHARS <- 1000L
.PK_SELECT_OLD_SCOPES <- 5L

# Önceki yanıtın yürütülen koşulları. Okunamayan kapsamda bırakılabilecek yaprak yoktur.
.pk_scope_leaves <- function(filter) {
  if (length(filter) != 1L || is.na(filter)) return(list())
  yapraklar <- tryCatch(jsonlite::fromJSON(sub("Filtre: ", "", filter, fixed = TRUE), simplifyVector = FALSE),
                        error = function(e) NULL)
  Filter(function(f) is.list(f) && is.character(f$column), if (is.list(yapraklar)) yapraklar)
}

# Dönem bildiren koşulların sırası. Değerin biçimi kanıt değildir, "2024" proje
# numarası da olabilir. Sütunun tanımlı rolü modelin bildiriminden önce gelir.
.pk_scope_periods <- function(periods, leaves, roles = NULL) {
  rol <- as.character(roles[vapply(leaves, `[[`, "", "column")] %||% NA)
  if (!is.list(periods)) periods <- list()
  sira <- vapply(unname(periods), pk_select_scalar_integer, 1L, min = 1L, max = length(leaves))
  setdiff(union(sira[!is.na(sira)], which(rol %in% "date")), which(rol %in% "id"))
}

# Sütun rolleri. Varlık adı taşıyan sütun da kimliktir, dönem sayılamaz.
.pk_scope_roles <- function(column_meta) {
  if (is.list(column_meta)) vapply(column_meta, function(m)
    if (any(c("entity", "entity_kinds") %in% names(m))) "id" else as.character(m[["role"]] %||% "")[1], character(1))
}

# Seçilen yaprakları taşır. Aynı sütunda VE ile ayrılan bir bölümün ilk yaprağı
# kalktıysa kalan ilk yaprak o bölümü açar. Yoksa önceki bölüme VEYA ile katılır.
.pk_scope_keep <- function(leaves, keep) {
  sutun <- vapply(leaves, `[[`, "", "column")
  acan <- !duplicated(sutun) | !(lapply(leaves, `[[`, "logic") %in% "or")
  bolum <- paste(sutun, stats::ave(as.integer(acan), sutun, FUN = cumsum))
  for (i in keep[!duplicated(bolum[keep])]) leaves[[i]]$logic <- "and"
  leaves[keep]
}

.pk_scope_json <- function(leaves) jsonlite::toJSON(leaves, auto_unbox = TRUE, null = "null")

# Modelin kalktığını ya da değiştiğini bildirdiği koşulların sırası. Her bildirim,
# kullanıcının son sorusunda aynen yazan bir söze dayanmalıdır. Doğrulanamayan
# bildirimde `NULL`. Eski değeri tam soruda süren koşullar `degisen` özniteliğindedir.
.pk_scope_dropped <- function(dropped, leaves, user_prompt, question, periods = NULL) {
  if (!is.list(dropped) || !is.null(names(dropped))) return(NULL)
  degerler <- lapply(leaves, function(f) stringi::stri_trans_nfc(as.character(unlist(f$values))))
  istek <- stringi::stri_trans_nfc(user_prompt)
  gecer <- function(metin, aranan) nzchar(trimws(aranan)) && nrow(.pk_tam_gecisler(metin, aranan)) > 0L
  sira <- integer()
  for (d in dropped) {
    no <- if (is.list(d)) pk_select_scalar_integer(d$no, min = 1L, max = length(leaves)) else NA
    dayanak <- if (is.list(d)) stringi::stri_trans_nfc(trimws(pk_select_scalar_string(d$evidence))) else NA
    if (is.na(no) || is.na(dayanak) || !gecer(istek, dayanak)) return(NULL)
    # Yıl anan söz, dönem olmayan koşulu tek başına kaldıramaz. Dayanak o koşulun
    # eski değerini ya da modelin bildirdiği yeni değeri de içermelidir.
    yeni <- if (is.numeric(d$new_value)) format(d$new_value, scientific = FALSE, trim = TRUE, digits = 15L) else d$new_value
    yeni <- stringi::stri_trans_nfc(pk_select_scalar_string(yeni))
    if (length(.pk_select_years(dayanak)) && !no %in% periods &&
        !any(vapply(c(degerler[[no]], yeni[!is.na(yeni)]), gecer, NA, metin = dayanak))) return(NULL)
    sira <- c(sira, no)
  }
  sira <- unique(sira)
  # Karşılaştırma, ekleme ve hariç tutmada eski değer tam soruda kalır. Böyle bir
  # koşul kalkmamış, değişmiştir. Tarih aralığında değer yerine yılı aranır.
  suren <- unlist(degerler[setdiff(seq_along(leaves), sira)])
  degisen <- integer()
  for (no in sira) {
    eski <- c(degerler[[no]], if (no %in% periods) .pk_select_years(paste(degerler[[no]], collapse = " ")))
    for (v in setdiff(eski, suren)) if (gecer(question, v) && !gecer(istek, v)) degisen <- union(degisen, no)
  }
  structure(sira, degisen = degisen)
}

# Artık geçerli olmayan koşul değerini önceki sorudan çıkarır. Değer, yürütülen yapraktan gelir.
.pk_scope_forget_values <- function(text, values) {
  if (!is.character(text) || length(text) != 1L || is.na(text) || !nzchar(text)) return(text)
  values <- enc2utf8(unique(as.character(unlist(values))))
  values <- values[!is.na(values) & nzchar(trimws(values))]
  yer <- do.call(rbind, lapply(values, .pk_tam_gecisler, metin = text))
  if (!length(yer)) return(text)
  # Yerler ilk metinde bulunur, örtüşenler tek parça silinir. Aradaki harf kaybolmaz.
  yer <- yer[order(yer[, 1L]), , drop = FALSE]
  parca <- cumsum(c(TRUE, yer[-1L, 1L] > cummax(yer[, 2L])[-nrow(yer)]))
  for (i in rev(unique(parca))) {
    stringi::stri_sub(text, min(yer[parca == i, 1L]), max(yer[parca == i, 2L])) <- "…"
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
         values = as.list(if (is.double(v) && !is.object(v)) {
           vapply(v, format, character(1), scientific = FALSE, trim = TRUE, digits = 15L)
         } else as.character(v)))
  })
  metin <- paste("Filtre:", .pk_scope_json(kosullar))
  if (nchar(metin) > .PK_SELECT_SCOPE_CHARS) NA_character_ else metin
}

# Yanıtın oturumdaki kaydı. Son yanıt yeniden oluşturulurken önceki yanıta dönülür.
.pk_scope_of_answer <- function(text, scope) {
  ozet <- pk_select_answer_digest(text)
  for (k in c(list(scope), scope$older)) if (identical(k$answer, ozet)) return(k)
  NULL
}

.pk_select_answer_scope <- function(text, scope) {
  parcalar <- strsplit(text, .PK_SELECT_SOURCE_MARK, fixed = TRUE)[[1]]
  kayit <- list(body = .pk_select_remove_download(parcalar[1]), filter = character())
  if (length(parcalar) > 1L && grepl("\nFiltre: ", tail(parcalar, 1L), fixed = TRUE))
    kayit$filter <- NA_character_
  scope <- .pk_scope_of_answer(text, scope)
  if (length(scope)) {
    # Kayıtlı kapsam boşsa koşul yoktur. Künyedeki satır ayrıca kanıt sayılmaz.
    kayit$filter <- scope$filter %||% character()
    kayit$question <- .pk_scope_forget_values(scope$question, scope$dropped)
    kayit$topic <- unlist(lapply(scope$topic, .pk_scope_forget_values, scope$dropped))
    kayit$known <- TRUE
    kayit$records <- scope$records
    kayit$roles <- scope$roles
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
      tur <- vapply(pending$facts, function(f) as.character((if (is.list(f)) f$aggregation) %||% "")[1], character(1))
      adlar <- pending$facts[tur == "record_name"]
      kapsam$records <- vapply(adlar, function(f) f$display %||% "", character(1), USE.NAMES = FALSE)
      if (!isTRUE(grepl(",", pending$query_id, fixed = TRUE))) {
        names(kapsam$records) <- vapply(adlar, function(f) {
          if (length(f$group_keys) == 3L) paste(f$group_keys[1:2], collapse = "/") else ""
        }, character(1), USE.NAMES = FALSE)
      }
      # Kategori dağılımındaki adlar da modele gider ve yanıtta geçebilir.
      kategori <- lapply(unname(pending$facts[tur == "category_count"]), `[[`, "group_keys")
      kapsam$records <- c(kapsam$records, .pk_etiket_gosterimi(as.character(unlist(lapply(kategori, tail, 1L)))))
    }
    durum[[k]]$pending_scope <- NULL
    if (!is.null(answer)) {
      kapsam$answer <- pk_select_answer_digest(answer)
      eski <- durum[[k]]$scope
      kapsam$older <- utils::head(c(if (length(eski)) list(eski[setdiff(names(eski), "older")]), eski$older), .PK_SELECT_OLD_SCOPES)
      durum[[k]]$scope <- kapsam
    }
    .pk_select_state_write(session, durum, touched = k)
    return(kapsam)
  }
  NULL
}
