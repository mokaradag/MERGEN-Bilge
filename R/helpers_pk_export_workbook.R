# ==============================================================================
# Dosya Yolu: R/helpers_pk_export_workbook.R
# Açıklama: Analiz çalışma kitabının BİÇİMİ: Excel'in taşıyamadığı değerlerin
#           karşılığı, sayı/tarih/yüzde biçimleri, sütun genişliği, kurumsal
#           başlık bandı ve kullanıcının gördüğü dosya adı.
#
#           Ne yazılacağına `R/helpers_pk_export_plan.R`, yazım sırasına ve geri
#           okumaya `R/helpers_pk_export_xlsx.R` karar verir.
# ==============================================================================

# Hücre ve sayfa biçimi `writexl` 2.x ile gelir.
.pk_export_formatted_available <- function() {
  requireNamespace("writexl", quietly = TRUE) &&
    "xl_sheet" %in% getNamespaceExports("writexl")
}

# Seri numarası olmayan tarihleri saat duyarlılığını koruyarak metne çevir.
.pk_export_excel_values <- function(df) {
  for (j in seq_along(df)) {
    x <- df[[j]]
    if (!inherits(x, c("Date", "POSIXt"))) next
    tz <- attr(x, "tzone")[1] %||% ""
    if (any(as.Date(x, tz = tz) < as.Date("1900-01-01"), na.rm = TRUE)) {
      df[[j]] <- format(x, if (inherits(x, "Date")) "%d.%m.%Y" else "%d.%m.%Y %H:%M:%OS6")
    } else if (inherits(x, "POSIXt")) {
      if (tz %in% c("UTC", "GMT") && all(as.numeric(x) == trunc(as.numeric(x)), na.rm = TRUE)) next
      # Excel saat dilimi taşımaz. Yazıcıya yerel duvar saatini UTC olarak ver.
      df[[j]] <- as.POSIXct(format(x, "%Y-%m-%d %H:%M:%OS6"), format = "%Y-%m-%d %H:%M:%OS", tz = "UTC")
    }
  }
  df
}

# Yalnız yazıcı girdisini kodla. Doğrulama özgün hücreleri karşılaştırır.
.pk_excel_metin <- function(df) {
  kodla <- function(x) {
    # Alt çizgi her zaman kaçırılabilir; okuyucu özgün metni geri verir.
    x <- gsub("_x", "_x005F_x", x, fixed = TRUE)
    bos <- !is.na(x) & nzchar(x) & !nzchar(trimws(x))
    if (!any(bos)) return(x)
    for (k in c(" ", "\t", "\n", "\r")) {
      x[bos] <- gsub(k, sprintf("_x%04X_", utf8ToInt(k)), x[bos], fixed = TRUE)
    }
    x
  }
  names(df) <- kodla(names(df))
  for (j in seq_along(df)) {
    if (is.character(df[[j]]) || is.factor(df[[j]])) df[[j]] <- kodla(as.character(df[[j]]))
  }
  df
}

# Biçimli yazımda sayı biçimleri metadata'dan gelir (§5.9 madde 2).
#
# `percent = TRUE` YALNIZCA `pk_export_prepare_percent()` ölçeği BEYAN EDİLMİŞ
# bulup değeri kesre çevirdiğinde verilir. Beyansız bir "%" sütununa `0.0%`
# uygulamak 61,3'ü %6130,0 yapardı — bu PR'ın önlediğini iddia ettiği hatanın
# ta kendisi. Ondalık basamak da metadata'dan gelir; sabit 1/2/6 basamak
# beyan edilen kesinliği görünüşte yuvarlar.
.pk_export_number_format <- function(cmeta, percent = FALSE) {
  if (!is.list(cmeta)) return(NULL)

  ondalik <- suppressWarnings(as.integer(cmeta$decimals %||% NA_integer_))[1]
  if (!is.na(ondalik)) ondalik <- max(0L, min(ondalik, 9L))

  kesirli <- function(basamak, onek) {
    if (basamak > 0L) paste0(onek, ".", strrep("0", basamak)) else onek
  }

  if (isTRUE(percent)) {
    if (is.na(ondalik)) return("0.#########%")
    return(paste0(kesirli(ondalik, "0"), "%"))
  }
  if (is.na(ondalik) && isTRUE(cmeta$unit %in% c("TL", "TRY"))) ondalik <- 2L
  if (is.na(ondalik)) return(NULL)
  kesirli(ondalik, "#,##0")
}

# Duyarlılığı bilinmeyen değerler Excel'in Genel biçiminde kalır.
.pk_export_cell_format <- function(x, cmeta, percent = FALSE) {
  .pk_export_number_format(cmeta, percent = percent)
}

# İçeriğe göre sütun genişliği (karakter); uzun açıklama sütunu tavanda durur.
.pk_export_col_width <- function(baslik, x, bicim = NULL) {
  if (is.character(x) || is.factor(x)) {
    # Metin için biçimlendirme yapmadan sınırlı dilimler halinde tara.
    genislik <- nchar(baslik, type = "width")
    if (length(x)) for (i in seq.int(1L, length(x), by = 1024L)) {
      dilim <- as.character(x[i:min(i + 1023L, length(x))])
      genislik <- max(genislik, nchar(substr(dilim, 1L, 96L), type = "width", allowNA = TRUE), na.rm = TRUE)
      if (genislik >= 48L) return(52L)
    }
    return(min(max(genislik + 4L, 11L), 52L))
  }
  if (is.numeric(x) && any(is.finite(x))) {
    x <- range(x, finite = TRUE)
    yuzde <- isTRUE(endsWith(bicim %||% "", "%"))
    if (yuzde) x <- x * 100
    kesir <- if (length(bicim)) strsplit(bicim, ".", fixed = TRUE)[[1]][-1]
    hane <- if (is.null(bicim)) 4L else sum(nchar(gsub("%", "", kesir, fixed = TRUE)))
    metin <- paste0(format(round(x, hane), nsmall = hane, scientific = FALSE,
                           big.mark = ".", decimal.mark = ","), if (yuzde) "%" else "")
  } else metin <- as.character(utils::head(x, 500L))
  genislik <- suppressWarnings(max(nchar(c(baslik, metin), type = "width", allowNA = TRUE), na.rm = TRUE))
  min(max(genislik + 4L, 11L), 52L)
}

.pk_export_write_formatted <- function(path, sheets, meta, percent_columns = character(0)) {
  sutun_meta <- if (is.list(meta) && is.list(meta$column_meta)) meta$column_meta else list()
  sayfalar <- lapply(sheets, function(df) {
    # `Özet`/`Bilgi` sayfaları kaynak sütun metadatası TAŞIMAZ.
    kaynaklar <- attr(df, "pk_source_columns")
    if (!is.character(kaynaklar) || length(kaynaklar) != ncol(df)) kaynaklar <- NULL
    attr(df, "pk_source_columns") <- NULL

    sutunlar <- lapply(seq_len(ncol(df)), function(i) {
      kaynak <- if (is.null(kaynaklar)) "" else kaynaklar[i]
      bilgi <- sutun_meta[[kaynak]]
      if (i == 3L && !is.null(attr(df, "pk_ondalik"))) bilgi <- list(decimals = attr(df, "pk_ondalik"))
      bicim <- .pk_export_cell_format(df[[i]], bilgi,
                                      percent = kaynak %in% percent_columns)
      # Sayı ve tarih sağa, metin sola yaslanır; girinti komşu sütunları ayırır.
      metin <- is.character(df[[i]]) || is.factor(df[[i]])
      hucre <- writexl::xl_align(horizontal = if (metin) "left" else "right", indent = 1L)
      if (!is.null(bicim)) hucre <- hucre + writexl::xl_num_format(bicim)
      writexl::xl_col_spec(i, width = .pk_export_col_width(names(df)[i], df[[i]], bicim), format = hucre)
    })
    writexl::xl_sheet(df, cols = sutunlar, freeze = "A2", gridlines = FALSE,
                      autofilter = !is.null(kaynaklar) && nrow(df) > 0L)
  })

  yazi <- writexl::xl_font(name = "Segoe UI", size = 10, color = "#1C2433")
  ozellikler <- writexl::xl_properties(
    default_format = yazi + writexl::xl_align(vertical = "center") +
      writexl::xl_border(bottom = "thin", bottom_color = "#E3E7EF"),
    header_format = writexl::xl_font(name = "Segoe UI", size = 10, bold = TRUE, color = "#FFFFFF") +
      writexl::xl_fill(background = "#003087") +
      writexl::xl_align(horizontal = "left", vertical = "center", indent = 1L),
    header_row_height = 24,
    date_format = writexl::xl_num_format("dd.mm.yyyy"),
    datetime_format = writexl::xl_num_format("dd.mm.yyyy hh:mm:ss.000")
  )
  writexl::write_xlsx(writexl::xl_workbook(sayfalar, properties = ozellikler), path = path)
  invisible(path)
}

# Kullanıcının kartta ve indirilen dosyada gördüğü ad; diskteki ad ASCII kalır.
.pk_export_title <- function(query_name, ext, part = NULL) {
  ad <- trimws(as.character(query_name %||% "")[1])
  if (is.na(ad) || !nzchar(ad)) return(NULL)
  ad <- enc2utf8(ad)
  temiz <- stringi::stri_replace_all_charclass(ad, "[\\p{Cc}<>:\"/\\\\|?*]", "_")
  if (!identical(temiz, ad) || nchar(ad, type = "bytes") > 180L) {
    prefix <- substr(temiz, 1L, 80L)
    while (nchar(prefix, type = "bytes") > 168L) prefix <- substr(prefix, 1L, nchar(prefix) - 1L)
    temiz <- paste0(prefix, "-", substr(digest::digest(ad, serialize = FALSE), 1L, 10L))
  }
  paste0(paste(c(temiz, part), collapse = " - "), ".", ext)
}

# Türkçe ad `filename*` ile UTF-8 taşınır; eski istemci ASCII adı alır.
.pk_export_disposition <- function(ascii_name, title = NULL) {
  kod <- httpuv::encodeURIComponent(enc2utf8(title %||% ascii_name))
  for (k in c("'", "(", ")", "*")) kod <- gsub(k, sprintf("%%%02X", utf8ToInt(k)), kod, fixed = TRUE)
  sprintf("attachment; filename=\"%s\"; filename*=UTF-8''%s", ascii_name, kod)
}
