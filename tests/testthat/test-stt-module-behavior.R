# ==============================================================================
# Dosya Yolu: tests/testthat/test-stt-module-behavior.R
# Açıklama: R/module_stt.R STT (Konuşma->Metin) modülünün davranışsal testleri.
#           Modal aç/iptal/onayla akışı, modal-active yayını, paket kilidi
#           (accept_chunks) ve API-anahtarı yoksa STT çağrısı yapılmaması.
#           Gerçek mikrofon/STT endpoint/tarayıcı gerektirmez.
# ==============================================================================

testthat::local_edition(3)
suppressMessages(library(promises))

.stt_env <- new.env(parent = globalenv())
source(file.path(resolve_repo_root_for_tests(), "R", "helpers_api_key_identity.R"),
       encoding = "UTF-8", local = .stt_env)
source(
  file.path(resolve_repo_root_for_tests(), "R", "module_stt.R"),
  encoding = "UTF-8",
  local = .stt_env
)

.stt_settings <- function() list(selected_character = "emre", font_size = "large")

# STT yalnızca doğrulanmış oturum kimliğiyle çalışır; mevcut davranış testleri
# kimliği hazır (giriş yapmış) bir kullanıcıyı modeller.
.stt_yetkili_ebeveyn <- function(user_id = 7L) {
  ud <- new.env()
  ud$auth_initialized <- user_id > 0L
  ud$user_id <- as.integer(user_id)
  ud$system_username <- "ses_sinama"
  # Gerçek kimlik yazıcısı (write_identity) gibi oturum sahibini kaydeder.
  if (user_id > 0L) ud$kimlik_sahibi <- as.integer(user_id)
  list(userData = ud)
}

# Kabul sınırı testleri için gönderimi ASKIDA tutar: parça worker'a gerçekten
# gitmez, bu yüzden `pending_stt_chunks` sayacı deterministik kalır. Kayıt
# `.stt_env` içinde gölgelenir ve test sonunda önceki hâline döndürülür.
.stt_askida_gonderim <- function() {
  vardi <- exists("tracked_future_promise", envir = .stt_env, inherits = FALSE)
  eski <- if (vardi) get("tracked_future_promise", envir = .stt_env) else NULL
  .stt_env$tracked_future_promise <- function(...) {
    promises::promise(function(resolve, reject) NULL)
  }
  withr::defer(
    {
      if (isTRUE(vardi)) {
        assign("tracked_future_promise", eski, envir = .stt_env)
      } else {
        rm("tracked_future_promise", envir = .stt_env)
      }
    },
    envir = parent.frame()
  )
  invisible(TRUE)
}

# shinyjs::delay gibi ifadeyi ÇAĞIRAN çerçevede (start_session yereli) bekletir;
# test geri çağrıları istediği anda (ör. kimlik değişiminden sonra) çalıştırır.
.stt_gecikme_biriktir <- function(kayit) {
  kayit$fns <- list()
  function(ms, expr) {
    ifade <- substitute(expr)
    cerceve <- parent.frame()
    kayit$fns[[length(kayit$fns) + 1L]] <- function() eval(ifade, cerceve)
    invisible(NULL)
  }
}

test_that("sttServer start_session ve final_text içeren liste döndürür", {
  skip_if_not_installed("shiny")

  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()),
    {
      api <- session$returned
      expect_true(is.list(api))
      expect_true(is.function(api$start_session))
      expect_true(is.function(api$final_text))
      # final_text başlangıçta boş string olmalı.
      expect_identical(api$final_text(), "")
    }
  )
})

test_that("start_session: modal-active 'true' yayını ve ns önekli initSTT mesajı gönderilir", {
  skip_if_not_installed("shiny")

  kayit <- new.env()
  kayit$msgs <- list()
  kayit$codes <- character(0)

  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()),
    {
      root <- .subset2(session, "parent")
      root$sendCustomMessage <- function(type, message) kayit$msgs[[type]] <- message

      testthat::local_mocked_bindings(
        runjs = function(code, ...) kayit$codes <- c(kayit$codes, code),
        delay = function(ms, expr) expr,        # gecikmeyi anında çalıştır
        .package = "shinyjs"
      )
      # showModal MockSession'da hata vermesin diye etkisiz kıl.
      testthat::local_mocked_bindings(
        showModal = function(...) invisible(NULL),
        .package = "shiny"
      )

      session$returned$start_session()

      # initSTT mesajı doğru ns öneki ve ses çubuğu kabı id'siyle gitmeli.
      expect_true("initSTT" %in% names(kayit$msgs))
      expect_equal(kayit$msgs$initSTT$nsPrefix, "stt")
      expect_equal(kayit$msgs$initSTT$barsId, "stt-stt_bars")
      expect_null(kayit$msgs$initSTT$canvasId)
      expect_null(kayit$msgs$initSTT$dbId)

      # Modal açıldığında stt_modal_active TRUE yayını yapılmalı.
      aktif_kod <- kayit$codes[grepl("stt_modal_active", kayit$codes, fixed = TRUE)]
      expect_true(length(aktif_kod) >= 1)
      expect_true(any(grepl("'stt_modal_active', true", aktif_kod, fixed = TRUE)))
    }
  )
})

test_that("accept_btn: kırpılmış metni final_text'e aktarır ve modal-active 'false' yayını yapar", {
  skip_if_not_installed("shiny")

  kayit <- new.env()
  kayit$codes <- character(0)

  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()),
    {
      testthat::local_mocked_bindings(
        runjs = function(code, ...) kayit$codes <- c(kayit$codes, code),
        .package = "shinyjs"
      )

      session$returned$start_session()
      rv$is_recording <- FALSE
      session$setInputs(transcribed_text = "  selam dünya  ")
      session$setInputs(accept_btn = 1)

      # Boşluklar kırpılarak final_text'e yazılmalı.
      expect_identical(session$returned$final_text(), "selam dünya")

      # Modal kapanırken stt_modal_active FALSE yayını ve temizleme çağrısı olmalı.
      expect_true(any(grepl("'stt_modal_active', false", kayit$codes, fixed = TRUE)))
      expect_true(any(grepl("stopAndCleanup", kayit$codes, fixed = TRUE)))
    }
  )
})

test_that("dismiss_btn: final_text'i değiştirmez ama modal-active 'false' yayını yapar", {
  skip_if_not_installed("shiny")

  kayit <- new.env()
  kayit$codes <- character(0)

  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()),
    {
      testthat::local_mocked_bindings(
        runjs = function(code, ...) kayit$codes <- c(kayit$codes, code),
        .package = "shinyjs"
      )

      session$setInputs(transcribed_text = "kaydedilmemeli")
      session$setInputs(dismiss_btn = 1)

      # İptal final_text'i değiştirmemeli.
      expect_identical(session$returned$final_text(), "")
      expect_true(any(grepl("'stt_modal_active', false", kayit$codes, fixed = TRUE)))
      expect_true(any(grepl("stopAndCleanup", kayit$codes, fixed = TRUE)))
    }
  )
})

test_that("audio_chunk: kayıt kabul kapalıyken (kilit) STT çağrısı yapılmaz", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("httr")

  kayit <- new.env()
  kayit$post <- 0L

  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()),
    {
      # POST çağrılırsa sayaç artar; kilit nedeniyle hiç çağrılmamalı.
      testthat::local_mocked_bindings(
        POST = function(...) {
          kayit$post <- kayit$post + 1L
          structure(list(), class = "response")
        },
        .package = "httr"
      )

      # start_session çağrılmadı -> accept_chunks varsayılan FALSE (kilit kapalı).
      session$setInputs(audio_chunk = "ZHVtbXk=")  # base64 "dummy"

      expect_identical(kayit$post, 0L)
    }
  )
})

test_that("toggle_record_btn (Durdur): transcribe_gen ve kuyruk sıfırlanmaz (uçuştaki parçalar korunur)", {
  skip_if_not_installed("shiny")

  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()),
    {
      testthat::local_mocked_bindings(
        runjs = function(code, ...) invisible(NULL),
        .package = "shinyjs"
      )

      # Kayıt sırasında dispatch edilmiş, henüz sonuçlanmamış bir STT parçasını
      # simüle et (uçuştaki durum).
      rv$is_recording <- TRUE
      rv$accept_chunks <- TRUE
      gen_once_dispatched <- isolate(rv$transcribe_gen)
      rv$next_chunk_seq <- 5L
      rv$next_append_seq <- 3L
      rv$pending_stt_chunks <- 1L

      session$setInputs(toggle_record_btn = 1) # Durdur

      # Duraklatma yeni paket kabulünü kapatmalı...
      expect_false(isolate(rv$accept_chunks))
      expect_false(isolate(rv$is_recording))
      # ...ama üretim jetonunu VE kuyruğu sıfırlamamalı; aksi halde uçuştaki
      # parça sonuçlandığında üretim uyuşmazlığı yüzünden sessizce düşer.
      expect_identical(isolate(rv$transcribe_gen), gen_once_dispatched)
      expect_identical(isolate(rv$next_chunk_seq), 5L)
      expect_identical(isolate(rv$next_append_seq), 3L)
      expect_identical(isolate(rv$pending_stt_chunks), 1L)
    }
  )
})

test_that("Durdur sonrası çözülen STT parçası geçmişe eklenir (düşürülmez)", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("promises")

  # tracked_future_promise, gerçek future/worker'a gitmeden elle çözülebilir
  # bir promise döndürecek şekilde .stt_env içinde GEÇİCİ olarak değiştirilir
  # (sttServer bu ismi .stt_env -> globalenv() zincirinde arar). Test sonunda
  # geri yüklenir ki diğer testleri etkilemesin.
  had_override <- exists("tracked_future_promise", envir = .stt_env, inherits = FALSE)
  old_override <- if (had_override) get("tracked_future_promise", envir = .stt_env) else NULL
  on.exit({
    if (had_override) {
      assign("tracked_future_promise", old_override, envir = .stt_env)
    } else if (exists("tracked_future_promise", envir = .stt_env, inherits = FALSE)) {
      rm("tracked_future_promise", envir = .stt_env)
    }
  }, add = TRUE)

  resolve_fn <- NULL
  .stt_env$tracked_future_promise <- function(task_fn, ..., globals = list()) {
    promises::promise(function(resolve, reject) {
      resolve_fn <<- resolve
    })
  }

  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()),
    {
      testthat::local_mocked_bindings(
        runjs = function(code, ...) invisible(NULL),
        delay = function(ms, expr) expr,
        .package = "shinyjs"
      )
      testthat::local_mocked_bindings(
        showModal = function(...) invisible(NULL),
        .package = "shiny"
      )

      .stt_env$mb_api_key_set_session_key(kimlik_oturumu, "ses-sinama")
      session$returned$start_session()
      session$setInputs(audio_chunk = "ZHVtbXk=") # parça dispatch edildi, henüz çözülmedi

      expect_identical(isolate(rv$pending_stt_chunks), 1L)

      # Kullanıcı, parça hâlâ uçuştayken Durdur'a basar.
      session$setInputs(toggle_record_btn = 1)
      expect_false(isolate(rv$accept_chunks))

      # Parça ŞİMDİ (duraklatmadan SONRA) gerçek metinle çözülür.
      resolve_fn("merhaba dünya")
      for (i in seq_len(50)) {
        if (later::loop_empty()) break
        later::run_now(timeout = 0)
      }
      session$flushReact()

      # Metin düşürülmemeli; sunucu geçmişine ve metin alanına eklenmiş olmalı.
      expect_identical(isolate(rv$transcription_history), "merhaba dünya")
      expect_identical(isolate(rv$pending_stt_chunks), 0L)
    }
  )
})

test_that("Durdur sonrası kayıtçının gönderdiği TEK final parça kapıdan geçer (düşürülmez)", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("promises")

  had_override <- exists("tracked_future_promise", envir = .stt_env, inherits = FALSE)
  old_override <- if (had_override) get("tracked_future_promise", envir = .stt_env) else NULL
  on.exit({
    if (had_override) {
      assign("tracked_future_promise", old_override, envir = .stt_env)
    } else if (exists("tracked_future_promise", envir = .stt_env, inherits = FALSE)) {
      rm("tracked_future_promise", envir = .stt_env)
    }
  }, add = TRUE)

  dispatch_count <- 0L
  .stt_env$tracked_future_promise <- function(task_fn, ..., globals = list()) {
    dispatch_count <<- dispatch_count + 1L
    promises::promise(function(resolve, reject) resolve("final parça"))
  }

  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()),
    {
      testthat::local_mocked_bindings(
        runjs = function(code, ...) invisible(NULL),
        .package = "shinyjs"
      )

      .stt_env$mb_api_key_set_session_key(kimlik_oturumu, "ses-sinama")
      rv$is_recording <- TRUE
      rv$accept_chunks <- TRUE

      # Durdur: kapı kapanır ama kayıtçının stop() sonrası göndereceği TEK
      # final parça için bütçe (expect_final_chunk) açılır.
      session$setInputs(toggle_record_btn = 1)
      expect_false(isolate(rv$accept_chunks))
      expect_true(isolate(rv$expect_final_chunk))

      # Kayıtçının 'stop' olayı, henüz dispatch edilmemiş final blobu gönderir.
      session$setInputs(audio_chunk = "ZHVtbXk=")
      for (i in seq_len(50)) {
        if (later::loop_empty()) break
        later::run_now(timeout = 0)
      }
      session$flushReact()

      # Bu parça KAPIDAN GEÇMİŞ (dispatch edilmiş) ve metne eklenmiş olmalı;
      # düşürülmemeli.
      expect_identical(dispatch_count, 1L)
      expect_identical(isolate(rv$transcription_history), "final parça")
      # Bütçe tek kullanımlıktır; tüketildikten sonra kapanmalı.
      expect_false(isolate(rv$expect_final_chunk))

      # Olası bir SONRAKİ (beklenmeyen) parça artık normal şekilde reddedilmeli.
      session$setInputs(audio_chunk = "c2Vjb25k") # base64 "second"
      expect_identical(dispatch_count, 1L)
      # Önceki kodlama düz paketi tüketse bile yalnız bu duraklamanın son kaydı alınır.
      duraklama <- list(token = rv$duraklama, veri = "Yg==")
      session$setInputs(audio_chunk = duraklama)
      session$setInputs(audio_chunk = duraklama)
      expect_identical(dispatch_count, 2L)
      expect_null(rv$duraklama)
    }
  )
})

test_that("Onayla sonrası kayıtçının gönderdiği TEK final parça beklenip eklenir", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("promises")

  had_override <- exists("tracked_future_promise", envir = .stt_env, inherits = FALSE)
  old_override <- if (had_override) get("tracked_future_promise", envir = .stt_env) else NULL
  on.exit({
    if (had_override) {
      assign("tracked_future_promise", old_override, envir = .stt_env)
    } else if (exists("tracked_future_promise", envir = .stt_env, inherits = FALSE)) {
      rm("tracked_future_promise", envir = .stt_env)
    }
  }, add = TRUE)

  resolve_fn <- NULL
  .stt_env$tracked_future_promise <- function(task_fn, ..., globals = list()) {
    promises::promise(function(resolve, reject) {
      resolve_fn <<- resolve
    })
  }

  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()),
    {
      testthat::local_mocked_bindings(
        runjs = function(code, ...) invisible(NULL),
        # Bu testte gerçek gecikme penceresinin HİÇ tetiklenmediği (henüz
        # dolmadığı) senaryo modellenir: tamamlanma yalnızca parçanın kendi
        # çözülme (promise resolve) yolundan gelmelidir, zamanlayıcıdan değil.
        delay = function(ms, expr) invisible(NULL),
        .package = "shinyjs"
      )

      .stt_env$mb_api_key_set_session_key(kimlik_oturumu, "ses-sinama")
      session$returned$start_session()

      session$setInputs(transcribed_text = "önceki metin")
      session$setInputs(accept_btn = 1)

      # Onayla anında kapı kapanır ama final parça bütçesi açılmış olmalı;
      # gecikme penceresi (mock nedeniyle) hiç tetiklenmediği için henüz
      # dispatch edilmemiş parça bekleniyorsa finish_accept çağrılmamalı
      # (final_text hâlâ boş).
      expect_false(isolate(rv$accept_chunks))
      expect_true(isolate(rv$expect_final_chunk))
      expect_identical(session$returned$final_text(), "")

      # Yoldaki önceki parça onayı bitirmemeli.
      session$setInputs(audio_chunk = "YQ==")
      resolve_fn("ara")
      for (i in seq_len(50)) later::run_now(timeout = 0)
      session$flushReact()
      expect_identical(session$returned$final_text(), "")
      session$setInputs(audio_chunk = list(token = "eski", veri = "Yg=="))
      expect_identical(isolate(rv$pending_stt_chunks), 0L)
      son <- list(token = rv$onay, veri = "ZHVtbXk=")
      session$setInputs(audio_chunk = son)
      session$setInputs(audio_chunk = son)
      expect_identical(isolate(rv$pending_stt_chunks), 1L)

      # Final parça çözülür; artık bekleyen kalmadığı için tamamlanmalı.
      resolve_fn("son parça")
      for (i in seq_len(50)) {
        if (later::loop_empty()) break
        later::run_now(timeout = 0)
      }
      session$flushReact()

      expect_identical(session$returned$final_text(), "önceki metin ara son parça")
    }
  )
})

test_that("Elle düzenlenen metin, bekleyen bir STT parçası eklenirken korunur", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("promises")

  had_override <- exists("tracked_future_promise", envir = .stt_env, inherits = FALSE)
  old_override <- if (had_override) get("tracked_future_promise", envir = .stt_env) else NULL
  on.exit({
    if (had_override) {
      assign("tracked_future_promise", old_override, envir = .stt_env)
    } else if (exists("tracked_future_promise", envir = .stt_env, inherits = FALSE)) {
      rm("tracked_future_promise", envir = .stt_env)
    }
  }, add = TRUE)

  resolve_fn <- NULL
  .stt_env$tracked_future_promise <- function(task_fn, ..., globals = list()) {
    promises::promise(function(resolve, reject) {
      resolve_fn <<- resolve
    })
  }

  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()),
    {
      testthat::local_mocked_bindings(
        runjs = function(code, ...) invisible(NULL),
        .package = "shinyjs"
      )

      .stt_env$mb_api_key_set_session_key(kimlik_oturumu, "ses-sinama")
      rv$is_recording <- TRUE
      rv$accept_chunks <- TRUE

      # İlk parça zaten sunucu tarafından itilmiş gibi kur (ör. önceki bir
      # STT sonucu). Senkron kapısının açılması için son push'un üzerinden
      # bolluk süresinden (STT_EDIT_SYNC_GRACE_SEC) FAZLA zaman geçmiş gibi
      # göster (deterministik test: gerçek Sys.sleep yerine geçmişe çekilir).
      push_transcription("ilk")
      rv$last_push_time <- Sys.time() - 1

      # Kullanıcı, hâlâ kayıt sürerken metin alanında elle düzeltme yapar.
      session$setInputs(transcribed_text = "ilk düzeltildi")

      # Bu düzenlemeden SONRA dispatch edilen bir STT parçası çözülür.
      session$setInputs(audio_chunk = "ZHVtbXk=")
      resolve_fn("ikinci")
      for (i in seq_len(50)) {
        if (later::loop_empty()) break
        later::run_now(timeout = 0)
      }
      session$flushReact()

      # Elle yapılan düzeltme KORUNMALI; STT parçası onun üzerine değil,
      # onun DEVAMINA eklenmeli.
      expect_identical(isolate(rv$transcription_history), "ilk düzeltildi ikinci")
    }
  )
})

test_that("Ardışık hızlı parça çözümlerinde henüz yansımamış istemci değeri 'elle düzenleme' sanılmaz (yarış korunur)", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("promises")

  had_override <- exists("tracked_future_promise", envir = .stt_env, inherits = FALSE)
  old_override <- if (had_override) get("tracked_future_promise", envir = .stt_env) else NULL
  on.exit({
    if (had_override) {
      assign("tracked_future_promise", old_override, envir = .stt_env)
    } else if (exists("tracked_future_promise", envir = .stt_env, inherits = FALSE)) {
      rm("tracked_future_promise", envir = .stt_env)
    }
  }, add = TRUE)

  resolvers <- list()
  .stt_env$tracked_future_promise <- function(task_fn, ..., globals = list()) {
    idx <- length(resolvers) + 1L
    promises::promise(function(resolve, reject) {
      resolvers[[idx]] <<- resolve
    })
  }

  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()),
    {
      testthat::local_mocked_bindings(
        runjs = function(code, ...) invisible(NULL),
        .package = "shinyjs"
      )

      .stt_env$mb_api_key_set_session_key(kimlik_oturumu, "ses-sinama")
      rv$is_recording <- TRUE
      rv$accept_chunks <- TRUE

      # İki parça art arda hızlıca dispatch edilir (istemci textarea'sı henüz
      # HİÇBİRİNİ yansıtmamıştır - input$transcribed_text hiç set edilmedi).
      session$setInputs(audio_chunk = "aXJz") # base64 "irs" (parça 1)
      session$setInputs(audio_chunk = "aWtp") # base64 "iki" (parça 2)

      # Birinci parça çözülür ve hemen ardından (bolluk süresi dolmadan)
      # ikinci parça da çözülür.
      resolvers[[1]]("birinci")
      for (i in seq_len(50)) {
        if (later::loop_empty()) break
        later::run_now(timeout = 0)
      }
      resolvers[[2]]("ikinci")
      for (i in seq_len(50)) {
        if (later::loop_empty()) break
        later::run_now(timeout = 0)
      }
      session$flushReact()

      # İstemcinin henüz yansıtmadığı (input$transcribed_text hâlâ boş/NULL)
      # değer sahte bir "elle düzenleme" sanılıp geçmişi geriye almamalı;
      # her iki parça da SIRAYLA eklenmiş olmalı.
      expect_identical(isolate(rv$transcription_history), "birinci ikinci")
    }
  )
})

test_that("audio_chunk: kabul açık olsa bile API anahtarı yoksa STT çağrısı yapılmaz", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("httr")

  kayit <- new.env()
  kayit$post <- 0L

  # LOCAL_STT_* anahtarlarını bu test boyunca boş tut.
  withr::local_envvar(c(
    LOCAL_STT_ENDPOINT = "",
    LOCAL_STT_MODEL = "",
    LOCAL_STT_API_KEY = "",
    MERGEN_ALLOW_DEFAULT_API_KEY = "FALSE"
  ))

  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()),
    {
      # MockSession userData$ai_api_key NULL döndürmesin diye boş string ata.
      session$userData$ai_api_key <- ""

      testthat::local_mocked_bindings(
        runjs = function(code, ...) invisible(NULL),
        delay = function(ms, expr) expr,
        .package = "shinyjs"
      )
      testthat::local_mocked_bindings(
        showModal = function(...) invisible(NULL),
        .package = "shiny"
      )
      testthat::local_mocked_bindings(
        POST = function(...) {
          kayit$post <- kayit$post + 1L
          structure(list(), class = "response")
        },
        .package = "httr"
      )

      # start_session -> accept_chunks TRUE (kilit açık)
      session$returned$start_session()
      session$setInputs(audio_chunk = "ZHVtbXk=")

      # Anahtar yokken POST yapılmamalı.
      expect_identical(kayit$post, 0L)
    }
  )
})

test_that("audio_chunk: kurum anahtarı izinsiz ve kişisel anahtar yoksa kayıt durur, oturum açık kalır", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("httr")

  kayit <- new.env()
  kayit$post <- 0L

  withr::local_envvar(c(
    LOCAL_STT_ENDPOINT = "",
    LOCAL_STT_MODEL = "",
    LOCAL_STT_API_KEY = "",
    MERGEN_ALLOW_DEFAULT_API_KEY = "FALSE"
  ))

  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()),
    {
      # Kişisel anahtar girilmedi: yuva hiç atanmaz (NULL).
      expect_null(session$userData$ai_api_key)

      testthat::local_mocked_bindings(
        runjs = function(code, ...) invisible(NULL),
        delay = function(ms, expr) expr,
        .package = "shinyjs"
      )
      testthat::local_mocked_bindings(
        showModal = function(...) invisible(NULL),
        .package = "shiny"
      )
      testthat::local_mocked_bindings(
        POST = function(...) {
          kayit$post <- kayit$post + 1L
          structure(list(), class = "response")
        },
        .package = "httr"
      )

      hatalar <- character()
      session$onUnhandledError(function(e) hatalar <<- c(hatalar, conditionMessage(e)))

      session$returned$start_session()
      # Eskiden burada "argument is of length zero" ile oturum düşüyordu.
      expect_no_error(session$setInputs(audio_chunk = "ZHVtbXk="))
      expect_identical(hatalar, character())
      expect_false(session$isClosed())
      expect_false(rv$is_recording)
      expect_false(rv$accept_chunks)
      expect_identical(kayit$post, 0L)
    }
  )
})

# ------------------------------------------------------------------------------
test_that("kişisel anahtar yokken izinli kurum anahtarıyla ses parçası gönderilir", {
  skip_if_not_installed("shiny")
  withr::local_envvar(LOCAL_STT_API_KEY = "", MERGEN_ALLOW_DEFAULT_API_KEY = "TRUE",
                      MERGEN_REQUIRE_PERSONAL_API_KEY = "FALSE", MERGEN_DEFAULT_API_KEY = "ses-sinama")
  .stt_askida_gonderim()
  shiny::testServer(.stt_env$sttServer,
    args = list(id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()), {
      expect_null(kimlik_oturumu$userData$ai_api_key)
      rv$is_recording <- TRUE
      rv$accept_chunks <- TRUE
      session$setInputs(audio_chunk = "ZHVtbXk=")
      expect_identical(rv$pending_stt_chunks, 1L)
      expect_true(rv$is_recording)
    })
})

# Kabul sınırları: parça boyutu ve uçuştaki iş sayısı
# ------------------------------------------------------------------------------
test_that("audio_chunk: boyut sınırını aşan parça worker'a gönderilmez", {
  skip_if_not_installed("shiny")

  withr::local_envvar(c(
    MERGEN_STT_MAX_CHUNK_MB = "0.001",
    LOCAL_STT_ENDPOINT = "http://127.0.0.1:9/stt",
    LOCAL_STT_MODEL = "test-model",
    LOCAL_STT_API_KEY = "test-key"
  ))
  .stt_askida_gonderim()

  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()),
    {
      # KABUL KAPISI AÇIK olmalı; aksi hâlde parça boyut denetimine hiç
      # ulaşmadan kilitte düşer ve sınır kaldırılsa bile test yeşil kalırdı.
      rv$accept_chunks <- TRUE
      session$flushReact()
      expect_true(shiny::isolate(rv$accept_chunks))

      # Sınırın ALTINDAKİ parça gerçekten bir iş üretir (kapının açık olduğunu
      # kanıtlar).
      session$setInputs(audio_chunk = "ZHVtbXk=")
      expect_identical(shiny::isolate(rv$pending_stt_chunks), 1L)

      # ~4 KB base64: 0.001 MB (~1 KB) sınırının üzerinde.
      buyuk <- paste(rep("A", 4096), collapse = "")
      session$setInputs(audio_chunk = buyuk)

      # Büyük parça reddedildiği için sayaç ARTMAMALI.
      expect_identical(shiny::isolate(rv$pending_stt_chunks), 1L)
    }
  )
})

test_that("audio_chunk: uçuştaki parça sınırına ulaşınca yeni parça kabul edilmez", {
  skip_if_not_installed("shiny")

  withr::local_envvar(c(
    MERGEN_STT_MAX_PENDING_CHUNKS = "1",
    LOCAL_STT_ENDPOINT = "http://127.0.0.1:9/stt",
    LOCAL_STT_MODEL = "test-model",
    LOCAL_STT_API_KEY = "test-key"
  ))
  .stt_askida_gonderim()

  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()),
    {
      rv$accept_chunks <- TRUE
      session$flushReact()

      # İlk parça TAM OLARAK bir bekleyen iş üretmeli (kapı açık).
      session$setInputs(audio_chunk = "ZHVtbXk=")
      expect_identical(shiny::isolate(rv$pending_stt_chunks), 1L)

      # Sınır 1: ikinci parça sayacı artırmamalı.
      session$setInputs(audio_chunk = "c2Vjb25k")
      expect_identical(shiny::isolate(rv$pending_stt_chunks), 1L)
    }
  )
})

# `tracked_future_promise()` gönderim anında SENKRON hata verebilir (worker planı
# yok, serileştirme hatası). Bu dalda parça için hiçbir tamamlama kaydedilmezse
# `next_append_seq` o sıra numarasında KİLİTLENİR: sonraki tüm parçalar
# `completed_stt_chunks` içinde birikir, metin alanına hiç yazılmaz ve
# "Onayla ve Gönder" boş metin üretir.
.stt_senkron_hata_gonderim <- function() {
  vardi <- exists("tracked_future_promise", envir = .stt_env, inherits = FALSE)
  eski <- if (vardi) get("tracked_future_promise", envir = .stt_env) else NULL
  .stt_env$tracked_future_promise <- function(...) {
    stop("worker plani yok")
  }
  withr::defer(
    {
      if (isTRUE(vardi)) {
        assign("tracked_future_promise", eski, envir = .stt_env)
      } else {
        rm("tracked_future_promise", envir = .stt_env)
      }
    },
    envir = parent.frame()
  )
  invisible(TRUE)
}

test_that("audio_chunk: senkron gönderim hatası sıra numarasında boşluk bırakmaz", {
  skip_if_not_installed("shiny")

  withr::local_envvar(c(
    LOCAL_STT_ENDPOINT = "http://127.0.0.1:9/stt",
    LOCAL_STT_MODEL = "test-model",
    LOCAL_STT_API_KEY = "test-key"
  ))
  .stt_senkron_hata_gonderim()

  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()),
    {
      rv$accept_chunks <- TRUE
      session$flushReact()

      onceki_append <- shiny::isolate(rv$next_append_seq)
      session$setInputs(audio_chunk = "ZHVtbXk=")

      # Sıra numarası ilerlemeli: boş tamamlama kaydedilip boşaltılmalıdır.
      expect_identical(
        shiny::isolate(rv$next_append_seq),
        onceki_append + 1L
      )
      # Bekleyen iş sayacı da geri bırakılmalıdır.
      expect_identical(shiny::isolate(rv$pending_stt_chunks), 0L)
      # Kilitlenme olmadığının kanıtı: ikinci parça da sırayı ilerletir.
      session$setInputs(audio_chunk = "c2Vjb25k")
      expect_identical(
        shiny::isolate(rv$next_append_seq),
        onceki_append + 2L
      )
    }
  )
})


# Regresyon: cok elemanli audio_chunk boyut sinirini asabiliyordu (yalnizca ilk
# oge olculuyor, worker'a TUM vektor gidiyordu).
test_that("audio_chunk: cok elemanli deger worker'a gonderilmez", {
  skip_if_not_installed("shiny")

  kayit <- new.env()
  kayit$dispatch <- 0L

  had_override <- exists("tracked_future_promise", envir = .stt_env, inherits = FALSE)
  old_override <- if (had_override) get("tracked_future_promise", envir = .stt_env) else NULL
  .stt_env$tracked_future_promise <- function(...) {
    kayit$dispatch <- kayit$dispatch + 1L
    promises::promise(function(resolve, reject) resolve(""))
  }
  on.exit({
    if (had_override) {
      assign("tracked_future_promise", old_override, envir = .stt_env)
    } else if (exists("tracked_future_promise", envir = .stt_env, inherits = FALSE)) {
      rm("tracked_future_promise", envir = .stt_env)
    }
  }, add = TRUE)

  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()),
    {
      session$setInputs(start_session = 1L)
      session$setInputs(audio_chunk = c("ZHVtbXk=", "ZHVtbXk="))
      expect_identical(kayit$dispatch, 0L)
    }
  )
})

# ------------------------------------------------------------------------------
# Yetki: istemci kayıt durumu yetki değildir
# ------------------------------------------------------------------------------
.stt_kimlik_kancalari_yukle <- function() {
  if (!exists("mergen_session_on_owner_change", envir = .stt_env, inherits = TRUE)) {
    sys.source(file.path(resolve_repo_root_for_tests(), "R", "helpers_user_session_identity.R"),
               envir = .stt_env, keep.source = FALSE)
  }
}

.stt_gonderim_sayaci <- function() {
  sayac <- new.env()
  sayac$n <- 0L
  vardi <- exists("tracked_future_promise", envir = .stt_env, inherits = FALSE)
  eski <- if (vardi) get("tracked_future_promise", envir = .stt_env) else NULL
  .stt_env$tracked_future_promise <- function(...) {
    sayac$n <- sayac$n + 1L
    promises::promise(function(resolve, reject) NULL)
  }
  withr::defer({
    if (isTRUE(vardi)) assign("tracked_future_promise", eski, envir = .stt_env)
    else rm("tracked_future_promise", envir = .stt_env)
  }, envir = parent.frame())
  sayac
}

test_that("kimliği doğrulanmamış oturum istemci girdileriyle STT gönderimi yapamaz", {
  skip_if_not_installed("shiny")
  .stt_kimlik_kancalari_yukle()
  sayac <- .stt_gonderim_sayaci()
  withr::local_envvar(LOCAL_STT_API_KEY = "test-stt-anahtari", LOCAL_STT_ENDPOINT = "http://stt.test/v1")

  for (ebeveyn in list(NULL, .stt_yetkili_ebeveyn(0L))) {
    shiny::testServer(
      .stt_env$sttServer,
      args = list(id = "stt", parent_session = ebeveyn, settings = .stt_settings()),
      {
        testthat::local_mocked_bindings(runjs = function(...) NULL, delay = function(ms, expr) expr,
                                        .package = "shinyjs")
        testthat::local_mocked_bindings(showModal = function(...) NULL, showNotification = function(...) NULL,
                                        .package = "shiny")
        # Modal açma API'si kayıt kabulünü açmaz.
        expect_false(isTRUE(session$returned$start_session()))
        # İstemci toggle ile kaydı "açmaya" çalışır, ardından ses gönderir.
        session$setInputs(toggle_record_btn = 1)
        session$setInputs(audio_chunk = "ZHVtbXk=")
        session$setInputs(toggle_record_btn = 2)
        session$setInputs(audio_chunk = "c2Vjb25k")
      }
    )
  }
  expect_identical(sayac$n, 0L)
})

test_that("kimlik kaybında kayıt kilitlenir ve sonraki parçalar gönderilmez", {
  skip_if_not_installed("shiny")
  .stt_kimlik_kancalari_yukle()
  sayac <- .stt_gonderim_sayaci()
  withr::local_envvar(LOCAL_STT_API_KEY = "test-stt-anahtari", LOCAL_STT_ENDPOINT = "http://stt.test/v1")
  ebeveyn <- .stt_yetkili_ebeveyn(7L)

  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = ebeveyn, settings = .stt_settings()),
    {
      testthat::local_mocked_bindings(runjs = function(...) NULL, delay = function(ms, expr) expr,
                                      .package = "shinyjs")
      testthat::local_mocked_bindings(showModal = function(...) NULL, showNotification = function(...) NULL,
                                      .package = "shiny")
      kapanan <- 0L
      testthat::local_mocked_bindings(removeModal = function(...) kapanan <<- kapanan + 1L, .package = "shiny")
      session$returned$start_session()
      session$setInputs(audio_chunk = "ZHVtbXk=")
      expect_identical(sayac$n, 1L)
      expect_identical(session$returned$final_text(), "")

      # Token süresi doldu: kanonik yetkisizleştirme kimliği düşürür.
      ebeveyn$userData$auth_initialized <- FALSE
      ebeveyn$userData$user_id <- 0L
      get("mergen_session_owner_transition", envir = .stt_env, inherits = TRUE)(ebeveyn$userData, 7L, 0L)
      session$flushReact()
      # Kayıt penceresi kapanır; uçuştaki parça kuyruğu sıfırlanır.
      expect_gte(kapanan, 1L)
      session$setInputs(audio_chunk = "c2Vjb25k")
      expect_identical(sayac$n, 1L)

      # Kimlik geri gelse bile kilit kendiliğinden açılmaz; istemci parçası yine reddedilir.
      ebeveyn$userData$auth_initialized <- TRUE
      ebeveyn$userData$user_id <- 7L
      session$setInputs(audio_chunk = "dGhpcmQ=")
      expect_identical(sayac$n, 1L)

      # Kullanıcı yeniden açınca normal akış sürer.
      session$returned$start_session()
      session$setInputs(audio_chunk = "Zm91cnRo")
      expect_identical(sayac$n, 2L)

      # Geçiş kancası çalışmadan kimlik düşerse (kabul hâlâ açıkken) parça
      # handler'ın kendi canlı kimlik denetiminde reddedilir ve kayıt kilitlenir.
      expect_true(isolate(rv$accept_chunks))
      ebeveyn$userData$auth_initialized <- FALSE
      ebeveyn$userData$user_id <- 0L
      session$setInputs(audio_chunk = "bGl2ZQ==")
      expect_identical(sayac$n, 2L)
      expect_false(isolate(rv$accept_chunks))
      # Kimlik geri gelse de kilitli açılış parça kabul etmez.
      ebeveyn$userData$auth_initialized <- TRUE
      ebeveyn$userData$user_id <- 7L
      session$setInputs(audio_chunk = "c29ucmFr")
      expect_identical(sayac$n, 2L)
    }
  )
})

test_that("kimlik değişimi bekleyen onayı iptal eder; önceki sahibin metni yayınlanmaz", {
  skip_if_not_installed("shiny")
  .stt_kimlik_kancalari_yukle()
  .stt_askida_gonderim()
  ebeveyn <- .stt_yetkili_ebeveyn(7L)

  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = ebeveyn, settings = .stt_settings()),
    {
      ertelenen_kayit <- new.env()
      testthat::local_mocked_bindings(
        runjs = function(...) NULL,
        # Onay sonrası bekleme süresi geri çağrısı kimlik değişiminden SONRA çalışsın.
        delay = .stt_gecikme_biriktir(ertelenen_kayit),
        .package = "shinyjs"
      )
      testthat::local_mocked_bindings(showModal = function(...) NULL, removeModal = function(...) NULL,
                                      showNotification = function(...) NULL, .package = "shiny")
      session$returned$start_session()
      session$setInputs(transcribed_text = "A kullanıcısının gizli metni")
      session$setInputs(accept_btn = 1)

      # Bekleme süresi dolmadan kimlik B'ye geçer.
      ebeveyn$userData$user_id <- 8L
      get("mergen_session_owner_transition", envir = .stt_env, inherits = TRUE)(ebeveyn$userData, 7L, 8L)
      session$flushReact()
      for (geri_cagri in ertelenen_kayit$fns) geri_cagri()
      session$flushReact()

      expect_identical(session$returned$final_text(), "")
    }
  )
})

test_that("kimlik değişiminden önce zamanlanan gecikmeli initSTT yeni sahibin modalında mikrofonu açmaz", {
  skip_if_not_installed("shiny")
  .stt_kimlik_kancalari_yukle()
  ebeveyn <- .stt_yetkili_ebeveyn(7L)
  gecis <- get("mergen_session_owner_transition", envir = .stt_env, inherits = TRUE)

  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = ebeveyn, settings = .stt_settings()),
    {
      init_sayisi <- 0L
      root <- .subset2(session, "parent")
      root$sendCustomMessage <- function(type, message) {
        if (identical(type, "initSTT")) init_sayisi <<- init_sayisi + 1L
      }
      ertelenen_kayit <- new.env()
      testthat::local_mocked_bindings(runjs = function(...) NULL,
                                      delay = .stt_gecikme_biriktir(ertelenen_kayit),
                                      .package = "shinyjs")
      testthat::local_mocked_bindings(showModal = function(...) NULL, removeModal = function(...) NULL,
                                      showNotification = function(...) NULL, .package = "shiny")

      # A modalı açar; initSTT henüz çalışmadan kimlik B'ye geçer, B yeni modal açar.
      session$returned$start_session()
      a_geri_cagri <- ertelenen_kayit$fns[[1]]
      ebeveyn$userData$user_id <- 8L
      gecis(ebeveyn$userData, 7L, 8L)
      session$flushReact()
      session$returned$start_session()
      b_geri_cagri <- ertelenen_kayit$fns[[2]]

      # A'nın bayat geri çağrısı aynı canvas id'sine rağmen kaydediciyi başlatmaz.
      a_geri_cagri()
      expect_identical(init_sayisi, 0L)
      b_geri_cagri()
      expect_identical(init_sayisi, 1L)

      # Kimlik tamamen düşerse bekleyen açılış da başlatılmaz.
      session$returned$start_session()
      c_geri_cagri <- ertelenen_kayit$fns[[3]]
      ebeveyn$userData$auth_initialized <- FALSE
      ebeveyn$userData$user_id <- 0L
      gecis(ebeveyn$userData, 8L, 0L)
      session$flushReact()
      c_geri_cagri()
      expect_identical(init_sayisi, 1L)
    }
  )
})

test_that("kimlik değişiminden sonra kuyruktaki eski onay yeni kimlikle yayınlanmaz; aynı metin yeniden gönderilebilir", {
  skip_if_not_installed("shiny")
  .stt_kimlik_kancalari_yukle()
  ebeveyn <- .stt_yetkili_ebeveyn(7L)
  gecis <- get("mergen_session_owner_transition", envir = .stt_env, inherits = TRUE)

  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = ebeveyn, settings = .stt_settings()),
    {
      testthat::local_mocked_bindings(runjs = function(...) NULL, delay = function(ms, expr) NULL,
                                      .package = "shinyjs")
      testthat::local_mocked_bindings(showModal = function(...) NULL, removeModal = function(...) NULL,
                                      showNotification = function(...) NULL, .package = "shiny")
      # A metni onaylar ve yayınlar.
      session$returned$start_session()
      session$setInputs(transcribed_text = "merhaba")
      session$setInputs(accept_btn = 1)
      session$setInputs(audio_final = list(token = rv$onay, ok = TRUE))
      expect_identical(session$returned$final_text(), "merhaba")

      jeton <- session$returned$oturum_jetonu()
      session$returned$start_session(list(jeton = jeton, metin = "merhaba"))
      expect_false(identical(session$returned$oturum_jetonu(), jeton))
      session$setInputs(transcribed_text = "")
      session$setInputs(onceki_btn = 1)
      expect_identical(rv$transcription_history, "merhaba")
      expect_identical(session$returned$oturum_jetonu(), jeton)
      session$setInputs(transcribed_text = "merhaba")
      session$setInputs(accept_btn = 4)
      session$setInputs(audio_final = list(token = rv$onay, ok = TRUE))
      expect_identical(session$returned$final_text(), "merhaba")

      # A modalı yeniden açar, metin yazar; onay işlenmeden kimlik B'ye geçer.
      session$returned$start_session()
      session$setInputs(transcribed_text = "A kullanıcısının gizli metni")
      ebeveyn$userData$user_id <- 8L
      gecis(ebeveyn$userData, 7L, 8L)
      session$flushReact()
      expect_identical(session$returned$final_text(), "")

      # Kuyrukta kalan onay olayı B yetkili olsa da reddedilir.
      session$setInputs(accept_btn = 2)
      expect_identical(session$returned$final_text(), "")

      # B yeni açılışla A'nın son metniyle aynı metni onaylarsa yayın tetiklenir.
      session$returned$start_session()
      session$setInputs(transcribed_text = "merhaba")
      session$setInputs(accept_btn = 3)
      session$setInputs(audio_final = list(token = rv$onay, ok = TRUE))
      expect_identical(session$returned$final_text(), "merhaba")
    }
  )
})

test_that("kimlik değişimi STT'nin açmadığı diyaloğu kapatmaz; iptal gecikmeli initSTT'yi geçersiz kılar", {
  skip_if_not_installed("shiny")
  .stt_kimlik_kancalari_yukle()
  ebeveyn <- .stt_yetkili_ebeveyn(7L)
  gecis <- get("mergen_session_owner_transition", envir = .stt_env, inherits = TRUE)

  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = ebeveyn, settings = .stt_settings()),
    {
      init_sayisi <- 0L
      root <- .subset2(session, "parent")
      root$sendCustomMessage <- function(type, message) {
        if (identical(type, "initSTT")) init_sayisi <<- init_sayisi + 1L
      }
      ertelenen_kayit <- new.env()
      kapanan <- 0L
      testthat::local_mocked_bindings(runjs = function(...) NULL,
                                      delay = .stt_gecikme_biriktir(ertelenen_kayit),
                                      .package = "shinyjs")
      testthat::local_mocked_bindings(showModal = function(...) NULL,
                                      removeModal = function(...) kapanan <<- kapanan + 1L,
                                      showNotification = function(...) NULL, .package = "shiny")

      # STT modalı hiç açılmadan kimlik değişir: başka modül diyaloğu kapanmaz.
      ebeveyn$userData$user_id <- 8L
      gecis(ebeveyn$userData, 7L, 8L)
      session$flushReact()
      expect_identical(kapanan, 0L)

      # Açılış sonrası 500 ms dolmadan İptal: bekleyen initSTT mikrofonu açmaz.
      session$returned$start_session()
      session$setInputs(dismiss_btn = 1)
      for (geri_cagri in ertelenen_kayit$fns) geri_cagri()
      expect_identical(init_sayisi, 0L)
      kapanan_iptal <- kapanan

      # İptal sonrası kimlik değişimi kapanmış modalı yeniden kapatmaya çalışmaz.
      gecis(ebeveyn$userData, 8L, 0L)
      session$flushReact()
      expect_identical(kapanan, kapanan_iptal)
    }
  )
})

test_that("kimlik düşünce kuyruktaki çeviri işi sesi STT ucuna göndermez", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("av")
  skip_if_not_installed("base64enc")
  skip_if_not_installed("httr")
  # Worker yardımcısı: iptal işareti varsa dönüştürme/POST yapılmaz; POST'tan
  # hemen önce de yeniden bakılır.
  calisan <- new.env(parent = globalenv())
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_stt_transcription.R"),
         local = calisan, encoding = "UTF-8", keep.source = FALSE)
  post_sayisi <- 0L
  isaret <- withr::local_tempfile()
  testthat::local_mocked_bindings(POST = function(...) { post_sayisi <<- post_sayisi + 1L; NULL },
                                  .package = "httr")
  testthat::local_mocked_bindings(av_audio_convert = function(input, output, ...) {
    file.create(isaret)  # dönüştürme sırasında kimlik düşer
    writeBin(as.raw(rep(1L, 4000L)), output)
    output
  }, .package = "av")
  ses <- base64enc::base64encode(as.raw(1:64))
  expect_identical(calisan$mergen_stt_transcribe_chunk(ses, "http://stt.test/v1", "m", "k", iptal_dosyasi = isaret), "")
  expect_identical(post_sayisi, 0L)
  expect_identical(calisan$mergen_stt_transcribe_chunk(ses, "http://stt.test/v1", "m", "k", iptal_dosyasi = isaret), "")
  expect_identical(post_sayisi, 0L)
  unlink(isaret)
  testthat::local_mocked_bindings(av_audio_convert = function(input, output, ...) {
    writeBin(as.raw(rep(1L, 4000L)), output); output
  }, .package = "av")
  expect_error(calisan$mergen_stt_transcribe_chunk(
    ses, "http://stt.test/v1", "m", "k", iptal_dosyasi = isaret
  ), "Ses hizmeti isteği başarısız")
  expect_identical(post_sayisi, 1L)

  # Son denetimden SONRA, POST sürerken gelen kilit: POST'a verilen curl ilerleme
  # kapısı işareti görür ve aktarımı keser (FALSE).
  kapi <- new.env()
  testthat::local_mocked_bindings(POST = function(...) {
    post_sayisi <<- post_sayisi + 1L
    ayar <- Filter(function(a) inherits(a, "request") && is.function(a$options$progressfunction), list(...))
    kapi$sayi <- length(ayar)
    kapi$once <- ayar[[1]]$options$progressfunction(0, 0)
    file.create(isaret)
    kapi$sonra <- ayar[[1]]$options$progressfunction(0, 100)
    kapi$noprogress <- ayar[[1]]$options$noprogress
    NULL
  }, .package = "httr")
  expect_identical(calisan$mergen_stt_transcribe_chunk(ses, "http://stt.test/v1", "m", "k", iptal_dosyasi = isaret), "")
  expect_identical(post_sayisi, 2L)
  expect_identical(kapi$sayi, 1L)
  expect_identical(kapi$noprogress, 0L)
  expect_true(kapi$once)
  expect_false(kapi$sonra)
  unlink(isaret)

  # Modül: gönderilen işin işaret yolu sunucuda üretilir; kilit o dönemi iptal eder.
  .stt_kimlik_kancalari_yukle()
  withr::local_envvar(LOCAL_STT_API_KEY = "test-stt-anahtari", LOCAL_STT_ENDPOINT = "http://stt.test/v1")
  yakalanan <- new.env()
  vardi <- exists("tracked_future_promise", envir = .stt_env, inherits = FALSE)
  eski <- if (vardi) get("tracked_future_promise", envir = .stt_env) else NULL
  .stt_env$tracked_future_promise <- function(..., globals = list()) {
    yakalanan$globals <- globals
    promises::promise(function(resolve, reject) NULL)
  }
  withr::defer(if (vardi) assign("tracked_future_promise", eski, envir = .stt_env) else
    rm("tracked_future_promise", envir = .stt_env))
  # Worker globals listesi zorlanır: modülün başvurduğu gerçek yardımcı bağlanır.
  .stt_env$mergen_stt_transcribe_chunk <- calisan$mergen_stt_transcribe_chunk
  withr::defer(rm("mergen_stt_transcribe_chunk", envir = .stt_env))
  ebeveyn <- .stt_yetkili_ebeveyn(7L)
  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = ebeveyn, settings = .stt_settings()),
    {
      testthat::local_mocked_bindings(runjs = function(...) NULL, delay = function(ms, expr) expr,
                                      .package = "shinyjs")
      testthat::local_mocked_bindings(showModal = function(...) NULL, removeModal = function(...) NULL,
                                      showNotification = function(...) NULL, .package = "shiny")
      session$returned$start_session()
      session$setInputs(audio_chunk = "ZHVtbXk=")
      yol <- yakalanan$globals$is_iptal_dosyasi
      expect_true(is.character(yol) && nzchar(yol))
      expect_false(file.exists(yol))
      ebeveyn$userData$auth_initialized <- FALSE
      ebeveyn$userData$user_id <- 0L
      get("mergen_session_owner_transition", envir = .stt_env, inherits = TRUE)(ebeveyn$userData, 7L, 0L)
      session$flushReact()
      expect_true(file.exists(yol))
    }
  )
})

test_that("oturum bitişi kuyruktaki işi iptal eder; işaretler son işle silinir, tekrarlanan red işaret açmaz", {
  skip_if_not_installed("shiny")
  .stt_kimlik_kancalari_yukle()
  withr::local_envvar(LOCAL_STT_API_KEY = "test-stt-anahtari", LOCAL_STT_ENDPOINT = "http://stt.test/v1")
  isler <- new.env()
  isler$liste <- list()
  vardi <- exists("tracked_future_promise", envir = .stt_env, inherits = FALSE)
  eski <- if (vardi) get("tracked_future_promise", envir = .stt_env) else NULL
  .stt_env$tracked_future_promise <- function(..., globals = list()) {
    p <- promises::promise(function(resolve, reject) {
      isler$liste[[length(isler$liste) + 1L]] <- list(yol = globals$is_iptal_dosyasi, coz = resolve)
    })
    p
  }
  withr::defer(if (vardi) assign("tracked_future_promise", eski, envir = .stt_env) else
    rm("tracked_future_promise", envir = .stt_env))
  .stt_env$mergen_stt_transcribe_chunk <- function(...) ""
  withr::defer(rm("mergen_stt_transcribe_chunk", envir = .stt_env))
  ebeveyn <- .stt_yetkili_ebeveyn(7L)
  gecis <- get("mergen_session_owner_transition", envir = .stt_env, inherits = TRUE)
  isaretler <-function() Sys.glob(paste0(sub("_[0-9]+$", "", isler$liste[[1]]$yol), "_*"))
  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = ebeveyn, settings = .stt_settings()),
    {
      testthat::local_mocked_bindings(runjs = function(...) NULL, delay = function(ms, expr) expr,
                                      .package = "shinyjs")
      testthat::local_mocked_bindings(showModal = function(...) NULL, removeModal = function(...) NULL,
                                      showNotification = function(...) NULL, .package = "shiny")
      session$returned$start_session()
      session$setInputs(audio_chunk = "ZHVtbXk=")
      expect_length(isler$liste, 1L)

      # Kimlik düşer: dönemin işareti bir kez oluşur; kilitliyken gelen her
      # yetkisiz parça yeni işaret dosyası açmaz.
      ebeveyn$userData$auth_initialized <- FALSE
      ebeveyn$userData$user_id <- 0L
      gecis(ebeveyn$userData, 7L, 0L)
      session$flushReact()
      for (i in 1:5) session$setInputs(audio_chunk = paste0("ZHVtbXk", i))
      session$returned$start_session()
      expect_identical(isaretler(), isler$liste[[1]]$yol)
      expect_length(isler$liste, 1L)

      # Yeni yetkili açılış yeni dönemde iş gönderir; oturum biterken bu iş de
      # iptal edilir ve uçuşta iş varken işaretler silinmez.
      ebeveyn$userData$auth_initialized <- TRUE
      ebeveyn$userData$user_id <- 7L
      gecis(ebeveyn$userData, 0L, 7L)
      session$flushReact()
      session$returned$start_session()
      session$setInputs(audio_chunk = "ZHVtbXk=")
      expect_length(isler$liste, 2L)
      expect_false(file.exists(isler$liste[[2]]$yol))
      session$close()
      expect_true(file.exists(isler$liste[[2]]$yol))
      expect_true(file.exists(isler$liste[[1]]$yol))

      isler$liste[[1]]$coz("")
      for (i in 1:5) later::run_now()
      expect_true(file.exists(isler$liste[[2]]$yol))
      isler$liste[[2]]$coz("")
      for (i in 1:5) later::run_now()
      expect_length(isaretler(), 0L)
    }
  )
})

test_that("kilitten sonra gelen geç 'Devam Et' kayıt kabulünü yeni açılış olmadan açmaz", {
  skip_if_not_installed("shiny")
  .stt_kimlik_kancalari_yukle()
  sayac <- .stt_gonderim_sayaci()
  withr::local_envvar(LOCAL_STT_API_KEY = "test-stt-anahtari", LOCAL_STT_ENDPOINT = "http://stt.test/v1")
  ebeveyn <- .stt_yetkili_ebeveyn(7L)
  gecis <- get("mergen_session_owner_transition", envir = .stt_env, inherits = TRUE)
  shiny::testServer(
    .stt_env$sttServer,
    args = list(id = "stt", parent_session = ebeveyn, settings = .stt_settings()),
    {
      testthat::local_mocked_bindings(runjs = function(...) NULL, delay = function(ms, expr) expr,
                                      .package = "shinyjs")
      testthat::local_mocked_bindings(showModal = function(...) NULL, removeModal = function(...) NULL,
                                      showNotification = function(...) NULL, .package = "shiny")
      session$returned$start_session()
      session$setInputs(toggle_record_btn = 1)  # Durdur
      # Kimlik B'ye geçer (B yetkili); A'nın açılışından geç bir "Devam Et" gelir.
      ebeveyn$userData$user_id <- 8L
      gecis(ebeveyn$userData, 7L, 8L)
      session$flushReact()
      session$setInputs(toggle_record_btn = 2)
      expect_false(isolate(rv$accept_chunks))
      session$setInputs(audio_chunk = "ZHVtbXk=")
      expect_identical(sayac$n, 0L)

      # Yeni açılış normal akışı geri getirir.
      session$returned$start_session()
      session$setInputs(audio_chunk = "c2Vjb25k")
      expect_identical(sayac$n, 1L)
    }
  )
})

test_that("ses onayı zaman aşımında veya eski bitiş bildirimiyle metin yayımlamaz", {
  shiny::testServer(.stt_env$sttServer, args = list(
    id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()), {
    kayit <- new.env()
    testthat::local_mocked_bindings(runjs = function(...) NULL, delay = .stt_gecikme_biriktir(kayit),
                                    .package = "shinyjs")
    testthat::local_mocked_bindings(showNotification = function(...) NULL, .package = "shiny")
    session$returned$start_session()
    session$setInputs(transcribed_text = "yarım")
    session$setInputs(accept_btn = 1L)
    session$setInputs(audio_final = list(token = "eski", ok = TRUE))
    expect_true(rv$accept_after_pending)
    for (geri in kayit$fns) geri()
    expect_false(rv$accept_after_pending)
    expect_identical(session$returned$final_text(), "")
    expect_identical(rv$transcription_history, "yarım")
    .stt_env$mb_api_key_set_session_key(kimlik_oturumu, "ses-sinama")
    .stt_askida_gonderim()
    .stt_env$tracked_future_promise <- function(...) promises::promise_reject(simpleError("Dönüşüm başarısız"))
    rv$is_recording <- TRUE
    session$setInputs(accept_btn = 2L)
    session$setInputs(audio_chunk = list(token = rv$onay, veri = "YQ=="))
    for (i in 1:20) later::run_now(timeout = 0)
    expect_false(rv$accept_after_pending)
    expect_identical(session$returned$final_text(), "")
    expect_identical(rv$transcription_history, "yarım")
  })
})

test_that("erken onay mikrofon açmaz ve ara parça hatası son sesi düşürmez", {
  withr::local_envvar(LOCAL_STT_API_KEY = "ses-sinama")
  isler <- list()
  onceki <- .stt_env$tracked_future_promise
  withr::defer(.stt_env$tracked_future_promise <- onceki)
  .stt_env$tracked_future_promise <- function(...) promises::promise(function(resolve, reject) {
    isler[[length(isler) + 1L]] <<- list(coz = resolve, reddet = reject)
  })
  shiny::testServer(.stt_env$sttServer, args = list(
    id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()), {
    kayit <- new.env()
    root <- .subset2(session, "parent")
    root$sendCustomMessage <- function(type, message) if (type == "initSTT") kayit$acildi <- TRUE
    testthat::local_mocked_bindings(runjs = function(...) NULL, delay = .stt_gecikme_biriktir(kayit),
                                    .package = "shinyjs")
    testthat::local_mocked_bindings(showModal = function(...) NULL, showNotification = function(...) NULL,
                                    .package = "shiny")
    session$returned$start_session()
    session$setInputs(accept_btn = 1L)
    session$setInputs(audio_final = list(token = rv$onay, ok = FALSE))
    kayit$fns[[1]]()
    expect_null(kayit$acildi)
    session$returned$start_session()
    session$setInputs(audio_chunk = "YQ==")
    session$setInputs(audio_chunk = "Yg==")
    session$setInputs(transcribed_text = "ilk")
    session$setInputs(accept_btn = 2L)
    jeton <- rv$onay
    isler[[1]]$reddet(simpleError("Ara parça hatası"))
    for (i in 1:10) later::run_now(0)
    expect_identical(rv$onay, jeton)
    son <- list(token = jeton, veri = "Yw==")
    session$setInputs(audio_chunk = son)
    session$setInputs(audio_chunk = son)
    expect_length(isler, 3L)
    isler[[3]]$coz("son")
    isler[[2]]$coz("ara")
    for (i in 1:20) later::run_now(0)
    expect_identical(rv$transcription_history, "ilk ara son")
    expect_false(rv$accept_after_pending)
    expect_identical(session$returned$final_text(), "")
  })
})

test_that("ardışık duraklamaların uçuşta kalan jetonları tek kez ve yalnız aynı açılışta geçer", {
  withr::local_envvar(LOCAL_STT_API_KEY = "ses-sinama")
  sayac <- .stt_gonderim_sayaci()
  shiny::testServer(.stt_env$sttServer, args = list(
    id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()), {
    testthat::local_mocked_bindings(runjs = function(...) NULL, .package = "shinyjs")
    rv$is_recording <- TRUE
    mikrofonu_baslat()
    session$setInputs(toggle_record_btn = 1L)
    bir <- list(token = rv$duraklama, veri = "YQ==")
    session$setInputs(toggle_record_btn = 2L)
    session$setInputs(toggle_record_btn = 3L)
    iki <- list(token = tail(rv$duraklama, 1), veri = "Yg==")
    session$setInputs(toggle_record_btn = 4L)
    session$setInputs(audio_chunk = bir)
    session$setInputs(audio_chunk = bir)
    session$setInputs(audio_chunk = iki)
    expect_identical(sayac$n, 2L)
    expect_null(rv$duraklama)
    session$setInputs(toggle_record_btn = 5L)
    eski <- list(token = rv$duraklama, veri = "Yw==")
    session$setInputs(dismiss_btn = 1L)
    session$setInputs(audio_chunk = eski)
    expect_identical(sayac$n, 2L)
  })
})

test_that("ara HTTP veya okuma hatasında son metin korunur ve yeniden onay gerekir", {
  skip_if_not_installed("av")
  withr::local_envvar(LOCAL_STT_API_KEY = "ses-sinama", LOCAL_STT_ENDPOINT = "http://stt.test/v1")
  calisan <- new.env(parent = globalenv())
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_stt_transcription.R"),
         local = calisan, encoding = "UTF-8")
  testthat::local_mocked_bindings(av_audio_convert = function(input, output, ...) {
    writeBin(raw(4000L), output)
  }, .package = "av")
  yanit <- list2env(list(durum = 200L, metin = ""))
  testthat::local_mocked_bindings(POST = function(...) {
    structure(list(status_code = yanit$durum, url = "http://stt.test/v1",
                   headers = list(`content-type` = "application/json"),
                   content = charToRaw(jsonlite::toJSON(list(text = yanit$metin), auto_unbox = TRUE))),
              class = "response")
  }, .package = "httr")
  expect_identical(calisan$mergen_stt_transcribe_chunk("YQ==", "http://stt.test", "m", "k"), "")
  .stt_askida_gonderim()
  .stt_env$mergen_stt_transcribe_chunk <- calisan$mergen_stt_transcribe_chunk
  withr::defer(rm("mergen_stt_transcribe_chunk", envir = .stt_env))
  .stt_env$tracked_future_promise <- function(task_fn, ...) {
    promises::promise(function(resolve, reject) resolve(task_fn()))
  }
  for (hata in c("hizmet", "okuma")) {
    shiny::testServer(.stt_env$sttServer, args = list(
      id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()), {
      testthat::local_mocked_bindings(runjs = function(...) NULL, delay = function(...) NULL,
                                      .package = "shinyjs")
      testthat::local_mocked_bindings(showNotification = function(...) NULL, .package = "shiny")
      session$returned$start_session()
      if (hata == "hizmet") {
        yanit$durum <- 500L
        session$setInputs(audio_chunk = "YQ==")
      }
      session$setInputs(accept_btn = 1L)
      yanit$durum <- 200L
      yanit$metin <- "son"
      session$setInputs(audio_chunk = list(token = rv$onay, veri = "Yg==", ok = hata != "okuma"))
      for (i in 1:20) later::run_now(0)
      expect_false(rv$accept_after_pending)
      expect_identical(rv$transcription_history, "son")
      expect_identical(session$returned$final_text(), "")
      session$setInputs(transcribed_text = "düzenlenmiş son")
      session$setInputs(accept_btn = 2L)
      expect_identical(session$returned$final_text(), "düzenlenmiş son")
    })
  }
})

test_that("dördüncü duruş ilk üç parçayı düşürmez, temizleme yalnız yeni metni gönderir", {
  withr::local_envvar(LOCAL_STT_API_KEY = "ses-sinama")
  sayac <- .stt_gonderim_sayaci()
  shiny::testServer(.stt_env$sttServer, args = list(
    id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()), {
    testthat::local_mocked_bindings(runjs = function(...) NULL, .package = "shinyjs")
    session$returned$start_session()
    mikrofonu_baslat()
    for (i in 1:5) session$setInputs(toggle_record_btn = i)
    ilk <- rv$duraklama
    for (i in 6:7) session$setInputs(toggle_record_btn = i)
    expect_identical(rv$duraklama, ilk)
    for (jeton in ilk) session$setInputs(audio_chunk = list(token = jeton, veri = "YQ=="))
    expect_identical(sayac$n, 3L)
    session$setInputs(clear_btn = 1L)
    session$setInputs(transcribed_text = "Yeni metin")
    session$setInputs(accept_btn = 1L)
    expect_identical(session$returned$final_text(), "Yeni metin")
    session$setInputs(transcribed_text = "Geç gelen eski değer")
    session$setInputs(accept_btn = 2L)
    expect_identical(session$returned$final_text(), "Yeni metin")
    session$returned$start_session()
    session$setInputs(dismiss_btn = 1L)
    session$setInputs(accept_btn = 3L)
    expect_identical(session$returned$final_text(), "")
  })
})

test_that("başarılı sessiz son parça önceki metni ek onay istemeden yayımlar", {
  withr::local_envvar(LOCAL_STT_API_KEY = "ses-sinama")
  .stt_askida_gonderim()
  .stt_env$tracked_future_promise <- function(...) promises::promise_resolve("")
  shiny::testServer(.stt_env$sttServer, args = list(
    id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()), {
    testthat::local_mocked_bindings(runjs = function(...) NULL, delay = function(...) NULL, .package = "shinyjs")
    session$returned$start_session()
    session$setInputs(transcribed_text = "Önceki konuşma")
    session$setInputs(accept_btn = 1L)
    session$setInputs(audio_chunk = list(token = rv$onay, veri = "YQ=="))
    for (i in 1:20) later::run_now(0)
    expect_identical(session$returned$final_text(), "Önceki konuşma")
  })
})

test_that("erken duruş ve dolu kuyruk kullanılmış duruş jetonu bırakmaz", {
  withr::local_envvar(LOCAL_STT_API_KEY = "ses-sinama", MERGEN_STT_MAX_PENDING_CHUNKS = "1")
  .stt_askida_gonderim()
  shiny::testServer(.stt_env$sttServer, args = list(
    id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()), {
    testthat::local_mocked_bindings(runjs = function(...) NULL, delay = function(...) NULL, .package = "shinyjs")
    session$returned$start_session()
    session$setInputs(toggle_record_btn = 1L)
    expect_null(rv$duraklama)
    expect_false(rv$expect_final_chunk)
    session$setInputs(toggle_record_btn = 2L)
    session$setInputs(audio_chunk = "YQ==")
    for (i in c(3L, 5L, 7L)) {
      session$setInputs(toggle_record_btn = i)
      expect_length(rv$duraklama, 1L)
      session$setInputs(audio_chunk = list(token = rv$duraklama, veri = "Yg=="))
      expect_null(rv$duraklama)
      session$setInputs(toggle_record_btn = i + 1L)
      expect_true(rv$is_recording)
    }
    expect_true(rv$accept_failed)
  })
})

test_that("son ses onayı eski metni engeller ve hata sonrası açıkça devam edilebilir", {
  withr::local_envvar(LOCAL_STT_API_KEY = "ses-sinama")
  .stt_askida_gonderim()
  shiny::testServer(.stt_env$sttServer, args = list(
    id = "stt", parent_session = .stt_yetkili_ebeveyn(), settings = .stt_settings()), {
    testthat::local_mocked_bindings(runjs = function(...) NULL, delay = function(...) NULL, .package = "shinyjs")
    session$returned$start_session(list(jeton = "eski", metin = "Önceki"))
    mikrofonu_baslat()
    session$setInputs(transcribed_text = "", accept_btn = 1L)
    session$setInputs(onceki_btn = 1L)
    expect_identical(rv$transcription_history, "")
    expect_null(tekrar_jetonu)
    jeton <- rv$onay
    session$setInputs(audio_final = list(token = jeton, ok = FALSE))
    expect_false(rv$is_recording)
    expect_false(rv$accept_after_pending)
    session$setInputs(toggle_record_btn = 1L)
    expect_true(rv$is_recording)
    expect_false(mikrofon_bekliyor)
    session$setInputs(audio_final = list(token = jeton, ok = TRUE))
    expect_true(rv$is_recording)
    expect_identical(session$returned$final_text(), "")
  })
})
