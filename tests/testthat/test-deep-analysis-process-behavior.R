# ==============================================================================
# Dosya Yolu: tests/testthat/test-deep-analysis-process-behavior.R
# Açıklama: helpers_deep_analysis.R içindeki pk_deep_analysis_process orkestrasyon
#           davranışını doğrular. Bu fonksiyon Derin Analiz akışını yönetir:
#           durdurma kontrolü -> DB/RLS yetki kontrolü -> çoklu sorgu seçimi (AI)
#           -> başarısız olursa tekil sorgu fallback'i -> her sorguyu çalıştırma
#           -> sonuçları bağlama birleştirme.
#
#           Tüm servis-bağlı yardımcılar (get_connection/get_user_rls_info/
#           find_multiple_queries_with_ai/select_smart_query/execute_single_deep_query/
#           build_deep_analysis_context) env içine stub'lanır; gerçek DB/LLM/ağ
#           yoktur. Çevrimdışı ve deterministik. Yönlendirme, fallback, boş-sonuç,
#           yetki-reddi, durdurma ve kullanıcıya dönen mesajlar doğrulanır.
# ==============================================================================

# Türkçe yorum: helpers_deep_analysis.R'yi yalıtılmış ortama yükler ve servis-bağlı
# bağımlılıkları kontrol edilebilir stub'larla değiştirir.
.deepProcessEnv <- function() {
  env <- new.env(parent = globalenv())
  kok <- resolve_repo_root_for_tests()
  env$`%||%` <- function(a, b) if (is.null(a)) b else a  # URETIM SEMANTIGI (R/utils_common.R): sifir uzunluk YEDEGE DUSMEZ.

  # Faz 6: orkestratör artık iptal/son tarih aritmetiğini, yapılandırma
  # çözümleyicisini ve derin uzlaştırma katmanını (D16) kullanır. CLAUDE.md
  # kuralı gereği izole test GERÇEK sahip dosyaları yükler; stub'lanmaz.
  for (dosya in c("helpers_pk_config.R", "helpers_pk_async_cancel.R",
                  "helpers_pk_exec_context.R", "helpers_pk_result_columns.R", "helpers_pk_result_size.R", "helpers_pk_sql_execute.R", "helpers_pk_sql_connection.R",
                  "utils_log_redact.R", "helpers_pk_rls_identity.R",
                  # `pk_deep_analysis_process()` Durdur yolunda
                  # `pk_rls_halt_message()` çağırır; sahibi bu dosyadır ve
                  # yüklenmezse test TEK BAŞINA çalıştığında
                  # "could not find function" ile düşerdi.
                  "helpers_pk_analysis_security_summary.R",
                  "helpers_deep_analysis_sql.R",
                  # Manifest sırası: birincil bağlantı yaşam döngüsü (edinme/bırakma/
                  # kısa ömürlü sağlayıcı) uzlaştırma katmanından ÖNCE yüklenir.
                  "helpers_deep_analysis_connection.R",
                  "helpers_deep_analysis_reconcile.R",
                     "helpers_deep_analysis_phase6.R",
                     "helpers_deep_analysis_selector.R")) {
    source(file.path(kok, "R", dosya), encoding = "UTF-8", local = env)
  }

  source(file.path(kok, "R", "helpers_deep_analysis.R"), encoding = "UTF-8", local = env)

  # Köprü, önceki testlerden kalan küresel işlevi değil bu ortamın çekirdeğini sarmalamalı.
  for (ad in c("policy", "deep")) {
    source(file.path(kok, "R", paste0("helpers_pk_query_selection_", ad, ".R")), local = env, encoding = "UTF-8")
  }

  # Tam test paketinde daha önce yüklenmiş global v2 motor durumu bu v1
  # orkestrasyon testlerini yön değiştirmemeli; testin motor seçimi isteğe-yereldir.
  env$pk_engine_is_v2 <- function(...) FALSE

  # D16 kimlik kapısı: ana yolun çözümleyicisi stub'lanır (SSO/DB yok).
  env$resolve_pk_analysis_username <- function(session) {
    list(ready = TRUE, username = "kullanici1", reason = "ok")
  }

  env$cat <- function(...) invisible(NULL)
  env$query_library <- list()
  env$get_analysis_detail_config <- function(level) list(instruction = "talimat", id = level)
  env$get_connection <- function() list(conn = "sahte-baglanti")
  env$release_connection <- function(x) invisible(NULL)
  # Türkçe yorum: varsayılan yetkili kullanıcı; testler gerektikçe ezer
  env$get_user_rls_info <- function(username, conn) list(authorized = TRUE, rls_filter = "")
  env$find_multiple_queries_with_ai <- function(user_prompt, library, session, max_queries = 5, ...) {
    list(list(id = 1L, name = "Sorgu A"))
  }
  env$select_smart_query <- function(prompt, library, chat_history, ...) NULL
  env$execute_single_deep_query <- function(query, user_prompt, session, rls_info, detail_config, stop_check = NULL, chat_history = NULL) {
    list(query_name = query$name, success = TRUE, row_count = 3L)
  }
  env$build_deep_analysis_context <- function(query_results, user_prompt, detail_config) {
    "BIRLESIK-BAGLAM"
  }
  env
}

.deepSession <- function() list(userData = list(system_username = "kullanici1"))

test_that("pk_deep_analysis_process başlangıçta durdurma talebinde iptal mesajı döner", {
  env <- .deepProcessEnv()
  res <- env$pk_deep_analysis_process(
    "soru", list(), .deepSession(),
    detail_level = "standart", stop_check = function() TRUE
  )
  expect_true(grepl("İşlem Durduruldu", res, fixed = TRUE))
  expect_true(grepl("iptal", res))
})

test_that("pk_deep_analysis_process yetkisiz kullanıcıya yetki hatası döner", {
  env <- .deepProcessEnv()
  env$get_user_rls_info <- function(username, conn) list(authorized = FALSE)
  res <- env$pk_deep_analysis_process(
    "soru", list(), .deepSession(),
    detail_level = "standart", stop_check = function() FALSE
  )
  expect_true(grepl("Yetki Hatası", res, fixed = TRUE))
  # PR #705: mesaj artık iki yolda da PAYLAŞILAN `pk_rls_denied_message()`
  # çıktısıdır; tekil yolun yerleşik metniyle birebir aynıdır.
  expect_true(grepl("kullanıcı kaydınız", res, fixed = TRUE))
  expect_true(grepl("bulunamadı", res, fixed = TRUE))
})

# PR #705: yetki verilmeyen ÜÇ durum TİPLİ olarak ayrılır. Karar hepsinde
# KAPALI BAŞARISIZ kalır (analiz çalışmaz); ayrılan yalnızca kullanıcıya
# görünen TEŞHİStir. Geçici bir DC01 kesintisi "kullanıcı kaydınız yok" diye
# raporlanamaz.
test_that("pk_deep_analysis_process DB hatasını yetki hatası gibi raporlamaz", {
  env <- .deepProcessEnv()
  env$get_user_rls_info <- function(username, conn) {
    list(authorized = FALSE, db_error = TRUE,
         reason = "Yetki bilgisi okunamadı (veritabanı erişim hatası).")
  }
  res <- env$pk_deep_analysis_process(
    "soru", list(), .deepSession(),
    detail_level = "standart", stop_check = function() FALSE
  )
  expect_true(grepl("Yetki Bilgisi Okunamadı", res, fixed = TRUE))
  expect_false(grepl("kullanıcı kaydınız bulunamadı", res, fixed = TRUE))
})

test_that("pk_deep_analysis_process mükerrer yetki kaydını BELİRSİZ olarak raporlar", {
  env <- .deepProcessEnv()
  env$get_user_rls_info <- function(username, conn) {
    list(authorized = FALSE, ambiguous = TRUE,
         reason = "Yetki kaydınız benzersiz değil (birden fazla kayıt bulundu).")
  }
  res <- env$pk_deep_analysis_process(
    "soru", list(), .deepSession(),
    detail_level = "standart", stop_check = function() FALSE
  )
  expect_true(grepl("Yetki Kaydı Belirsiz", res, fixed = TRUE))
  expect_false(grepl("kullanıcı kaydınız bulunamadı", res, fixed = TRUE))
})

test_that("pk_deep_analysis_process RLS sonrası durdurma talebinde iptal mesajı döner", {
  env <- .deepProcessEnv()
  # Türkçe yorum: ilk çağrı FALSE (giriş), ikinci çağrı TRUE (RLS sonrası)
  sayac <- new.env(parent = emptyenv()); sayac$n <- 0L
  stop_check <- function() { sayac$n <- sayac$n + 1L; sayac$n >= 2L }
  res <- env$pk_deep_analysis_process(
    "soru", list(), .deepSession(),
    detail_level = "standart", stop_check = stop_check
  )
  expect_true(grepl("İşlem Durduruldu", res, fixed = TRUE))
})

test_that("pk_deep_analysis_process çoklu sorgu seçip bağlamı oluşturur", {
  env <- .deepProcessEnv()
  yakalanan <- new.env(parent = emptyenv())
  env$find_multiple_queries_with_ai <- function(user_prompt, library, session, max_queries = 5, ...) {
    list(list(id = 1L, name = "Sorgu A"), list(id = 2L, name = "Sorgu B"))
  }
  env$build_deep_analysis_context <- function(query_results, user_prompt, detail_config) {
    yakalanan$results <- query_results
    "BAGLAM-COKLU"
  }
  res <- env$pk_deep_analysis_process(
    "soru", list(), .deepSession(),
    detail_level = "standart", stop_check = function() FALSE
  )
  expect_identical(res, "BAGLAM-COKLU")
  # Türkçe yorum: iki sorgu çalıştırılmış ve bağlama geçirilmiş olmalı
  expect_length(yakalanan$results, 2L)
  expect_true(all(vapply(yakalanan$results, function(r) isTRUE(r$success), logical(1))))
})

test_that("pk_deep_analysis_process çoklu seçim başarısızsa tekil sorgu fallback'i kullanır", {
  env <- .deepProcessEnv()
  env$find_multiple_queries_with_ai <- function(...) NULL
  env$select_smart_query <- function(prompt, library, chat_history, ...) list(id = 9L, name = "Tekil Sorgu")
  yakalanan <- new.env(parent = emptyenv())
  env$execute_single_deep_query <- function(query, ...) {
    yakalanan$query_name <- query$name
    list(query_name = query$name, success = TRUE)
  }
  res <- env$pk_deep_analysis_process(
    "soru", list(), .deepSession(),
    detail_level = "standart", stop_check = function() FALSE
  )
  expect_identical(res, "BIRLESIK-BAGLAM")
  expect_identical(yakalanan$query_name, "Tekil Sorgu")
})

test_that("pk_deep_analysis_process hiç sorgu bulunamazsa kullanıcıya bilgilendirici mesaj döner", {
  env <- .deepProcessEnv()
  env$find_multiple_queries_with_ai <- function(...) NULL
  env$select_smart_query <- function(...) NULL
  res <- env$pk_deep_analysis_process(
    "soru", list(), .deepSession(),
    detail_level = "standart", stop_check = function() FALSE
  )
  expect_true(grepl("analiz kütüphanesinde bulunamadı", res, fixed = TRUE))
})

test_that("pk_deep_analysis_process hiçbir sorgu çalıştırılamazsa hata mesajı döner", {
  env <- .deepProcessEnv()
  # Türkçe yorum: execute NULL döndürür -> query_results boş kalır
  env$execute_single_deep_query <- function(...) NULL
  res <- env$pk_deep_analysis_process(
    "soru", list(), .deepSession(),
    detail_level = "standart", stop_check = function() FALSE
  )
  expect_true(grepl("Hiçbir sorgu çalıştırılamadı", res, fixed = TRUE))
})

test_that("pk_deep_analysis_process sorgu hatasını yakalar ve başarısız sonuç olarak bağlama taşır", {
  env <- .deepProcessEnv()
  yakalanan <- new.env(parent = emptyenv())
  env$execute_single_deep_query <- function(...) stop("sorgu çöktü")
  env$build_deep_analysis_context <- function(query_results, user_prompt, detail_config) {
    yakalanan$results <- query_results
    "BAGLAM-HATALI"
  }
  res <- env$pk_deep_analysis_process(
    "soru", list(), .deepSession(),
    detail_level = "standart", stop_check = function() FALSE
  )
  expect_identical(res, "BAGLAM-HATALI")
  # Türkçe yorum: hata yakalanıp success=FALSE sonuç olarak eklenmiş olmalı
  expect_length(yakalanan$results, 1L)
  expect_false(isTRUE(yakalanan$results[[1]]$success))
  # PR #705 inceleme sertleştirmesi: HAM istisna metni `error_msg` ile
  # KULLANICIYA/MODELE taşınmaz. `build_deep_analysis_context()` bu alanı ya
  # doğrudan gösterir ya da modele "başarısızlık nedenini bildir" diye verir;
  # beklenmeyen bir istisna sürücü/DSN/dosya yolu/SQL ayrıntısı taşıyabilir.
  # Ham metin yalnızca (redakte edilerek) sunucu günlüğüne yazılır.
  expect_false(grepl("sorgu çöktü", yakalanan$results[[1]]$error_msg, fixed = TRUE))
  expect_true(nzchar(yakalanan$results[[1]]$error_msg))
})

# PR #705 / CI regresyonu: MESAJ DETERMINISTIKTIR.
#
# Ilk duzeltme `pk_safe_error_message()` cagiriyordu. O yardimcinin sozlesmesi
# "ALTYAPI GORUNUMLU metni genellestir, aksi halde OLDUGU GIBI gecir"dir; keyfi
# bir BEKLENMEYEN istisna (ODBC'ye benzemeyen ama dosya yolu/ic ayrinti
# tasiyan) o suzgecten DEGISMEDEN geciyordu. Dahasi `exists()` kapisi yuzunden
# davranis CALISMA BAGLAMINA bagliydi: yardimci yuklu degilken genel mesaj,
# yukluyken ham metin. Bu yuzden izole kosum GECIYOR, tam paket (ve Windows CI)
# DUSUYORDU. Bu test her iki baglami da ACIKCA kapsar.
test_that("beklenmeyen istisna mesaji yardimci yuklu olsa da OLMASA da AYNIDIR", {
  kok <- resolve_repo_root_for_tests()

  mesaji_al <- function(yardimci_yuklu) {
    # GERI YUKLEME SILMEDEN ONCE KAYDEDILIR (PR #705 inceleme, P3).
    #
    # Eski kod once `rm(list = ad, envir = globalenv())` yapip SONRA
    # `withr::defer(..., envir = parent.frame(4))` cagiriyordu. Uc ayri kusur
    # vardi: (a) `withr` kurulu degilse (bu dosyada `skip_if_not_installed()`
    # YOK) satir HATA verir ve ad TUM paket icin SILINMIS kalir; (b)
    # `parent.frame(4)` `local()`/`eval()` cerceve duzenine bagimlidir ve yanlis
    # bir cerceveye baglanirsa geri yukleme HIC calismaz; (c) `inherits = TRUE`
    # ile arama `globalenv()` USTUNDEKI bir baglamayi da eslestirir, `rm()`
    # yalnizca uyari verir ve ertelenen `assign()` daha ONCE OLMAYAN bir kuresel
    # baglama YARATIR. Geri yukleme artik BU cercevenin `on.exit()` kancasina
    # baglanir; cerceve KESIN olarak cikar ve `withr` bagimliligi yoktur.
    geri_yukle <- list()
    on.exit({
      for (.geri_ad in names(geri_yukle)) {
        assign(.geri_ad, geri_yukle[[.geri_ad]], envir = globalenv())
      }
    }, add = TRUE)

    env <- .deepProcessEnv()
    if (isTRUE(yardimci_yuklu)) {
      source(file.path(kok, "R", "utils_log_redact.R"), encoding = "UTF-8", local = env)
      source(file.path(kok, "R", "helpers_pk_safe_errors.R"), encoding = "UTF-8", local = env)
      stopifnot(exists("pk_safe_error_message", envir = env, mode = "function"))
    } else {
      # YOKLUK KANITLANIR, VARSAYILMAZ (PR incelemesi).
      #
      # `.deepProcessEnv()` ortamı `parent = globalenv()` ile kurar ve üretim
      # kodu yardımcıları `exists(..., inherits = TRUE)` ile çözer. Aynı
      # oturumdaki BAŞKA bir test dosyası bu yardımcıları `globalenv()` içine
      # yüklemişse "yardımcısız" dal da onları GÖRÜR, iki çağrı AYNI yolu koşar
      # ve `expect_identical()` ÖNEMSİZ biçimde geçerdi. Ön koşul kanıtlanamazsa
      # test SESSİZCE geçmek yerine ATLANIR.
      # YALNIZCA DALLARI AYIRAN AD DENETLENİR. `redact_connection_identifiers`
      # `.deepProcessEnv()` içinde HER İKİ dalda da `env`'e yüklenir ve yerel
      # bağlama önce bulunur; `globalenv()` sızıntısı bu bağlamı GEÇERSİZ
      # KILMAZ. Onu ön koşula almak testi tam suite koşumunda GEREKSİZ yere
      # atlatıyor ve determinizm kapısı hiç çalışmıyordu.
      # `inherits = FALSE`: YALNIZCA `globalenv()` UZERINDEKI baglama sayilir.
      # `TRUE` ile eklenmis paketlerdeki bir ad da eslesir; `rm()` onu kaldiramaz
      # (yalnizca uyarir) ve geri yukleme daha once OLMAYAN bir kuresel baglama
      # yaratirdi.
      sizmis <- vapply(
        c("pk_safe_error_message"),
        function(ad) exists(ad, envir = globalenv(), mode = "function",
                            inherits = FALSE),
        logical(1)
      )
      # SIZAN BAGLANTI GECICI OLARAK KALDIRILIR, TEST ATLANMAZ.
      #
      # `skip()` her iki dali da (yardimcisiz VE yardimcili) dogrulanmamis
      # birakiyordu: onceki bir dosya `pk_safe_error_message` adini
      # `globalenv()` icine yazdiginda bu sozlesme HIC calismiyordu. Ad
      # kaldirilir, test kosar ve `on.exit` ile GERI YUKLENIR.
      for (.sizan_ad in names(sizmis)[sizmis]) {
        # ONCE KAYDET, SONRA SIL: yukaridaki `on.exit()` bu listeyi okur.
        geri_yukle[[.sizan_ad]] <- get(.sizan_ad, envir = globalenv(),
                                       inherits = FALSE)
        rm(list = .sizan_ad, envir = globalenv())
      }
    }
    yakalanan <- new.env(parent = emptyenv())
    # Hassas ama ODBC'ye BENZEMEYEN bir istisna: eski yol bunu aynen gecirirdi.
    env$execute_single_deep_query <- function(...) {
      stop("beklenmeyen: /home/operator/gizli/sorgu.sql okunamadi")
    }
    env$build_deep_analysis_context <- function(query_results, ...) {
      yakalanan$results <- query_results
      "BAGLAM"
    }
    invisible(env$pk_deep_analysis_process(
      "soru", list(), .deepSession(),
      detail_level = "standart", stop_check = function() FALSE
    ))
    yakalanan$results[[1]]$error_msg
  }

  yardimcisiz <- mesaji_al(FALSE)
  yardimcili  <- mesaji_al(TRUE)

  # MESAJIN VARLIGI ONCE IDDIA EDILIR (PR #705 incelemesi, P3).
  #
  # `error_msg` tamamen KAYBOLURSA `mesaji_al()` `NULL` doner:
  # `expect_identical(NULL, NULL)` gecer ve asagidaki `c(yardimcisiz,
  # yardimcili)` BOS vektore indigi icin sizinti iddialarinin govdesi HIC
  # calismazdi. Sozlesme sessizce hicbir sey dogrulamiyordu.
  for (mesaj in list(yardimcisiz, yardimcili)) {
    expect_true(is.character(mesaj) && length(mesaj) == 1L && !is.na(mesaj))
  }
  # Ayni kod yolu her iki baglamda AYNI mesaji uretmelidir.
  expect_identical(yardimcisiz, yardimcili)
  # Ham istisna ayrintisi (dosya yolu dahil) KULLANICIYA/MODELE gitmez.
  for (mesaj in c(yardimcisiz, yardimcili)) {
    expect_false(grepl("gizli", mesaj, fixed = TRUE))
    expect_false(grepl(".sql", mesaj, fixed = TRUE))
    expect_false(grepl("beklenmeyen:", mesaj, fixed = TRUE))
    expect_true(nzchar(mesaj))
  }
})

test_that("derin analiz her iki motorda da seçim aşamasına konuşma geçmişini taşır", {
  gecmis <- list(list(role = "user", content = "Bütçeleri karşılaştır"))
  for (v2 in c(FALSE, TRUE)) {
    e <- .deepProcessEnv()
    gelen <- NULL
    sorgu <- list(id = "q001", name = "Bütçe")
    e$pk_engine_is_v2 <- function() v2
    e$find_multiple_queries_with_ai <- function(prompt, library, session, ..., chat_history) {
      gelen <<- chat_history
      list(sorgu)
    }
    e$pk_select_queries_v2 <- function(prompt, library, chat_history, ...) {
      gelen <<- chat_history
      list(primary = sorgu, queries = list(sorgu))
    }
    sonuc <- e$pk_deep_analysis_process("Peki süreler?", gecmis, .deepSession())
    expect_identical(gelen, gecmis, info = as.character(v2))
    expect_identical(sonuc, "BIRLESIK-BAGLAM")
  }
})

test_that("derin analizde iki başarılı gözlem de etkin soru ile filtre kaydına ulaşır", {
  e <- .deepProcessEnv()
  source(file.path(resolve_repo_root_for_tests(), "R/helpers_pk_query_selection_policy.R"), local = e)
  soru <- "Alfa 2024 toplamı"
  e$find_multiple_queries_with_ai <- function(...) lapply(1:2, function(i)
    list(id = i, name = paste0("S", i), pk_effective_question = soru))
  e$execute_single_deep_query <- function(query, ...) list(
    query_name = query$name, success = TRUE, row_count = 3L, pk_observation = list(id = query$id))
  e$build_deep_analysis_context <- function(query_results, ...) {
    kayit <- setNames(c("A düştü", "B düştü"), paste(1:2, soru))
    paste(vapply(query_results, function(x) {
      o <- x$pk_observation
      kayit[[paste(o$id, o$answered_question)]]
    }, character(1)), collapse = " ")
  }
  expect_identical(e$pk_deep_analysis_process("Toplamı?", list(), .deepSession(),
    detail_level = "standart", stop_check = function() FALSE), "A düştü B düştü")
})
