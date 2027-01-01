# ==============================================================================
# Dosya Yolu: R/helpers_pk_export_csv.R
# Açıklama: Proje ve Kaynak Analizi dışa aktarımının ORTAK G/Ç TABANI ve CSV
#           yedeği (master plan §5.9).
#
#           Burada üç sorumluluk vardır:
#             1. ÇAKIŞMASIZ DOSYA YOLU. Dışa aktarım dosyaları kullanıcıya özel
#                RLS filtreli veridir. Yalnızca saniye çözünürlüklü bir zaman
#                damgası, süreç genelinde ORTAK olan `tempdir()/pk_export`
#                altında iki kullanıcı için AYNI yolu üretebilir; ikinci yazım
#                birincinin baytlarını ezer ve her iki oturumun temizliği de
#                paylaşılan dosyayı siler. Bu yüzden her dışa aktarım kendi
#                TEKİL çalışma dizinine yazar (`pk_export_run_dir()`).
#             2. AKIŞLI CSV YAZIMI. `capture.output()` + `paste()` + `charToRaw()`
#                zinciri tüm dosyayı birkaç kez bellekte oluştururdu; izin
#                verilen tavanda (20 x 100.000 satır) bu, XLSX zaten
#                başarısız olmuşken paylaşılan Shiny sürecini tüketebilir.
#                Yazım parça parça yapılır ve bellek parça boyutuyla sınırlıdır.
#             3. DOĞRULANMIŞ YEDEK. XLSX geri okunup doğrulanırken CSV'nin
#                "yazma çağrısı hata vermedi" varsayımıyla eksiksiz sayılması
#                tutarsızdı. Her parça geri okunur; başlık, satır/sütun sayısı
#                ve hücre değerleri karşılaştırılır. Parçalardan biri bile
#                doğrulanamazsa TÜM yedek reddedilir (yarım küme sunulmaz) ve
#                `Ozet`/`Bilgi` denetim bağlamı yan dosya olarak yazılır.
#
#           UTF-8 **BOM** zorunludur: Excel BOM'suz UTF-8'i ANSI sanar ve Türkçe
#           bozulur (Bilge Yolaç `.txt` sözleşmesiyle aynı kural).
#
#           Dosya G/Ç yapar; saf DEĞİLDİR. Saf kararlar
#           `R/helpers_pk_export_plan.R` içindedir.
# ==============================================================================

# Bir CSV parçası tek seferde değil, bu kadar satırlık bloklar hâlinde yazılır.
.PK_CSV_CHUNK_ROWS <- 5000L

#' Dışa aktarım dosya adı (kullanıcıya görünen ad)
#'
#' Tekillik DİZİNDEN gelir (`pk_export_run_dir()`); ad okunabilir kalır.
.pk_export_filename <- function(base, ext, index = NULL, total = 1L) {
  temiz <- gsub("[^A-Za-z0-9_.-]+", "_", as.character(base %||% "analiz")[1])
  temiz <- gsub("^_+|_+$", "", temiz)
  if (!nzchar(temiz)) temiz <- "analiz"

  damga <- format(Sys.time(), "%Y%m%d_%H%M%S")
  parca <- if (!is.null(index) && total > 1L) sprintf("_%03d", as.integer(index)) else ""
  sprintf("%s_%s%s.%s", temiz, damga, parca, ext)
}

#' Bu dışa aktarıma ÖZEL, çakışmasız çalışma dizini
#'
#' Aynı saniyede aynı sorguyu dışa aktaran iki kullanıcı ayrı dizinlere yazar;
#' kayıtlı indirme bağlantısı böylece DEĞİŞMEZ kalır ve bir oturumun temizliği
#' diğerinin dosyasını silemez.
#' @return Yalnızca ve yalnızca izole dizin; oluşturulamazsa `NULL`.
pk_export_run_dir <- function(base_dir = NULL) {
  kok <- base_dir %||% file.path(tempdir(), "pk_export")
  if (!dir.exists(kok)) dir.create(kok, recursive = TRUE, showWarnings = FALSE)

  yol <- tempfile(pattern = "run_", tmpdir = kok)
  if (!dir.create(yol, mode = "0700", showWarnings = FALSE)) return(NULL)

  # PAYLAŞILAN KÖKE GERİ DÜŞÜLMEZ (güvenlik sınırı).
  #
  # Eskiden izole `run_` dizini oluşturulamadığında paylaşılan `pk_export`
  # kökü dönüyordu. Dosya adları yalnızca sorgudan türeyen taban ad ve SANİYE
  # çözünürlüklü zaman damgası taşır; aynı saniyede aynı sorguyu dışa aktaran
  # iki oturum böylece AYNI yola yazabilir ve ilk oturumun kayıtlı indirme
  # bağlantısı ikinci kullanıcının RLS ile süzülmüş verisini sunabilirdi.
  # İzolasyon sağlanamıyorsa dışa aktarım BAŞARISIZ olur.
  if (!dir.exists(yol)) return(NULL)
  yol
}

# ELEKTRONİK TABLO FORMÜL ENJEKSİYONU ETKİSİZLEŞTİRİLİR.
#
# `=`, `+`, `-`, `@` (ve satır başı/sekme öncüleri) ile başlayan bir metin
# hücresi Excel/LibreOffice'te FORMÜL olarak yorumlanır. Açıklama/yorum alanları
# kullanıcı denetimindedir, yani RLS uygulanmış bir dışa aktarım açıldığında
# hücre çalıştırılabilir hâle gelirdi. Değer bir tek tırnakla ön eklenir: bu,
# elektronik tabloların METİN olarak yorumlama sözleşmesidir; veri KAYBOLMAZ.
#
# Doğrulayıcı da AYNI gösterimle karşılaştırır (bkz. `pk_export_csv_neutralize`
# çağrısı), aksi hâlde yuvarlak yolculuk denetimi yanlış pozitif verirdi.
.PK_CSV_FORMULA_LEADS <- c("=", "+", "-", "@")

pk_export_csv_neutralize <- function(df) {
  if (!is.data.frame(df) || !ncol(df)) return(df)

  for (j in seq_along(df)) {
    sutun <- df[[j]]
    if (is.factor(sutun)) sutun <- as.character(sutun)
    if (!is.character(sutun)) next

    riskli <- .pk_csv_formula_risk(sutun)
    if (any(riskli)) sutun[riskli] <- paste0("'", sutun[riskli])
    df[[j]] <- sutun
  }

  df
}

.pk_csv_formula_risk <- function(x) {
  bas <- sub("^[\t\r\n ]+", "", x)
  !is.na(x) & nzchar(x) & substr(bas, 1L, 1L) %in% .PK_CSV_FORMULA_LEADS
}

# Matris/veri çerçevesi sütunu as.matrix() adlandırmasıyla düz sütunlara açılır.
.pk_csv_flat_columns <- function(df) {
  sutunlar <- list()
  for (j in seq_along(df)) {
    s <- df[[j]]
    alt <- if (is.data.frame(s)) {
      .pk_csv_flat_columns(s)
    } else if (length(dim(s)) == 2L) {
      m <- unclass(s)
      k <- seq_len(ncol(m))
      stats::setNames(lapply(k, function(i) unname(m[, i])), colnames(m) %||% k)
    } else {
      stats::setNames(list(s), names(df)[j])
    }
    if (length(dim(s)) == 2L && length(alt)) {
      names(alt) <- if (length(alt) > 1L) paste(names(df)[j], names(alt), sep = ".") else names(df)[j]
    }
    sutunlar <- c(sutunlar, alt)
  }
  sutunlar
}

# Tarih-saatin sabit metni. Gece yarısında yalnız gün, kesirli saniyede mikrosaniyeye
# kadar hane yazılır. R'nin kendi dönüşümü sürüme ve sütunun geri kalanına bağlıdır.
.pk_csv_zaman_metni <- function(s) {
  s <- as.POSIXct(s)
  t <- as.numeric(s)
  tam <- floor(t + 5e-7)
  mikro <- pmin(round((t - tam) * 1e6), 999999)
  bolge <- attr(s, "tzone")[1] %||% ""
  an <- as.POSIXct(tam, origin = "1970-01-01", tz = bolge)
  saat <- format(an, "%H:%M:%S")
  kesirli <- which(mikro > 0)
  saat[kesirli] <- paste0(saat[kesirli], stringi::stri_trim_right(sprintf(".%06.0f", mikro[kesirli]), "[^0]"))
  ifelse(is.na(t), NA_character_, paste0(format(an, "%Y-%m-%d"), ifelse(saat == "00:00:00", "", paste0(" ", saat))))
}

# write.table'ın kendi yaptığı dönüşümler (matrisi tüm çerçeveyle as.matrix'e
# çevirme, sınıflı sütunu tırnaksız as.character ile yazma) önceden ve parça
# başına yapılır; yazım ve doğrulama AYNI düz gösterimi görür.
.pk_csv_prepare <- function(df) {
  n <- nrow(df)
  if (any(vapply(df, function(s) length(dim(s)) == 2L, logical(1)))) {
    df <- .pk_csv_flat_columns(df)
    class(df) <- "data.frame"
    attr(df, "row.names") <- .set_row_names(n)
  }
  # `read.csv()` bütün satır sonlarını \n okur, yazım da aynı gösterimi kullanır.
  names(df) <- stringi::stri_replace_all_fixed(names(df), c("\r\n", "\r"), "\n", vectorize_all = FALSE)
  for (j in seq_along(df)) {
    s <- df[[j]]
    if (inherits(s, "POSIXt")) df[[j]] <- .pk_csv_zaman_metni(s)
    if (is.character(s) || is.factor(s))
      df[[j]] <- stringi::stri_replace_all_fixed(as.character(s), c("\r\n", "\r"), "\n", vectorize_all = FALSE)
  }
  df <- pk_export_csv_neutralize(df)

  for (j in seq_along(df)) {
    s <- df[[j]]
    if (is.double(s) && !is.object(s) && any(is.finite(s) & abs(s) >= 1e13)) {
      # 15 basamak 1e13 üstünde kuruşu taşıyamaz. Değeri koruyan en kısa yazım
      # seçilir, küçük değerlerde ikilik artık görünmez.
      metin <- sprintf("%.15g", s)
      i <- which(is.finite(s) & abs(s) >= 1e13)
      for (hane in c("%.16g", "%.17g")) {
        i <- i[abs(s[i]) >= 1e15 | as.numeric(metin[i]) != s[i]]
        metin[i] <- sprintf(hane, s[i])
      }
      df[[j]] <- ifelse(is.na(s), NA_character_, metin)
      # Sayı yazımında olmayan eksi sonsuz, metin hücresinde formül sanılır.
      eksi <- which(is.infinite(s) & s < 0)
      df[[j]][eksi] <- paste0("'", df[[j]][eksi])
      next
    }
    if (!is.list(s) && !is.object(s)) next
    v <- stringi::stri_replace_all_fixed(as.character(s), c("\r\n", "\r"), "\n", vectorize_all = FALSE)
    # Sayı olarak okunan değer formül değildir (ör. integer64 -5).
    riskli <- .pk_csv_formula_risk(v) & is.na(suppressWarnings(as.numeric(v)))
    if (is.list(s) || any(riskli | grepl("[^\\x20-\\x7E]|[,\"]", v, perl = TRUE, useBytes = TRUE))) {
      v[riskli] <- paste0("'", v[riskli])
      df[[j]] <- v
    }
  }
  # Tek sütunda boş değer boş satır olur ve parça başında okunamaz. Tırnaklı yazılır.
  if (length(df) == 1L && anyNA(df[[1L]])) {
    v <- as.character(df[[1L]])
    v[is.na(v)] <- ""
    df[[1L]] <- v
  }
  df
}

# write.csv yerel kod sayfasından geçer (CP1254'te U+00DD harfi <U+00DD> olur). UTF-8 dışı
# oturumda metin hücreleri ve başlıklardaki ASCII dışı harfler \001HEX\002
# işaretine çevrilip tek geçişte yazılır, çıktıda UTF-8'e geri açılır.
.pk_csv_lines_utf8 <- function(df, utf8_yerel = isTRUE(l10n_info()[["UTF-8"]])) {
  yaz <- function(d) utils::capture.output(utils::write.csv(d, row.names = FALSE, na = ""))
  if (utf8_yerel) return(enc2utf8(yaz(df)))

  kodla <- function(x) {
    x <- enc2utf8(as.character(x))
    i <- which(!is.na(x) & grepl("[^\\x02-\\x7F]", x, perl = TRUE))
    x[i] <- vapply(x[i], function(h) {
      k <- utf8ToInt(h)
      paste(ifelse(k > 127L | k == 1L, sprintf("\001%X\002", k), intToUtf8(k, multiple = TRUE)),
            collapse = "")
    }, character(1), USE.NAMES = FALSE)
    x
  }
  # Sınıflı/matris sütunlar `.pk_csv_prepare()` ile önceden metne açılmıştır.
  for (j in seq_along(df)) {
    s <- df[[j]]
    if (is.factor(s)) s <- as.character(s)
    if (is.character(s)) df[[j]] <- kodla(s)
  }
  names(df) <- kodla(names(df))

  satirlar <- enc2utf8(yaz(df))
  i <- grep("\001", satirlar, fixed = TRUE)
  if (length(i)) {
    m <- gregexpr("\001[0-9A-F]+\002", satirlar[i], perl = TRUE)
    regmatches(satirlar[i], m) <- lapply(regmatches(satirlar[i], m), function(t) {
      intToUtf8(strtoi(substr(t, 2L, nchar(t) - 1L), 16L), multiple = TRUE)
    })
  }
  enc2utf8(satirlar)
}

#' UTF-8 BOM'lu CSV'yi PARÇA PARÇA yaz (tam kopya materyalize edilmez)
.pk_export_write_csv_bom <- function(path, df, chunk_rows = .PK_CSV_CHUNK_ROWS) {
  chunk_rows <- max(1L, suppressWarnings(as.integer(chunk_rows)))
  if (is.na(chunk_rows)) chunk_rows <- .PK_CSV_CHUNK_ROWS

  con <- file(path, open = "wb")
  on.exit(close(con), add = TRUE)
  writeBin(as.raw(c(0xEF, 0xBB, 0xBF)), con)

  yaz <- function(parca, basligi_yaz) {
    metin <- .pk_csv_lines_utf8(.pk_csv_prepare(parca))
    if (!basligi_yaz && length(metin)) metin <- metin[-1L]
    if (!length(metin)) return(invisible(NULL))
    writeBin(charToRaw(paste0(paste(metin, collapse = "\n"), "\n")), con)
    invisible(NULL)
  }

  toplam <- nrow(df)
  if (toplam == 0L) {
    yaz(df, TRUE)
    return(invisible(path))
  }

  bas <- 1L
  ilk <- TRUE
  while (bas <= toplam) {
    son <- min(bas + chunk_rows - 1L, toplam)
    yaz(df[bas:son, , drop = FALSE], ilk)
    ilk <- FALSE
    bas <- son + 1L
  }

  invisible(path)
}

# Dosyaya `digits` anlamlı basamakla yazılan sayı geri okunduğunda aynı mı?
#
# Basamaklı METNE çevirip karşılaştırmak sağlam dosyayı reddettiriyordu: son bit
# farkı metnin yuvarlama sınırına denk gelince iki metin ayrışır, hesaplanmış oran
# sütunlarında bu olağandır. Kesirli sayıda yalnızca o basamağın yuvarlama payı
# kabul edilir; dosyanın birebir taşıyabildiği tam sayı BİREBİR aynı olmalıdır.
.pk_export_numbers_match <- function(expected, actual, digits) {
  if (length(expected) != length(actual) || !identical(is.na(expected), is.na(actual))) return(FALSE)
  sonlu <- is.finite(expected)
  if (!identical(sonlu, is.finite(actual)) || !all(expected[!sonlu] == actual[!sonlu], na.rm = TRUE)) return(FALSE)
  b <- expected[sonlu]
  g <- actual[sonlu]
  # Yalnız farklı hücreler için yazıcının yuvarlamasını yeniden hesapla.
  fark <- b != g
  if (!any(fark)) return(TRUE)
  if (any(b[fark] == trunc(b[fark]))) return(FALSE)
  yuvarlak <- as.numeric(sprintf(paste0("%.", digits, "g"), b[fark]))
  gercek <- g[fark]
  if (digits == 15L) {
    # CSV yazıcısı sabit gösterimde ek basamak koruyabilir.
    kalan <- yuvarlak != gercek
    if (!any(kalan)) return(TRUE)
    alternatif <- chartr(",", ".", as.character(b[fark][kalan]))
    return(all(as.numeric(alternatif) == gercek[kalan]))
  }
  all(yuvarlak == gercek | (b[fark] != trunc(b[fark]) &
    abs(yuvarlak - gercek) <= .Machine$double.eps * abs(yuvarlak)))
}

# CSV yuvarlak yolculuğunda NA ile "" ayırt EDİLEMEZ (`na = ""` yazılır). Bu
# yüzden beklenen çerçeve de aynı sözleşmeye indirgenerek karşılaştırılır.
.pk_csv_expected_chr <- function(x) {
  ham <- as.character(x)
  ham[is.na(ham)] <- ""
  ham
}

#' Yazılan CSV parçasını geri okuyup doğrula
#'
#' Başlıklar BİREBİR karşılaştırılır (yeniden adlandırılmış/kaymış bir başlık
#' değerleri yanlış etiket altında sunar). Sayısal sütunlar sayısal olarak,
#' diğerleri metin olarak ve SIRA KORUNARAK karşılaştırılır.
pk_export_csv_verify <- function(path, expected) {
  if (!file.exists(path)) return(list(ok = FALSE, reason = "CSV dosyasi olusmadi."))
  if (!is.data.frame(expected)) {
    return(list(ok = FALSE, reason = "Karsilastirilacak cerceve yok."))
  }

  # DOĞRULAMA, GERÇEKTEN YAZILAN GÖSTERİMLE karşılaştırılır: formül öncüsü
  # etkisizleştirme ve matris açma yazımdaki gibi DİLİM BAŞINA yapılır
  # (bkz. `.pk_csv_prepare`); tam boyutlu ikinci bir kopya oluşturulmaz.

  # DOĞRULAMA BELLEK SINIRLIDIR (PARÇA PARÇA GERİ OKUMA).
  #
  # Eskiden tüm CSV parçası `read.csv(..., colClasses = "character")` ile
  # BİR KEREDE belleğe alınıyordu. Bu yol tam da XLSX'in bellek açısından
  # ağır bulunduğu sonuçlar için seçilir; hâlâ canlı olan kaynak/sonuç
  # çerçevelerinin ÜZERİNE çok büyük bir karakter çerçevesi eklemek, bellek
  # güvenliği için yönlendirilen isteği işçiyi tüketerek düşürebiliyordu.
  #
  # `read.csv()` AÇIK bir bağlantıdan `nrows` ile okurken KAYIT bazlı çalışır;
  # tırnak içine alınmış gömülü satır sonları doğru ayrıştırılır. Karşılaştırma
  # da aynı dilim üzerinde yapılır, böylece bellek parça boyutuyla sınırlıdır.
  karsilastir_dilim <- function(okunan, bek_dilim, sutun_adlari) {
    if (!identical(names(okunan), sutun_adlari)) {
      return("Sutun basliklari kaynakla ayni degil.")
    }
    for (i in seq_along(bek_dilim)) {
      bek <- bek_dilim[[i]]
      ger <- okunan[[i]]

      # `integer64` TAM ONDALIK METİN olarak karşılaştırılır.
      #
      # `bit64::integer64` `is.numeric()` denetimini GEÇER; iki tarafı da
      # `as.numeric()` ile çevirmek 2^53 üstünde AYNI yuvarlamayı uygular ve
      # DEĞİŞMİŞ bir kimlik "doğrulandı" sayılırdı. XLSX doğrulayıcısı
      # (`.pk_export_compare_column()`) zaten metin karşılaştırır; iki
      # doğrulayıcı TEK sözleşmeye bağlanır.
      if (inherits(bek, "integer64")) {
        bek_metin <- trimws(as.character(bek))
        bek_metin[is.na(bek_metin)] <- ""
        if (!identical(bek_metin, trimws(as.character(ger)))) {
          return(sprintf("'%s' sutununda tam sayi degeri degismis (integer64).",
                         sutun_adlari[i]))
        }
        next
      }

      if (is.numeric(bek)) {
        ger_sayi <- suppressWarnings(as.numeric(ger))
        bek_sayi <- as.numeric(bek)
        bos <- is.na(bek_sayi)
        if (!identical(bos, is.na(ger_sayi))) {
          return(sprintf("'%s' sutununda bos deger deseni degismis.", sutun_adlari[i]))
        }
        sonsuz_bek <- !bos & is.infinite(bek_sayi)
        sonsuz_ger <- !bos & is.infinite(ger_sayi)
        if (!identical(sonsuz_bek, sonsuz_ger) ||
            any(sonsuz_bek & (sign(bek_sayi) != sign(ger_sayi)))) {
          return(sprintf("'%s' sutununda sonsuz deger deseni degismis.", sutun_adlari[i]))
        }
        # `utils::write.csv()` sayıyı 15 anlamlı basamakla yazar.
        sonlu <- !bos & !sonsuz_bek
        if (!.pk_export_numbers_match(bek_sayi[sonlu], ger_sayi[sonlu], 15L)) {
          return(sprintf("'%s' sutununda sayisal deger degismis.", sutun_adlari[i]))
        }
        next
      }

      if (!identical(.pk_csv_expected_chr(bek), as.character(ger))) {
        return(sprintf("'%s' sutununda metin degeri degismis.", sutun_adlari[i]))
      }
    }
    NA_character_
  }

  tryCatch({
    beklenen_adlar <- names(.pk_csv_prepare(expected[0L, , drop = FALSE]))
    # Yerel koda çevrilmeden okunur, UTF-8 işaretlenir (CP1254'te harf kaybı olmaz).
    baglanti <- file(path, open = "r", encoding = "native.enc")
    on.exit(try(close(baglanti), silent = TRUE), add = TRUE)
    bas_satir <- readLines(baglanti, n = 1L, warn = FALSE)
    if (length(bas_satir)) {
      pushBack(sub("^\ufeff", "", bas_satir, useBytes = TRUE), baglanti, encoding = "bytes")
    }

    parca_satir <- .PK_CSV_CHUNK_ROWS
    # BOŞ SATIR ATLANMAZ: `write.csv(..., na = "")` TEK sütunlu bir sonuçta
    # değeri `NA` olan satır için BOŞ bir satır yazar; `read.csv()` varsayılan
    # `blank.lines.skip = TRUE` ile o satırı düşürür. Okunan satır sayısı
    # beklenenin altında kalıyor, `pk_export_csv_verify()` "Satir sayisi
    # uyusmuyor" diyor, geçerli dosya SİLİNİYOR ve kullanıcıya HİÇ dosya
    # gitmiyordu.
    ilk <- utils::read.csv(
      baglanti, nrows = parca_satir, header = TRUE,
      colClasses = "character", check.names = FALSE,
      na.strings = character(0), stringsAsFactors = FALSE,
      blank.lines.skip = FALSE, encoding = "UTF-8"
    )
    okunan <- ilk
    sutun_adlari <- names(ilk)

    if (ncol(okunan) != length(beklenen_adlar)) {
      return(list(ok = FALSE, reason = sprintf(
        "Sutun sayisi uyusmuyor: beklenen %d, okunan %d.", length(beklenen_adlar), ncol(okunan)
      )))
    }
    if (!identical(sutun_adlari, beklenen_adlar)) {
      return(list(ok = FALSE, reason = "Sutun basliklari kaynakla ayni degil."))
    }
    if (anyDuplicated(beklenen_adlar) > 0L) {
      return(list(ok = FALSE, reason = "Mukerrer sutun basligi: etiketler belirsiz."))
    }

    toplam_beklenen <- nrow(expected)
    okunan_toplam <- 0L

    repeat {
      okunan_satir <- nrow(okunan)
      if (okunan_satir > 0L) {
        if (okunan_toplam + okunan_satir > toplam_beklenen) {
          return(list(ok = FALSE, reason = sprintf(
            "Satir sayisi uyusmuyor: beklenen %d, okunan en az %d.",
            toplam_beklenen, okunan_toplam + okunan_satir
          )))
        }

        dilim <- .pk_csv_prepare(expected[(okunan_toplam + 1L):(okunan_toplam + okunan_satir), ,
                                          drop = FALSE])
        hata <- karsilastir_dilim(okunan, dilim, sutun_adlari)
        if (!is.na(hata)) return(list(ok = FALSE, reason = hata))

        okunan_toplam <- okunan_toplam + okunan_satir
      }

      if (okunan_satir < parca_satir) break

      # DOSYA SONUNDA YENİDEN OKUNMAZ.
      #
      # Beklenen satır sayısı tamamlandığında bir sonraki okuma bağlantının
      # SONUNDA yapılırdı. `read.table()` tükenmiş bir bağlantıda R sürümüne ve
      # sütun bilgisine göre "no lines available in input" hatası verebilir; bu
      # hata `tryCatch` tarafından yakalanıp GEÇERLİ bir CSV parçası "geri okuma
      # hatası" olarak reddedilirdi. Tetikleyici, parça satır sayısının
      # `.PK_CSV_CHUNK_ROWS` katı olmasıdır (varsayılan parça boyutu tam 20
      # katıdır). Fazladan içerik varsa AÇIKÇA raporlanır.
      if (okunan_toplam >= toplam_beklenen) {
        fazla <- tryCatch(readLines(baglanti, n = 1L, warn = FALSE),
                          error = function(e) character(0))
        if (length(fazla) && nzchar(trimws(fazla[1]))) {
          return(list(ok = FALSE, reason = sprintf(
            "Satir sayisi uyusmuyor: beklenen %d, dosyada fazladan satir var.",
            toplam_beklenen
          )))
        }
        break
      }

      okunan <- utils::read.csv(
        baglanti, nrows = parca_satir, header = FALSE,
        col.names = sutun_adlari, colClasses = "character", check.names = FALSE,
        na.strings = character(0), stringsAsFactors = FALSE,
        blank.lines.skip = FALSE, encoding = "UTF-8"
      )
      if (!nrow(okunan)) break
    }

    if (okunan_toplam != toplam_beklenen) {
      return(list(ok = FALSE, reason = sprintf(
        "Satir sayisi uyusmuyor: beklenen %d, okunan %d.", toplam_beklenen, okunan_toplam
      )))
    }

    list(ok = TRUE, reason = NULL)
  }, error = function(e) {
    list(ok = FALSE, reason = sprintf("CSV geri okuma hatasi: %s", conditionMessage(e)))
  })
}

# Tek bir CSV dosyası yaz + doğrula. Başarısızlıkta yarım dosya BIRAKILMAZ.
.pk_export_csv_emit <- function(dir, name, df, verify = TRUE) {
  yol <- file.path(dir, name)

  yazildi <- tryCatch({
    .pk_export_write_csv_bom(yol, df)
    TRUE
  }, error = function(e) {
    cat(sprintf("[PK_ANALIZ] CSV yazilamadi (%s): %s\n", name, conditionMessage(e)))
    FALSE
  })

  if (!yazildi) {
    if (exists("safe_unlink_if_exists", mode = "function", inherits = TRUE)) {
      safe_unlink_if_exists(yol)
    }
    return(list(ok = FALSE, reason = "CSV yazilamadi.", path = yol))
  }

  if (isTRUE(verify)) {
    dogrulama <- pk_export_csv_verify(yol, df)
    if (!isTRUE(dogrulama$ok)) {
      if (exists("safe_unlink_if_exists", mode = "function", inherits = TRUE)) {
        safe_unlink_if_exists(yol)
      }
      return(list(ok = FALSE, reason = dogrulama$reason, path = yol))
    }
  }

  list(ok = TRUE, reason = NULL, path = yol)
}

#' CSV yedeğini EKSİKSİZ üret (hepsi ya da hiçbiri) + denetim yan dosyaları
#'
#' XLSX artefaktı `Ozet` ve `Bilgi` sayfalarını taşır. Yedek yalnızca ham veri
#' parçalarını yazsaydı indirilen/paylaşılan dosya hangi popülasyonu ve hangi
#' filtreleri temsil ettiğini kaybederdi; bu yüzden aynı iki içerik yan dosya
#' olarak yazılır.
#'
#' @param body Yüzde sözleşmesi CSV için hazırlanmış (ölçeklenmemiş) gövde.
#' @return `list(ok=, files=, reason=)`
#' @param transform İSTEĞE BAĞLI, parça başına uygulanan saf dönüşüm. `NULL`
#'   ise `body` zaten hazırlanmış kabul edilir (eski davranış). Verildiğinde
#'   `body` HAM çerçevedir ve dönüşüm her dilime AYRI uygulanır; böylece tam
#'   boyutlu ikinci bir kopya hiç oluşturulmaz.
#' @param stop_check İSTEĞE BAĞLI iptal/son tarih kapısı; PARÇALAR ARASINDA
#'   yoklanır.
pk_export_csv_bundle <- function(dir, base_name, plan, body,
                                 summary_sheet = NULL, info_sheet = NULL,
                                 transform = NULL, stop_check = NULL) {
  dosyalar <- list()
  uretilenler <- character(0)
  tamamlandi <- FALSE

  # PARÇASIZ PLAN BAŞARILI SAYILMAZ (PR #719 incelemesi, P3).
  #
  # `pk_export_plan()` `status = "empty"` ya da `"refuse"` durumunda
  # `parts = list()` döner. Döngü hiç çalışmaz, parça sayısı denetimi (0 == 0)
  # geçer ve fonksiyon YALNIZCA `Ozet`/`Bilgi` yan dosyalarını yazıp
  # `ok = TRUE` dönerdi: kullanıcı veri İÇERMEYEN bir "başarılı" dışa aktarım
  # alırdı. XLSX çağıranı bu durumları şu an önceden süzüyor; kapı burada da
  # açık kalmamalıdır.
  if (!length(plan$parts %||% list())) {
    return(list(ok = FALSE, files = list(),
                reason = sprintf("Dışa aktarım planı parça içermiyor (%s).",
                                 as.character(plan$status %||% "?")[1])))
  }

  geri_al <- function(reason) {
    if (exists("safe_unlink_if_exists", mode = "function", inherits = TRUE)) {
      for (y in uretilenler) safe_unlink_if_exists(y)
    }
    list(ok = FALSE, files = list(), reason = reason)
  }

  # İSTİSNA DA YARIM PAKET BIRAKAMAZ.
  #
  # `geri_al()` yalnızca DÖNÜŞ yollarında çalışır. `transform()` ya da
  # `pk_export_neutralize_csv()` hata fırlattığında yığın `geri_al()`i ATLAYARAK
  # çözülüyor, çağıran tarafta hata `ok = FALSE`a çevriliyor ve o ana kadar
  # yazılmış RLS süzülmüş CSV parçaları çalışma dizininde SAHİPSİZ kalıyordu:
  # `.pk_export_track_artifact()` de yalnızca başarı yolunda çağrılır.
  on.exit({
    if (!isTRUE(tamamlandi) &&
        exists("safe_unlink_if_exists", mode = "function", inherits = TRUE)) {
      for (y in uretilenler) try(safe_unlink_if_exists(y), silent = TRUE)
    }
  }, add = TRUE)

  # İPTAL/SON TARİH PARÇALAR ARASINDA YOKLANIR.
  #
  # Eskiden kapı yalnızca tüm paket üretildikten SONRA yoklanıyordu; büyük ama
  # izinli bir dışa aktarım Durdur'a ya da mutlak son tarihe rağmen her parçayı
  # yazıp geri okumaya devam ediyor, senkron geri düşmede tüm oturumları
  # bloke ediyordu.
  durduruldu <- function() {
    is.function(stop_check) && isTRUE(tryCatch(stop_check(), error = function(e) FALSE))
  }

  for (parca in plan$parts) {
    if (durduruldu()) return(geri_al("Dışa aktarım durduruldu."))

    alt <- body[parca$ordinals, , drop = FALSE]
    rownames(alt) <- NULL
    attr(alt, "pk_source_columns") <- NULL
    # Dönüşüm PARÇA BAŞINA uygulanır: yüzde/etiket hazırlığı yalnızca
    # metadata'ya bağlıdır, dolayısıyla dilim dilim uygulamak tüm çerçeveyi
    # dönüştürüp bölmekle AYNI sonucu verir ve ikinci tam kopyayı önler.
    if (is.function(transform)) alt <- transform(alt)
    alt <- pk_export_neutralize_csv(alt)

    ad <- .pk_export_filename(base_name, "csv", parca$index, length(plan$parts))
    sonuc <- .pk_export_csv_emit(dir, ad, alt)
    if (!isTRUE(sonuc$ok)) {
      return(geri_al(sprintf("CSV parcasi dogrulanamadi (%s): %s", ad,
                             as.character(sonuc$reason %||% "?")[1])))
    }

    uretilenler <- c(uretilenler, sonuc$path)
    dosyalar[[length(dosyalar) + 1L]] <- list(
      path = sonuc$path, name = ad, rows = parca$rows, cols = ncol(alt), format = "csv",
      part = if (length(plan$parts) > 1L) sprintf("bölüm %d", as.integer(parca$index))
    )
  }

  if (length(dosyalar) != length(plan$parts)) {
    return(geri_al("CSV parca sayisi plan ile uyusmuyor."))
  }

  # Denetim bağlamı: XLSX'teki `Ozet`/`Bilgi` ile aynı içerik.
  yan_dosyalar <- list(Ozet = summary_sheet, Bilgi = info_sheet)
  for (etiket in names(yan_dosyalar)) {
    df <- yan_dosyalar[[etiket]]
    if (!is.data.frame(df)) next

    ad <- .pk_export_filename(paste0(base_name, "_", etiket), "csv")
    sonuc <- .pk_export_csv_emit(dir, ad, pk_export_neutralize_csv(df))
    if (!isTRUE(sonuc$ok)) {
      return(geri_al(sprintf("Denetim yan dosyasi yazilamadi (%s): %s", etiket,
                             as.character(sonuc$reason %||% "?")[1])))
    }

    uretilenler <- c(uretilenler, sonuc$path)
    dosyalar[[length(dosyalar) + 1L]] <- list(
      path = sonuc$path, name = ad, rows = nrow(df), cols = ncol(df), format = "csv",
      part = if (identical(etiket, "Ozet")) PK_EXPORT_SUMMARY_SHEET else PK_EXPORT_INFO_SHEET
    )
  }

  tamamlandi <- TRUE
  list(ok = TRUE, files = dosyalar, reason = NULL)
}
