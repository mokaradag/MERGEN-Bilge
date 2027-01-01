# ==============================================================================
# Dosya Yolu: R/helpers_pk_packet_keys.R
# Açıklama: Paket gruplama ANAHTARI ve grup ETİKETİ üreten saf yardımcılar.
#
#           NEDEN AYRI DOSYA: `R/helpers_pk_analysis_packet.R` bakım
#           ratchet'inin satır tavanındadır (global 796 satır). Anahtar/etiket
#           üretimi kendi başına bütün bir sorumluluktur: birleşik anahtarın
#           ENJEKTİF olması, boş metnin `NA` sayılması ve etiketin anahtarla
#           AYNI ayrımı koruması köken doğrulamasının doğruluk sınırıdır.
#
#           Dosya saftır: Shiny/reaktif/DB/ağ bağımlılığı YOKTUR ve işçi
#           sürecinde çalışabilir. Kaynak manifesti bu dosyayı
#           `helpers_pk_analysis_packet.R` dosyasından ÖNCE yükler.
# ==============================================================================

# Boş/yalnızca boşluk metin, SQL sonuçlarında yaygın bir "eksik" biçimidir.
# `NA` sayılmazsa kapsama raporu eksikliği olduğundan az gösterir ve boş dize
# kategorik dağılımda gerçek (çoğu zaman ilk sıradaki) bir değer olur.
.pk_blank_to_na <- function(x) {
  # FAKTOR SUTUNU DA METINDIR: seviye olarak saklanan bos/bosluk degeri `pk_packet_categorical()` icinde NA sayilirken kapsama raporunda DOLU gorunuyor, ayni sutun icin IKI CELISKILI sayi yayimlaniyordu.
  if (is.factor(x)) x <- as.character(x)
  if (!is.character(x)) return(x)
  x[!is.na(x) & !nzchar(trimws(x))] <- NA_character_
  x
}

# Tarihten sonra gelen saatin gün başına göre saniyesi (UTC farkı düşülmüş).
# Saniye, kesir ve fark isteğe bağlıdır. Saat yoksa ya da bir bileşen aralık
# dışındaysa `NA` döner.
.pk_saat_saniyesi <- function(x) {
  x <- trimws(x)
  u <- unique(x)
  # Bileşen, ayrıştırılıp yeniden yazıldığında aynı metni vermelidir.
  oku <- function(metin, bicim) {
    t <- strptime(metin, bicim, tz = "UTC")
    ifelse(!is.na(t) & format(t, bicim) == metin & t$sec < 60, t$hour * 3600 + t$min * 60 + t$sec, NA_real_)
  }
  sonuc <- ifelse(substr(u, 11L, 11L) %in% c(" ", "T"), oku(substr(u, 12L, 16L), "%H:%M"), NA_real_)
  kalan <- substring(u, 17L)
  saniyeli <- startsWith(kalan, ":") %in% TRUE
  sonuc[saniyeli] <- sonuc[saniyeli] + oku(paste0("00:", substr(kalan[saniyeli], 2L, 3L)), "%M:%S")
  kalan[saniyeli] <- substring(kalan[saniyeli], 4L)
  kesirli <- saniyeli & startsWith(kalan, ".") %in% TRUE
  hane <- nchar(kalan[kesirli]) - 1L - nchar(stringi::stri_trim_left(substring(kalan[kesirli], 2L), "[^0-9]"))
  sonuc[kesirli] <- sonuc[kesirli] + ifelse(hane > 0L, suppressWarnings(as.numeric(paste0("0", substr(kalan[kesirli], 1L, hane + 1L)))), NA_real_)
  kalan[kesirli] <- substring(kalan[kesirli], hane + 2L)
  fark <- ifelse(startsWith(kalan, " "), substring(kalan, 2L), kalan)
  bolge <- !is.na(fark) & nzchar(kalan) & fark != "Z"
  isaret <- c("+" = 1, "-" = -1)[substr(fark[bolge], 1L, 1L)]
  # Yalnız SSDD ve SS:DD yazımı geçerlidir.
  sade <- substring(fark[bolge], 2L)
  sade <- ifelse(substr(sade, 3L, 3L) == ":", paste0(substr(sade, 1L, 2L), substring(sade, 4L)), sade)
  sonuc[bolge] <- sonuc[bolge] - unname(isaret) * oku(sade, "%H%M")
  sonuc[match(x, u)]
}

# Geçerli saat metni; yoksa `NA`.
.pk_saat_eki <- function(x) {
  ifelse(is.na(.pk_saat_saniyesi(x)), NA_character_, substring(trimws(x), 12L))
}

# Metadata `role = "date"` diyebilir ama `convert_date_columns()` ayrıştırma
# oranı düşük olduğunda sütunu BİLEREK karakter bırakır. Ayrıştırılamayan bir
# sütuna `as.Date()` uygulamak tüm v2 isteğini düşürürdü.
.pk_as_date_safe <- function(values) {
  if (inherits(values, "Date")) return(values)
  if (inherits(values, "POSIXt")) {
    # ZAMAN DİLİMİ KORUNUR.
    #
    # `as.Date.POSIXct()` varsayılan olarak UTC uygular; `tzone` alanını YOK
    # SAYAR. `Europe/Istanbul` ile saklanan `2024-03-01 00:30` bu yüzden
    # `2024-02-29` oluyor ve yerel gece yarısına yakın kayıtlar YANLIŞ güne/aya
    # düşüyordu (paket zaman penceresi ve aylık dağılım hatalı yayımlanırdı).
    tz <- attr(values, "tzone")
    tz <- if (is.character(tz) && length(tz) >= 1L && !is.na(tz[1]) && nzchar(tz[1])) {
      tz[1]
    } else {
      # `Sys.timezone()` platform saat dilimi çözülemediğinde `NA_character_`
      # döner; depo `%||%` yalnızca `is.null()` denetler, dolayısıyla NA
      # geçip `as.Date(..., tz = NA)` "invalid 'tz' value" hatası verirdi.
      yerel <- tryCatch(Sys.timezone(), error = function(e) NA_character_)
      if (is.character(yerel) && length(yerel) == 1L &&
          !is.na(yerel) && nzchar(yerel)) yerel else "UTC"
    }
    return(as.Date(values, tz = tz))
  }

  if (is.character(values)) {
    values <- trimws(values)
    u <- unique(values)
    # Gün katı biçimle, kalan metin geçerli bir saat olarak doğrulanır.
    gun <- substr(u, 1L, 10L)
    gun[!is.na(u) & nchar(u) > 10L & is.na(.pk_saat_eki(u))] <- NA_character_
    tarih <- as.Date(rep(NA_character_, length(u)))
    for (bicim in c("%Y-%m-%d", "%d.%m.%Y", "%Y/%m/%d")) {
      x <- as.Date(gun, format = bicim)
      i <- which(!is.na(x) & format(x, bicim) == gun)
      tarih[i] <- x[i]
      if (!anyNA(tarih)) break
    }
    cikti <- tarih[match(values, u)]
  } else if (is.numeric(values)) {
    # Yıl (2024), YYYYAAGG ve Excel sıra numarası gün sayısı değildir.
    gun <- as.numeric(values)
    gun[!(is.finite(gun) & gun == floor(gun) & gun >= .PK_GUN_SAYISI[1] & gun <= .PK_GUN_SAYISI[2])] <- NA
    cikti <- as.Date(gun, origin = "1970-01-01")
  } else cikti <- suppressWarnings(tryCatch(as.Date(values), error = function(e) NULL))
  if (is.null(cikti) || !inherits(cikti, "Date")) return(NULL)
  if (all(is.na(cikti)) && any(!is.na(values))) return(NULL)
  cikti
}

# Tarih rolündeki sütunun sıralama anahtarı. Saat varsa an, yoksa gün verir;
# çözülemeyen hücre `NA` olur ve sona gider.
.pk_zaman_anahtari <- function(x) {
  tarih <- .pk_as_date_safe(x)
  if (is.null(tarih) || !is.character(x)) return(tarih)
  saniye <- .pk_saat_saniyesi(x)
  if (all(is.na(saniye))) return(tarih)
  as.POSIXct(as.numeric(tarih) * 86400 + ifelse(is.na(saniye), 0, saniye), origin = "1970-01-01", tz = "UTC")
}

# Ayraç çakışmasız birleşik anahtar: her parça bayt uzunluğu ön ekiyle yazılır,
# eksik değer ayrı bir jetonla kodlanır.
.pk_join_key <- function(data, columns) {
  parcalar <- lapply(columns, function(s) {
    v <- data[[s]]
    # KESİRLİ SANİYE KAYBEDİLEMEZ.
    #
    # `format.POSIXct()` varsayılanı kesirli saniyeyi YAZMAZ; aynı saniye
    # içindeki FARKLI damgalar tek anahtara düşüyor, bu da ya sahte "tanecik
    # mükerrerliği" (geçerli toplulaştırmayı bloklar) ya da iki ayrı
    # `default_group_by` kovasının BİRLEŞMESİ (yanlış grup olgusu) demekti.
    # Kayıpsız temsil: sayısal an (epoch saniye, tam basamakla).
    # `%.6f` MİKROSANİYEDE KESERDİ: aynı mikrosaniye penceresine düşen FARKLI
    # damgalar tek anahtar parçası üretip iki ayrı grubu BİRLEŞTİRİYORDU.
    # `%.17g` bir `double` değerini kayıpsız (round-trip) yazar.
    ch <- if (inherits(v, "POSIXt")) {
      sprintf("%.17g", as.numeric(v))
    } else if (is.double(v) && !inherits(v, c("integer64", "Date"))) {
      sprintf("%.17g", v + 0)  # eksi sıfır ile sıfır aynı anahtardır
    } else if (inherits(v, "Date")) {
      format(v)
    } else {
      as.character(v)
    }
    ch[is.na(v)] <- NA_character_
    out <- paste0(nchar(ch, type = "bytes"), ":", ch)
    out[is.na(ch)] <- "<NA>:"
    out
  })
  do.call(paste, c(parcalar, list(sep = "|")))
}

# Okunabilir ama ENJEKTİF zaman damgası etiketi. `%OS6` kesirli saniyeyi
# MİKROSANİYEDE KESER; `.pk_join_key()` mikrosaniye altındaki iki damgayı AYIRIR
# ama etiket onları birleştirir, iki farklı grup AYNI `fact_id`yi alır ve doğru
# alıntılanan bir değer DİĞER grubun olgusuna karşı doğrulanırdı. Mikrosaniye
# altı artık YALNIZCA gerçekten varsa eklenir; olağan durumda etiket DEĞİŞMEZ.
.pk_posix_label <- function(v) {
  metin <- format(v, "%Y-%m-%d %H:%M:%OS6")
  mikro <- suppressWarnings(as.numeric(v) * 1e6)
  if (length(mikro) != 1L || is.na(mikro) || !is.finite(mikro)) return(metin)
  artik <- mikro - floor(mikro)  # `%OS6` KESER, bu yüzden `floor()` ile hizalanır.
  if (artik <= 0) return(metin)
  # EK ARTIK "NANOSANİYE" DİYE SUNULMAZ (PR #705 inceleme, P3): güncel epoch'ta
  # bir `double` yalnızca ~250 ns çözünürlük taşır, bu yüzden `artik * 1000`
  # GERÇEK bir nanosaniye ÖLÇÜMÜ değil YUVARLAMA KUANTUMUDUR ve sıradan bir
  # damgaya uydurma `+250ns` ekliyordu. Etiketin ENJEKTİF kalması ise hâlâ
  # ZORUNLUDUR (`%OS6` mikrosaniyede KESER, `.pk_join_key()` `%.17g` ile AYIRIR),
  # bu yüzden ayrım açık bir EŞİTLİK BOZUCU (`#`) olarak yazılır: mikrosaniyenin
  # kesri olduğu bellidir ve hiçbir birim iddiası taşımaz.
  sprintf("%s#%s", metin, format(round(artik, 6), scientific = FALSE, trim = TRUE))
}

# Kullanıcıya/model paketine görünen grup etiketi. ENJEKTİF olmak ZORUNDADIR:
# `group_keys` olarak olgu kayıtlarına geçer, yani OLGU KİMLİĞİNİN parçasıdır.
# Düz `" | "` birleşimi `("A | B", "C")` ile `("A", "B | C")` gruplarını AYNI
# gösterirdi; kaçışsız tırnak ise `ProjeAdi = 'A", Yil="1'` + `Yil = 2` ile
# `ProjeAdi = "A"` + `Yil = 1` çiftini tek dizeye çökertir; köken doğrulaması o
# zaman geçerli bir olguyu reddeder ya da değeri YANLIŞ gruba bağlar. Ters bölü
# ÖNCE kaçışlanır; aksi hâlde `\"` dizisi belirsiz kalırdı.
.pk_group_label <- function(data, columns, index, meta = NULL) {
  paste(vapply(columns, function(s) {
    ch <- .pk_hucre_etiketi(data[[s]][index], meta$column_meta[[s]])
    if (length(ch) != 1L || is.na(ch)) return(sprintf("%s=(bos)", s))
    ch <- gsub("\"", "\\\"", gsub("\\", "\\\\", ch, fixed = TRUE), fixed = TRUE)
    sprintf("%s=\"%s\"", s, ch)
  }, character(1)), collapse = ", ")
}

# 1970'ten sayılan gün için olağan aralık (1990-2049).
.PK_GUN_SAYISI <- as.integer(as.Date(c("1990-01-01", "2049-12-31")))

# Bir boyut hücresinin görünen metni. Grup ve kategori aynı ölçeği, aynı tarih
# gösterimini ve aynı eksiklik kuralını kullanır.
.pk_hucre_etiketi <- function(v, spec = NULL) {
  # KESIRLI SANIYE ETIKETTE DE KORUNUR: `.pk_join_key()` ayni saniyedeki iki damgayi AYIRIR; etiket birlestirirse iki grup AYNI `fact_id`yi alir ve dogru alintilanan bir deger DIGER grubun olgusuna karsi dogrulanirdi.
  ch <- if (inherits(v, "POSIXt") && length(v) == 1L) .pk_posix_label(v) else if (inherits(v, "Date")) format(v) else .pk_record_label(v)
  if (is.numeric(v) && !inherits(v, c("Date", "integer64"))) {
    if (identical(spec$role, "date")) {
      # Gün sayısı olmayan kod (2024) ham kalır.
      gun <- .pk_as_date_safe(v)
      i <- which(!is.na(gun))
      ch[i] <- format(gun[i])
    } else if (identical(spec$unit, "%") && identical(spec$percent_scale, "fraction")) {
      i <- which(is.finite(v * 100))
      yuzde <- v[i] * 100
      ch[i] <- paste0(.pk_record_label(yuzde), " %", ifelse(yuzde / 100 != v[i], paste0(" (oran ", ch[i], ")"), ""))
    }
  }
  ch[is.na(v)] <- NA_character_
  ch
}

.pk_record_label <- function(v) {
  x <- as.character(v)
  if (is.double(v) && !inherits(v, c("integer64", "Date", "POSIXt"))) {
    # Ondalık ayıracı virgül olan oturumda da geri dönüş denetimi çalışır.
    ayirac <- getOption("OutDec")
    i <- which(is.finite(v) & (as.numeric(sub(ayirac, ".", x, fixed = TRUE)) != v | abs(v) >= 1e14))
    x[i] <- sub(".", ayirac, sprintf("%.17g", v[i]), fixed = TRUE)
  }
  x
}

# Bir satırın takip sorusunda anılabilecek adları. Boş hücre ad değildir.
.pk_kayit_adlari <- function(row, meta = NULL) {
  adlar <- unlist(lapply(names(row), function(s) .pk_hucre_etiketi(row[[s]], meta$column_meta[[s]])), use.names = FALSE)
  adlar[!is.na(adlar) & nzchar(trimws(adlar)) & nchar(adlar) <= 1000L]
}

# Yanıtta ve istemde görünen kayıt adı. Uzun ad kısaltılır.
.pk_gorunen_ad <- function(metin) {
  metin <- stringi::stri_replace_all_charclass(metin, "\\p{Cc}", " ")
  .pk_etiket_gosterimi(if (nchar(metin) > 1000L) paste0(substr(metin, 1L, 80L), "…") else metin)
}

# Sayımda sınırdaki eşitlerin tümü adaydır. Yerel etiket sırası yalnız bu
# adaylarda gerekir. Görünmeyenlerin toplamları tam kümeden hesaplanır.
.pk_gorunur_gruplar <- function(sirali, sayimlar, top_n, sayim) {
  n <- max(1L, suppressWarnings(as.integer(top_n)))
  if (!sayim || !length(sirali)) return(utils::head(sirali, n))
  adet <- as.integer(sayimlar[sirali])
  esik <- adet[min(n, length(adet))]
  aday <- seq_len(max(which(adet == esik)))
  artan <- adet[1] < adet[length(adet)]
  sira <- order(if (artan) adet[aday] else -adet[aday], sirali[aday])
  utils::head(sirali[sira], n)
}
