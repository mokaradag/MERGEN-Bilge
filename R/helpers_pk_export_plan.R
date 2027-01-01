# ==============================================================================
# Dosya Yolu: R/helpers_pk_export_plan.R
# Açıklama: Excel/CSV dışa aktarımının SAF karar katmanı (master plan §5.9).
#
#           Burada dosya yazılmaz; yalnızca "ne yazılacağı" kararlaştırılır:
#             * kararlı satır sırası (`.pk_export_row_id`) ve parça bölmesi,
#             * parça tavanının aşıldığı durumda AÇIK RET (sessiz kırpma YOK),
#             * yazıcıya özgü yüzde sözleşmesi (biçimli ve düz yazım),
#             * CSV'ye özgü formül etkisizleştirme (yalnızca KARAKTER sütunlar),
#             * `Bilgi` ve `Özet` sayfalarının içeriği.
#
#           Yüzde sözleşmesi kritiktir: Excel'in `0.0%` biçimi saklanan değeri
#           100 ile ÇARPAR. Yüzde-puan olarak saklanan 61,3 bu biçimle
#           **%6130,0** görünür — yönetim raporuna giden bir dosyada iki
#           büyüklük mertebesi hata. İki yol da sayısaldır ve ikisi de bu hatayı
#           üretemez:
#             düz yazım     : 61.3 saklanır, başlık "... (%)"
#             biçimli yazım : 0.613 saklanır + `0.0%` stili, başlık "..."
#
#           `Bilgi` sayfasına RLS ÖNCESİ satır sayısı ASLA yazılmaz; yalnızca
#           yetkili popülasyon ve filtre sonrası popülasyon yer alır.
#
#           Dosya bilerek SAFTIR: Shiny/reactive/DB/ağ/LLM bağımlılığı yoktur.
# ==============================================================================

PK_EXPORT_ROW_ID <- ".pk_export_row_id"
PK_EXPORT_SUMMARY_SHEET <- "Özet"
PK_EXPORT_INFO_SHEET <- "Bilgi"

.pk_export_cfg <- function(key, query_meta = NULL, fallback) {
  if (!exists("pk_config_resolve", mode = "function", inherits = TRUE)) return(fallback)
  tryCatch(pk_config_resolve(key, query_meta = query_meta), error = function(e) fallback)
}

#' Sayfa adını Excel kurallarına indirge (<=31 karakter, yasak karakter yok)
#'
#' Türkçe karakterler sayfa adında SERBESTTİR; yalnızca Excel'in reddettiği
#' `[ ] : * ? / \` karakterleri ve tek tırnak temizlenir.
pk_export_sheet_name <- function(base, index = NULL) {
  ad <- as.character(base %||% "Veri")[1]
  if (is.na(ad) || !nzchar(trimws(ad))) ad <- "Veri"

  ad <- gsub("[\\[\\]:*?/\\\\]", " ", ad, perl = TRUE)
  ad <- gsub("'", " ", ad, fixed = TRUE)
  ad <- trimws(gsub("[[:space:]]+", " ", ad))
  if (!nzchar(ad)) ad <- "Veri"

  ek <- if (is.null(index)) "" else sprintf("_%03d", as.integer(index))
  kalan <- 31L - nchar(ek)
  if (nchar(ad) > kalan) ad <- substr(ad, 1L, kalan)

  paste0(ad, ek)
}

.pk_export_count <- function(n) {
  format(n, scientific = FALSE, big.mark = ".", decimal.mark = ",")
}

#' Kararlı satır sırası ata
#'
#' Sıra numarası, tam yetkili+filtreli çerçeve üzerinde verilir ve parça
#' bölmesini deterministik yapar. MEŞRU MÜKERRER SATIRLAR KORUNUR; hiçbir
#' aşamada tekilleştirme yapılmaz.
pk_export_row_ordinals <- function(data) {
  if (!is.data.frame(data)) return(integer(0))
  seq_len(nrow(data))
}

#' Parça planı: tam aktarım, çok parçalı aktarım veya AÇIK RET
#'
#' @return `list(status = "ok"|"refuse", parts=, total_rows=, message=)`
pk_export_plan <- function(data, base_name = "Veri", query_meta = NULL,
                           max_rows = NULL, max_parts = NULL) {
  toplam <- if (is.data.frame(data)) nrow(data) else 0L

  # SIFIR UZUNLUKLU AÇIK DEĞER VARSAYILANA DÜŞER (PR #719 inceleme, P3): `%||%`
  # yalnızca `NULL` yakalar, bu yüzden `integer(0)`/`character(0)` bir tavan
  # `as.integer()` sonrası `integer(0)` kalıyor ve `if (is.na(...))` "argument is
  # of length zero" ile TÜM dışa aktarım planını TİPSİZ bir R hatasıyla
  # düşürüyordu. Çok ögeli bir değer de skalere indirilir.
  .tavan <- function(deger, varsayilan) {
    ham <- suppressWarnings(as.integer(deger)[1])
    if (length(ham) != 1L || is.na(ham) || ham < 1L) as.integer(varsayilan) else ham
  }
  max_rows <- .tavan(max_rows %||% .pk_export_cfg("MERGEN_PK_EXPORT_MAX_ROWS", query_meta, 100000L), 100000L)
  max_parts <- .tavan(max_parts %||% .pk_export_cfg("MERGEN_PK_EXPORT_MAX_PARTS", query_meta, 20L), 20L)

  if (toplam == 0L) {
    return(list(status = "empty", parts = list(), total_rows = 0L, max_rows = max_rows,
                message = "Dosyaya aktarılacak kayıt bulunamadı."))
  }

  parca_sayisi <- as.integer(ceiling(toplam / max_rows))

  if (parca_sayisi > max_parts) {
    return(list(
      status = "refuse", parts = list(), total_rows = toplam, max_rows = max_rows,
      message = sprintf(paste0(
        "Sonuç %s kayıt içeriyor ve dosya sınırını (%s kayıt) aşıyor. Sorunuza bir ",
        "tarih aralığı ya da proje ekleyerek yeniden deneyebilirsiniz."
      ), .pk_export_count(toplam), .pk_export_count(as.numeric(max_parts) * max_rows))
    ))
  }

  parcalar <- lapply(seq_len(parca_sayisi), function(i) {
    bas <- (i - 1L) * max_rows + 1L
    son <- min(i * max_rows, toplam)
    list(
      index = i,
      from = bas,
      to = son,
      rows = son - bas + 1L,
      ordinals = bas:son,
      sheet = if (parca_sayisi == 1L) {
        pk_export_sheet_name(base_name)
      } else {
        pk_export_sheet_name(base_name, i)
      }
    )
  })

  list(status = "ok", parts = parcalar, total_rows = toplam, max_rows = max_rows,
       message = NULL)
}

#' Yazıcıya özgü yüzde hazırlığı (§5.9 madde 2)
#'
#' @param formatted `TRUE` ise biçimli yazım (kesir + `0.0%` stili),
#'   `FALSE` ise düz yazım (yüzde-puan + "(%)" başlığı).
pk_export_prepare_percent <- function(data, meta = list(), formatted = FALSE) {
  if (!is.data.frame(data) || !ncol(data)) {
    return(list(data = data, headers = character(0), percent_columns = character(0),
                notes = character(0)))
  }

  sutun_meta <- if (is.list(meta) && is.list(meta$column_meta)) meta$column_meta else list()
  basliklar <- names(data)
  yuzde_sutunlari <- character(0)
  notlar <- character(0)

  for (i in seq_along(names(data))) {
    sutun <- names(data)[i]
    cmeta <- sutun_meta[[sutun]]
    if (!is.list(cmeta)) next

    birim <- as.character(cmeta$unit %||% "")[1]
    if (is.na(birim) || !identical(birim, "%")) next
    if (!is.numeric(data[[sutun]])) next

    etiket <- as.character(cmeta$label %||% sutun)[1]
    olcek <- as.character(cmeta$percent_scale %||% "")[1]

    if (!olcek %in% c("points", "fraction")) {
      # percent_scale beyan edilmemiş: DEĞER ÖLÇEKLENMEZ. Ölçeği tahmin etmek
      # tam da %6130,0 hatasını üreten davranıştır.
      basliklar[i] <- sprintf("%s (%%)", etiket)
      notlar <- c(notlar, sprintf(
        "'%s' sutunu icin percent_scale beyan edilmemis; deger olceklenmeden yazildi.",
        sutun
      ))
      next
    }

    yuzde_sutunlari <- c(yuzde_sutunlari, sutun)

    if (isTRUE(formatted)) {
      if (identical(olcek, "points")) data[[sutun]] <- data[[sutun]] / 100
      basliklar[i] <- etiket
    } else {
      if (identical(olcek, "fraction")) data[[sutun]] <- data[[sutun]] * 100
      basliklar[i] <- sprintf("%s (%%)", etiket)
    }
  }

  list(data = data, headers = basliklar, percent_columns = yuzde_sutunlari, notes = notlar)
}

#' CSV yedeğinde formül benzeri METİN değerleri etkisizleştir (§5.9 madde 8)
#'
#' GERİYE DÖNÜK UYUMLU AD. Tek gerçek gövde `pk_export_csv_neutralize()`
#' içindedir (`R/helpers_pk_export_csv.R`); burada YALNIZCA ona devredilir.
#'
#' Eskiden bu dosyada ikinci, AYRI bir gövde vardı ve iki kural birbirinden
#' sapıyordu: buradaki `grepl("^[=+@\\-\t\r]", ...)` öncü BOŞLUĞU görmüyor
#' (`" =1+1"` etkisizleştirilmiyordu; oysa elektronik tablo öncü boşluğu atıp
#' `=` ile karşılaşır) ve zararsız `"\tmetin"` değerini gereksiz yere
#' etkisizleştiriyordu. Kanonik gövde öncü boşluk/sekme/satır başını KIRPIP
#' ilk GERÇEK karaktere bakar; bu hem daha doğru hem de yazım ile doğrulamanın
#' AYNI gösterimi kullanmasını garanti eder.
#'
#' Kanonik gövde yüklenmemişse SESSİZCE ZAYIF bir kurala düşmek yerine
#' AÇIKÇA durulur: yanlış etkisizleştirme bir güvenlik sınırıdır.
pk_export_neutralize_csv <- function(data) {
  if (!exists("pk_export_csv_neutralize", mode = "function", inherits = TRUE)) {
    stop("pk_export_csv_neutralize bulunamadı: R/helpers_pk_export_csv.R yüklenmeli.",
         call. = FALSE)
  }
  pk_export_csv_neutralize(data)
}

#' `Bilgi` sayfası içeriği
#'
#' RLS ÖNCESİ satır sayısı BURAYA YAZILMAZ (§5.9 madde 5). Kapsamlı kullanıcı
#' için "yetkili popülasyon" ve "filtre sonrası" yeterlidir; yetkisi dışındaki
#' satır sayısı korunan bilgidir.
pk_export_info_sheet <- function(context = list(), plan = list()) {
  context <- if (is.list(context)) context else list()

  filtreler <- context$filters %||% list()
  filtre_metni <- vapply(filtreler, function(f) {
    # LİSTE OLMAYAN GİRDİDE `$` HATA FIRLATIR; ham hata dışa aktarımı düşürürdü.
    if (!is.list(f)) return(as.character(f)[1])
    sprintf("%s %s: %s", as.character(f$column %||% "?")[1],
            as.character(f$operation %||% "exact_match")[1],
            paste(as.character(f[["values"]] %||% f[["value"]] %||% ""), collapse = ", "))
  }, character(1))
  # Bağlaç, maskeyi kuran kuralla aynıdır: `or` yaprağı aynı sütundaki açık parçaya
  # katılır, diğerleri yeni parça başlatır. Parçalar VE ile bağlanır.
  if (length(filtre_metni) > 1L && !isTRUE(attr(filtreler, "nested"))) {
    al <- function(ad) vapply(filtreler, function(f) as.character((if (is.list(f)) f[[ad]]) %||% NA)[1], character(1))
    grup <- factor(al("column"), exclude = NULL)
    grup <- factor(grup, levels = unique(grup), exclude = NULL)
    filtre_metni <- vapply(split(seq_along(filtre_metni), grup), function(i) {
      parca <- cumsum(c(TRUE, !al("logic")[i[-1]] %in% "or"))
      metin <- tapply(filtre_metni[i], parca, paste, collapse = " VEYA ")
      cok <- length(metin) > 1L & tabulate(parca) > 1L
      metin[cok] <- paste0("(", metin[cok], ")")
      paste(metin, collapse = " VE ")
    }, character(1), USE.NAMES = FALSE)
  }

  bolumler <- if (identical(plan$status, "ok") && length(plan$parts) > 0L) {
    paste(vapply(plan$parts, function(p) p$sheet, character(1)), collapse = ", ")
  }

  # Türkçe adlar argüman adı değil METİNDİR: argüman adı kod sayfasına çevrilir.
  alanlar <- list(
    list("Analiz", context$query_name),
    list("Analiz kimliği", context$query_id),
    list("Hazırlanma zamanı", format((context$timestamp %||% Sys.time())[1], "%d.%m.%Y %H:%M:%S")),
    list("Kullanıcı", context$username),
    list("Uygulanan filtreler", if (length(filtre_metni)) paste(filtre_metni, collapse = "; ") else "Yok"),
    list("Yetkiniz dâhilindeki kayıt", context$authorized_rows),
    list("Yetki kapsamı", context$rls_scope),
    list("Eşleşen değerler", paste(context$resolved_values, collapse = ", ")),
    list("Filtre sonrası kayıt", context$filtered_rows),
    list("Veri sayfaları", bolumler),
    list("Not", context$note)
  )
  # Bilinmeyen alan yer tutucuyla değil hiç yazılmaz.
  degerler <- vapply(alanlar, function(a) as.character(a[[2]] %||% NA_character_)[1], character(1))
  dolu <- !is.na(degerler) & nzchar(degerler)
  stats::setNames(
    data.frame(vapply(alanlar, `[[`, character(1), 1L)[dolu], degerler[dolu], stringsAsFactors = FALSE),
    c("Alan", "Değer")
  )
}

#' `Özet` sayfası içeriği: R'nin hesapladığı ve değeri olan olgular
pk_export_summary_sheet <- function(packet) {
  # `value` sonlu gözlem yoksa `numeric(0)`, bazı olgularda çok ögeli olabilir.
  olgular <- Filter(function(o) {
    is.list(o) && (length(o$value) == 1L && is.numeric(o$value) ||
      !is.null(o$status) && !identical(o$status, "ok") && !length(o$value))
  }, packet$facts %||% list())
  metin <- function(al) vapply(olgular, function(o) as.character(al(o) %||% "")[1], character(1))

  tablo <- stats::setNames(data.frame(
    metin(function(o) o$label %||% o$column),
    metin(function(o) pk_fact_aggregation_label(o$aggregation)),
    vapply(olgular, function(o) as.numeric(o$value)[1], numeric(1)),
    metin(function(o) o$unit),
    vapply(olgular, function(o) suppressWarnings(as.integer(o$n_finite %||% NA_integer_)[1]), integer(1)),
    stringsAsFactors = FALSE
  ), c("Ölçü", "Hesap", "Değer", "Birim", "Kayıt sayısı"))
  durum <- metin(function(o) o$status)
  if (any(nzchar(durum) & durum != "ok")) {
    tablo$Durum <- durum
    tablo[["Gerekçe"]] <- metin(function(o) o$note)
  }
  basamak <- suppressWarnings(as.integer(metin(function(o) o$decimals)))
  basamak <- unique(basamak[is.finite(tablo[[3L]])])
  if (length(basamak) == 1L && !is.na(basamak)) attr(tablo, "pk_ondalik") <- basamak
  tablo
}

# Elektronik tablo yazıcıları boş metni ve eksik değeri AYNI boş hücre olarak
# saklar; geri okuyucu ikisini de `NA` verir. Sözleşme bu yüzden "boş <-> boş"
# eşdeğerliğidir. Beklenen `NA` iken okunanın `"NA"` METNİ olması ise eşdeğer
# DEĞİLDİR; eski `paste()` tabanlı anahtar bu ayrımı kaybediyordu.
.pk_export_blank <- function(x) {
  if (is.character(x)) return(is.na(x) | !nzchar(x))
  is.na(x)
}

# Tek bir sütunu TİPİYLE BİRLİKTE ve SIRA KORUNARAK karşılaştırır. Hata varsa
# Türkçe gerekçe, yoksa NULL döner.
.pk_export_compare_column <- function(bek, ger, ad) {
  bek_bos <- unname(.pk_export_blank(bek))
  ger_bos <- unname(.pk_export_blank(ger))

  if (!identical(bek_bos, ger_bos)) {
    return(sprintf("'%s' sutununda bos hucre deseni degismis.", ad))
  }
  # Tüm hücreler boşsa okuyucu sütun tipini düşürebilir; bu meşru bir yuvarlak
  # yolculuk artefaktıdır ve tip karşılaştırması yapılmaz.
  if (all(bek_bos)) return(NULL)

  dolu <- !bek_bos

  # `integer64` TAM ONDALIK METİN olarak karşılaştırılır.
  #
  # XLSX yazıcısı bu sütunu `double`a çevirir ve 2^53 üstü değeri YUVARLAR;
  # doğrulayıcı da BEKLENEN sütuna AYNI `as.numeric()`i uyguladığı için iki
  # taraf aynı biçimde bozuluyor ve bozuk çalışma kitabı "doğrulandı" sayılıp
  # tam-CSV yedeğine düşülmüyordu.
  if (inherits(bek, "integer64") || inherits(ger, "integer64")) {
    b <- trimws(as.character(bek))[dolu]
    # GERİ OKUNAN SAYISAL DEĞER BİLİMSEL GÖSTERİMLE METNE ÇEVRİLMEZ.
    #
    # XLSX geri okuması `integer64` sütununu sıradan `double` olarak döndürür ve
    # `as.character(1e15)` R'de `"1e+15"` üretir. Beklenen taraf `integer64`
    # olduğu için `"1000000000000000"` metnini verir; iki taraf DEĞİŞMEMİŞ
    # olmasına rağmen eşleşmez, doğrulama başarısız olur ve geçerli bir çalışma
    # kitabı gereksiz yere CSV yedeğine düşerdi.
    g <- if (is.numeric(ger) && !inherits(ger, "integer64")) {
      trimws(format(ger[dolu], scientific = FALSE, trim = TRUE, digits = 22L))
    } else {
      trimws(as.character(ger))[dolu]
    }
    # Elektronik tablo geri okuması ondalık kuyruk ekleyebilir ("42" -> "42.0").
    g <- sub("\\.0+$", "", g)
    b <- sub("\\.0+$", "", b)
    if (!identical(b, g)) {
      return(sprintf("'%s' sutununda tam sayi degeri degismis (integer64).", ad))
    }
    return(NULL)
  }

  if (is.numeric(bek)) {
    if (!is.numeric(ger)) {
      return(sprintf("'%s' sutunu sayisal degil metin olarak yazilmis.", ad))
    }
    b <- as.numeric(bek)[dolu]
    g <- as.numeric(ger)[dolu]
    # Çalışma kitabı sayıyı 16 anlamlı basamakla saklar.
    if (!.pk_export_numbers_match(b, g, 16L)) {
      return(sprintf("'%s' sutununda sayisal deger degismis.", ad))
    }
    return(NULL)
  }

  if (inherits(bek, "Date")) {
    if (!(inherits(ger, "Date") || inherits(ger, "POSIXt"))) {
      return(sprintf("'%s' sutunu tarih olarak yazilmamis.", ad))
    }
    if (!identical(format(as.Date(bek))[dolu],
                   format(as.Date(ger, tz = "UTC"))[dolu])) {
      return(sprintf("'%s' sutununda tarih degeri degismis.", ad))
    }
    return(NULL)
  }

  if (inherits(bek, "POSIXt")) {
    if (!inherits(ger, "POSIXt")) {
      return(sprintf("'%s' sutunu zaman damgasi olarak yazilmamis.", ad))
    }
    # ALT SANİYE HASSASİYETİ DE KARŞILAŞTIRILIR — AMA DUVAR SAATİ ÜZERİNDEN.
    #
    # `%H:%M:%S` biçimi SQL Server `datetime2` değerlerinde milisaniyeyi ATAR:
    # `12:34:56.100` ile `12:34:56.900` aynı görünür ve milisaniyeyi kaydıran/
    # kırpan bir XLSX gidiş dönüşü "sadık" raporlanırdı.
    #
    # Ancak HAM AN (`as.numeric()`) karşılaştırması SAAT DİLİMİNE bağlıdır:
    # yazıcılar duvar saatini saat dilimi bilgisi OLMADAN saklar, `readxl` ise
    # okunan değeri UTC olarak döndürür. Beklenen sütun UTC dışı bir saat
    # dilimindeyse iki an UTC farkı kadar ayrışır, tolerans aşılır ve SADIK bir
    # çalışma kitabı CSV yedeğine düşürülürdü. Bu yüzden iki taraf da KENDİ
    # saat diliminde biçimlenip UTC'de yeniden okunur: karşılaştırma duvar
    # saati üzerinden, alt saniye hassasiyeti KORUNARAK yapılır.
    duvar_saati <- function(x) {
      suppressWarnings(as.numeric(as.POSIXct(
        format(x, format = "%Y-%m-%d %H:%M:%OS6"),
        tz = "UTC"
      )))
    }
    bek_an <- duvar_saati(bek)[dolu]
    ger_an <- duvar_saati(ger)[dolu]
    if (length(bek_an) != length(ger_an) ||
        any(is.na(bek_an) != is.na(ger_an)) ||
        # Okuyucu milisaniyeye YUVARLAR (en çok 0,5 ms); pay mikrosaniyelik
        # `datetime2` değerini reddettirmez, 1 ms'lik kaymayı yine yakalar.
        any(abs(bek_an - ger_an) > 6e-4, na.rm = TRUE)) {
      return(sprintf("'%s' sutununda zaman damgasi degismis.", ad))
    }
    return(NULL)
  }

  if (is.logical(bek)) {
    if (!is.logical(ger)) return(sprintf("'%s' sutunu mantiksal yazilmamis.", ad))
    if (!identical(bek[dolu], ger[dolu])) {
      return(sprintf("'%s' sutununda mantiksal deger degismis.", ad))
    }
    return(NULL)
  }

  if (is.numeric(ger)) {
    return(sprintf("'%s' sutunu metin yerine sayi olarak yazilmis.", ad))
  }
  if (!identical(as.character(bek)[dolu], as.character(ger)[dolu])) {
    return(sprintf("'%s' sutununda metin degeri degismis.", ad))
  }

  NULL
}

#' Yazılan parçayı kaynak parçayla karşılaştır (mükerrer satırları KORUYARAK)
#'
#' Karşılaştırma SIRA ve TİP KORUNARAK yapılır. Sıralanmış çoklu-küme
#' karşılaştırması satırların herhangi bir permütasyonunu geçirirdi; oysa sıra
#' sıralamalı/kronolojik sorgu sonuçlarında anlam taşır ve ters çevrilmiş bir
#' sıralama "doğrulanmış" diye sunulamaz. Meşru mükerrer satırlar korunur;
#' hiçbir aşamada tekilleştirme yapılmaz.
pk_export_verify_multiset <- function(expected, actual) {
  if (!is.data.frame(expected) || !is.data.frame(actual)) {
    return(list(ok = FALSE, reason = "Karsilastirilacak cerceve yok."))
  }
  if (nrow(expected) != nrow(actual)) {
    return(list(ok = FALSE, reason = sprintf(
      "Satir sayisi uyusmuyor: beklenen %d, okunan %d.", nrow(expected), nrow(actual)
    )))
  }
  if (ncol(expected) != ncol(actual)) {
    return(list(ok = FALSE, reason = sprintf(
      "Sutun sayisi uyusmuyor: beklenen %d, okunan %d.", ncol(expected), ncol(actual)
    )))
  }

  # Başlıklar da doğrulanır: yeniden adlandırılmış/kaymış bir başlık, değerler
  # eşleşse bile kullanıcıya YANLIŞ ETİKET altında veri sunar.
  if (!identical(names(expected), names(actual))) {
    return(list(ok = FALSE, reason = "Sutun basliklari kaynakla ayni degil."))
  }
  if (anyDuplicated(names(expected)) > 0L) {
    return(list(ok = FALSE, reason = "Mukerrer sutun basligi: etiketler belirsiz."))
  }

  if (!nrow(expected)) return(list(ok = TRUE, reason = NULL))

  for (i in seq_along(expected)) {
    hata <- .pk_export_compare_column(expected[[i]], actual[[i]], names(expected)[i])
    if (!is.null(hata)) return(list(ok = FALSE, reason = hata))
  }

  list(ok = TRUE, reason = NULL)
}

# XLSX yolunun tahmini bayt tavanı (bayt cinsinden).
#
# `object.size()` çerçeveyi KOPYALAMAZ; yalnızca yürür. Geçici kopya payı
# çarpanı burada uygulanır: XLSX yolu normalleştirilmiş bir kopya ve onun
# yanında çalışma kitabı kurar.
.pk_export_byte_ceiling <- function(query_meta = NULL) {
  mb <- if (!exists("pk_config_resolve", mode = "function", inherits = TRUE)) {
    128L
  } else {
    tryCatch(
      pk_config_resolve("MERGEN_PK_EXPORT_MAX_BYTES_MB", query_meta = query_meta),
      error = function(e) 128L
    )
  }
  mb <- suppressWarnings(as.integer(mb))
  if (length(mb) != 1L || is.na(mb) || mb < 1L) mb <- 128L
  as.numeric(mb) * 1024 * 1024
}
