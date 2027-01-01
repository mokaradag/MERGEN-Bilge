# ==============================================================================
# Dosya Yolu: R/helpers_pk_answer_compose.R
# Açıklama: Yanıt kompozisyonu — düzyazı + tablo + ek yönlendirmesi (§5.8).
#
#           Sözleşme:
#             * Düzyazı MODELE aittir ve yalnızca pakette bulunan olguları
#               alıntılayabilir; hiçbir aritmetik yapmaz.
#             * TABLO R'ye aittir ve model tarafından ASLA yeniden üretilmez.
#               Bu yüzden sistem isteminden "markdown tablo üret" talimatı
#               kaldırılmıştır (D20 / §5.8) — o talimat aracın en yüksek riskli,
#               en düşük değerli LLM görevi ve yuvarlanmış/uydurulmuş sayıların
#               doğrudan kaynağıydı.
#             * EK R'ye aittir: tam yetkili+filtreli sonuç ya eksiksiz aktarılır
#               ya da açıkça reddedilir; sessizce kırpılmış bir dosya "eksiksiz"
#               diye sunulmaz.
#             * R'ye ait tablo hücreleri de VERİDİR: markdown bağlantı/görsel
#               söz dizimi etkisizleştirilir, sayılar sütun metadata'sıyla
#               (birim / ondalık / yüzde ölçeği) biçimlenir.
#
#           Eşik kuralları SIRALIDIR ve İLK EŞLEŞEN KAZANIR. Sıra olmadan
#           100 satır x 20 sütunluk bir sonuç hem "<= 200 satır" hem "> 12 sütun"
#           koşulunu sağlar ve iki uygulama farklı davranır.
#
#           Dosya bilerek SAFTIR: Shiny/reactive/DB/ağ/LLM bağımlılığı yoktur.
# ==============================================================================

# TAM SAYI VEYA YEDEK: sifir uzunluk / NA / sayisal olmayan deger yedege duser
# ve sonuc en az 1 olur.
.pk_compose_int_or <- function(x, yedek) {
  v <- suppressWarnings(as.integer(x)[1])
  if (length(v) != 1L || is.na(v)) return(yedek)
  max(1L, v)
}

# Yapilandirma degerini cozup TAM SAYIYA indirger.
.pk_compose_int_cfg <- function(key, query_meta, yedek) {
  .pk_compose_int_or(.pk_compose_cfg(key, query_meta, yedek), yedek)
}

.pk_compose_cfg <- function(key, query_meta = NULL, fallback) {
  if (!exists("pk_config_resolve", mode = "function", inherits = TRUE)) return(fallback)
  tryCatch(pk_config_resolve(key, query_meta = query_meta), error = function(e) fallback)
}

# Kullanıcının açıkça liste/döküm/rapor/excel istediği KÖKLER. Türkçe eklemeli
# bir dildir; bu yüzden kök EŞLEŞMESİ sözcük başında aranır ("listeyi",
# "excel'e", "raporunu" hepsi sayılır) ama sözcük ORTASINDA aranmaz.
PK_COMPOSE_EXPORT_HINTS <- c(
  "liste", "listele", "listeyi", "dokum", "döküm", "rapor", "excel",
  "xlsx", "disa aktar", "dışa aktar", "indir", "tablo halinde", "csv"
)

PK_COMPOSE_CSV_HINTS <- c("csv")
PK_COMPOSE_XLSX_HINTS <- c("excel", "xlsx")

# Olumsuzlama: "Excel istemiyorum", "rapor gerek yok", "dosya olmasın".
# TEK BASINA `degil` de olumsuzlamadir: "CSV degil, Excel istiyorum" isteginde
# ilk cumlecik olumsuz sayilmadigi icin `bicim` "csv" olarak kilitleniyor ve
# analiz kullanicinin REDDETTIGI bicimi disa aktariyordu.
#
# `pk_tr_fold()` yalnizca KUCULTUR; Turkce harfleri ASCII'ye INDIRGEMEZ. Bu
# yuzden Turkce harf tasiyan her belirtec HER IKI yazimla da listelenir
# (`PK_COMPOSE_EXPORT_HINTS` icindeki "dokum"/"döküm" ciftiyle ayni kural).
PK_COMPOSE_NEGATIONS <- c(
  "isteme", "istemem", "istemiyor", "gerek yok", "gerekmiyor",
  "degil", "değil", "gerekli degil", "gerekli değil", "lazim degil",
  "lazım değil", "olmasin", "olmasın", "hayir", "hayır", "yollama",
  "gonderme", "gönderme", "ekleme", "cikarma", "çıkarma",
  "olusturma", "oluşturma", "uretme", "üretme"
)

.pk_compose_fold <- function(x) {
  txt <- as.character(x %||% "")[1]
  if (is.na(txt)) return("")
  if (exists("pk_tr_fold", mode = "function", inherits = TRUE)) {
    katlanmis <- tryCatch(pk_tr_fold(txt), error = function(e) NULL)
    if (is.character(katlanmis) && length(katlanmis) == 1L && !is.na(katlanmis)) {
      return(katlanmis)
    }
  }
  # pk_tr_fold yoksa SESSİZCE tolower()'a düşmek yerine yalnızca ASCII katlanır;
  # Türkçe İ/I eşlemesi tahmin edilmez.
  chartr("ABCDEFGHIJKLMNOPQRSTUVWXYZ", "abcdefghijklmnopqrstuvwxyz", txt)
}

# Kök, sözcük BAŞINDA mı geçiyor? ("excel" -> "excelde" evet, "makexcel" hayır)
#
# Eşleşme SABİT metinle yapılır; ipucu köklerini düzenli ifadeye kaçırmak
# gereksiz ve kırılgandır (köşeli ifade içinde `{}` TRE'de geçersizdir).
.pk_compose_has_root <- function(katlanmis, kok) {
  if (!nzchar(kok)) return(FALSE)

  konum <- gregexpr(kok, katlanmis, fixed = TRUE)[[1]]
  if (identical(konum[1], -1L)) return(FALSE)

  # HER EŞLEŞME KENDİ ÖNCEKİ KARAKTERİYLE DENETLENİR.
  #
  # `katlanmis` SKALER olduğu için `substr()` `konum` birden çok konum taşısa
  # da TEK bir değer döndürür; `ifelse()` onu tüm konumlara geri dönüştürüp
  # her eşleşmeyi İLK eşleşmenin önceki karakterine göre yargılıyordu.
  # "makexcel excel" (kök `excel`) örneğinde konumlar 4 ve 10, önceki karakter
  # ise ikisi için de 3. konumdaki `k` sanılıyor; bağımsız ikinci geçiş
  # tanınmıyor ve AÇIK bir dışa aktarım isteği yok sayılıyordu.
  onceki <- vapply(konum, function(k) {
    if (k <= 1L) "" else substr(katlanmis, k - 1L, k - 1L)
  }, character(1))
  any(konum == 1L | !grepl("^[a-z0-9]$", onceki))
}

# OLUMSUZLAMANIN KAPSAMI CÜMLECİĞİN TAMAMI DEĞİL, KOMŞU İPUCUDUR.
#
# Türkçede olumsuzlama nesnenin ARDINDAN gelir ("Excel istemiyorum",
# "CSV değil"). Cümleciğin tamamını atmak aynı cümlecikteki OLUMLU ipucunu da
# düşürüyordu: "Excel istemiyorum CSV gönder" isteğinde hiç ek üretilmiyordu.
# Cümlecik olumsuzlama belirteçlerine göre bölünür ve YALNIZCA son belirteçten
# SONRAKİ parça olumlu sayılır; öncesindeki her şey olumsuzlanmış kabul edilir.
# OLUMSUZLAMA KÖKÜ SÖZCÜK BAŞINDA OLMALI; `-ma/-me` KÖKLERİ EK DENETİMİ İSTER.
#
# `gonderme` / `ekleme` / `olusturma` / `uretme` / `isteme` kökleri SIRADAN
# OLUMLU istek biçimlerinin İÇİNDE de geçer: "göndermeni istiyorum",
# "eklemeni istiyorum", "rapor oluşturmanı istiyorum". Çıplak alt dize
# eşleşmesi bunları olumsuzlama sayıyor, olumlu kapsam "ni istiyorum"a
# düşüyor, hiçbir ipucu eşleşmiyor ve KULLANICININ İSTEDİĞİ dışa aktarım
# sessizce düşüyordu. Bu kökler yalnızca sözcük ORADA BİTİYORSA ya da ardından
# GERÇEK bir olumsuz emir eki geliyorsa olumsuzlama sayılır.
.PK_COMPOSE_NEG_STEM_SUFFIX_REQUIRED <- c(
  "yollama", "gonderme", "gönderme", "ekleme", "cikarma", "çıkarma",
  "olusturma", "oluşturma", "uretme", "üretme", "isteme"
)

.PK_COMPOSE_NEG_IMPERATIVE_SUFFIX <-
  "^(yin|yın|yiniz|yınız|yiz|yız|sin|sın|sinler|sınlar)"

.PK_COMPOSE_WORD_CHAR <- "[a-z0-9çğıöşü]"

.pk_compose_negation_is_real <- function(cumle, bas, kok) {
  onceki <- if (bas == 1L) "" else substr(cumle, bas - 1L, bas - 1L)
  if (nzchar(onceki) && grepl(.PK_COMPOSE_WORD_CHAR, onceki)) return(FALSE)

  if (!(kok %in% .PK_COMPOSE_NEG_STEM_SUFFIX_REQUIRED)) return(TRUE)

  kalan <- substr(cumle, bas + nchar(kok), nchar(cumle))
  if (!nzchar(kalan) || !grepl(paste0("^", .PK_COMPOSE_WORD_CHAR), kalan)) return(TRUE)
  grepl(.PK_COMPOSE_NEG_IMPERATIVE_SUFFIX, kalan, perl = TRUE)
}

.pk_compose_positive_span <- function(cumle) {
  sonlar <- integer(0)
  for (n in PK_COMPOSE_NEGATIONS) {
    kok <- .pk_compose_fold(n)
    if (!nzchar(kok)) next
    konum <- gregexpr(kok, cumle, fixed = TRUE)[[1]]
    if (identical(konum[1], -1L)) next
    for (bas in as.integer(konum)) {
      if (!.pk_compose_negation_is_real(cumle, bas, kok)) next
      sonlar <- c(sonlar, bas + nchar(kok))
    }
  }
  if (!length(sonlar)) return(cumle)

  bas <- max(sonlar)
  if (bas > nchar(cumle)) return("")
  substr(cumle, bas, nchar(cumle))
}

#' Kullanıcının dışa aktarım niyeti (biçim dâhil)
#'
#' Çıplak alt dize eşleşmesi `Excel istemiyorum; sadece özetle` isteğini de
#' "Excel istiyor" sayıyor ve kullanıcının AÇIK talimatına rağmen tam eki ve
#' G/Ç'sini zorluyordu. Niyet cümlecik cümlecik değerlendirilir; olumsuzlama
#' taşıyan cümlecikteki ipucu SAYILMAZ.
#'
#' @return `list(wants = , format = "xlsx"|"csv"|NA_character_)`
pk_compose_export_intent <- function(user_prompt) {
  katlanmis <- .pk_compose_fold(user_prompt)
  if (!nzchar(katlanmis)) return(list(wants = FALSE, format = NA_character_))

  cumlecikler <- unlist(strsplit(katlanmis, "[.;:\n]|,| ama | ancak | fakat ", perl = TRUE))
  cumlecikler <- trimws(cumlecikler)
  cumlecikler <- cumlecikler[nzchar(cumlecikler)]
  if (!length(cumlecikler)) cumlecikler <- katlanmis

  istiyor <- FALSE
  bicim <- NA_character_

  for (cumle in cumlecikler) {
    olumlu <- .pk_compose_positive_span(cumle)
    if (!nzchar(trimws(olumlu))) next

    eslesen <- Filter(function(ipucu) {
      .pk_compose_has_root(olumlu, .pk_compose_fold(ipucu))
    }, PK_COMPOSE_EXPORT_HINTS)
    if (!length(eslesen)) next

    istiyor <- TRUE
    if (is.na(bicim)) {
      if (any(vapply(PK_COMPOSE_CSV_HINTS, function(h) {
        .pk_compose_has_root(olumlu, .pk_compose_fold(h))
      }, logical(1)))) {
        bicim <- "csv"
      } else if (any(vapply(PK_COMPOSE_XLSX_HINTS, function(h) {
        .pk_compose_has_root(olumlu, .pk_compose_fold(h))
      }, logical(1)))) {
        bicim <- "xlsx"
      }
    }
  }

  list(wants = istiyor, format = bicim)
}

#' Kullanıcı açıkça liste/dışa aktarım istedi mi?
pk_compose_wants_export <- function(user_prompt) {
  isTRUE(pk_compose_export_intent(user_prompt)$wants)
}

#' Sunum kipini belirle (SIRALI, ilk eşleşen kazanır)
#'
#' @return `list(mode = "attachment"|"inline_table"|"dt", rule=, preview_rows=,
#'   format=)`
pk_compose_decide <- function(rows, cols, user_prompt = "", query_meta = NULL) {
  rows <- suppressWarnings(as.integer(rows %||% 0L))
  cols <- suppressWarnings(as.integer(cols %||% 0L))
  if (is.na(rows)) rows <- 0L
  if (is.na(cols)) cols <- 0L

  # YAPILANDIRMA DEĞERİ TAM SAYIYA İNDİRGENİR. `.pk_compose_cfg()` yalnızca
  # çözücü YOKSA/HATA verirse yedeğe döner; çözülen ama sayısal olmayan bir
  # değer olduğu gibi geçerdi. Karakter değerde `rows > dt_satir` METİN
  # karşılaştırması yapar ("100" > "200" TRUE); `NA` değerde `if (NA)` tüm v2
  # kompozisyonunu düşürür.
  onizleme <- .pk_compose_int_cfg("MERGEN_PK_PREVIEW_ROWS", query_meta, 10L)
  dt_satir <- .pk_compose_int_cfg("MERGEN_PK_DT_MAX_ROWS", query_meta, 200L)
  dt_sutun <- .pk_compose_int_cfg("MERGEN_PK_INLINE_MAX_COLS_DT", query_meta, 12L)
  ic_satir <- .pk_compose_int_cfg("MERGEN_PK_INLINE_MAX_ROWS", query_meta, 15L)
  ic_sutun <- .pk_compose_int_cfg("MERGEN_PK_INLINE_MAX_COLS", query_meta, 8L)

  niyet <- pk_compose_export_intent(user_prompt)

  if (isTRUE(niyet$wants)) {
    return(list(mode = "attachment", rule = 1L, preview_rows = onizleme,
                format = niyet$format))
  }
  if (rows > dt_satir || cols > dt_sutun) {
    return(list(mode = "attachment", rule = 2L, preview_rows = onizleme,
                format = NA_character_))
  }
  if (rows <= ic_satir && cols <= ic_sutun) {
    return(list(mode = "inline_table", rule = 3L, preview_rows = rows,
                format = NA_character_))
  }

  list(mode = "dt", rule = 4L, preview_rows = onizleme, format = NA_character_)
}

#' Model metnini R'ye ait blok eklenebilecek hâle getir
#'
#' Kapatılmamış bir çitli kod bloğu, ardına eklenen tabloyu/eki/alt bilgiyi
#' kendi içine alır: indirme bağlantısı tıklanamaz, alt bilgi kod gibi görünür.
pk_compose_close_markdown <- function(text) {
  txt <- as.character(text %||% "")[1]
  if (length(txt) != 1L || is.na(txt) || !nzchar(txt)) return("")

  # AÇIK ÇİT KENDİ AYRACIYLA KAPATILIR.
  #
  # Yalnızca çit SAYISINI saymak ve her durumda ``` eklemek, `~~~` ile açılmış
  # bir bloğu KAPATMAZ: ardına eklenen tablo, indirme bağlantıları ve yetkili
  # alt bilgi kod bloğunun İÇİNDE kalır (bağlantı tıklanamaz olur). Ayraç
  # durumu satır satır izlenir; açık kalan ayracın AYNISI eklenir.
  #
  # AYRACIN TAM BİÇİMİ SAKLANIR (karakter + UZUNLUK).
  #
  # Eskiden ayraç `substr(..., 1L, 3L)` ile ÜÇ karaktere kırpılıyordu. Dört
  # ters tırnakla (` ```` `) açılmış bir blok, içindeki sıradan üç ters tırnaklı
  # satırla KAPANMIŞ sayılıyor; Markdown ise bloğu AÇIK kabul ediyordu. Eklenen
  # tablo ve indirme bağlantıları yine kod bloğunun içinde kalıyordu.
  #
  # CommonMark kuralı: kapanış çiti AYNI karakteri kullanır, açılıştan KISA
  # OLAMAZ ve satırda çitten başka (boşluk dışında) bir şey TAŞIYAMAZ. Bilgi
  # dizesi (` ```python `) yalnızca AÇILIŞTA bulunabilir.
  satirlar <- strsplit(txt, "\n", fixed = TRUE)[[1]]
  acik_kar <- NA_character_
  acik_uzunluk <- NA_integer_
  for (satir in satirlar) {
    eslesme <- regmatches(satir, regexpr("^\\s*(`{3,}|~{3,})", satir, perl = TRUE))
    if (!length(eslesme)) next
    ayrac <- trimws(eslesme[1])
    kar <- substr(ayrac, 1L, 1L)
    uzunluk <- nchar(ayrac, type = "chars")
    if (is.na(acik_kar)) {
      acik_kar <- kar
      acik_uzunluk <- uzunluk
      next
    }
    # Farklı ayraç ya da kısa ayraç, açık blok İÇİNDE sıradan metindir.
    if (!identical(kar, acik_kar) || uzunluk < acik_uzunluk) next
    # Kapanış çiti bilgi dizesi taşıyamaz.
    kalan <- sub("^\\s*(`{3,}|~{3,})\\s*$", "", satir, perl = TRUE)
    if (nzchar(kalan)) next
    acik_kar <- NA_character_
    acik_uzunluk <- NA_integer_
  }

  if (!is.na(acik_kar)) txt <- paste0(txt, "\n", strrep(acik_kar, acik_uzunluk))

  txt
}

# Markdown yapısını bozabilecek karakterleri etkisizleştirir. Ham HTML kaçışı
# merkezî markdown güvenlik sınırında yapılır; buradaki amaç hem tablo
# yapısının bir hücre yüzünden kırılmaması hem de VERİ DEĞERİNİN etkin
# bağlantı/görsele dönüşememesidir.
.pk_compose_escape <- function(txt, max_chars = 120L) {
  if (length(txt) != 1L || is.na(txt)) txt <- ""
  txt <- gsub("[\r\n\t]+", " ", txt)
  txt <- gsub("|", "\\|", txt, fixed = TRUE)
  # `[etiket](url)` ve `![](url)` veri hücresinden ETKİN bağlantı/görsel
  # üretemez; köşeli parantezler kırpmadan sonra varlık olarak yazılır ve görünen
  # ad kaynaktaki adla aynı kalır.
  # KÜME PARANTEZİ SİLİNMEZ, ÇİFTİ BOZULUR. R'ye ait blok köken çözümlemesinden
  # SONRA eklenir; bir hücredeki yuva söz dizimi çözülmez ve kullanıcıya HAM
  # jeton olarak görünürdü. Her parantezi silmek ise meşru veri değerlerini
  # (`Proje {A-17}`, JSON hücreleri) bozuyor, `A{B}` ile `AB` gibi FARKLI
  # değerleri aynı gösterime indiriyordu; yalnızca çift parantez ayrılır.
  # Üç ve daha uzun diziler de ayrılır (`{{{fact:x}}}`): her bitişik çift bölünür.
  txt <- gsub("\\{(?=\\{)", "{ ", txt, perl = TRUE)
  txt <- gsub("\\}(?=\\})", "} ", txt, perl = TRUE)
  txt <- trimws(gsub("[[:space:]]+", " ", txt))

  kirpildi <- nchar(txt) > max_chars
  if (kirpildi) txt <- paste0(substr(txt, 1L, max_chars), "…")
  txt <- stringi::stri_replace_all_fixed(txt, c("[", "]", "`", "*"),
                                         c("&#91;", "&#93;", "&#96;", "&#42;"), vectorize_all = FALSE)

  list(text = txt, truncated = kirpildi)
}

# Sayısal hücreler dışa aktarımla AYNI değer sözleşmesini kullanır: kesir
# olarak saklanan bir yüzde (`0,613`) tabloda `%61,3` görünür, `points`
# ölçeğindeki `61,3` de öyle. Ölçek beyan edilmemişse değer ÖLÇEKLENMEZ ve
# yüzde işareti EKLENMEZ (tahmin, tam da %6130,0 hatasını üreten davranıştır).
.pk_compose_cell <- function(x, cmeta = NULL, max_chars = 120L) {
  cmeta <- if (is.list(cmeta)) cmeta else list()

  if (inherits(x, "Date") || inherits(x, "POSIXt")) {
    return(.pk_compose_escape(format(x), max_chars))
  }

  # integer64 KESİNLİĞİ TABLODA DA KORUNUR.
  #
  # `bit64::integer64` için `is.numeric()` FALSE'tur, bu yüzden eskiden en
  # alttaki `as.character(x)` dalına düşüyordu ve o dal doğru davranıyordu.
  # Ancak bir ölçü sütunu double'a çevrilmiş integer64 taşıdığında (2^53 üstü)
  # `pk_fmt_number()` yuvarlanmış bir sayı basardı. Değer zaten integer64 ise
  # KAYIPSIZ metin gösterimi kullanılır; biçimlendirici devreye girmez.
  if (inherits(x, "integer64")) {
    return(.pk_compose_escape(format(x, scientific = FALSE), max_chars))
  }

  if (is.numeric(x)) {
    birim <- as.character(cmeta$unit %||% "")[1]
    if (is.na(birim)) birim <- ""
    ondalik <- cmeta$decimals
    olcek <- as.character(cmeta$percent_scale %||% "")[1]

    if (identical(birim, "%")) {
      if (identical(olcek, "fraction")) {
        return(.pk_compose_escape(
          paste0("%", pk_fmt_number(x * 100, ondalik %||% 1L)), max_chars))
      }
      if (identical(olcek, "points")) {
        return(.pk_compose_escape(
          paste0("%", pk_fmt_number(x, ondalik %||% 1L)), max_chars))
      }
      return(.pk_compose_escape(pk_fmt_number(x, ondalik), max_chars))
    }

    return(.pk_compose_escape(pk_fmt_number(x, ondalik, if (nzchar(birim)) birim else NULL),
                              max_chars))
  }

  .pk_compose_escape(as.character(x), max_chars)
}

# Başlık: metadata etiketi + birim. Yüzde sütunlarında ölçek beyan edilmemişse
# birim başlıkta "(%)" olarak görünür (dışa aktarımla aynı sözleşme).
.pk_compose_header <- function(column, cmeta) {
  cmeta <- if (is.list(cmeta)) cmeta else list()
  ham_etiket <- as.character(cmeta$label %||% "")[1]; if (length(ham_etiket) != 1L || is.na(ham_etiket)) ham_etiket <- ""  # ETİKET ÖNCE SKALERE İNDİRGENİR: `%||%` yalnızca `NULL` değerini değiştirir, dolayısıyla `label = character(0)` için `is.character()` TRUE, `nzchar(character(0))` ise `logical(0)` dönüyor ve `&&` sıfır uzunluklu koşulla `if` içinde HATA fırlatıyordu; `pk_compose_markdown_table()` düşüyor ve tüm v2 kompozisyonu hataya çeviriyordu. Bu dosyadaki diğer yardımcılar (`birim`, `percent_scale`) zaten aynı indirgemeyi uygular.
  etiket <- if (nzchar(ham_etiket)) ham_etiket else column
  birim <- as.character(cmeta$unit %||% "")[1]
  if (is.na(birim)) birim <- ""

  if (identical(birim, "%") &&
      !(as.character(cmeta$percent_scale %||% "")[1] %in% c("points", "fraction"))) {
    etiket <- sprintf("%s (%%)", etiket)
  } else if (nzchar(birim) && !identical(birim, "%") && !grepl(birim, etiket, fixed = TRUE)) {
    etiket <- sprintf("%s (%s)", etiket, birim)
  }

  .pk_compose_escape(etiket, 60L)$text
}

#' Deterministik markdown tablo (R'ye aittir; model üretmez)
#' @param attachment_available Ek dosya GERÇEKTEN üretildi mi? `inline_table`
#'   kipinde `pk_export_build()` HİÇ çağrılmaz; hücre kırpma notunun "tam
#'   değerler ek dosyadadır" demesi kullanıcıya var olmayan bir dosya vaat
#'   ediyor ve kırpılan içerik ERİŞİLEMEZ kalıyordu.
#' @param view `pk_focus_view()` çıktısı; sıralandıysa tablo notu yönü söyler.
pk_compose_markdown_table <- function(data, max_rows = 15L, max_cols = 12L, meta = list(),
                                      attachment_available = TRUE, view = NULL) {
  if (!is.data.frame(data) || !nrow(data) || !ncol(data)) return(NULL)

  # SAYISAL OLMAYAN SINIR VARSAYILANA DÜŞER: `max(1L, NA_integer_)` `NA` kalır
  # ve `utils::head(data, NA)` TÜM kompozisyonu hataya düşürürdü.
  max_rows <- .pk_compose_int_or(max_rows, 15L)
  max_cols <- .pk_compose_int_or(max_cols, 12L)

  gorunur <- utils::head(data, max_rows)
  satir_sayisi <- view$rows %||% nrow(data)
  sutun_sayisi <- view$cols %||% ncol(data)
  sutun_kirp <- sutun_sayisi > max_cols
  if (sutun_kirp) gorunur <- gorunur[, seq_len(max_cols), drop = FALSE]

  sutun_meta <- if (is.list(meta) && is.list(meta$column_meta)) meta$column_meta else list()
  basliklar <- vapply(names(gorunur), function(s) .pk_compose_header(s, sutun_meta[[s]]),
                      character(1))

  satirlar <- c(
    paste0("| ", paste(basliklar, collapse = " | "), " |"),
    paste0("|", paste(rep("---", length(basliklar)), collapse = "|"), "|")
  )

  kirpilan_hucre <- 0L
  for (i in seq_len(nrow(gorunur))) {
    hucreler <- character(ncol(gorunur))
    for (j in seq_along(gorunur)) {
      sonuc <- .pk_compose_cell(gorunur[[j]][i], sutun_meta[[names(gorunur)[j]]])
      hucreler[j] <- sonuc$text
      if (isTRUE(sonuc$truncated)) kirpilan_hucre <- kirpilan_hucre + 1L
    }
    satirlar <- c(satirlar, paste0("| ", paste(hucreler, collapse = " | "), " |"))
  }

  kapsam <- c(
    if (satir_sayisi > max_rows) {
      sprintf("%s kaydın ilk %s kaydı", pk_fmt_number(satir_sayisi, 0L), pk_fmt_number(max_rows, 0L))
    },
    if (sutun_kirp) {
      sprintf(if (length(view$cols)) "%s sütundan seçilen %s sütun" else "%s sütunun ilk %s sütunu", pk_fmt_number(sutun_sayisi, 0L), pk_fmt_number(max_cols, 0L))
    }
  )
  notlar <- if (length(kapsam)) paste(paste(kapsam, collapse = ", "), "gösteriliyor") else character(0)
  if (length(view$sorted_by)) {
    yonler <- if (identical(view$sort_type, "text")) {
      c("Z’den A’ya", "A’dan Z’ye")
    } else if (identical(view$sort_type, "numeric") || is.numeric(data[[view$sorted_by]])) {
      c("büyükten küçüğe", "küçükten büyüğe")
    } else {
      c("yeniden eskiye", "eskiden yeniye")
    }
    notlar <- c(notlar, sprintf(
      "%s değerine göre %s sıralı", .pk_compose_header(view$sorted_by, sutun_meta[[view$sorted_by]]),
      yonler[if (identical(view$order, "desc")) 1L else 2L]
    ))
  }
  # Hücre kırpması da AÇIKÇA bildirilir: 60. karakterden sonra ayrışan iki
  # proje adı aksi hâlde ayırt edilemez görünürdü.
  if (kirpilan_hucre > 0L) {
    notlar <- c(notlar, if (isTRUE(attachment_available)) {
      sprintf("%s uzun hücre kısaltıldı, tam metin ek dosyada",
              pk_fmt_number(kirpilan_hucre, 0L))
    } else {
      sprintf("%s uzun hücre kısaltıldı, tam metin için Excel dosyası isteyin",
              pk_fmt_number(kirpilan_hucre, 0L))
    })
  }

  if (length(notlar)) {
    satirlar <- c(satirlar, sprintf("\n_%s._", paste(notlar, collapse = "; ")))
  }

  paste(satirlar, collapse = "\n")
}

#' Ek (attachment) kartının kullanıcıya görünen metni
pk_compose_attachment_card <- function(artifact) {
  if (!is.list(artifact)) return(NULL)

  if (identical(artifact$status, "refused")) {
    return(paste0("\n\nDosya hazırlanmadı. ",
                  as.character(artifact$message %||% "")[1]))
  }
  if (identical(artifact$status, "failed")) {
    return(paste0("\n\nDosya hazırlanamadı. ",
                  as.character(artifact$message %||% "")[1]))
  }
  # Açıkça Excel/CSV istenen ama sıfır satır dönen bir sorgu SESSİZ kalmamalı.
  if (identical(artifact$status, "empty")) {
    return(paste0("\n\n", as.character(
      artifact$message %||% "Dosyaya aktarılacak kayıt bulunamadı."
    )[1]))
  }
  if (!length(artifact$files %||% list())) return(NULL)

  satirlar <- vapply(artifact$files, function(dosya) {
    boyut <- suppressWarnings(file.info(dosya$path)$size[1])
    etiket <- paste(c(
      sprintf("**%s** %s", if (length(dosya$title)) .pk_etiket_gosterimi(dosya$title) else .pk_compose_escape(dosya$name)$text,
              if (identical(dosya$format, "csv")) "CSV dosyası" else "Excel dosyası"),
      sprintf("%s kayıt, %s sütun", pk_fmt_number(dosya$rows, 0L), pk_fmt_number(dosya$cols, 0L)),
      if (!is.na(boyut)) sprintf("%s KB", pk_fmt_number(max(1, boyut / 1024), 0L))
    ), collapse = " · ")
    if (is.null(dosya$url) || !nzchar(dosya$url)) etiket else sprintf("[%s](%s)", etiket, dosya$url)
  }, character(1))

  aciklama <- if (identical(artifact$status, "csv_fallback")) as.character(artifact$message)[1]
  paste0("\n\n", paste(c(aciklama, satirlar), collapse = "\n\n"))
}

# HTML öznitelik kaçışı: metadata'daki tırnak/açılı ayraç üretilen işaretlemeyi
# BOZAMAZ.
.pk_compose_attr <- function(x) {
  txt <- as.character(x %||% "")[1]
  if (length(txt) != 1L || is.na(txt)) return("")
  txt <- gsub("&", "&amp;", txt, fixed = TRUE)
  txt <- gsub("<", "&lt;", txt, fixed = TRUE)
  txt <- gsub(">", "&gt;", txt, fixed = TRUE)
  txt <- gsub("\"", "&quot;", txt, fixed = TRUE)
  gsub("'", "&#39;", txt, fixed = TRUE)
}

#' Sorgu metadata'sındaki ek dosya/bağlantı satırları (R'ye AİTTİR)
#'
#' Eskiden bu iki bağlantı sistem isteminde modele "şu HTML'i cevabının en
#' altına ekle" diye veriliyordu; model bağlantıyı atlayabilir, değiştirebilir
#' veya uydurabilirdi. Bağlantılar artık deterministik olarak burada üretilir;
#' `info_url` yalnızca `http`/`https` şemasıyla kabul edilir (`javascript:` gibi
#' bir şema hiç yazılmaz).
pk_compose_reference_links <- function(query) {
  if (!is.list(query)) return("")
  parcalar <- character(0)

  dosya <- as.character(query$info_file %||% "")[1]
  if (!is.na(dosya) && nzchar(dosya)) {
    yol <- .pk_compose_attr(gsub("\\\\", "/", dosya))
    parcalar <- c(parcalar, paste0(
      "\U0001F449 <span class=\"analysis-file-link\" data-filepath=\"", yol,
      "\" style=\"color:#007bff; cursor:pointer; text-decoration:underline; ",
      "font-weight:bold;\">İlgili Dosyayı Görüntüle</span>"
    ))
  }

  adres <- as.character(query$info_url %||% "")[1]
  if (!is.na(adres) && nzchar(adres) && grepl("^https?://", trimws(adres), perl = TRUE)) {
    parcalar <- c(parcalar, paste0(
      "\U0001F310 <a href=\"", .pk_compose_attr(trimws(adres)),
      "\" target=\"_blank\" rel=\"noopener noreferrer\"><b>Daha Fazla Bilgi</b></a>"
    ))
  }

  if (!length(parcalar)) return("")
  paste0("\n\n", paste(parcalar, collapse = "<br>"))
}

#' R'ye ait yanıt bloğunu kur (tablo + ek + kip notu)
#'
#' Model düzyazısının ARDINA eklenir; baloncuğun tablo duvarına dönmesini
#' engelleyen şey sıralı eşik kurallarıdır.
#' Ek KULLANICIYA GERÇEKTEN SUNULDU MU?
#'
#' TEK SÖZLEŞME: `pk_compose_block()`, `pk_compose_attachment_card()` ve
#' `pk_build_analysis_result_v2()` aynı ölçütü kullanmak ZORUNDADIR. XLSX yolu
#' bozulup `pk_export_build()` `csv_fallback` döndürdüğünde dosyalar YİNE
#' sunulur ve indirme bağlantısı üretilir; yalnızca `status == "ok"` kontrol
#' eden bir çağıran, aynı mesajda bağlantısı verilen eki "yok" sayar ve
#' "kalan değerler gösterilmiyor" der.
#'
#' @param artifact `pk_export_build()` artefaktı.
#' @return Tek ögeli mantıksal.
pk_attachment_is_served <- function(artifact) {
  is.list(artifact) &&
    (identical(artifact$status, "ok") || identical(artifact$status, "csv_fallback")) &&
    length(artifact$files %||% list()) > 0L
}

# Yanıta basılan tablo görünümü. Blok ve takip adları AYNI görünümü okur.
.pk_compose_view <- function(decision, data, query_meta = NULL, focus = NULL) {
  if (!exists("pk_focus_view", mode = "function", inherits = TRUE)) return(list(data = data))
  sinir <- if (identical(decision$mode, "inline_table")) {
    .pk_compose_int_cfg("MERGEN_PK_INLINE_MAX_ROWS", query_meta, 15L)
  } else decision$preview_rows
  pk_focus_view(data, focus, .pk_compose_int_or(sinir, 15L),
                .pk_compose_int_cfg("MERGEN_PK_INLINE_MAX_COLS", query_meta, 8L))
}

#' Tabloda görünen satırların adları (metin ve kimlik sütunları)
pk_compose_visible_names <- function(decision, data, query_meta = NULL, focus = NULL) {
  gorunum <- .pk_compose_view(decision, data, query_meta, focus)$data
  if (!is.data.frame(gorunum) || !nrow(gorunum)) return(list())
  if (!identical(decision$mode, "inline_table")) gorunum <- utils::head(gorunum, .pk_compose_int_or(decision$preview_rows, 15L))
  gorunum <- gorunum[seq_len(min(ncol(gorunum), .pk_compose_int_cfg("MERGEN_PK_INLINE_MAX_COLS", query_meta, 8L)))]
  ad_mi <- vapply(names(gorunum), function(s) is.character(gorunum[[s]]) || is.factor(gorunum[[s]]) ||
    identical(query_meta$column_meta[[s]]$role, "id"), logical(1))
  lapply(seq_len(nrow(gorunum)), function(i) .pk_kayit_adlari(gorunum[i, ad_mi, drop = FALSE], query_meta))
}

#' @param focus Filtre adımında doğrulanmış soru odağı; tabloyu öne alır, sıralar.
pk_compose_block <- function(decision, data, artifact = NULL, meta = list(),
                             query_meta = NULL, focus = NULL) {
  parcalar <- character(0)
  # `pk_compose_decide()` ile AYNI indirgeme: sayısal olmayan bir değer ANAHTARIN
  # kendi varsayılanına düşer, tablo katmanının varsayılanına (15/12) DEĞİL.
  ic_satir <- .pk_compose_int_cfg("MERGEN_PK_INLINE_MAX_ROWS", query_meta, 15L)
  ic_sutun <- .pk_compose_int_cfg("MERGEN_PK_INLINE_MAX_COLS", query_meta, 8L)

  gorunum <- .pk_compose_view(decision, data, query_meta, focus)

  if (identical(decision$mode, "inline_table")) {
    # `inline_table` kipinde EK ÜRETİLMEZ; kırpma notu bunu bilmelidir.
    tablo <- pk_compose_markdown_table(gorunum$data, ic_satir, ic_sutun, meta,
                                       attachment_available = FALSE, view = gorunum)
    if (!is.null(tablo)) parcalar <- c(parcalar, paste0("\n\n**Sonuç tablosu**\n\n", tablo))
  } else {
    ek_var <- pk_attachment_is_served(artifact)
    onizleme <- pk_compose_markdown_table(gorunum$data, decision$preview_rows, ic_sutun, meta,
                                          attachment_available = ek_var, view = gorunum)
    if (!is.null(onizleme)) {
      parcalar <- c(parcalar, paste0("\n\n**Önizleme**\n\n", onizleme))
    }
    kart <- pk_compose_attachment_card(artifact)
    if (!is.null(kart)) parcalar <- c(parcalar, kart)
  }

  if (!length(parcalar)) return("")
  paste(parcalar, collapse = "")
}
