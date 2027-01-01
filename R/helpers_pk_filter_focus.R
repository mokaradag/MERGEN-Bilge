# ==============================================================================
# Dosya Yolu: R/helpers_pk_filter_focus.R
# Açıklama: Soru odağı: cevabın hangi sütunları anması gerektiğini filtre
#           adımındaki dil modeli bildirir, bu dosya bildirimi doğrular.
#
# KURAL: Sorunun anlamını YALNIZCA dil modeli yorumlar. Soru metni burada
# okunmaz; kelime listesi, kök eşleştirme ya da düzenli ifade kullanılmaz.
# Türkçe eklerle çoğalan biçimler bu yöntemlerle güvenilir ayırt edilemez.
# Modelin yazdığı ad sonuç kümesinde BİREBİR aranır, bulunmayan ad yok sayılır.
#
# Dosya SAFTIR: Shiny/DB/LLM/ağ bağımlılığı yoktur, worker güvenlidir.
# ==============================================================================

.PK_FOCUS_COLUMNS_MAX <- 8L
.PK_FOCUS_COUNT <- "Adet"  # R'nin grup sayımında ürettiği sütun

#' Filtre istemine eklenen soru odağı bölümü
pk_filter_focus_prompt <- function() {
  paste0(
    "### SORU ODAĞI ('focus_columns'):\n",
    "Cevapta anılması gereken sütunları ÖNEM SIRASIYLA yaz (en çok ",
    .PK_FOCUS_COLUMNS_MAX, " ad):\n",
    "1. Sorunun sorduğu ölçü (sayısal) sütunu; ardından onu açıklayan ölçüler.\n",
    "2. Kaydı okuyana tanıtan ad sütunları (proje, aktivite, kişi, dönem). Kod ",
    "sütununu yalnızca ad sütunu yoksa yaz.\n",
    "3. Soruyla ilgili tarih sütunu.\n",
    "Adları MEVCUT SÜTUNLAR listesindeki yazımıyla aynen kullan. Soru bir ",
    "kırılım ya da karşılaştırma istiyorsa o sütunu 'group_column' alanına yaz.\n",
    "Soru bir uç ya da sıra soruyorsa İLK odak sütununun yönünü 'order' alanına ",
    "yaz: büyükten küçüğe \"desc\", küçükten büyüğe \"asc\". Sormuyorsa null.\n",
    "Gruplar kayıt sayısına göre sıralanacaksa 'order_by_count' alanına true yaz. ",
    "Aynı adlı bir sütun olsa bile sayım bu alanla belirtilir.\n\n"
  )
}

#' Model yanıtındaki odak bildirimini doğrula
#'
#' @return `columns` (modelin verdiği sırada, sonuçta VAR olan adlar), `group`,
#'   `order` ve kayıt sayısına göre grup sırası `group_order` ("desc", "asc" ya da boş).
pk_filter_focus <- function(parsed, data) {
  adlar <- function(alan) {
    ham <- as.character(unlist(alan, use.names = FALSE))
    aday <- names(data)
    kisa <- trimws(aday)
    ham <- ham[!is.na(ham)]
    as.character(unique(unlist(lapply(ham, function(ad) {
      if (sum(ad == aday) == 1L) return(ad)
      i <- which(kisa == trimws(ad))
      if (length(i) == 1L) aday[i] else character()
    }), use.names = FALSE)))
  }
  if (!is.list(parsed)) parsed <- list()

  ham <- as.character(unlist(parsed$focus_columns, use.names = FALSE))
  ham <- ham[!is.na(ham) & nzchar(trimws(ham))]
  grup <- adlar(parsed$group_column)
  tur <- pk_ascii_token(unlist(parsed$aggregation)[1])
  # Sayım sütunu kaynakta yoktur, R onu gruplarken üretir. Kaynakta aynı adlı bir
  # sütun bulunabildiği için sayım ayrı alanla seçilir.
  sayac_adi <- length(ham) && identical(trimws(ham[1]), .PK_FOCUS_COUNT) && !length(adlar(ham[1]))
  sayim <- length(grup) == 1L && any(tur %in% c("group_by", "count")) &&
    (!length(ham) || sayac_adi || any(pk_ascii_token(unlist(parsed$order_by_count)[1]) %in% "true"))
  if (sayim && sayac_adi) ham <- ham[-1]
  # Toplam ve listede sayım yalnız grupların sırasını belirler, odak ölçü değişmez.
  grup_sirasi <- length(grup) && !sayim && any(pk_ascii_token(unlist(parsed$order_by_count)[1]) %in% "true")
  yon <- utils::head(intersect(pk_ascii_token(unlist(parsed$order, use.names = FALSE)), c("desc", "asc")), 1L)
  # Odaksız grup toplamında yön korunur, sıralanacak ölçü özetten belirlenir.
  odaksiz_toplam <- !length(ham) && length(grup) == 1L && any(tur %in% "sum")
  # Gruptan sonra gelen ilk ad sorulan ölçüdür. Bulunamazsa başka ölçü yerine geçmez.
  olcu <- Filter(function(ad) !any(adlar(ad) %in% grup), ham)
  list(
    columns = utils::head(adlar(ham), .PK_FOCUS_COLUMNS_MAX),
    invalid_primary = if (!sayim && length(ham) && !length(adlar(ham[1]))) TRUE,
    invalid_measure = if (length(olcu) && !length(adlar(olcu[1]))) TRUE,
    count_order = if (sayim) TRUE,
    group = grup,
    group_order = if (grup_sirasi && length(yon)) yon,
    order = if (grup_sirasi || (!sayim && !odaksiz_toplam && !length(adlar(ham[1])))) character(0) else yon
  )
}

#' Yanıt tablosunda gösterilecek görünüm
#'
#' Odak sütunları başa alınır, kaydı tanıtan metin sütunu onların da önündedir;
#' model yön bildirdiyse satırlar ilk odak sütununa göre sıralanır. Hiçbir satır ya da sütun atılmaz, dosya eki etkilenmez.
#' @return `data` ve sıralandıysa `sorted_by` ile `order`.
pk_focus_view <- function(data, focus, max_rows = nrow(data), max_cols = ncol(data)) {
  bildirilen <- if (is.list(focus)) as.character(focus$columns) else character(0)
  one <- match(intersect(bildirilen, names(data)), names(data))
  if (!is.data.frame(data) || !length(one)) return(list(data = data))
  metin <- which(vapply(data, function(x) is.character(x) || is.factor(x), logical(1)))
  tanitici <- utils::head(c(intersect(one, metin), metin), 1L)
  sutunlar <- utils::head(unique(c(if (length(one) < max_cols || (max_cols == 1L && inherits(data[[one[1]]], "integer64"))) tanitici, one, seq_along(data))), max_cols)
  gorunum <- list(rows = nrow(data), cols = ncol(data))
  sira <- seq_len(nrow(data))
  if (length(focus$order) && identical(bildirilen[1], names(data)[one[1]])) {
    anahtar <- .pk_sira_anahtari(data[[one[1]]], isTRUE(focus$date_sort))
    if (!all(is.na(anahtar)) && (!is.list(anahtar) || inherits(anahtar, "POSIXt"))) {
      sira <- .pk_sira_indeksi(anahtar, identical(focus$order, "desc"))
      gorunum$sort_type <- if (inherits(anahtar, c("Date", "POSIXt"))) "date" else if (is.character(anahtar)) "text" else "numeric"
      gorunum$sorted_by <- names(data)[one[1]]
      gorunum$order <- focus$order
    }
  }
  gorunum$data <- data[utils::head(sira, max_rows), sutunlar, drop = FALSE]
  gorunum
}

.pk_sira_anahtari <- function(x, tarih_rolu = FALSE) {
  if (is.factor(x)) x <- as.character(x)
  # Tarih rolündeki metin sütununda çözülemeyen hücre sona gider, sıra metne dönmez.
  if (tarih_rolu && is.character(x)) return(.pk_zaman_anahtari(x) %||% rep(NA_real_, length(x)))
  if (is.character(x)) {
    x[!nzchar(trimws(x))] <- NA_character_
    u <- unique(x[!is.na(x)])
    kirpik <- trimws(u)
    # Yalnız rakam ve ayraçla başlayan on karakter tarih OLABİLİR. Kararı ayrıştırma verir.
    tarihsi <- nchar(kirpik) >= 10L & !stringi::stri_detect_charclass(substr(kirpik, 1L, 10L), "[^0-9./\\-]")
    # Yer tutucu hücre tarih sütununu metne çevirmez. Tarihler azınlıktaysa sütun metindir.
    if (sum(tarihsi) <= sum(!tarihsi)) return(x)
    zaman <- .pk_zaman_anahtari(u)
    if (is.null(zaman)) return(x)  # hiçbiri tarih değilse koddur
    # Karma gün/ay yazımı tek takvime çevrilmez, çözülemeyen tarih metin sırasına düşmez.
    bicim <- ifelse(substr(kirpik, 3L, 3L) == ".", ".", substr(kirpik, 5L, 5L))[tarihsi]
    if (anyNA(zaman[tarihsi]) || length(unique(bicim)) > 1L) return(rep(NA_real_, length(x)))
    return(zaman[match(x, u)])
  }
  if (is.numeric(x) && !inherits(x, "integer64")) x[!is.finite(x)] <- NA
  x
}

.pk_sira_indeksi <- function(x, azalan) {
  if (inherits(x, "integer64")) return(bit64::order(x, decreasing = azalan, na.last = TRUE))
  if (is.character(x)) return(stringi::stri_order(x, decreasing = azalan, na_last = TRUE, locale = "tr"))
  order(x, decreasing = azalan, na.last = TRUE)
}
