# ==============================================================================
# Dosya Yolu: R/helpers_pk_filter_compile.R
# Açıklama: Proje ve Kaynak Analizi v2 filtre derleyicisi (D1 / D2 / D3).
#
#           Düzeltilen üç kusur:
#             D1 — v1 her filtreyi `dt <- dt[...]` ile ARD ARDA uyguluyordu;
#                  bu yüzden AYNI sütuna gelen iki filtre KESİŞİYORDU ve
#                  "ProjeAdi contains A" + "ProjeAdi contains B" garantili
#                  SIFIR satır döndürüyordu. Doğru anlam: sütun İÇİNDE VEYA,
#                  sütunlar ARASINDA VE; tamamlayıcı aralık sınırları ise aynı
#                  sütunda VE kalır (>= başlangıç VE <= bitiş).
#             D2 — v1 `as.character(val)[1]` ile çok değerli filtrelerin ilk
#                  değerinden sonrasını SESSİZCE atıyordu.
#             D3 — v1 `grepl(..., ignore.case = TRUE)` kullanıyordu; bu Türkçe
#                  İ/I/ı/i eşlemesini BİLMEZ ve C yerel ayarı ile Türkçe VM
#                  arasında farklı davranır. Karşılaştırma tek Türkçe katlama
#                  otoritesi olan `pk_tr_fold()` üzerinden yapılır.
#
#           Dosya bilerek SAFTIR: Shiny/reactive/DB/ağ/LLM bağımlılığı yoktur.
#           Yalnızca MERGEN_PK_ENGINE=v2 altında çağrılır (master plan §10).
# ==============================================================================

# Eşdeğer/alternatif seçim üreten işlemler.
PK_FILTER_ALTERNATIVE_OPS <- c("exact_match", "equals", "contains", "in", "starts_with")
# Aralık sınırı üreten işlemler (sütun içinde VE'lenir).
PK_FILTER_LOWER_OPS <- c("greater_than", "greater_or_equal", "from", "min")
PK_FILTER_UPPER_OPS <- c("less_than", "less_or_equal", "to", "max")

# KAPSAYICI üst sınır işlemleri: yalnız-tarih değeri gün SONUNA genişletilebilir.
# `less_than` KATI'dır ve bu kümede YOKTUR.
.PK_FILTER_INCLUSIVE_UPPER_OPS <- c("less_or_equal", "to", "max")
# Dışlama üreten işlemler (sütun içinde VE'lenen NOT).
PK_FILTER_EXCLUDE_OPS <- c("not_equals", "exclude", "not_in", "not_contains")

# İZİN VERİLEN İŞLEMLERİN TEK LİSTESİ.
#
# Bu liste KAPALIDIR: burada olmayan bir işlem adı SESSİZCE eşitliğe
# düşürülmez, yaprak DÜŞÜRÜLÜR. Eski davranışta `switch(...)`'in varsayılan
# dalı ve `.pk_filter_leaf_role()`'un "alternative" yedeği, LLM'den gelen
# tanınmayan bir işlemi (örn. `regex`, `between`, `like`) fark edilmeden TAM
# EŞLEŞMEYE çeviriyordu; kullanıcı "1000'den büyük" derken sistem "== 1000"
# uyguluyor ve yanlış bir kümeyi doğruymuş gibi raporluyordu.
PK_FILTER_KNOWN_OPS <- c(
  PK_FILTER_ALTERNATIVE_OPS,
  PK_FILTER_LOWER_OPS,
  PK_FILTER_UPPER_OPS,
  PK_FILTER_EXCLUDE_OPS
)

# Sütun içi birleştirme YALNIZCA açıkça beyan edildiğinde VEYA olur.
#
# Eski davranış aynı sütuna gelen her alternatifi otomatik VEYA'lıyordu; bu,
# "birden çok yüklem aynı sütuna değiniyor" gözleminden VEYA anlamı ÇIKARMAK
# demektir ve kullanıcının "hem X hem Y içeren" isteğini sessizce "X veya Y"
# hâline getirir. Tek bir yaprağın çok değerli olması (`values` vektörü) zaten
# AÇIK bir VEYA'dır (D2) ve o davranış korunur; AYRI yapraklar ise açık bir
# `logic = "or"` beyanı olmadıkça VE'lenir.
PK_FILTER_OR_TOKENS <- c("or", "veya", "any", "herhangi")
PK_FILTER_AND_TOKENS <- c("and", "ve", "all", "tumu", "hepsi")

# İşlem adı gibi SAF ASCII belirteçleri için yerelden BAĞIMSIZ küçük harf.
#
# Burada `tolower()` KULLANILAMAZ: Türkçe Windows yerel ayarında `tolower("I")`
# noktasız `ı` üretir, yani LLM'den büyük harfle gelen `CONTAINS` sessizce
# `contaıns` olur, hiçbir işlem listesiyle eşleşmez ve alt dizge araması fark
# edilmeden TAM EŞLEŞMEYE düşerek yanlış (çoğunlukla boş) sonuç verir. Bu, tam
# olarak bu dosyanın düzelttiği D3 kusurunun kendisidir.
#
# `pk_tr_fold()` de kullanılamaz: o Türkçe metin katlamasıdır (İ/Ş/Ü/Ö/Ç ve
# boşluk sadeleştirme), işlem adı ise ASCII bir protokol belirtecidir. Burada
# `chartr()` doğru araçtır çünkü eşleme YALNIZCA A-Z ile sınırlıdır;
# R/helpers_pk_text_turkish.R başlığındaki "Türkçe katlama için chartr
# kullanma" uyarısı Türkçe harfler içindir ve ihlal edilmez.
.pk_filter_ascii_lower <- function(x) {
  if (exists("pk_ascii_lower", mode = "function", inherits = TRUE)) {
    return(pk_ascii_lower(x))
  }
  chartr("ABCDEFGHIJKLMNOPQRSTUVWXYZ", "abcdefghijklmnopqrstuvwxyz", as.character(x))
}

# Mantıksal sütunlar için KAPALI sözlük. Sözlükte olmayan bir değer FALSE'a
# çevrilmez; yaprak düşürülür (aksi hâlde "Durum = belirsiz" sessizce
# "Durum = FALSE" olur ve yanlış bir alt küme doğruymuş gibi raporlanır).
.PK_FILTER_TRUE_TOKENS <- c("true", "t", "1", "evet", "e", "yes", "y", "aktif", "var")
# Türkçe yazım da kapsanır: `.pk_filter_ascii_lower()` yalnız `A-Z` katlar,
# bu yüzden noktasız `ı` taşıyan `hayır` biçimi `hayir`e DÖNÜŞMEZ. Doğru
# Türkçe yazan bir model çıktısı sözlük dışı sayılıp yaprağı düşürüyordu.
# Sözcük burada listelenir; `.pk_filter_fold()` çağırmak bu yola `stringi`
# zorunluluğu ve kapalı başarısızlık riski eklerdi.
.PK_FILTER_FALSE_TOKENS <- c("false", "f", "0", "hayir", "hayır", "h", "no", "n",
                             "pasif", "yok")

# bit64::integer64 sütunlarını KAYIPSIZ karşılaştır.
#
# `as.numeric()` 2^53 üstü BIGINT değerlerini bozar; iki farklı kimlik aynı
# double'a düşer ve filtre yanlış satırı seçer. Değerler bu yüzden integer64
# uzayında karşılaştırılır ve dönüştürülemeyen bir değer sessizce eşitliğe
# düşmek yerine yaprağı düşürür. Sınıf denetimi `inherits(x, "integer64")`
# olarak YERİNDE yazılır; tek satırlık sarmalayıcı, dosyanın fonksiyon
# bütçesini gereksiz yere tüketiyordu (CLAUDE.md ratchet kuralı).
.pk_filter_as_integer64 <- function(x) {
  if (!requireNamespace("bit64", quietly = TRUE)) return(NULL)
  out <- suppressWarnings(tryCatch(bit64::as.integer64(x), error = function(e) NULL))
  if (is.null(out)) return(NULL)
  out
}

.pk_filter_fold <- function(x) {
  if (exists("pk_tr_fold", mode = "function", inherits = TRUE)) {
    return(pk_tr_fold(x))
  }
  # Katlama otoritesi yoksa SESSİZCE tolower()'a düşülmez; bu, D3'ün ta
  # kendisidir. Çağıran tarafın kapalı başarısız olması için hata yükseltilir.
  stop("pk_tr_fold bulunamadi; Turkce karsilastirma guvenli yapilamaz.", call. = FALSE)
}

#' Ham filtre yaprağını normalleştir
#'
#' D2: `value` tek bir skaler, karakter vektörü veya liste olabilir; hepsi
#' korunur, hiçbiri kırpılmaz.
pk_filter_normalize_leaf <- function(f) {
  f <- if (is.list(f)) f else list()

  sutun <- as.character(f$column %||% "")[1]
  if (is.na(sutun)) sutun <- ""
  sutun <- trimws(sutun)

  islem <- as.character(f$operation %||% "exact_match")[1]
  if (is.na(islem) || !nzchar(trimws(islem))) islem <- "exact_match"
  islem <- .pk_filter_ascii_lower(trimws(islem))

  ham <- f$value
  if (is.list(ham)) ham <- unlist(ham, use.names = FALSE)
  degerler <- if (is.double(ham)) vapply(ham[!is.na(ham)], format, "", scientific = FALSE, digits = 15L) else as.character(ham %||% character(0))
  degerler <- trimws(degerler[!is.na(degerler)])
  degerler <- degerler[nzchar(degerler)]

  # Sütun içi birleştirme AÇIK beyandan okunur; beyan yoksa VE.
  birlesim <- .pk_filter_ascii_lower(trimws(as.character(
    f$logic %||% f$combine %||% f$join %||% ""
  )[1]))
  if (is.na(birlesim)) birlesim <- ""
  # TANINMAYAN BİRLEŞTİRME BELİRTECİ SESSİZCE `and` OLMAZ.
  #
  # `.pk_filter_group_operator()` bilinmeyen belirteci `NA` sayıp grubu AÇIK bir
  # bildirimle reddeder; bu dal ise `PK_FILTER_OR_TOKENS` dışındaki HER şeyi
  # `and`e eşliyordu. Model `logic = "veyaa"` yazdığında aynı sütundaki iki
  # `contains` yaprağı KESİŞİM üretiyor (çoğu zaman sıfır satır), hiçbir yaprak
  # düşürülmediği için kullanıcıya HİÇBİR bildirim gitmiyordu.
  birlesim_ham <- birlesim
  bilinen_birlesim <- !nzchar(birlesim) ||
    birlesim %in% PK_FILTER_OR_TOKENS || birlesim %in% PK_FILTER_AND_TOKENS
  birlesim <- if (birlesim %in% PK_FILTER_OR_TOKENS) "or" else "and"

  bilinen_islem <- islem %in% PK_FILTER_KNOWN_OPS

  list(
    column = sutun,
    operation = islem,
    values = degerler,
    logic = birlesim,
    ok = nzchar(sutun) && length(degerler) > 0L && bilinen_islem && bilinen_birlesim,
    reason = if (!nzchar(sutun)) {
      "filtrelenecek alan belirtilmemiş"
    } else if (!length(degerler)) {
      "filtre değeri boş"
    } else if (!bilinen_islem) {
      # Tanınmayan işlem SESSİZCE eşitliğe düşürülmez.
      "desteklenmeyen karşılaştırma işlemi"
    } else if (!bilinen_birlesim) {
      "desteklenmeyen koşul birleştirmesi"
    } else {
      NA_character_
    }
  )
}

# Karakter/faktör sütun için bir yaprağın maskesi.
.pk_filter_mask_character <- function(col_vals, leaf) {
  metin <- .pk_filter_fold(as.character(col_vals))
  aranan <- .pk_filter_fold(leaf$values)
  metin[is.na(metin)] <- ""

  if (leaf$operation %in% c("contains", "not_contains")) {
    maske <- rep(FALSE, length(metin))
    for (deger in aranan) {
      # fixed = TRUE: katlanmış metinde arama yapılır, regex kaçışı gerekmez.
      maske <- maske | grepl(deger, metin, fixed = TRUE)
    }
    return(maske)
  }

  if (identical(leaf$operation, "starts_with")) {
    maske <- rep(FALSE, length(metin))
    for (deger in aranan) maske <- maske | startsWith(metin, deger)
    return(maske)
  }

  metin %in% aranan
}

# Bir sıralı/karşılaştırılabilir sütun için ortak maske üretimi.
#
# `degerler` sütun değerleri, `sinirlar` filtre değerleridir; ikisi de AYNI
# uzayda (numeric / integer64 / Date / POSIXct) olmalıdır. Bilinmeyen işlem
# buraya ULAŞMAZ (yaprak normalleştirmede reddedilir); yine de savunmacı
# olarak NULL döner.
# BIT64 ÜYELİĞİ TABAN `%in%` İLE YAPILAMAZ.
#
# `requireNamespace("bit64")` bit64'ün `%in%` genelini EKLEMEZ; taban `%in%`
# integer64 vektörünün altındaki DOUBLE bit desenleriyle eşleştirir. Bit deseni
# `NaN` çözülen iki FARKLI BIGINT değeri bu yüzden aynı sayılır: dahil etme
# filtresi ikisini birden seçer, dışlama filtresi ikisini birden atardı.
# Karşılaştırma karakter gösterime taşınır; integer64 için kayıpsızdır.
.pk_filter_uyelik <- function(degerler, sinirlar) {
  if (inherits(degerler, "integer64") || inherits(sinirlar, "integer64")) {
    return(as.character(degerler) %in% as.character(sinirlar))
  }
  degerler %in% sinirlar
}

.pk_filter_compare_mask <- function(degerler, sinirlar, operation) {
  gecerli <- !is.na(degerler)

  maske <- switch(
    operation,
    greater_than     = degerler >  min(sinirlar),
    greater_or_equal = degerler >= min(sinirlar),
    from             = degerler >= min(sinirlar),
    min              = degerler >= min(sinirlar),
    less_than        = degerler <  max(sinirlar),
    less_or_equal    = degerler <= max(sinirlar),
    to               = degerler <= max(sinirlar),
    max              = degerler <= max(sinirlar),
    exact_match      = .pk_filter_uyelik(degerler, sinirlar),
    equals           = .pk_filter_uyelik(degerler, sinirlar),
    `in`             = .pk_filter_uyelik(degerler, sinirlar),
    not_equals       = .pk_filter_uyelik(degerler, sinirlar),
    not_in           = .pk_filter_uyelik(degerler, sinirlar),
    exclude          = .pk_filter_uyelik(degerler, sinirlar),
    NULL
  )

  if (is.null(maske)) return(NULL)
  as.logical(maske) & gecerli
}

# Sayısal sütun için bir yaprağın maskesi.
#
# İki kapalı-başarısız kural:
#   * BİR değer bile sayıya çevrilemiyorsa yaprak DÜŞÜRÜLÜR (NULL). Eskiden
#     çevrilemeyen değerler sessizce atılıyor ve kalan alt küme uygulanıyordu;
#     "bütçesi 1000'den büyük ve 'yüksek' olanlar" isteği fark edilmeden
#     yalnızca 1000 sınırına indirgeniyordu.
#   * integer64 sütunlar double'a DÜŞÜRÜLMEZ; 2^53 üstü kimlikler çakışır.
.pk_filter_mask_numeric <- function(col_vals, leaf) {
  if (!length(leaf$values)) return(NULL)

  if (inherits(col_vals, "integer64")) {
    # BİÇİM KAPISI DÖNÜŞÜMDEN ÖNCE (PR #705 incelemesi, P2).
    #
    # `bit64::as.integer64()` SAYISAL girdiyi sessizce KIRPAR (`1.5` -> `1`);
    # `anyNA()` bunu yakalayamaz ve yaprak DÜŞMEK yerine YANLIŞ satırları
    # seçerdi. `pk_filter_numeric_operand()` aynı riski `^[+-]?[0-9]+$`
    # kapısıyla zaten kapatıyor. Sayısal girdi bilimsel gösterime düşürülmez
    # (`format(1e15)` -> "1e+15" tam sayı kapısını geçemezdi).
    ham_deger <- if (is.character(leaf$values)) {
      trimws(leaf$values)
    } else {
      trimws(format(leaf$values, scientific = FALSE, trim = TRUE))
    }
    if (anyNA(ham_deger) || !all(nzchar(ham_deger)) ||
        !all(grepl("^[+-]?[0-9]+$", ham_deger))) {
      return(NULL)
    }
    sinirlar <- .pk_filter_as_integer64(leaf$values)
    if (is.null(sinirlar) || anyNA(sinirlar)) return(NULL)
    return(.pk_filter_compare_mask(col_vals, sinirlar, leaf$operation))
  }

  sayilar <- suppressWarnings(as.numeric(leaf$values))
  # "100.000" hem yüz bin hem yüz okunabilir; tahmin edilmez, koşul gerekçesiyle düşer.
  ham <- stringi::stri_trim_left(as.character(leaf$values), "[0-9]")
  binlik <- is.character(leaf$values) & substring(ham, nchar(ham) - 3L, nchar(ham) - 3L) == "." & nchar(ham) %in% 5:7 & !startsWith(ham, "0")
  if (anyNA(sayilar) || any(binlik)) return(NULL)

  .pk_filter_compare_mask(as.numeric(col_vals), sayilar, leaf$operation)
}

# Tarih sütunu için bir yaprağın maskesi.
#
# `as.Date()` ayrıştırılamayan metin için UYARI değil HATA yükseltir
# ("character string is not in a standard unambiguous format"); bu yüzden
# `suppressWarnings()` tek başına yetmez. Filtre değerleri LLM üretimidir ve
# "geçen ay" gibi bir metin kolayca gelebilir. Korumasız hâlde bu hata
# `apply_smart_filters()` üzerinden dışarı sızar ve analiz, yaprağı düşürüp
# gerekçesini bildirmek yerine ham İngilizce R hatasıyla çöker.
.pk_filter_mask_date <- function(col_vals, leaf) {
  guvenli_tarih <- function(x) {
    suppressWarnings(tryCatch(as.Date(x), error = function(e) as.Date(NA)))
  }

  tarihler <- guvenli_tarih(leaf$values)
  # Kapalı başarısız: bir değer bile tarihe çevrilemiyorsa yaprak düşürülür.
  # "15/03/2024" yılı 15 olan bir tarihe dönüşür, o da çevrilememiş sayılır.
  if (!length(tarihler) || anyNA(tarihler) || any(tarihler < as.Date("1000-01-01"))) return(NULL)

  degerler <- guvenli_tarih(col_vals)
  if (!inherits(degerler, "Date") || length(degerler) != length(col_vals)) return(NULL)

  .pk_filter_compare_mask(degerler, tarihler, leaf$operation)
}

# POSIXct/POSIXlt sütunu için maske — GÜN İÇİ SAAT KORUNUR.
#
# Eskiden zaman damgalı sütunlar da `as.Date()` üzerinden geçiyordu; bu, günü
# 00:00'a yuvarlar. "16:00'dan sonra" gibi bir sınır tamamen kaybolur ve
# `less_than "2024-05-01"` sorgusu 2024-05-01 00:30'daki kaydı YANLIŞLIKLA
# dışarıda bırakır (ya da `greater_or_equal` onu yanlışlıkla içeri alır).
#
# Filtre değeri yalnızca tarih içeriyorsa (saat yoksa) sınır o günün
# başlangıcı/sonu olarak yorumlanır; böylece "1 Mayıs'a kadar" isteği o günün
# tamamını kapsar ve gün içi bilgi de kaybolmaz.
.pk_filter_mask_posix <- function(col_vals, leaf) {
  if (!length(leaf$values)) return(NULL)

  tz <- attr(col_vals, "tzone")
  # `POSIXlt` üç ögeli bir `tzone` taşıyabilir; `tz[1]` denetimi geçse bile TAM VEKTÖR `as.POSIXct()` çağrısına gidiyor, o da tek dizge beklediği için hata veriyordu. Hata yakalayıcı `NA` döndürüyor, sınırlar reddediliyor ve POSIX yaprağı filtre uygulanmak yerine DÜŞÜRÜLÜYORDU.
  tz <- if (is.null(tz) || !length(tz) || is.na(tz[1]) || !nzchar(tz[1])) "" else as.character(tz)[1]

  yalniz_tarih <- grepl("^\\d{4}-\\d{2}-\\d{2}$", trimws(leaf$values))

  # GÜN SONU TAKVİMDEN KURULUR, SABİT SANİYEDEN DEĞİL.
  #
  # Yerel gece yarısına `86399.999` saniye eklemek YAZ SAATİ geçiş gününde
  # bozulur: bir saat kaybeden günde sınır ERTESİ günün `23:59:59`una,
  # bir saat kazanan günde `22:59:59`a düşer. `less_or_equal 2024-03-31`
  # o zaman ertesi günün satırlarını içeri alır ya da istenen günün son
  # saatini dışarıda bırakır. Sütunun zaman dilimi `attr(col_vals, "tzone")`
  # ile geldiği için DST'li bir bölge ERİŞİLEBİLİRDİR. Doğru üst sınır,
  # ERTESİ GÜNÜN BAŞLANGICINDAN bir milisaniye öncesidir; bu, günün gerçek
  # uzunluğundan bağımsızdır.
  ayrist <- function(metin, gun_sonu) {
    suppressWarnings(tryCatch({
      if (grepl("^\\d{4}-\\d{2}-\\d{2}$", trimws(metin))) {
        temel <- as.POSIXct(paste0(trimws(metin), " 00:00:00"), tz = tz)
        if (isTRUE(gun_sonu)) {
          gun <- as.Date(trimws(metin))
          ertesi <- as.POSIXct(paste0(format(gun + 1L), " 00:00:00"), tz = tz)
          # Ertesi gün yerel gece yarısı YOKSA (ileri atlayan bölge) eski
          # davranışa düşülür; sessizce NA sınır üretilmez.
          temel <- if (length(ertesi) == 1L && !is.na(ertesi)) {
            ertesi - 0.001
          } else {
            temel + 86399.999
          }
        }
        temel
      } else {
        as.POSIXct(trimws(metin), tz = tz)
      }
    }, error = function(e) as.POSIXct(NA)))
  }

  # YALNIZ-TARİH DEĞERİ SADECE KAPSAYICI ÜST SINIRDA GÜN SONUNA GENİŞLER.
  #
  # `less_or_equal 2024-05-01` ("1 Mayıs DAHİL") gün sonunu kapsamalıdır; ama
  # KATI `less_than 2024-05-01` ("1 Mayıs'tan ÖNCE") sınırı `00:00:00`da
  # bitirmelidir. Eskiden ikisi de gün sonuna genişletiliyordu ve katı
  # karşılaştırma 1 Mayıs'ın neredeyse tamamını İÇERİYORDU.
  gun_sonu <- leaf$operation %in% .PK_FILTER_INCLUSIVE_UPPER_OPS
  # KATI ALT SINIR DA GÜN SONUNA GENİŞLER: yalnız-tarih değeri BİR GÜNÜ anlatır. `less_than` o günü TAMAMEN dışarıda bırakırken `greater_than` günü neredeyse TAMAMEN İÇERİYORDU (1 Mayıs'tan SONRA istenirken 1 Mayıs'ın saatli satırları geliyordu); iki uç simetrik olmalıdır ve yaprak düşürülmediği için hiçbir ifşa da gitmiyordu.
  if (identical(leaf$operation, "greater_than")) gun_sonu <- TRUE

  sinirlar <- do.call(c, lapply(seq_along(leaf$values), function(i) {
    ayrist(leaf$values[i], gun_sonu && yalniz_tarih[i])
  }))

  if (is.null(sinirlar) || !length(sinirlar) || anyNA(sinirlar) || any(sinirlar < as.POSIXct("1000-01-01", tz = "UTC"))) return(NULL)

  degerler <- as.POSIXct(col_vals)

  # YALNIZ-TARİH EŞİTLİĞİ GÜN DÜZEYİNDE DEĞERLENDİRİLİR.
  #
  # Gün genişletmesi yalnızca KAPSAYICI ÜST SINIR için çalışıyordu; eşitlik ve
  # üyelik işlemleri sınırı yerel `00:00:00`da bırakıyordu. `POSIXt` sütunda
  # `equals "2026-05-01"` bu yüzden YALNIZCA tam gece yarısı kayıtlarını
  # eşleştiriyor, yaprak düşürülmediği için kullanıcıya HİÇBİR ifşa gitmiyor ve
  # analiz neredeyse boş bir alt kümeyi "istenen popülasyon" diye raporluyordu;
  # dışlama işlemleri de aynı maskeyi tersleyip neredeyse hiçbir şey atmıyordu.
  # Karar aralık işlemlerinde kapatılmış olan bu sessiz anlam kaymasının aynısı.
  uyelik_op <- leaf$operation %in% c("exact_match", "equals", "in",
                                     "not_equals", "not_in", "exclude")
  if (uyelik_op && any(yalniz_tarih)) {
    gunler <- suppressWarnings(as.Date(format(degerler, tz = tz, "%Y-%m-%d")))
    maske <- rep(FALSE, length(degerler))

    hedef_gunler <- suppressWarnings(as.Date(trimws(leaf$values[yalniz_tarih])))
    hedef_gunler <- hedef_gunler[!is.na(hedef_gunler)]
    if (length(hedef_gunler)) maske <- maske | (gunler %in% hedef_gunler)

    # Saat taşıyan değerler AN düzeyinde karşılaştırılmaya devam eder.
    if (any(!yalniz_tarih)) {
      anlar <- do.call(c, lapply(leaf$values[!yalniz_tarih],
                                 function(v) ayrist(v, FALSE)))
      if (!is.null(anlar) && length(anlar) && !anyNA(anlar)) {
        maske <- maske | (degerler %in% anlar)
      }
    }
    return(as.logical(maske) & !is.na(degerler))
  }

  .pk_filter_compare_mask(degerler, sinirlar, leaf$operation)
}

#' Tek yaprağın satır maskesini üret
#'
#' @return list(ok, mask, reason)
pk_filter_leaf_mask <- function(data, leaf, query = NULL) {
  if (!isTRUE(leaf$ok)) {
    return(list(ok = FALSE, mask = NULL, reason = leaf$reason %||% "filtre geçersiz"))
  }
  if (!(leaf$column %in% names(data))) {
    return(list(ok = FALSE, mask = NULL, reason = "sütun veri kümesinde bulunamadı"))
  }

  # METADATA `filterable` KAPISI (kapalı başarısız).
  #
  # `pk_meta_is_filterable()` vardı ama derleyici onu HİÇ çağırmıyordu; yani
  # metadata "bu sütun filtrelenemez" dese bile üretim yolu filtreyi yine de
  # uyguluyordu. Kapı yalnızca metadata GERÇEKTEN sütun tanımı taşıdığında
  # uygulanır; Tier-0 / metadata'sız sorgularda davranış değişmez.
  if (!is.null(query) && exists("pk_meta_is_filterable", mode = "function", inherits = TRUE)) {
    # KAPALI BAŞARISIZ: metadata kararı DEĞERLENDİRİLEMİYORSA yaprak engellenir.
    # Eski `FALSE` yedeği, filtrelenebilirlik denetimi hata verdiğinde filtreyi
    # yine de uyguluyor ve metadata sözleşmesini tam da uygulanamadığı anda
    # atlıyordu.
    kapali <- tryCatch(.pk_filter_meta_blocks(query, leaf$column), error = function(e) TRUE)
    if (isTRUE(kapali)) {
      return(list(
        ok = FALSE, mask = NULL,
        reason = "bu analizde bu alana göre filtreleme tanımlı değil"
      ))
    }
  }

  col_vals <- data[[leaf$column]]

  # TÜR/İŞLEM UYUMU KAPISI (kapalı başarısız).
  #
  # `PK_FILTER_KNOWN_OPS` işlemin GENEL olarak tanınıp tanınmadığını denetler;
  # ancak genel olarak geçerli bir işlem, ÇALIŞMA ZAMANI sütun türünde
  # UYGULANAMIYOR olabilir. Metin/faktör sütununda `greater_than` gibi bir
  # aralık işlemi `.pk_filter_mask_character()` içindeki son `%in%` dalına
  # düşer ve istek SESSİZCE eşitliğe dönerdi; mantıksal sütunda da işlem
  # tamamen yok sayılıyordu. Bu, dosyanın başındaki "tanınmayan işlem sessizce
  # eşitliğe düşürülmez" kuralının TÜR düzeyindeki karşılığıdır: yüklem anlamı
  # değiştirilmez, yaprak DÜŞÜRÜLÜR ve gerekçesi ifşa edilir.
  metinsel <- is.character(col_vals) || is.factor(col_vals)
  mantiksal <- is.logical(col_vals)
  if (metinsel || mantiksal) {
    if (leaf$operation %in% c(PK_FILTER_LOWER_OPS, PK_FILTER_UPPER_OPS)) {
      return(list(
        ok = FALSE, mask = NULL,
        reason = "aralık koşulu bu alanın türüne uygulanamaz"
      ))
    }
  }
  if (mantiksal && leaf$operation %in% c("contains", "not_contains", "starts_with")) {
    return(list(
      ok = FALSE, mask = NULL,
      reason = "metin koşulu evet/hayır türündeki bir alana uygulanamaz"
    ))
  }

  maske <- if (is.character(col_vals) || is.factor(col_vals)) {
    .pk_filter_mask_character(col_vals, leaf)
  } else if (inherits(col_vals, "POSIXt")) {
    .pk_filter_mask_posix(col_vals, leaf)
  } else if (inherits(col_vals, "Date")) {
    .pk_filter_mask_date(col_vals, leaf)
  } else if (is.logical(col_vals)) {
    .pk_filter_mask_logical(col_vals, leaf)
  } else if (is.numeric(col_vals) || inherits(col_vals, "integer64")) {
    .pk_filter_mask_numeric(col_vals, leaf)
  } else {
    NULL
  }

  if (is.null(maske)) {
    return(list(ok = FALSE, mask = NULL, reason = "değer sütun türüne dönüştürülemedi"))
  }

  maske[is.na(maske)] <- FALSE
  list(ok = TRUE, mask = maske, reason = NA_character_)
}

# AÇIK MANTIK GRUBU YAPRAKLARINI GERÇEK SÜTUN ADLARIYLA RAPORLA
#
# Grup maskesi TEK bir birleşik maskedir; her sütun için ayrı satır sayısı
# üretilemez. Bu yüzden her sütun grubu AYNI birleşik maskeyi taşır ama KENDİ
# adıyla raporlanır: aşağı akış (sıfır-eşleşme politikası, provenans, paket,
# telemetri) sentetik `__group__` yerine gerçek kısıtı görür.
.pk_filter_tree_groups <- function(applied, mask, n) {
  if (!length(applied)) return(list())

  eslesen <- sum(mask)
  sutunlar <- unique(vapply(applied, function(x) as.character(x$column %||% "")[1],
                            character(1)))
  sutunlar <- sutunlar[!is.na(sutunlar) & nzchar(sutunlar)]
  if (!length(sutunlar)) sutunlar <- "__group__"

  lapply(sutunlar, function(sutun) {
    list(
      column = sutun,
      applied = Filter(function(x) identical(as.character(x$column %||% "")[1], sutun),
                       applied),
      rows_before = n, rows_after = eslesen,
      group_matches = eslesen, zero_match = eslesen == 0L,
      contradictory_bounds = FALSE,
      from_logic_group = TRUE
    )
  })
}

# KÜRATÖRLENMEMİŞ SÜTUN FİLTRELENEBİLİR SAYILMAZ.
#
# Metadata sözleşmesi `filterable` yoksa FALSE der (`pk_meta_tier0_fallbacks()`).
# Bu kapı ise sorgunun `column_meta` haritasında HİÇ GEÇMEYEN bir sütunu
# "engellenmemiş" sayıyordu: SQL sonucu yeni bir sütun kazandığında model o
# sütunu adıyla filtreleyebiliyor ve `pk_filter_leaf_mask()` onu normal biçimde
# derliyordu. `pk_meta_validate_actual_columns()` yalnızca BEYAN EDİLİP sonuçta
# OLMAYAN sütunları denetler; FAZLADAN sütunları değil. Artık `column_meta`
# tanımlıyken beyan edilmemiş sütun ENGELLENİR.
#
# `column_meta` HİÇ tanımlı değilse (Tier-0/v1 sorgular) eski davranış korunur;
# aksi hâlde metadata'sı olmayan her sorguda filtreleme tamamen ölürdü.
.pk_filter_meta_blocks <- function(query, column) {
  meta <- if (is.list(query)) (query$meta %||% query) else NULL
  sutunlar <- if (is.list(meta)) meta$column_meta else NULL
  if (!is.list(sutunlar) || !length(sutunlar)) return(FALSE)
  if (!(column %in% names(sutunlar))) return(TRUE)
  !isTRUE(pk_meta_is_filterable(query, column))
}

# Mantıksal sütun maskesi — sözlük dışı değer FALSE'a ÇEVRİLMEZ.
.pk_filter_mask_logical <- function(col_vals, leaf) {
  if (!length(leaf$values)) return(NULL)

  belirtec <- .pk_filter_ascii_lower(trimws(leaf$values))
  dogru <- belirtec %in% .PK_FILTER_TRUE_TOKENS
  yanlis <- belirtec %in% .PK_FILTER_FALSE_TOKENS

  # Tanınmayan bir mantıksal değer varsa yaprak düşürülür.
  if (any(!(dogru | yanlis))) return(NULL)

  # HEM DOĞRU HEM YANLIŞ İSTEYEN YAPRAK HİÇBİR ŞEYİ KISITLAMAZ: `c("evet", "hayir")` için `unique(dogru)` `c(TRUE, FALSE)` olur ve maske `NA` dışındaki HER satırı tutar. Yaprak "uygulandı" diye raporlanırken kullanıcı KISITLANMAMIŞ sonucu istediği alt küme sanıyordu; çözülemeyen yaprak olarak düşürülür.
  if (length(unique(dogru)) > 1L) return(NULL)

  col_vals %in% unique(dogru)
}

# Yaprakları rolüne göre ayır: alternatif / alt sınır / üst sınır / dışlama.
.pk_filter_leaf_role <- function(operation) {
  if (operation %in% PK_FILTER_EXCLUDE_OPS) return("exclude")
  if (operation %in% PK_FILTER_LOWER_OPS) return("lower")
  if (operation %in% PK_FILTER_UPPER_OPS) return("upper")
  if (operation %in% PK_FILTER_ALTERNATIVE_OPS) return("alternative")
  "alternative"
}

# Tek bir sütun grubunun maskesini kurar.
#
# Birleştirme kuralı (BAĞLAÇ KONUMSALDIR):
#   * `logic` yaprağın KENDİ niteliği değil, ÖNCEKİ yaprakla arasındaki
#     BAĞLAÇTIR: `logic = "or"` beyan eden yaprak AÇIK parçaya katılır (VEYA),
#     beyan etmeyen yaprak YENİ parça başlatır; parçalar kendi aralarında VE'lenir.
#   * İlk yaprağın bağlacı yoktur; `or` beyan etse bile parçayı BAŞLATIR.
#   * Tek yaprağın çok değerli olması zaten VEYA'dır (maske üretiminde ele alınır).
#   * Dışlamalar VE'lenen NOT'tur; yalnızca AÇIK `or` bağlacı onları VEYA parçasına taşır.
# NEDEN GRUP DÜZEYİ BAYRAK DEĞİL (PR #705 inceleme, P2): grup içindeki HERHANGİ bir `or` beyanı TÜM yaprakları VEYA havuzuna alan eski kural, beyanı OLMAYAN kardeşleri de havuza sokuyordu. `Yil > 2020 (or)`, `Yil < 2000 (or)`, `Yil != 2010 (beyansız)` girdisinde dışlama maskesi neredeyse tamamen TRUE olduğu için havuz da TRUE oluyor, `kisit` hiç daralmıyor ve grup PRATİKTE HİÇBİR kısıt uygulamıyordu; hiçbir yaprak düşmediği için `dropped` boş kalıyor, `all_dropped` FALSE oluyor ve kullanıcı sessizce GENİŞLETİLMİŞ bir popülasyon okuyordu. Konumsal okuma, bağlacın yalnızca İKİNCİ yaprakta göründüğü (`Yil > 2020` + `Yil < 2000 logic="or"`) modeli de doğru çözer: birinci yaprak parçayı başlatır, ikincisi ona KATILIR ve sonuç KESİŞİM değil BİRLEŞİM olur.
.pk_filter_column_group_mask <- function(data, leaves, query = NULL) {
  n <- nrow(data)
  uygulanan <- list()
  dusen <- list()
  parcalar <- list()

  for (leaf in leaves) {
    sonuc <- pk_filter_leaf_mask(data, leaf, query = query)
    if (!isTRUE(sonuc$ok)) {
      dusen[[length(dusen) + 1L]] <- list(leaf = leaf, reason = sonuc$reason)
      next
    }

    rol <- .pk_filter_leaf_role(leaf$operation)

    if (identical(rol, "exclude")) {
      dilim <- !sonuc$mask
      # BİLİNMEYEN DEĞER DIŞLAMAYA GİRMEZ: pozitif maske `NA` satırlarını ZATEN
      # düşürür (`pk_filter_leaf_mask()`), tersleme onları TRUE yapıyor ve
      # `not_equals`/`not_in`/`exclude` eşleşen pozitif yükleme göre DAHA GENİŞ
      # bir popülasyon raporluyordu (eşdeğer SQL yüklemi de bunları dışarıda
      # bırakır).
      if (!is.null(leaf$column) && !is.null(data[[leaf$column]])) {
        dilim[is.na(data[[leaf$column]])] <- FALSE
      }
    } else {
      dilim <- sonuc$mask
    }

    # BEYAN EDİLEN `logic = "or"` HER ROLDE ONURLANDIRILIR: `lower` / `upper` /
    # `exclude` rolündeki bir yaprak da açık bağlaçla VEYA parçasına katılabilir
    # ("Yıl > 2020 VEYA Yıl < 2000" = bir aralığın DIŞI).
    if (identical(as.character(leaf$logic %||% "")[1], "or") && length(parcalar)) {
      son <- length(parcalar)
      parcalar[[son]]$mask <- parcalar[[son]]$mask | dilim
      parcalar[[son]]$roles <- c(parcalar[[son]]$roles, rol)
    } else {
      parcalar[[length(parcalar) + 1L]] <- list(mask = dilim, roles = rol)
    }

    uygulanan[[length(uygulanan) + 1L]] <- leaf
  }

  maske <- rep(TRUE, n)
  alt_sinir_sayisi <- 0L
  ust_sinir_sayisi <- 0L
  for (parca in parcalar) {
    maske <- maske & parca$mask
    # ÇELİŞKİLİ SINIR YALNIZCA VE'LENEN (tek yapraklı) PARÇALARDA SAYILIR: bir
    # VEYA parçasındaki iki alt sınır çelişki DEĞİLDİR.
    if (length(parca$roles) == 1L) {
      if (identical(parca$roles, "lower")) alt_sinir_sayisi <- alt_sinir_sayisi + 1L
      if (identical(parca$roles, "upper")) ust_sinir_sayisi <- ust_sinir_sayisi + 1L
    }
  }

  list(
    mask = maske,
    applied = uygulanan,
    dropped = dusen,
    contradictory_bounds = alt_sinir_sayisi > 1L || ust_sinir_sayisi > 1L
  )
}

#' Düz filtre listesini derle (v2)
#'
#' Normalleştirme kuralı yalnızca DÜZ liste için geçerlidir: yapraklar sütuna
#' göre gruplanır, sütun içinde VEYA / sınırlarda VE uygulanır, sütun grupları
#' arasında VE alınır.
#'
#' @return list(mask, groups, dropped, noop_columns, ok)
pk_filter_compile <- function(data, filters, noop_ratio = NULL, query = NULL) {
  n <- nrow(data)
  bos <- list(
    mask = rep(TRUE, n), groups = list(), dropped = list(),
    noop_columns = character(0), ok = TRUE, requested = 0L, all_dropped = FALSE
  )

  filters <- if (is.list(filters)) filters else list()
  if (!length(filters) || n == 0L) return(bos)

  # AÇIK MANTIK GRUPLARI (inert veri yapısı).
  #
  # `filter_expression` (çalıştırılabilir R metni) kaldırıldığı için iç içe
  # VEYA/VE gereksinimi burada VERİ olarak temsil edilir:
  #   list(operator = "or", children = list(<yaprak>, <yaprak veya grup>))
  # Hiçbir aşamada `parse()`/`eval()` yoktur; yalnızca izin verilen işlemler
  # değerlendirilir.
  gruplar_agac <- Filter(.pk_filter_is_group_node, filters)
  filters <- Filter(function(x) !.pk_filter_is_group_node(x), filters)

  agac_maskesi <- rep(TRUE, n)
  agac_dusen <- list()
  agac_uygulanan <- list()
  agac_reddedildi <- FALSE
  for (dugum in gruplar_agac) {
    sonuc <- .pk_filter_eval_group(data, dugum, query = query)
    agac_dusen <- c(agac_dusen, sonuc$dropped)
    agac_uygulanan <- c(agac_uygulanan, sonuc$applied)
    # REDDEDİLEN GRUP (`mask = NULL`) KISITSIZ GRUPTAN AYRILIR: eskiden ikisi de
    # atlanıyordu; model bir grup düğümü + bir düz yaprak gönderdiğinde grup
    # reddedilse bile `uygulanan_sayisi > 0` kalıyor, `all_dropped` FALSE
    # oluyordu ve politika katmanı REDDEDEMİYORDU. Analiz o zaman TÜM yetkili
    # 2024 kümesini "istenen popülasyon" diye raporluyordu.
    if (is.null(sonuc$mask)) agac_reddedildi <- TRUE
    else agac_maskesi <- agac_maskesi & sonuc$mask
  }

  if (!length(filters)) {
    if (!length(gruplar_agac)) return(bos)
    bos$mask <- agac_maskesi
    bos$dropped <- agac_dusen
    bos$requested <- length(agac_uygulanan) + length(agac_dusen)
    bos$all_dropped <- isTRUE(agac_reddedildi) ||
      (!length(agac_uygulanan) && length(agac_dusen) > 0L)
    if (length(agac_uygulanan)) bos$groups <- .pk_filter_tree_groups(
      agac_uygulanan, agac_maskesi, n
    )
    return(bos)
  }

  if (is.null(noop_ratio) && exists("pk_config_resolve", mode = "function", inherits = TRUE)) {
    noop_ratio <- tryCatch(pk_config_resolve("MERGEN_PK_NOOP_FILTER_RATIO"), error = function(e) 0.95)
  }
  if (is.null(noop_ratio) || !is.finite(noop_ratio)) noop_ratio <- 0.95

  yapraklar <- lapply(filters, pk_filter_normalize_leaf)

  gecersiz <- Filter(function(x) !isTRUE(x$ok), yapraklar)
  gecerli <- Filter(function(x) isTRUE(x$ok), yapraklar)

  dusen <- c(agac_dusen, lapply(gecersiz, function(x) list(leaf = x, reason = x$reason)))
  istenen <- length(yapraklar) + length(agac_uygulanan) + length(agac_dusen)

  if (!length(gecerli)) {
    # Düz atama; `utils::modifyList()` adsız listeleri (dropped) düşürür.
    bos$mask <- agac_maskesi
    bos$dropped <- dusen
    bos$requested <- istenen
    # UYGULANAN MANTIK GRUBU BU DALDA DA KORUNUR (PR #719 inceleme, P2): grup düşünce `pk_filter_zero_match_policy()` `sifir_gruplar` görmüyor, sıfır-eşleşme reddi ve açıklaması ATLANIYOR, köken/`Bilgi` sayfası da aynı kısıtı kaybediyordu.
    if (length(agac_uygulanan)) bos$groups <- .pk_filter_tree_groups(
      agac_uygulanan, agac_maskesi, n
    )
    # HİÇBİR yaprak uygulanamadı: çağıran taraf bunu "filtre yoktu" ile
    # KARIŞTIRMAMALIDIR; politika katmanı bu bayrağı görüp reddeder.
    bos$all_dropped <- isTRUE(agac_reddedildi) || !length(agac_uygulanan)  # REDDEDİLEN MANTIK GRUBU BU YOLDA DA SAYILIR: aşağıdaki ana dönüş `agac_reddedildi` bayrağını birleştiriyordu, bu erken dönüş birleştirmiyordu; reddetme yalnızca `__group__` düşme kaydına bağlı kalıyordu.
    return(bos)
  }

  sutunlar <- unique(vapply(gecerli, function(x) x$column, character(1)))

  # SÜTUNLAR ARASI `or` BEYANI SESSİZCE VE'LENMEZ (karar `helpers_pk_filter_group.R` içindedir; VEYA semantiğinin sahibi orasıdır).
  .or_ayikla <- .pk_filter_reject_crosscolumn_or(gecerli, sutunlar)
  dusen <- c(dusen, .or_ayikla$dropped)
  gecerli <- .or_ayikla$valid
  sutunlar <- .or_ayikla$columns

  toplam_maske <- agac_maskesi
  # GRUP YAPRAKLARI DA `groups` İÇİNDE RAPORLANIR.
  #
  # Model açık bir mantık grubu ile düz filtreyi BİRLİKTE gönderdiğinde
  # (`(Proje=A OR Proje=B) AND Yil=2024`), grup maskesi UYGULANIYOR ama
  # `groups` yalnızca düz filtreleri taşıyordu. Analiz paketi, telemetri,
  # provenans alt bilgisi ve dışa aktarım bilgisi bu yüzden sonucu GERÇEKTEN
  # belirleyen proje kısıtını atlıyordu. Ayrıca birincil varlık grubun İÇİNDE
  # olduğunda sıfır-eşleşme politikası `__group__` sentetik adını görüyor,
  # birincil varlık reddini üretemiyordu; yapraklar GERÇEK sütun adlarıyla
  # raporlanır.
  gruplar <- .pk_filter_tree_groups(agac_uygulanan, agac_maskesi, n)
  etkisiz <- character(0)
  uygulanan_sayisi <- length(agac_uygulanan)

  for (sutun in sutunlar) {
    grup_yapraklari <- Filter(function(x) identical(x$column, sutun), gecerli)
    grup <- .pk_filter_column_group_mask(data, grup_yapraklari, query = query)
    dusen <- c(dusen, grup$dropped)

    if (!length(grup$applied)) next
    uygulanan_sayisi <- uygulanan_sayisi + length(grup$applied)

    onceki <- sum(toplam_maske)
    toplam_maske <- toplam_maske & grup$mask
    sonraki <- sum(toplam_maske)
    grup_eslesme <- sum(grup$mask)

    # ETKİSİZLİK (no-op) HAYATTA KALAN SATIRLARA GÖRE ÖLÇÜLÜR.
    #
    # Eskiden oran TÜM veri kümesine (`n`) bölünüyordu. Diğer filtreler
    # kümeyi 5 satıra indirdiğinde, o 5 satırın hepsini koruyan bir filtre
    # 5/1000 = %0.5 hesaplanıyor ve GERÇEKTEN etkisiz olduğu hâlde etkili
    # sayılıyordu; ifşa hattı da bu yüzden sessiz kalıyordu.
    payda <- max(onceki, 1L)
    if (onceki > 0L && sonraki > 0L && (sonraki / payda) > noop_ratio) {
      etkisiz <- c(etkisiz, sutun)
    }

    gruplar[[length(gruplar) + 1L]] <- list(
      column = sutun,
      applied = grup$applied,
      rows_before = onceki,
      rows_after = sonraki,
      group_matches = grup_eslesme,
      zero_match = grup_eslesme == 0L,
      contradictory_bounds = isTRUE(grup$contradictory_bounds)
    )
  }

  list(
    mask = toplam_maske,
    groups = gruplar,
    dropped = dusen,
    noop_columns = etkisiz,
    ok = TRUE,
    requested = istenen,
    all_dropped = isTRUE(agac_reddedildi) ||
      (uygulanan_sayisi == 0L && length(dusen) > 0L)
  )
}
