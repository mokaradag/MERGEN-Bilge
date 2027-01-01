# ==============================================================================
# Dosya Yolu: tests/testthat/test-pk-runtime-hardening-behavior.R
# Açıklama: PR #714 (CodeRabbit) inceleme bulgularının regresyon sözleşmeleri.
#
#           Tamamen ÇEVRİMDIŞI ve DETERMİNİSTİKtir: gerçek DB, LLM, tarayıcı,
#           SSO sunucusu, ağ ya da gizli değer GEREKMEZ. Üretim SQL'i, proje
#           adı, kullanıcı adı, DSN ya da kimlik bilgisi KULLANILMAZ; tüm
#           fixture'lar sentetiktir.
# ==============================================================================

.pk_hardening_test_env <- function(dosyalar) {
  kok <- resolve_repo_root_for_tests()
  env <- new.env(parent = globalenv())
  # URETIM OPERATORUYLE AYNI (R/utils_common.R): yalniz `NULL` yedege duser.
  env$`%||%` <- function(x, y) if (is.null(x)) y else x
  for (dosya in dosyalar) {
    source(file.path(kok, "R", dosya), encoding = "UTF-8", local = env)
  }
  env
}

# --- Bağlantı sırrı redaksiyonu ------------------------------------------------

test_that("suslu parantezli baglanti SIFRESI de maskelenir", {
  env <- .pk_hardening_test_env("utils_log_redact.R")

  # Sentetik degerler; gercek bir DSN/sifre DEGILDIR.
  metin <- paste0("DSN=", "SentetikKaynak", ";Pwd={", "sahte-deger-42", "}")
  cikti <- env$redact_connection_identifiers(metin)

  expect_false(grepl("sahte-deger-42", cikti, fixed = TRUE))
  expect_false(grepl("SentetikKaynak", cikti, fixed = TRUE))
  # ALAN ADI korunur: tani icin "hangi alan" bilgisi yeterlidir.
  expect_true(grepl("Pwd=", cikti, fixed = TRUE))
  expect_true(grepl("DSN=", cikti, fixed = TRUE))

  surucu <- paste0("Driver={ODBC Driver 17};", "Pwd={", "bir;iki", "}")
  expect_false(grepl("bir;iki", env$redact_connection_identifiers(surucu), fixed = TRUE))

  # KACISLI AMA KAPANMAMIS DEGER: `}}` ODBC'de kacislanmis tek `}` demektir.
  # Kesilmis bir surucu tanisinda son kapanis `}` bulunmayabilir; eski desenler
  # bu bicimi HIC maskelemiyor, parola kuyrugu kalici loga yaziliyordu.
  kesik <- paste0("Pwd={", "sahte", "}}", "kuyruk")
  cikti_kesik <- env$redact_connection_identifiers(kesik)
  expect_false(grepl("sahte", cikti_kesik, fixed = TRUE))
  expect_false(grepl("kuyruk", cikti_kesik, fixed = TRUE))
  expect_true(grepl("Pwd=", cikti_kesik, fixed = TRUE))
})

# --- RLS kimlik sınırı ---------------------------------------------------------

.pk_rls_test_env <- function() .pk_hardening_test_env(c("utils_log_redact.R", "helpers_pk_rls_identity.R"))

test_that("noktali/noktasiz I ailesi yetkilendirmede BIRLESTIRILMEZ", {
  env <- .pk_rls_test_env()
  noktasiz <- "Ipek"
  noktali <- paste0(intToUtf8(0x0130), "pek")  # "İpek"

  expect_false(identical(env$.pk_rls_user_key(noktasiz),
                         env$.pk_rls_user_key(noktali)))

  satirlar <- data.frame(
    KullaniciAdi = c(noktasiz, noktali),
    ProjeKodu = c("P-1", "P-2"),
    stringsAsFactors = FALSE
  )
  secilen <- env$.pk_rls_rows_for_user(satirlar, noktasiz)
  expect_equal(nrow(secilen), 1L)
  expect_equal(secilen$ProjeKodu, "P-1")
})

test_that("ASCII buyuk/kucuk harf farki (I DAHIL) hala eslesir", {
  env <- .pk_rls_test_env()
  expect_identical(env$.pk_rls_user_key("AHMET"), env$.pk_rls_user_key("ahmet"))
  # Mevcut dagitim davranisi KORUNUR: ASCII `I` <-> `i` ayni harftir.
  expect_identical(env$.pk_rls_user_key("ALI"), env$.pk_rls_user_key("Ali"))
  # Turkce C/G/O/S/U ciftleri de katlanir.
  expect_identical(env$.pk_rls_user_key(paste0(intToUtf8(0xC7), "AGRI")),
                   env$.pk_rls_user_key(paste0(intToUtf8(0xE7), "agri")))
  # ANCAK `İ`/`ı` ASCII i-ailesine INDIRILMEZ.
  expect_false(identical(env$.pk_rls_user_key(paste0(intToUtf8(0x130), "pek")),
                         env$.pk_rls_user_key("ipek")))
  expect_false(identical(env$.pk_rls_user_key(paste0("K", intToUtf8(0x131), "z")),
                         env$.pk_rls_user_key("Kiz")))
})

test_that("baglanti redaktoru YOKKEN tani metni yayimlanmaz", {
  # `redact_sensitive_text()` sozlesmesi geregi DSN/UID/Server DEGERLERINI
  # KORUR; ona geri dusmek kalici log'a altyapi yazmak olurdu.
  #
  # ORTAM `baseenv()` uzerine kurulur, `globalenv()` uzerine DEGIL: tam paket
  # kosumunda onceki bir test dosyasi `utils_log_redact.R` dosyasini
  # `globalenv()` icine yuklemis olabilir ve `exists(..., inherits = TRUE)` o
  # gercek redaktoru bulup bu KAPALI BASARISIZ yolunu hic calistirmazdi
  # (dosya tek basina GECER, paket icinde DUSER).
  kok <- resolve_repo_root_for_tests()
  env <- new.env(parent = baseenv())
  # URETIM OPERATORUYLE AYNI (R/utils_common.R): yalniz `NULL` yedege duser.
  env$`%||%` <- function(x, y) if (is.null(x)) y else x
  source(file.path(kok, "R", "helpers_pk_rls_identity.R"), encoding = "UTF-8", local = env)
  env$redact_sensitive_text <- function(x) x  # yalnizca genel redaktor var
  cikti <- env$.pk_rls_safe_detail("Server=SentetikSunucu;UID=sentetik")
  expect_equal(cikti, "(redaktor yuklenmedi)")
  expect_false(grepl("SentetikSunucu", cikti, fixed = TRUE))
})

test_that("izin sorgusu sarmalanirken SONDAKI noktali virgul kirpilir", {
  env <- .pk_rls_test_env()
  expect_equal(env$.pk_rls_strip_terminal_semicolon("SELECT a FROM t;"),
               "SELECT a FROM t")
  expect_equal(env$.pk_rls_strip_terminal_semicolon("SELECT a FROM t; \n"),
               "SELECT a FROM t")
  # Govde ICINDEKI noktali virgule DOKUNULMAZ.
  expect_equal(env$.pk_rls_strip_terminal_semicolon("SELECT 'a;b' FROM t"),
               "SELECT 'a;b' FROM t")
})

test_that("sarmalanmis izin sorgusu turetilmis tabloda GECERLI kalir", {
  env <- .pk_rls_test_env()
  gorulen <- new.env(parent = emptyenv())
  env$.pk_rls_bounded_query <- function(conn, statement, params = NULL) {
    gorulen$sql <- statement
    data.frame(KullaniciAdi = "u", ProjeKodu = "P-1", stringsAsFactors = FALSE)
  }
  env$.pk_rls_halt_error <- function(e) FALSE

  env$.pk_rls_permission_rows(NULL, "SELECT KullaniciAdi, ProjeKodu FROM izin;", "u")
  # `... FROM (SELECT ...;) AS t` SQL Server tarafindan REDDEDILIR.
  expect_false(grepl(";\n) AS mb_izin", gorulen$sql, fixed = TRUE))
  expect_true(grepl(") AS mb_izin WHERE mb_izin.KullaniciAdi = ?", gorulen$sql, fixed = TRUE))
})

test_that("cozulemeyen kimlik DB tarafi izin sorgusunu HIC calistirmaz", {
  env <- .pk_rls_test_env()
  sayac <- new.env(parent = emptyenv())
  sayac$n <- 0L
  env$.pk_rls_bounded_query <- function(conn, statement, params = NULL) {
    sayac$n <- sayac$n + 1L
    data.frame(KullaniciAdi = "", ProjeKodu = "P-1", stringsAsFactors = FALSE)
  }
  env$.pk_rls_halt_error <- function(e) FALSE

  # `KullaniciAdi = ''` satirlari, cozulemeyen kimlik icin DB tarafinda
  # ESLESIR ve `pk_rls_db_narrowed = TRUE` ile otoriter sayilirdi.
  for (kimlik in list(NULL, "", "   ", NA_character_)) {
    expect_error(env$.pk_rls_permission_rows(NULL, "SELECT 1", kimlik),
                 "cozulmus bir kullanici kimligi")
  }
  expect_equal(sayac$n, 0L)
})

test_that("DB tarafi daraltilmis satirlarda AKSAN farki satiri DUSURUR", {
  env <- .pk_rls_test_env()
  o_aksanli <- paste0(intToUtf8(0x00D6), "z")  # "Öz"

  satirlar <- data.frame(
    KullaniciAdi = c("Oz", o_aksanli),
    ProjeKodu = c("P-1", "P-2"),
    stringsAsFactors = FALSE
  )
  attr(satirlar, "pk_rls_db_narrowed") <- TRUE

  # Aksan DUYARSIZ collation (`_CI_AI`) `Oz` sorgusuna `Öz` satirini da
  # dondurur; ikisi FARKLI hesaptir ve kapsam DEVRALINMAZ.
  secilen <- env$.pk_rls_rows_for_user(satirlar, "Oz")
  expect_equal(nrow(secilen), 1L)
  expect_equal(secilen$ProjeKodu, "P-1")
})

test_that("DB tarafi daraltmada I ailesi YETKILI satiri DUSURMEZ", {
  env <- .pk_rls_test_env()
  noktali <- paste0(intToUtf8(0x0130), "pek")  # "İpek"

  satirlar <- data.frame(
    KullaniciAdi = noktali, ProjeKodu = "P-9", stringsAsFactors = FALSE
  )
  attr(satirlar, "pk_rls_db_narrowed") <- TRUE

  # Dagitim collation'i (`Turkish_CI_AS`) `i` ile `İ`yi esit sayar; R tarafi
  # bunlari AYIRSAYDI yetkili kullanici BOS kapsam alirdi.
  secilen <- env$.pk_rls_rows_for_user(satirlar, "ipek")
  expect_equal(nrow(secilen), 1L)
  expect_equal(secilen$ProjeKodu, "P-9")
})

test_that("gecici surucu hatasi TAM TABLO geri dusmesini TETIKLEMEZ", {
  env <- .pk_rls_test_env()
  sayac <- new.env(parent = emptyenv())
  sayac$n <- 0L
  env$.pk_rls_halt_error <- function(e) FALSE
  env$.pk_rls_bounded_query <- function(conn, statement, params = NULL) {
    sayac$n <- sayac$n + 1L
    if (!is.null(params)) stop("08S01 Communication link failure", call. = FALSE)
    data.frame(KullaniciAdi = "u", stringsAsFactors = FALSE)
  }

  # Gecici hata YUKARI YAYILIR: cagiran onu TIPLI `db_error` olarak raporlar.
  expect_error(env$.pk_rls_permission_rows(NULL, "SELECT 1", "u"),
               "Communication link failure")
  expect_equal(sayac$n, 1L)  # IKINCI tam tablo okumasi YOK
})

test_that("sozdizimi sinifi hata R tarafi geri dusmesine IZIN VERIR", {
  env <- .pk_rls_test_env()
  sayac <- new.env(parent = emptyenv())
  sayac$n <- 0L
  env$.pk_rls_halt_error <- function(e) FALSE
  env$.pk_rls_bounded_query <- function(conn, statement, params = NULL) {
    sayac$n <- sayac$n + 1L
    if (!is.null(params)) stop("[42000] Incorrect syntax near ')'", call. = FALSE)
    data.frame(KullaniciAdi = "u", stringsAsFactors = FALSE)
  }
  cikti <- utils::capture.output(
    satirlar <- env$.pk_rls_permission_rows(NULL, "SELECT 1", "u")
  )
  expect_equal(nrow(satirlar), 1L)
  expect_equal(sayac$n, 2L)
  expect_true(any(grepl("daraltilamadi", cikti, fixed = TRUE)))
})

test_that("yetki reddi mesaji IC KAYNAK ADI sizdirmaz", {
  env <- .pk_rls_test_env()
  mesaj <- env$pk_rls_denied_message(list(authorized = FALSE))
  expect_false(grepl("DC01", mesaj, fixed = TRUE))
  expect_true(grepl("Yetki Hatas", mesaj, fixed = TRUE))
  expect_true(grepl("yönetici", mesaj, fixed = TRUE))
})

# --- Toplama kesinliği ---------------------------------------------------------

# TEST URETIM KODUNU CAGIRIR. Eski surum `eski`/`yeni` ifadelerini TESTIN
# ICINDE hesaplayip birbiriyle karsilastiriyordu; hicbir uretim fonksiyonu
# calismiyor, hicbir uretim kaynagi taranmiyordu. Yani `as.numeric()` cevrimi
# uretimde geri gelse bile bu test YESIL kalir, adinda vaat ettigi sozlesmeyi
# DOGRULAMAZDI (yalnizca `as.numeric()`in 2^53 ustunde kayipli oldugunu
# gosteriyordu).
test_that("2^53 ustundeki integer64 olcusu YUVARLANMIS istatistik URETMEZ", {
  skip_if_not_installed("bit64")
  # `.pk_stat_test_env()` bu dosyada DAHA SONRA tanımlanır; testthat dosyayı
  # yukarıdan aşağı değerlendirdiği için ortak kurucu doğrudan çağrılır.
  env <- .pk_hardening_test_env("helpers_pk_statistical_summary.R")
  # Üretimde `R/config_file_store.R` tarafından tanımlanır; izole ortamda
  # yalnızca varsayılan bütçe gerekir.
  if (!exists("MAX_ANALYSIS_PROMPT_CHARS", envir = env, inherits = TRUE)) {
    env$MAX_ANALYSIS_PROMPT_CHARS <- 120000L
  }

  veri <- data.frame(x = 1:3)
  veri$Buyuk <- bit64::as.integer64(c("9007199254740993", "2", NA))

  sonuc <- env$generate_statistical_summary(veri, mode = "summary")
  metin <- paste(sonuc$summary_text, collapse = "\n")

  # `as.numeric()` cevriminin urettigi YUVARLANMIS toplam YAYIMLANMAZ.
  expect_false(grepl("9007199254740994", metin, fixed = TRUE))
  expect_false(grepl("9.0072e+15", metin, fixed = TRUE))
  # Dislama SESSIZ DEGILDIR: model/kullanici neden istatistik olmadigini gorur.
  expect_true(grepl("HASSASIYET SINIRI", metin, fixed = TRUE))

  # 2^53 ALTINDAKI bir integer64 olcusu NORMAL sekilde ozetlenir.
  veri2 <- data.frame(x = 1:3)
  veri2$Kucuk <- bit64::as.integer64(c("10", "20", NA))
  metin2 <- paste(env$generate_statistical_summary(veri2, mode = "summary")$summary_text,
                  collapse = "\n")
  expect_false(grepl("HASSASIYET SINIRI", metin2, fixed = TRUE))
  expect_true(grepl("SAYISAL SUTUNLAR OZETI", metin2, fixed = TRUE))
})

# --- Ölçü sözleşmesi ve filtre uyarısı ----------------------------------------

# OLUMLU KAYNAK TARAMALARI YALNIZCA KOD SATIRLARINDA YAPILIR.
#
# `readBin()` + `iconv()` dosyanın TAMAMINI döndürür, yorum satırları dâhil.
# Olumlu bir `grepl(..., fixed = TRUE)` iddiası, gerçek çağrı SİLİNSE bile aynı
# metni ALINTILAYAN bir açıklama satırıyla YEŞİL kalır; PK kaynakları tam da bu
# tür açıklayıcı düzyazıyı taşır. Aynı normalleştirme bu dosyanın alt
# bölümünde ve `.pk_rls_code_only()` içinde (test-pk-rls-failclosed-contract.R)
# zaten kullanılıyordu; tek yardımcıya toplanır.
# SATIR İÇİ YORUMLAR DA ATILIR (PR #719 inceleme, P3): eski biçim yalnızca TAM
# SATIR yorumlarını atıyordu, `kod  # açıklama` biçimindeki satır içi yorum
# taranan metinde KALIYORDU ve yasaklı ifadeyi alıntılayan bir açıklama
# üretimde hiçbir gerileme olmadan olumsuz iddiayı kırabilirdi. Ortak okuyucu
# ayrıştırıcı tabanlıdır ve dize içindeki `#` karakterini KORUR
# (bkz. `tests/testthat/helper_pk_source_scan.R`).
.pk_hardening_code_only <- function(metin) {
  pk_test_strip_r_comments(metin)
}

.pk_stat_test_env <- function() .pk_hardening_test_env("helpers_pk_statistical_summary.R")

test_that("additive BILDIRILMEMIS bir olcu toplulastirilmaz", {
  env <- .pk_stat_test_env()
  degerler <- c(1.5, 2.5, 3.5)

  acik <- list(x = list(role = "measure", additive = TRUE))
  expect_true(env$.pk_stat_is_measure(degerler, acik, "x"))

  for (eksik in list(
    list(x = list(role = "measure")),
    list(x = list(role = "measure", additive = NA)),
    list(x = list(role = "measure", additive = "evet")),
    list(x = list(role = "measure", additive = c(TRUE, TRUE))),
    list(x = list(role = "measure", additive = FALSE))
  )) {
    expect_false(env$.pk_stat_is_measure(degerler, eksik, "x"))
  }

  # Metadata HIC yoksa davranis DEGISMEZ (yapisal kimlik dislamasi).
  expect_true(env$.pk_stat_is_measure(degerler, NULL, "x"))
})

test_that("v1 terminal geri dusmesi FILTRELEME UYARISINI korur", {
  # DAVRANIS SINANIR, KOSULUN YAZIM BICIMI DEGIL (PR #719 inceleme, P3).
  #
  # Eski surum yalnizca `if (pk_v2 && isTRUE(user_filter_applied)` dizesinin
  # YOKLUGUNU ariyordu; kosul `if (isTRUE(user_filter_applied) && pk_v2)`
  # bicimine donse v1 terminal geri dusmesi uyariyi YINE bastirir ve test
  # yesil kalirdi. Artik geri dusme GERCEKTEN calistirilir.
  env <- .pk_stat_test_env()

  # Terminal geri dusmeye ZORLA: bicimlendirilmis ozet cok kucuk bir karakter
  # butcesini asar ve fonksiyon temel ozete duser.
  veri <- data.frame(
    Kod = sprintf("K%03d", seq_len(40)),
    Tutar = seq_len(40) * 1.5,
    stringsAsFactors = FALSE
  )

  sonuc <- env$generate_statistical_summary(
    veri,
    max_total_chars = 200L,
    mode = "full",
    rls_total_rows = 500L,
    user_filter_applied = TRUE
  )

  metin <- paste(sonuc$summary_text, collapse = "\n")
  # Gercekten terminal geri dusmedeyiz (temel ozet biciminde).
  expect_true(grepl("TOPLAM SATIR: 40", metin, fixed = TRUE))
  # ... ve kapsam uyarisi KAYBOLMAMISTIR.
  expect_true(grepl("F\u0130LTRELEME UYARISI", metin, fixed = TRUE))
  expect_true(grepl("Yetki dahilinde toplam sat\u0131r: 500", metin, fixed = TRUE))

  # KORUMA GEVSEMEZ: filtre uygulanmadiginda uyari URETILMEZ.
  filtresiz <- env$generate_statistical_summary(
    veri,
    max_total_chars = 200L,
    mode = "full",
    rls_total_rows = 500L,
    user_filter_applied = FALSE
  )
  expect_false(grepl("F\u0130LTRELEME UYARISI",
                     paste(filtresiz$summary_text, collapse = "\n"), fixed = TRUE))
})

# --- Markdown çiti -------------------------------------------------------------

test_that("dort ters tirnakli blok UC tirnakla KAPANMIS sayilmaz", {
  env <- .pk_hardening_test_env("helpers_pk_answer_compose.R")
  metin <- paste("````", "kod ``` icinde siradan metin", sep = "\n")
  kapali <- env$pk_compose_close_markdown(metin)
  satirlar <- strsplit(kapali, "\n", fixed = TRUE)[[1]]
  expect_equal(trimws(satirlar[length(satirlar)]), "````")
})

test_that("bilgi dizeli satir KAPANIS citi sayilmaz", {
  env <- .pk_hardening_test_env("helpers_pk_answer_compose.R")
  metin <- paste("```", "x <- 1", "```r", sep = "\n")
  kapali <- env$pk_compose_close_markdown(metin)
  satirlar <- strsplit(kapali, "\n", fixed = TRUE)[[1]]
  expect_equal(trimws(satirlar[length(satirlar)]), "```")
})

test_that("duzgun kapanmis blok DEGISTIRILMEZ", {
  env <- .pk_hardening_test_env("helpers_pk_answer_compose.R")
  metin <- paste("```python", "x = 1", "```", sep = "\n")
  expect_equal(env$pk_compose_close_markdown(metin), metin)
})

# --- Birim katlaması -----------------------------------------------------------

test_that("kucuk harfli Turkce birim harfleri de katlanir", {
  env <- .pk_hardening_test_env(c("helpers_pk_fact_reference.R",
                                  "helpers_pk_fact_reference_scan.R",
                                  "helpers_pk_numeric_provenance.R"))
  # Katlama YEREL AYARDAN BAGIMSIZDIR: "gün"/"gun" ve "kişi"/"kisi" ayni
  # jetona duser. Birim jetonu yalnizca sayi tarayicisinin "veri gibi" kapisi
  # icindir; olgu eslestirmesinde KULLANILMAZ.
  gun_tr <- paste0("g", intToUtf8(0xFC), "n")  # "gün"
  expect_identical(env$.pk_scan_fold(gun_tr), env$.pk_scan_fold("gun"))
  kisi_tr <- paste0("ki", intToUtf8(0x15F), "i")  # "kişi"
  expect_identical(env$.pk_scan_fold(kisi_tr), env$.pk_scan_fold("kisi"))
})

# --- Olgu ad alanı -------------------------------------------------------------

.pk_deep_test_env <- function() {
  kok <- resolve_repo_root_for_tests()
  env <- new.env(parent = globalenv())
  # URETIM OPERATORUYLE AYNI (R/utils_common.R): yalniz `NULL` yedege duser.
  env$`%||%` <- function(x, y) if (is.null(x)) y else x
  source(file.path(kok, "R", "helpers_pk_packet_stats.R"), encoding = "UTF-8", local = env)
  # `helpers_pk_query_selection_deep.R` üst düzeyde geniş bir bağımlılık
  # zincirine dayanır; burada YALNIZCA saf ad alanı yardımcıları değerlendirilir.
  satirlar <- readLines(file.path(kok, "R", "helpers_pk_query_selection_deep.R"),
                        encoding = "UTF-8", warn = FALSE)
  # CRLF DAYANIKLILIĞI: `readLines()` CRLF çalışma kopyasında satır sonunda
  # `\r` bırakır; TAM EŞİTLİK karşılaştırması o durumda HİÇ eşleşmez ve
  # `satirlar[bas:...]` boş indeks üzerinde değerlendirilirdi.
  satirlar <- sub("\r$", "", satirlar)
  bas <- which(satirlar == ".pk_deep_id_checksum <- function(x) {")
  expect_length(bas, 1L)
  eval(parse(text = paste(satirlar[bas:length(satirlar)], collapse = "\n")), envir = env)
  env
}

test_that("ad alani KISALTILMAMIS sorgu kimligiyle carpismaya dayaniklidir", {
  env <- .pk_deep_test_env()
  # `pk_fact_slug()` ASCII disini `_` yapar ve 60 karakterde KESER.
  expect_identical(env$pk_fact_slug("A-B"), env$pk_fact_slug("A B"))
  expect_false(identical(env$.pk_deep_id_checksum("A-B"),
                         env$.pk_deep_id_checksum("A B")))

  uzun1 <- paste0(strrep("q", 60), "_alfa")
  uzun2 <- paste0(strrep("q", 60), "_beta")
  expect_identical(env$pk_fact_slug(uzun1), env$pk_fact_slug(uzun2))
  expect_false(identical(env$.pk_deep_id_checksum(uzun1), env$.pk_deep_id_checksum(uzun2)))

  # Deterministik ve ASCII.
  expect_identical(env$.pk_deep_id_checksum("q1"), env$.pk_deep_id_checksum("q1"))
  expect_match(env$.pk_deep_id_checksum("q1"), "^[0-9a-f]{8}$")
})

test_that("NA olgu kimligi ad alanlama sirasinda HATA firlatmaz", {
  env <- .pk_deep_test_env()
  sonuc <- env$.pk_deep_namespace_facts(
    "metin {{fact:a}} son",
    list(list(fact_id = NA_character_), list(fact_id = "a"), list(fact_id = character(0))),
    "q1"
  )
  expect_length(sonuc$facts, 3L)
  expect_true(is.na(sonuc$facts[[1]]$fact_id))
  expect_true(grepl("{{fact:q1_", sonuc$text, fixed = TRUE))
})

# --- Eşzamansız istek sözleşmesi ----------------------------------------------

test_that("devralinan varlik baglami request$user_session'dan okunur", {
  kok <- resolve_repo_root_for_tests()
  yol <- file.path(kok, "R", "helpers_pk_async_bootstrap.R")
  ham <- readBin(yol, "raw", file.info(yol)$size)
  metin <- .pk_hardening_code_only(iconv(rawToChar(ham), from = "UTF-8", to = "UTF-8", sub = "byte"))
  # `pk_async_build_request()` alani `user_session` adiyla tasir.
  expect_true(grepl(".pk_async_plain_user_data(request$user_session)", metin, fixed = TRUE))
  expect_false(grepl("request$user_session_snapshot", metin, fixed = TRUE))
})

test_that("bekci SOHBET DEGISTIGINDE gonderim durumunu temizler", {
  kok <- resolve_repo_root_for_tests()
  yol <- file.path(kok, "R", "server_handler_pk_async.R")
  ham <- readBin(yol, "raw", file.info(yol)$size)
  metin <- .pk_hardening_code_only(iconv(rawToChar(ham), from = "UTF-8", to = "UTF-8",
                                         sub = "byte"))
  expect_true(grepl(
    "} else if (isTRUE(karar_bekci$apply) && !isTRUE(ayni_chat_bekci)) {",
    metin, fixed = TRUE))
})

# --- Salt-okunur SQL kapısı ----------------------------------------------------

test_that("SELECT sonrasi UST DUZEY ikinci ifadeler REDDEDILIR", {
  env <- .pk_hardening_test_env(c("helpers_pk_sql_statements.R", "helpers_pk_sql_readonly.R", "helpers_pk_sql_local_temp_batch.R"))
  for (sorgu in c("SELECT 1; SET NOCOUNT ON",
                  "SELECT 1 SET NOCOUNT ON",
                  "SELECT a FROM t SELECT b FROM u",
                  "SELECT a FROM t DECLARE @x INT",
                  "SELECT a FROM t EXEC dbo.p",
                  "SELECT a FROM t BEGIN TRAN",
                  "SELECT a FROM t USE master")) {
    expect_false(isTRUE(env$pk_sql_classify_readonly(sorgu)$allowed), info = sorgu)
  }
  # Mesru tek-ifade bicimleri KABUL edilmeye devam eder.
  for (sorgu in c("SELECT 1",
                  "SELECT a FROM t UNION ALL SELECT b FROM u",
                  "SELECT a FROM (SELECT b FROM u) z",
                  "SET NOCOUNT ON; SELECT a FROM t")) {
    expect_true(isTRUE(env$pk_sql_classify_readonly(sorgu)$allowed), info = sorgu)
  }
})

# NOT: tamamlanmis getirimde tepe projeksiyonunun UYGULANMAMASI DAVRANIS
# duzeyinde `tests/testthat/test-pk-sql-execute-bounded-behavior.R` icinde
# GERCEK bir RSQLite arka uctan kanitlanir (kaynak metni taramak yerine).
# Burada yalnizca surucu sorgusunun var oldugu dogrulanir.
test_that("tepe projeksiyonu surucunun TAMAMLANDI durumunu yoklar", {
  kok <- resolve_repo_root_for_tests()
  yol <- file.path(kok, "R", "helpers_pk_sql_execute.R")
  ham <- readBin(yol, "raw", file.info(yol)$size)
  metin <- .pk_hardening_code_only(iconv(rawToChar(ham), from = "UTF-8", to = "UTF-8",
                                         sub = "byte"))
  expect_true(grepl("DBI::dbHasCompleted(res)", metin, fixed = TRUE))
})

# --- Metadata üreticisi çitleme kaybı -----------------------------------------

test_that("kilit kaybi ara kayit UYARISINA indirgenmez", {
  env <- .pk_hardening_test_env(character(0))
  kok <- resolve_repo_root_for_tests()
  source(file.path(kok, "tools", "pk", "helpers_meta_generator_run.R"),
         encoding = "UTF-8", local = env)
  expect_equal(env$PKG_META_LOCK_LOST_CLASS, "pkg_meta_lock_lost")

  yol <- file.path(kok, "tools", "pk", "helpers_meta_generator_run.R")
  ham <- readBin(yol, "raw", file.info(yol)$size)
  metin <- .pk_hardening_code_only(iconv(rawToChar(ham), from = "UTF-8", to = "UTF-8", sub = "byte"))
  expect_true(grepl("if (inherits(kayit_ok, PKG_META_LOCK_LOST_CLASS)) stop(kayit_ok)",
                    metin, fixed = TRUE))

  yol2 <- file.path(kok, "tools", "pk", "generate_query_meta.R")
  ham2 <- readBin(yol2, "raw", file.info(yol2)$size)
  metin2 <- .pk_hardening_code_only(iconv(rawToChar(ham2), from = "UTF-8", to = "UTF-8", sub = "byte"))
  expect_true(grepl("class = c(PKG_META_LOCK_LOST_CLASS,", metin2, fixed = TRUE))
})

# --- Modül yükleyici tutarlılığı ----------------------------------------------

test_that("pk_required_helpers her BILDIRILEN fonksiyonu gercekten yukler", {
  kok <- resolve_repo_root_for_tests()
  satirlar <- readLines(file.path(kok, "R", "module_proje_kaynak_analizi.R"),
                        encoding = "UTF-8", warn = FALSE)
  # CRLF DAYANIKLILIĞI (yukarıdaki tarayıcıyla AYNI gerekçe).
  satirlar <- sub("\r$", "", satirlar)
  bas <- which(satirlar == "pk_required_helpers <- list(")
  expect_length(bas, 1L)
  son <- which(satirlar == ")")
  son <- min(son[son > bas])

  env <- new.env(parent = globalenv())
  eval(parse(text = paste(satirlar[bas:son], collapse = "\n")), envir = env)
  spec_listesi <- env$pk_required_helpers
  expect_true(length(spec_listesi) > 0L)

  for (spec in spec_listesi) {
    hedef <- new.env(parent = globalenv())
    for (yol in spec$path) {
      tam <- file.path(kok, yol)
      expect_true(file.exists(tam), info = yol)
      # KAYNAK HATASI YUTULMAZ: dosya beklenen fonksiyonları tanımlayıp ÜST
      # DÜZEY başlatmada düşerse, `try(..., silent = TRUE)` hatayı atıyor ve
      # kalan denetimler GEÇİYORDU; üretim açılışı ise aynı dosyada düşerdi.
      kaynak_sonucu <- try(source(tam, encoding = "UTF-8", local = hedef), silent = TRUE)
      expect_false(inherits(kaynak_sonucu, "try-error"),
                   info = paste(yol, if (inherits(kaynak_sonucu, "try-error")) {
                     conditionMessage(attr(kaynak_sonucu, "condition"))
                   } else ""))
    }
    for (fn in spec$functions) {
      expect_true(exists(fn, envir = hedef, mode = "function", inherits = FALSE),
                  info = paste(fn, "<-", paste(spec$path, collapse = ",")))
    }
  }
})

test_that("paket kurucusunun izole yukleme zinciri manifestin Faz 2 blogunu AYNEN yansitir", {
  # `helpers_pk_packet_keys.R` zincirden eksikti: `pk_build_analysis_result`
  # yoksa calisan bu yolda ilk gruplu v2 paketi "could not find function
  # .pk_join_key" ile dusuyordu. Fonksiyon VARLIGI denetimi bunu yakalamaz.
  kok <- resolve_repo_root_for_tests()
  satirlar <- sub("\\r$", "", readLines(
    file.path(kok, "R", "module_proje_kaynak_analizi.R"), encoding = "UTF-8", warn = FALSE
  ))
  bas <- which(satirlar == "pk_required_helpers <- list(")
  son <- min(which(satirlar == ")")[which(satirlar == ")") > bas])
  env <- new.env(parent = globalenv())
  eval(parse(text = paste(satirlar[bas:son], collapse = "\n")), envir = env)
  spec <- Filter(function(x) "pk_build_analysis_result" %in% x$functions, env$pk_required_helpers)
  expect_length(spec, 1L)
  zincir <- gsub("\\\\", "/", spec[[1]]$path)

  manifest <- new.env(parent = globalenv())
  source(file.path(kok, "R", "config_source_manifest.R"), encoding = "UTF-8", local = manifest)
  tum <- manifest$source_manifest_runtime_paths
  blok <- tum[seq(which(tum == "R/helpers_pk_fact_reference.R"),
                  which(tum == "R/helpers_pk_analysis_result.R"))]
  expect_true("R/helpers_pk_packet_keys.R" %in% blok)
  expect_identical(zincir[zincir %in% blok], blok)
})

test_that("v2 secim zinciri MODUL-ONLY yuklemede GERCEK bir secim uretir", {
  # Fonksiyon varligi yetmez: zincirde eksik bir yardimci ancak GERCEK bir istek
  # calisirken "could not find function" ile dusuyor ve istek v2 ic hata yoluna
  # gidiyordu (`compact.R` boyle atlanmisti).
  #
  # ORTAM `globalenv()`E DUSMEZ: ayni oturumda baska bir test dosyasinin kuresel
  # ortama yukledigi bir yardimci, manifestteki eksigi MASKELER ve bu iddia
  # yesil kalirken modul-only acilis yine duserdi. Yalnizca manifestte DAHA
  # ONCE gelen onkosullar acikca yuklenir.
  kok <- resolve_repo_root_for_tests()
  satirlar <- sub("\\r$", "", readLines(
    file.path(kok, "R", "module_proje_kaynak_analizi.R"),
    encoding = "UTF-8", warn = FALSE
  ))
  bas <- which(satirlar == "pk_required_helpers <- list(")
  son <- min(which(satirlar == ")")[which(satirlar == ")") > bas])

  env <- new.env(parent = globalenv())
  eval(parse(text = paste(satirlar[bas:son], collapse = "\n")), envir = env)
  spec <- Filter(function(x) "pk_select_query_v2" %in% x$functions,
                 env$pk_required_helpers)
  expect_length(spec, 1L)

  onkosul <- new.env(parent = baseenv())
  assign("%||%", function(x, y) if (is.null(x)) y else x, envir = onkosul)
  # ONKOSULLAR: manifestte v2 zincirinden ONCE gelen ve modulun kendi guard
  # listesinde DAHA ONCEKI bir spec tarafindan yuklenen dosyalar.
  for (yol in c("R/utils_log_redact.R", "R/helpers_pk_config.R",
                "R/helpers_pk_ascii_tokens.R", "R/helpers_pk_text_turkish.R",
                "R/helpers_pk_query_meta_schema.R", "R/helpers_pk_query_meta_access.R",
                "R/helpers_pk_provenance.R",
                "R/helpers_pk_analysis_query_selection.R")) {
    source(file.path(kok, yol), encoding = "UTF-8", local = onkosul)
  }

  hedef <- new.env(parent = onkosul)
  for (yol in spec[[1]]$path) source(file.path(kok, yol), encoding = "UTF-8", local = hedef)

  kutuphane <- list(
    list(id = "q001", name = "Proje Ozeti", description = "Projelerin genel ozeti."),
    list(id = "q002", name = "Kaynak Listesi", description = "Kaynak dagilimi.")
  )

  # IKI GECISLI deterministik LLM: Gecis A aday kimlikleri, Gecis B secimi.
  cagri <- new.env(parent = emptyenv()); cagri$n <- 0L
  llm <- function(messages, settings) {
    cagri$n <- cagri$n + 1L
    icerik <- if (cagri$n == 1L) {
      '{"candidates":["q001","q002"]}'
    } else {
      paste0('{"id":"q001","confidence":95,"reason":"ozet",',
             '"alternates":[{"id":"q002","confidence":20}],',
             '"requirements":{"entity":null,"measures":[],"dates":[],',
             '"dimensions":[],"group_by":[],"unsupported":[]},"missing_info":null}')
    }
    list(content = icerik)
  }

  karar <- hedef$pk_select_run(
    user_prompt = "projeleri ozetle",
    library = kutuphane,
    cfg = hedef$pk_select_normalize_config(list(
      timeout_sec = 20L, recall_n = 5L, min_confidence = 50L, min_margin = 15L,
      disagree_penalty = 15L, desc_chars = 220L, sample_chars = 120L,
      sample_n = 2L, history_turns = 2L, name_chars = 120L, keyword_chars = 160L,
      history_chars = 240L, answer_chars = 3000L, pass_b_chars = 60000L, pass_a_chars = 200000L
    )),
    llm_fn = llm
  )

  expect_equal(cagri$n, 2L)
  expect_identical(karar$status, hedef$PK_SELECT_STATUS_AUTO)
  expect_identical(karar$query_id, "q001")
})

# --- Bağlantı hatası sınıflandırması ------------------------------------------

test_that("kucuk harfli surucu imzalari da VERITABANI hatasi sayilir", {
  env <- .pk_hardening_test_env(c("utils_log_redact.R", "helpers_pk_async_worker.R"))
  env$.pk_async_log <- function(...) invisible(NULL)
  for (metin in c("dsn=sentetik baglanti kurulamadi",
                  "odbc surucu hatasi",
                  "sqlstate 08001",
                  "ODBC Driver hatasi")) {
    expect_equal(env$.pk_async_safe_error_text(metin),
                 "Veritabani erisiminde teknik bir hata olustu.", info = metin)
  }
})

test_that("secim hata log'u BAGLANTI redaktorunu kullanir", {
  kok <- resolve_repo_root_for_tests()
  yol <- file.path(kok, "R", "helpers_pk_query_selection_apply.R")
  ham <- readBin(yol, "raw", file.info(yol)$size)
  metin <- iconv(rawToChar(ham), from = "UTF-8", to = "UTF-8", sub = "byte")
  # YORUM SATIRLARI TARAMA DIŞIDIR: olumlu iddia, çağrı SİLİNSE bile aynı adı
  # ALINTILAYAN bir açıklama satırıyla geçebilir; olumsuz iddia ise ESKİ
  # yardımcıyı ANAN bir yorum yüzünden davranış DEĞİŞMEDEN kırılabilirdi
  # (bkz. `.pk_rls_code_only()`, test-pk-rls-failclosed-contract.R).
  metin <- pk_test_strip_r_comments(metin)
  expect_true(grepl("redact_connection_identifiers(metin)", metin, fixed = TRUE))
  expect_false(grepl("redact_sensitive_text(metin)", metin, fixed = TRUE))
})

# --- XLSX doğrulaması ----------------------------------------------------------

test_that("geri okunan buyuk tam sayi BILIMSEL GOSTERIMLE karsilastirilmaz", {
  # Uretimdeki karsilastirma tabani: `as.character(1e15)` -> "1e+15".
  #
  # `scipen` YUKSEKKEN `as.character(1e15)` "1000000000000000" dondurur ve bu
  # kontrol ihrac davranisi hic test edilmeden duserdi; taban yerel olarak
  # sabitlenir. Asagidaki acik `format(..., scientific = FALSE)` iddiasi zaten
  # `scipen` bagimsizdir.
  eski_scipen <- getOption("scipen")
  on.exit(options(scipen = eski_scipen), add = TRUE)
  options(scipen = 0)
  expect_equal(as.character(1e15), "1e+15")
  expect_equal(trimws(format(1e15, scientific = FALSE, trim = TRUE, digits = 22L)),
               "1000000000000000")

  kok <- resolve_repo_root_for_tests()
  yol <- file.path(kok, "R", "helpers_pk_export_plan.R")
  ham <- readBin(yol, "raw", file.info(yol)$size)
  metin <- .pk_hardening_code_only(iconv(rawToChar(ham), from = "UTF-8", to = "UTF-8", sub = "byte"))
  expect_true(grepl("scientific = FALSE", metin, fixed = TRUE))
})

# --- RLS reddi siniflandirmasi -------------------------------------------------

test_that("TUM RLS reddi baslikları 'Yetkisiz' olarak siniflandirilir", {
  env <- .pk_hardening_test_env("helpers_pk_worker_observers.R")
  kok <- resolve_repo_root_for_tests()
  source(file.path(kok, "R", "helpers_pk_rls_identity.R"), encoding = "UTF-8",
         local = env)

  # BASLIKLAR URETIM URETICISINDEN ALINIR: sabit metin kopyalamak, uretimdeki
  # baslik degisirse testi SESSIZCE anlamsiz birakirdi.
  for (durum in list(list(db_error = TRUE), list(ambiguous = TRUE), list())) {
    varsayilan <- env$pk_rls_denied_message(durum)
    expect_identical(env$pk_direct_exit_outcome(varsayilan), "Yetkisiz")

    # OZEL GEREKCE eklendiginde de taninir: `db_error`/`ambiguous` sonuclari
    # bir `reason` tasidiginda mesaj KARARLI BASLIK + gerekce olur ve birebir
    # esitlik karsilastirmasi bu yaniti kaciriyordu.
    ozel <- env$pk_rls_denied_message(c(durum, list(reason = "Ozel gerekce metni.")))
    expect_identical(env$pk_direct_exit_outcome(ozel), "Yetkisiz")
  }
})

test_that("CIPLAK 'Yetki Hatasi' metni de taninmaya DEVAM eder", {
  env <- .pk_hardening_test_env("helpers_pk_worker_observers.R")

  # Kural kesin bir GENISLETMEDIR: markdown kalin imi TASIMAYAN eski bicim
  # (uretimde baska yollarca uretilebilir) yetki reddi SAYILMAYA devam eder.
  expect_identical(
    env$pk_direct_exit_outcome("Yetki Hatası: bu veriye erisim yetkiniz yok."),
    "Yetkisiz"
  )
})

test_that("RLS DISI metinler yetki reddi sayilmaz", {
  env <- .pk_hardening_test_env("helpers_pk_worker_observers.R")

  expect_identical(env$pk_direct_exit_outcome("Beklenmeyen bir ariza olustu."),
                   "DogrudanYanit")
  expect_identical(env$pk_direct_exit_outcome("**Yetki** disinda bir sey"),
                   "DogrudanYanit")
  expect_identical(env$pk_direct_exit_outcome("**Yetki değerlendirmesi:** Sonuç hazır."),
                   "DogrudanYanit")
  expect_identical(env$pk_direct_exit_outcome(list(
    type = "error_message", content = "**Yetki değerlendirmesi:** İşlem başarısız."
  )), "Hata")
  # Durdurma ve hata dallari DEGISMEZ.
  expect_identical(env$pk_direct_exit_outcome("herhangi", stopped = TRUE), "Durduruldu")
  expect_identical(env$pk_direct_exit_outcome("herhangi", error = TRUE), "Hata")
})
