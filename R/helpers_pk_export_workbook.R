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
    if (inherits(x, c("Date", "POSIXt")) &&
               any(as.Date(x) < as.Date("1900-01-01"), na.rm = TRUE)) {
      df[[j]] <- format(x, if (inherits(x, "Date")) "%d.%m.%Y" else "%d.%m.%Y %H:%M:%OS6")
    }
  }
  df
}

# Yalnız yazıcı girdisini kodla. Doğrulama özgün hücreleri karşılaştırır.
.pk_excel_metin <- function(df) {
  kodla <- function(x) {
    x <- gsub("_(?=x[0-9A-Fa-f]{4}_)", "_x005F_", x, perl = TRUE)
    bos <- grepl("^[ \\t\\n\\r]+$", x, perl = TRUE)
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

  birim <- as.character(cmeta$unit %||% "")[1]
  if (is.na(birim)) birim <- ""
  ondalik <- suppressWarnings(as.integer(cmeta$decimals %||% NA_integer_))
  if (!is.na(ondalik)) ondalik <- max(0L, min(ondalik, 9L))

  kesirli <- function(basamak, onek) {
    if (basamak > 0L) paste0(onek, ".", strrep("0", basamak)) else onek
  }

  if (isTRUE(percent)) {
    basamak <- if (is.na(ondalik)) 1L else ondalik
    return(paste0(kesirli(basamak, "0"), "%"))
  }
  if (identical(birim, "TL") || identical(birim, "TRY")) {
    return(kesirli(if (is.na(ondalik)) 2L else ondalik, "#,##0"))
  }
  if (is.na(ondalik)) return(NULL)

  kesirli(ondalik, "#,##0")
}

# Metadata yoksa yalnızca kesirli sütun biçimlenir: tam sayı sütunu yıl ya da kod
# olabilir, binlik ayracı onu bozuk gösterirdi.
.pk_export_cell_format <- function(x, cmeta, percent = FALSE) {
  bicim <- .pk_export_number_format(cmeta, percent = percent)
  if (!is.null(bicim) || !is.numeric(x) || inherits(x, "integer64")) return(bicim)
  sonlu <- x[is.finite(x)]
  if (any(sonlu != trunc(sonlu))) "#,##0.00##" else NULL
}

# İçeriğe göre sütun genişliği (karakter); uzun açıklama sütunu tavanda durur.
.pk_export_col_width <- function(baslik, x) {
  x <- utils::head(x, 500L)
  metin <- if (is.numeric(x)) format(round(x, 4L), big.mark = ".", decimal.mark = ",") else as.character(x)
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
      # Özet sayfasındaki sayılar ölçüdür; binlik ayracı güvenlidir.
      if (is.null(kaynaklar) && is.null(bicim) && is.numeric(df[[i]])) bicim <- "#,##0"
      # Sayı ve tarih sağa, metin sola yaslanır; girinti komşu sütunları ayırır.
      metin <- is.character(df[[i]]) || is.factor(df[[i]])
      hucre <- writexl::xl_align(horizontal = if (metin) "left" else "right", indent = 1L)
      if (!is.null(bicim)) hucre <- hucre + writexl::xl_num_format(bicim)
      writexl::xl_col_spec(i, width = .pk_export_col_width(names(df)[i], df[[i]]), format = hucre)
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
  paste0(paste(c(substr(ad, 1L, 80L), part), collapse = " - "), ".", ext)
}

# Türkçe ad `filename*` ile UTF-8 taşınır; eski istemci ASCII adı alır.
.pk_export_disposition <- function(ascii_name, title = NULL) {
  kod <- httpuv::encodeURIComponent(enc2utf8(title %||% ascii_name))
  for (k in c("'", "(", ")", "*")) kod <- gsub(k, sprintf("%%%02X", utf8ToInt(k)), kod, fixed = TRUE)
  sprintf("attachment; filename=\"%s\"; filename*=UTF-8''%s", ascii_name, kod)
}
