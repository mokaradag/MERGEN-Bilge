.soylesi_ortami <- function() {
  env <- new.env(parent = baseenv())
  env$.MB_PRESENCE_DIRECTORY <- list(chat_path = tempdir())
  env$.MERGEN_CANCELLABLE_WORKERS <- new.env(parent = emptyenv())
  env$removeUI <- shiny::removeUI
  env$mergen_db_error_log_summary <- function(e) class(e)[1]
  for (file in c("utils_common.R", "helpers_process_ownership.R", "helpers_chat_message_formatting.R", "helpers_saved_chats_merge.R", "helpers_chat_runtime.R",
                 "welcome_screen_modern.R", "server_welcome_handlers.R", "helpers_async_result_guard.R",
                 "helpers_llm_true_streaming_task.R", "helpers_send_message_request_lifecycle.R")) {
    source(file.path(resolve_repo_root_for_tests(), "R", file), local = env, encoding = "UTF-8")
  }
  env
}

test_that("Yeni Söyleşi etkin isteği durdurup yerel listeyi veritabanını beklemeden gösterir", {
  env <- .soylesi_ortami()
  olaylar <- character()
  kaydet <- function(ad) olaylar <<- c(olaylar, ad)
  env$resolve_effective_user_id <- function(...) 42L
  env$mergen_startup_async_worker_ready <- function() TRUE
  env$mergen_startup_chat_preview_promise <- function(...) {
    kaydet("işçi")
    promises::promise_resolve(list("7" = list(title = "Güncel", message_count = 4L), "8" = list(title = "Diğer sekme"),
                                   "9" = list(title = "Silindi")))
  }
  env$load_chats_preview_from_db <- function(...) { kaydet("sorgu"); list() }
  env$session_user_data_reset_lists <- env$showToast <- function(...) NULL
  env$createWelcomeScreen <- function(chats, first_name = "") {
    kaydet(chats[["7"]]$title)
    shiny::div()
  }
  env$createModernRecentChatsSection <- function(chats) { kaydet("alt bölüm"); shiny::div() }
  testthat::with_mocked_bindings({
    shiny::testServer(function(input, output, session) NULL, {
      session$userData$mergen_etkin_istegi_durdur <- function() kaydet("durdur")
      values <- shiny::reactiveValues(is_sending = TRUE, show_welcome = FALSE, current_chat_id = 7L,
        messages = list(list(id = "a")), saved_chats = list("7" = list(title = "Ölçüm")))
      handlers <- env$welcomeHandlersInit(session, values, list(refresh = function() kaydet("yenile")),
                                         shiny::reactiveVal(list()), NULL, 42L, NULL)
      handlers$start_new_chat()
      expect_null(values$current_chat_id)
      expect_length(values$messages, 0L)
      expect_true(values$show_welcome)
      values$is_sending <- FALSE
      handlers$start_new_chat()
      expect_identical(olaylar, c("durdur", "Ölçüm", "alt bölüm"))
      # Geciken istem kaydında varsayılan Shiny oturumu bulunmayabilir.
      shiny::withReactiveDomain(NULL, session$userData$refresh_recent_chats(values$saved_chats))
      expect_identical(olaylar, c("durdur", "Ölçüm", "alt bölüm", "alt bölüm"))
      session$userData$saved_chats_silinenler <- "9"
      session$flushReact()
      for (i in 1:20) later::run_now(0)
      expect_equal(sum(olaylar == "işçi"), 1L)
      expect_identical(values$saved_chats[["7"]]$title, "Güncel")
      expect_identical(values$saved_chats[["8"]]$title, "Diğer sekme")
      expect_null(values$saved_chats[["9"]])
    })
  }, runjs = function(...) NULL, delay = function(...) NULL, .package = "shinyjs")
})

test_that("Geciken istem ve yanıt birer kez sırayla yazılır ve yeni söyleşiye taşınmaz", {
  env <- .soylesi_ortami()
  isler <- list()
  bitir <- list()
  env$mergen_stream_write <- function(session, user_id, chat_id, message, prompt_id = NULL, ...) {
    isler[[length(isler) + 1L]] <<- list(user_id, chat_id, message$content, prompt_id)
    promises::promise(function(resolve, reject) bitir[[length(bitir) + 1L]] <<- resolve)
  }
  shiny::testServer(function(input, output, session) NULL, {
    session$userData$user_id <- 42L
    session$userData$llm_request_owner <- "ilk"
    values <- shiny::reactiveValues(saved_chats = list(), show_welcome = TRUE)
    stream <- list2env(list(req_id = "ilk", user_prompt_id = "i",
                            chat_epoch = 0L, owner_guard = env$mergen_session_owner_guard(session)),
                       parent = emptyenv())
    ctx <- list(session = session, values = values, current_user_id = 42L, pending_chat_title = "Başlık",
                user_prompt_msg = list(id = "i", content = "İstem", type = "user"))
    yanit <- list(id = "y", content = "Yanıt", type = "ai")
    temizlendi <- 0L
    env$mergen_stream_prompt_write(ctx, stream)
    env$mergen_stream_finish_write(ctx, stream, yanit, list(success = TRUE),
      function() temizlendi <<- temizlendi + 1L, function() fail("Eski öneri yayımlandı"))
    expect_length(isler, 1L)
    session$userData$pk_unsaved_chat_epoch <- 1L
    session$userData$saved_chats_yetkili_surum <- 1L
    bitir[[1]](list(chat_id = 7L, db_id = 10L))
    for (i in 1:20) later::run_now(0)
    expect_null(values$current_chat_id)
    expect_identical(values$saved_chats[["7"]]$title, "Başlık")
    expect_identical(isler, list(list(42L, NULL, "İstem", NULL), list(42L, 7L, "Yanıt", 10L)))
    # Aynı söyleşi yeniden açıldı. Yerel mesaj kimliği dahi aynı olsa nesil değişti.
    values$current_chat_id <- stream$chat_id <- 7L
    values$messages <- list(yanit)
    env$mergen_chat_activity_seconds <- as.numeric
    zaman <- Sys.time() + 1
    bitir[[2]](list(chat_id = 7L, db_id = 11L, message_count = 2L, last_message_timestamp = zaman))
    for (i in 1:20) later::run_now(0)
    expect_identical(values$messages, list(yanit))
    expect_identical(values$saved_chats[["7"]]$message_count, 2L)
    expect_identical(values$saved_chats[["7"]]$last_message_timestamp, zaman)
    expect_true(values$saved_chats[["7"]]$transkript_yenile)
    expect_identical(temizlendi, 1L)
    session$userData$saved_chats_silinenler <- "7"
    values$saved_chats <- list()
    env$mergen_stream_record_write(ctx, stream, yanit, list(chat_id = 7L, db_id = 11L))
    expect_length(values$saved_chats, 0L)
    session$userData$kimlik_nesli <- 1L
    session$userData$saved_chats_silinenler <- NULL
    env$mergen_stream_record_write(ctx, stream, yanit, list(chat_id = 7L, db_id = 11L))
    expect_length(values$saved_chats, 0L)
  })
})

test_that("Akış kaydı yalnız yazılacak veriyi sınırlı işçiye iletir", {
  env <- .soylesi_ortami()
  source(file.path(resolve_repo_root_for_tests(), "R", "config_source_manifest.R"),
         local = env, encoding = "UTF-8")
  env$.DEFAULT_DB_CLIENT_ENCODING <- env$.DEFAULT_DB_NAME_ENCODING <- "UTF-8"
  env$safe_source <- function(...) fail("Ana süreçte DB başlatıldı")
  oturum <- new.env(parent = emptyenv())
  env$tracked_future_promise <- function(task_fn, task_type, globals, dependency_mode, cancel_check,
                                         execution_timeout, queue_timeout, ...) {
    expect_identical(task_type, "chat_persistence")
    expect_identical(dependency_mode, "explicit")
    expect_true(is.function(cancel_check) && isTRUE(cancel_check()))
    oturum$saved_chats_temizleme_nesli <- 1L
    expect_false(cancel_check())
    expect_true(is.finite(execution_timeout) && is.finite(queue_timeout))
    expect_identical(globals$record$message, list(content = "Ölçüm", type = "user"))
    expect_identical(globals$record$user_id, 42L)
    expect_false(any(c("session", "values", "settings_data") %in% names(globals)))
    "kuyrukta"
  }
  mesaj <- list(content = "Ölçüm", type = "user", html_content = "görünüm", followups = "öneri")
  expect_identical(env$mergen_stream_write(list(token = "oturum", userData = oturum), 42L, NULL, mesaj, "Başlık"), "kuyrukta")
})

test_that("Eski istem reddedildiğinde yanıt bağlamdan çıkarılır ve kaynaklar bırakılır", {
  env <- .soylesi_ortami()
  env$log_warn <- env$showToast <- function(...) NULL
  env$mergen_stream_write <- function(...) {
    promises::promise_reject(errorCondition("İstem değişti", class = "mergen_stale_prompt"))
  }
  shiny::testServer(function(input, output, session) NULL, {
    session$userData$llm_request_owner <- "istek"
    values <- shiny::reactiveValues(current_chat_id = 7L, saved_chats = list("7" = list(title = "İş")),
      messages = list(list(id = "yanıt", type = "ai", include_in_context = TRUE)))
    ctx <- list(session = session, values = values, active_request_id = shiny::reactiveVal("istek"))
    stream <- list(req_id = "istek", chat_id = 7L, chat_epoch = 0L, user_prompt_db_id = 3L,
                   owner_guard = env$mergen_session_owner_guard(session))
    temizlendi <- 0L
    env$mergen_stream_finish_write(ctx, stream, values$messages[[1]], list(success = TRUE),
      function() temizlendi <<- temizlendi + 1L, function() fail("Eski isteme öneri üretildi"))
    for (i in 1:20) later::run_now(0)
    expect_identical(temizlendi, 1L)
    expect_true(values$messages[[1]]$bayat_istem)
    expect_false(values$messages[[1]]$include_in_context)
    values$is_sending <- FALSE
    expect_match(env$mergen_chat_submission_warning(session, values), "yeniden açın")
    values$messages <- list(list(type = "ai", content = "Kayıtlı yanıt"))
    expect_match(env$mergen_chat_submission_warning(session, values), "yeniden açın")
    expect_true(values$saved_chats[["7"]]$transkript_yenile)
    values$saved_chats[["7"]] <- env$mergen_chat_reconcile_hydrated_detail(
      list(messages = values$messages, message_count = 1L), values$saved_chats[["7"]])
    expect_null(env$mergen_chat_submission_warning(session, values))
  })
})

test_that("ilk istem reddedilirse başlık ve mesaj aynı işlemde geri alınır", {
  env <- .soylesi_ortami()
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_db_chat_mutations.R"),
         local = env, encoding = "UTF-8")
  olaylar <- character()
  kaydet <- function(ad) olaylar <<- c(olaylar, ad)
  source(file.path(resolve_repo_root_for_tests(), "R/helpers_db_validation.R"), local = env, encoding = "UTF-8")
  env$normalize_db_visible_value <- env$normalize_db_technical_value <- env$normalize_db_params <- identity
  env$db_acquire_tx_connection <- function(...) list(conn = "işlem")
  env$db_release_tx_connection <- function(...) kaydet("iade")
  env$get_connection <- function() fail("İkinci bağlantı açıldı")
  env$dbGetQuery <- function(conn, query, params) {
    expect_identical(conn, "işlem")
    if (grepl("INSERT INTO MB_Chats", query, fixed = TRUE)) {
      expect_identical(params, list(42L, "İlk sohbet"))
      kaydet("başlık")
      return(data.frame(ChatID = 9L))
    }
    if (grepl("MAX(MessageOrder)", query, fixed = TRUE)) {
      expect_identical(params, list(9L))
      expect_match(query, "WITH (UPDLOCK, HOLDLOCK)", fixed = TRUE)
      kaydet("sıra")
      return(data.frame(next_order = 1L, message_count = 1L))
    }
    expect_identical(trimws(gsub("[[:space:]]+", " ", query)), paste(
      "INSERT INTO MB_Messages (ChatID, MessageContent, MessageType, MessageTimestamp, MessageOrder, ReasoningContent)",
      "OUTPUT INSERTED.MessageID AS MessageID VALUES (?, ?, ?, ?, ?, ?)"))
    expect_identical(params[-4], list(9L, "İçerik", "user", 1L, NA_character_))
    expect_match(params[[4]], "^[0-9-]{10} [0-9:]{8}$")
    kaydet("istem")
    stop("İstem reddedildi")
  }
  testthat::with_mocked_bindings({
    expect_error(env$save_message_to_db(NULL, list(content = "İçerik", type = "user"),
      new_chat = list(user_id = 42L, title = "İlk sohbet"), receipt = TRUE), "İstem reddedildi")
    expect_identical(olaylar, c("başlat", "başlık", "sıra", "istem", "geri al", "iade"))
  }, dbBegin = function(...) kaydet("başlat"), dbCommit = function(...) kaydet("onayla"),
     dbRollback = function(...) kaydet("geri al"), .package = "DBI")
})

test_that("önizleme yalnız dönen başlıkları uzlaştırır ve eksik transkripti yeniletir", {
  env <- .soylesi_ortami()
  once <- list("7" = list(title = "Önce", message_count = 2L, last_message_timestamp = 2,
                         messages = list(list(id = "1"), list(id = "2"))),
               "8" = list(title = "Eski", message_count = 1L), "10" = list(title = "Liste dışı"))
  simdi <- once
  simdi[["8"]] <- list(title = "Yerel", message_count = 3L, last_message_timestamp = 9,
                       messages = list(list(id = "1"), list(id = "2"), list(id = "yerel", db_id = NULL)))
  simdi[["11"]] <- list(title = "Yeni", yerel_olusturuldu = 5)
  db <- list("7" = list(title = "Uzak", message_count = 4L, last_message_timestamp = 5),
             "8" = list(title = "Uzak", message_count = 2L, last_message_timestamp = 3),
             "9" = list(title = "Silinen"))
  session <- list(userData = list(saved_chats_silinenler = "9"))
  sonuc <- env$mergen_saved_chats_merge_preview(db, once, simdi, session)
  expect_setequal(names(sonuc), names(simdi))
  expect_identical(sonuc[["7"]]$title, "Uzak")
  expect_identical(sonuc[["7"]]$message_count, 4L)
  expect_identical(sonuc[["7"]]$last_message_timestamp, 5)
  expect_true(sonuc[["7"]]$transkript_yenile)
  for (k in c("7", "8")) expect_identical(sonuc[[k]]$messages, simdi[[k]]$messages)
  expect_identical(sonuc[["8"]]$title, "Yerel")
  expect_identical(sonuc[["8"]]$message_count, 3L)
  expect_identical(sonuc[["8"]]$last_message_timestamp, 9)
  expect_true(sonuc[["8"]]$transkript_yenile)
  expect_identical(sonuc[["11"]], simdi[["11"]])
})

test_that("aynı isteğe geri dönüldüğünde eksik kimlik ve etkin makbuz sayısı korunur", {
  env <- .soylesi_ortami()
  shiny::testServer(function(input, output, session) NULL, {
    etkin <- character()
    testthat::local_mocked_bindings(enable = function(id) etkin <<- c(etkin, id), .package = "shinyjs")
    session$userData$llm_request_owner <- "a"
    eski <- list(list(id = "1"), list(id = "2"))
    values <- shiny::reactiveValues(current_chat_id = 7L, messages = eski,
      saved_chats = list("7" = list(messages = eski, message_count = 2L, last_message_timestamp = 9)))
    ctx <- list(session = session, values = values)
    stream <- list(req_id = "a", chat_epoch = 0L, chat_id = 7L, owner_guard = env$mergen_session_owner_guard(session))
    yanit <- list(id = "y", type = "ai", content = "Yanıt")
    makbuz <- list(chat_id = 7L, db_id = 6L, message_count = 6L, last_message_timestamp = 7)
    env$mergen_stream_record_write(ctx, stream, yanit, makbuz)
    expect_identical(values$messages, eski)
    expect_length(etkin, 0L)
    expect_true(values$saved_chats[["7"]]$transkript_yenile)
    expect_identical(values$saved_chats[["7"]]$message_count, 6L)
    values$messages <- c(eski, list(yanit))
    makbuz$message_count <- 8L
    env$mergen_stream_record_write(ctx, stream, yanit, makbuz)
    expect_identical(values$messages[[3]]$db_id, 6L)
    expect_identical(etkin, c("like_y", "dislike_y"))
    expect_identical(values$saved_chats[["7"]]$message_count, 8L)
    expect_identical(values$saved_chats[["7"]]$last_message_timestamp, 9)
  })
})

test_that("yazı hatasında kayıtsız mesaj yalnız kendi söyleşisinde kalır ve öneri bir kez üretilir", {
  for (durum in c("etkin", "ayrıldı", "silindi", "temizlendi", "durduruldu", "istem", "belirsiz", "kimliksiz")) {
    env <- .soylesi_ortami()
    env$log_warn <- env$showToast <- function(...) NULL
    yazim <- temizlik <- oneri <- 0L
    env$mergen_stream_write <- function(...) {
      yazim <<- yazim + 1L
      promises::promise_reject(simpleError("yazı hatası"))
    }
    shiny::testServer(function(input, output, session) NULL, {
      session$userData$llm_request_owner <- "a"
      istem <- list(id = "i", type = "user", content = "İstem", kayit_belirsiz = durum == "belirsiz")
      yanit <- list(id = "y", type = "ai", content = "Yanıt")
      id <- if (durum != "kimliksiz") 7L
      values <- shiny::reactiveValues(current_chat_id = id, messages = list(istem, yanit),
        saved_chats = list("7" = list(title = "A", messages = list())))
      ctx <- list(session = session, values = values, user_prompt_msg = istem, active_request_id = shiny::reactiveVal("a"),
                  stop_generation = shiny::reactiveVal(FALSE), pending_chat_title = "A", current_user_id = 42L)
      stream <- list2env(list(req_id = "a", chat_id = id, chat_epoch = 0L, user_prompt_id = "i",
        pk_validated = TRUE, owner_guard = env$mergen_session_owner_guard(session)))
      if (!durum %in% c("istem", "belirsiz", "kimliksiz")) stream$user_prompt_db_id <- 1L
      env$mergen_stream_finish_write(ctx, stream, yanit, list(success = TRUE),
        function() temizlik <<- temizlik + 1L, function() oneri <<- oneri + 1L)
      if (durum %in% c("ayrıldı", "istem")) {
        values$current_chat_id <- 8L
        values$messages <- list(list(id = "b"))
      }
      if (durum == "durduruldu") ctx$stop_generation(TRUE)
      if (durum == "silindi") session$userData$saved_chats_silinenler <- "7"
      if (durum == "temizlendi") session$userData$saved_chats_temizleme_nesli <- 1L
      if (durum %in% c("silindi", "temizlendi", "kimliksiz")) values$saved_chats <- list()
      for (i in 1:30) later::run_now(0)
      expect_identical(temizlik, 1L)
      expect_identical(oneri, as.integer(durum %in% c("etkin", "belirsiz", "kimliksiz")))
      expect_identical(yazim, as.integer(!durum %in% c("belirsiz", "silindi", "temizlendi")), info = durum)
      if (durum %in% c("silindi", "temizlendi", "kimliksiz")) {
        expect_length(values$saved_chats, 0L)
      } else {
        msgs <- values$saved_chats[["7"]]$messages
        expect_identical(vapply(msgs, function(m) m$id, ""), if (durum %in% c("istem", "belirsiz")) c("i", "y") else "y")
        expect_true(all(vapply(msgs, env$mergen_chat_message_unsaved, logical(1))))
      }
      if (durum %in% c("ayrıldı", "istem")) expect_identical(values$messages, list(list(id = "b")))
    })
  }
})

test_that("önizleme hazır olmayan işçiyi bir kez bekler ve yinelenen tıklamaları birleştirir", {
  env <- .soylesi_ortami()
  env$resolve_effective_user_id <- function(...) 42L
  env$session_user_data_reset_lists <- env$showToast <- env$log_warn <- function(...) NULL
  env$createModernRecentChatsSection <- env$createWelcomeScreen <- function(...) shiny::div()
  env$mergen_startup_async_worker_ready <- function() FALSE
  sorgu <- 0L
  env$mergen_startup_chat_preview_promise <- function(...) {
    sorgu <<- sorgu + 1L
    promises::promise_reject(simpleError("okuma hatası"))
  }
  tekrar <- list()
  planla <- later::later
  testthat::local_mocked_bindings(later = function(func, delay = 0, ...) {
    if (identical(delay, 1)) tekrar[[length(tekrar) + 1L]] <<- func else planla(func, delay, ...)
  }, .package = "later")
  testthat::local_mocked_bindings(runjs = function(...) NULL, delay = function(...) NULL, .package = "shinyjs")
  shiny::testServer(function(input, output, session) NULL, {
    values <- shiny::reactiveValues(saved_chats = list(), show_welcome = TRUE)
    handlers <- env$welcomeHandlersInit(session, values, list(), shiny::reactiveVal(list()), NULL, 42L, NULL)
    handlers$start_new_chat()
    handlers$start_new_chat()
    session$flushReact()
    expect_length(tekrar, 1L)
    expect_identical(sorgu, 0L)
    env$mergen_startup_async_worker_ready <- function() TRUE
    tekrar[[1]]()
    for (i in 1:20) later::run_now(0)
    expect_identical(sorgu, 1L)
    expect_length(tekrar, 1L)
    handlers$start_new_chat()
    session$flushReact()
    for (i in 1:20) later::run_now(0)
    expect_length(tekrar, 2L)
    session$userData$saved_chats_yetkili_surum <- 1L
    tekrar[[2]]()
    expect_identical(sorgu, 2L)
  })
})

test_that("aynı süreçte ilk istem kuyruğu ve çalışan iş kullanıcıya göre ayrılır", {
  env <- .soylesi_ortami()
  source(file.path(resolve_repo_root_for_tests(), "R", "config_source_manifest.R"), local = env, encoding = "UTF-8")
  env$.DEFAULT_DB_CLIENT_ENCODING <- env$.DEFAULT_DB_NAME_ENCODING <- "UTF-8"
  env$safe_source <- function(...) fail("Ana süreçte DB açıldı")
  env$.MERGEN_CANCELLABLE_WORKERS <- new.env(parent = emptyenv())
  bildirim <- 0L
  env$showToast <- function(...) bildirim <<- bildirim + 1L
  env$tracked_future_promise <- function(cancel_check, on_uncertain, ...) {
    env$.MERGEN_CANCELLABLE_WORKERS$jobs <- list(list(current = cancel_check, uyar = on_uncertain))
  }
  a <- list(token = "a", userData = new.env(parent = emptyenv()))
  b <- list(token = "b", userData = new.env(parent = emptyenv()))
  istem <- list(type = "user", content = "Ölçüm")
  env$mergen_stream_write(a, 42L, NULL, istem, "Başlık")
  uyar <- env$.MERGEN_CANCELLABLE_WORKERS$jobs[[1]]$uyar
  uyar(NULL)
  expect_identical(bildirim, 1L)
  a$userData$pk_unsaved_chat_epoch <- 1L
  uyar(NULL)
  a$userData$pk_unsaved_chat_epoch <- 0L
  a$userData$kimlik_nesli <- 1L
  uyar(NULL)
  expect_identical(bildirim, 1L)
  expect_true(env$mergen_stream_creation_pending("42"))
  expect_false(env$mergen_stream_creation_pending(43L))
  env$.MERGEN_CANCELLABLE_WORKERS$jobs[[1]]$process <- "çalışıyor"
  expect_true(env$mergen_stream_creation_pending(42L))
  env$.MERGEN_CANCELLABLE_WORKERS$jobs <- list()
  expect_false(env$mergen_stream_creation_pending(42L))
  b$userData$saved_chats_temizleme_nesli <- 1L
  env$mergen_stream_write(b, 42L, NULL, istem, "Yeni")
  expect_true(env$.MERGEN_CANCELLABLE_WORKERS$jobs[[1]]$current())
  env$mergen_stream_write(b, 42L, 7L, istem)
  expect_false(env$mergen_stream_creation_pending(42L))
  b$userData$saved_chats_temizleme_nesli <- 2L
  expect_false(env$.MERGEN_CANCELLABLE_WORKERS$jobs[[1]]$current())
})

test_that("silinen veya başkasına ait söyleşide işlem sıra almadan geri döner", {
  env <- .soylesi_ortami()
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_db_chat_mutations.R"), local = env, encoding = "UTF-8")
  env$validate_message_content <- env$normalize_db_visible_value <- env$normalize_db_technical_value <- identity
  env$db_acquire_tx_connection <- function(...) list(conn = "işlem")
  adimlar <- character()
  ekle <- function(ad) adimlar <<- c(adimlar, ad)
  env$db_release_tx_connection <- function(...) ekle("iade")
  env$dbGetQuery <- function(conn, query, params) {
    expect_match(query, "FROM MB_Chats WITH (UPDLOCK, HOLDLOCK)", fixed = TRUE)
    expect_match(query, "ChatID = ? AND UserID = ? AND IsDeleted = 0", fixed = TRUE)
    expect_identical(params, list(7L, 42L))
    ekle("sahip")
    data.frame(ChatID = integer())
  }
  testthat::with_mocked_bindings({
    expect_error(env$save_message_to_db(7L, list(type = "user", content = "İstem"),
      new_chat = list(user_id = 42L), receipt = TRUE), class = "mergen_stale_prompt")
    expect_identical(adimlar, c("başlat", "sahip", "geri al", "iade"))
  }, dbBegin = function(...) ekle("başlat"), dbCommit = function(...) fail("Onaylandı"),
  dbRollback = function(...) ekle("geri al"), .package = "DBI")
})

test_that("önizleme okuma anına göre başlık seçer ve eşit sayıda yeni etkinliği fark eder", {
  env <- .soylesi_ortami()
  once <- list("7" = list(title = "İlk", message_count = 2L, last_message_timestamp = 3))
  simdi <- once
  simdi[["7"]]$title <- "Açılış"
  simdi[["7"]]$hidrate_edildi <- TRUE
  simdi[["7"]]$hidrate_zamani <- 5
  db <- list("7" = list(title = "Diğer sekme", message_count = 2L, last_message_timestamp = 6))
  oku <- function(an) {
    attr(db, "mergen_okuma_zamani") <- an
    env$mergen_saved_chats_merge_preview(db, once, simdi, list(userData = list()))[["7"]]
  }
  expect_identical(oku(4)$title, "Açılış")
  expect_identical(oku(7)$title, "Diğer sekme")
  expect_true(oku(7)$transkript_yenile)
  simdi[["7"]]$baslik_yerel_degisti <- TRUE
  expect_identical(oku(7)$title, "Açılış")
})

test_that("bekleyen yanıt yalnız kendi söyleşisinin gönderimini durdurur ve ret o önbelleği yeniletir", {
  env <- .soylesi_ortami()
  source(file.path(resolve_repo_root_for_tests(), "R/server_send_message.R"), local = env, encoding = "UTF-8")
  env$SSO_ENABLED <- FALSE
  env$resolve_effective_user_id <- function(...) 42L
  env$log_info <- env$log_warn <- env$showToast <- function(...) NULL
  kabul <- character()
  env$mergen_resolve_existing_prompt <- function(id, values, ...) {
    kabul <<- c(kabul, as.character(values$current_chat_id))
    NULL
  }
  reddet <- NULL
  env$mergen_stream_write <- function(...) promises::promise(function(resolve, reject) reddet <<- reject)
  shiny::testServer(function(input, output, session) NULL, {
    session$userData$llm_request_owner <- "ilk"
    yanit <- list(id = "y", type = "ai")
    values <- shiny::reactiveValues(is_sending = FALSE, current_chat_id = 7L, messages = list(yanit),
      saved_chats = list("7" = list(title = "A"), "8" = list(title = "B")))
    ctx <- list(session = session, values = values, current_user_id = 42L)
    stream <- list(req_id = "ilk", chat_id = 7L, chat_epoch = 0L, user_prompt_db_id = 3L,
                   owner_guard = env$mergen_session_owner_guard(session))
    gonder <- env$sendMessageInit(session = session, values = values, current_user_id = 42L)$send_message
    env$mergen_stream_finish_write(ctx, stream, yanit, list(success = TRUE), function() NULL, function() NULL)
    session$userData$pk_unsaved_chat_epoch <- 1L
    values$current_chat_id <- 8L
    gonder("", existing_prompt_id = "i")
    values$current_chat_id <- "007"
    gonder("", existing_prompt_id = "i")
    expect_identical(kabul, "8")
    for (i in 1:10) later::run_now(0)
    values$current_chat_id <- 8L
    reddet(errorCondition("Son istem değişti", class = "mergen_stale_prompt"))
    for (i in 1:20) later::run_now(0)
    expect_true(values$saved_chats[["7"]]$transkript_yenile)
    expect_null(values$saved_chats[["8"]]$transkript_yenile)
    expect_identical(values$messages, list(yanit))
    values$current_chat_id <- 7L
    gonder("", existing_prompt_id = "i")
    expect_identical(kabul, "8")
    values$saved_chats[["7"]] <- list(title = "A", hidrate_edildi = TRUE)
    gonder("", existing_prompt_id = "i")
    expect_identical(kabul, c("8", "7"))
  })
})

test_that("sıralı planda önizleme yalnız iptal edilebilir sınırlı işçiye gider", {
  env <- .soylesi_ortami()
  source(file.path(resolve_repo_root_for_tests(), "R/helpers_startup_chat_preview.R"), local = env, encoding = "UTF-8")
  env$mergen_startup_chat_preview_sql <- function(...) "SELECT 1"
  env$tracked_future_promise <- function(task_fn, globals, cancel_check, execution_timeout, queue_timeout, ...) {
    expect_identical(cancel_check, gecerli)
    expect_identical(globals$startup_preview_user_id, 42L)
    expect_identical(globals$startup_preview_limit, 6L)
    expect_true(is.finite(execution_timeout) && is.finite(queue_timeout))
    promises::promise_resolve(NULL)
  }
  gecerli <- function() FALSE
  sonuc <- env$mergen_startup_chat_preview_promise(42L, 6L, "oturum", gecerli, ayri_surec = TRUE)
  expect_true(promises::is.promise(sonuc))
  for (i in 1:10) later::run_now(0)
})

test_that("yalnız bağlantı alınmadan kesilen istem bir kez daha yazılır", {
  env <- .soylesi_ortami()
  source(file.path(resolve_repo_root_for_tests(), "R/helpers_db_chat_mutations.R"), local = env, encoding = "UTF-8")
  env$validate_message_content <- env$normalize_db_visible_value <- env$normalize_db_technical_value <- identity
  env$normalize_db_params <- env$normalize_character_id <- env$isolate <- identity
  env$format_timestamp <- function() "10:30"
  env$process_message_content <- function(content, ...) list(html = content, has_code = FALSE)
  env$get_character_record <- env$render_message_bubble_ui <- env$insertUI <- env$showToast <- env$log_warn <- function(...) NULL
  env$tail <- utils::tail
  env$db_release_tx_connection <- function(...) NULL
  testthat::local_mocked_bindings(runjs = function(...) NULL, .package = "shinyjs")
  testthat::local_mocked_bindings(dbBegin = function(...) NULL, dbRollback = function(...) NULL,
    dbCommit = function(...) fail("Belirsiz işlem onaylandı"), .package = "DBI")
  for (baglanti in c(FALSE, TRUE)) {
    ekleme <- tekrar <- 0L
    env$db_acquire_tx_connection <- function(...) {
      if (!baglanti) stop("Bağlantı edinilemedi")
      list(conn = "işlem")
    }
    env$dbGetQuery <- function(conn, query, params) {
      if (grepl("MAX(MessageOrder)", query, fixed = TRUE)) return(data.frame(next_order = 2L))
      expect_match(query, "INSERT INTO MB_Messages", fixed = TRUE)
      ekleme <<- ekleme + 1L
      stop("Bağlantı koptu. Sorgu metni: INSERT INTO MB_Messages (..., ReasoningContent)")
    }
    env$mergen_stream_write <- function(...) {
      tekrar <<- tekrar + 1L
      promises::promise_resolve(list(chat_id = 7L, db_id = 11L, message_count = 1L))
    }
    values <- list2env(list(current_chat_id = 7L, messages = list(), saved_chats = list()))
    session <- list(userData = list2env(list(llm_request_owner = "a")))
    gunluk <- character()
    env$log_warn <- function(metin) gunluk <<- c(gunluk, metin)
    once <- list.files(tempdir(), "^failed_messages_", full.names = TRUE)
    boyut <- file.size(once)
    istem <- env$chat_add_message(session, values, list(), NULL, "GizliDeney", current_user_id = 42L)
    expect_true(any(grepl("İleti kaydedilemedi", gunluk)))
    expect_false(any(grepl("GizliDeney|INSERT INTO", gunluk)))
    expect_identical(file.size(list.files(tempdir(), "^failed_messages_", full.names = TRUE)), boyut)
    ctx <- list(session = session, values = values, current_user_id = 42L, user_prompt_msg = istem)
    stream <- list2env(list(req_id = "a", user_prompt_id = istem$id, chat_id = 7L, chat_epoch = 0L,
                            owner_guard = env$mergen_session_owner_guard(session)))
    for (i in 1:2) env$mergen_stream_prompt_write(ctx, stream)
    for (i in 1:20) later::run_now(0)
    expect_identical(ekleme, as.integer(baglanti))
    expect_identical(tekrar, as.integer(!baglanti))
    expect_length(values$saved_chats[["7"]]$messages, 1L)
    expect_identical(values$messages[[1]]$db_id, if (!baglanti) 11L)
  }
})

test_that("eski şemada yalnız kesin sütun hatası bir kez yedek yazıya izin verir", {
  env <- .soylesi_ortami()
  source(file.path(resolve_repo_root_for_tests(), "R/helpers_db_chat_mutations.R"), local = env, encoding = "UTF-8")
  env$validate_message_content <- env$normalize_db_visible_value <- env$normalize_db_technical_value <- identity
  env$normalize_db_params <- identity
  env$db_acquire_tx_connection <- function(...) list(conn = "işlem")
  env$db_release_tx_connection <- env$log_warn <- function(...) NULL
  sorgular <- character()
  env$dbGetQuery <- function(conn, query, params) {
    if (grepl("MAX(MessageOrder)", query, fixed = TRUE)) return(data.frame(next_order = 2L))
    sorgular <<- c(sorgular, query)
    if (grepl("ReasoningContent", query, fixed = TRUE)) stop("42S22 Invalid column name 'ReasoningContent'")
    expect_identical(params[-4], list(7L, "Ölçüm", "ai", 2L))
    data.frame(MessageID = 11L)
  }
  testthat::local_mocked_bindings(dbBegin = function(...) NULL, dbCommit = function(...) NULL,
    dbRollback = function(...) fail("Geçerli yazı geri alındı"), .package = "DBI")
  expect_identical(env$save_message_to_db(7L, list(content = "Ölçüm", type = "ai")), 11L)
  expect_length(sorgular, 2L)
})

test_that("başka süreçte kuyruktaki ilk istem bitmeden temizleme SQL çalıştırmaz", {
  env <- .soylesi_ortami()
  dizin <- withr::local_tempdir()
  kok <- resolve_repo_root_for_tests()
  source(file.path(kok, "R", "helpers_db_chat_mutations.R"), local = env, encoding = "UTF-8")
  env$.MB_PRESENCE_DIRECTORY <- list(chat_path = dizin)
  env$get_connection <- function() list(conn = "deneme")
  env$release_connection <- function(...) NULL
  env$normalize_db_params <- identity
  sayi <- 0L
  env$dbExecute <- function(...) { sayi <<- sayi + 1L; 0L }
  bekle <- file.path(dizin, "bekle")
  bitir <- file.path(dizin, "bitir")
  isci <- callr::r_bg(function(kok, dizin, bekle, bitir) {
    for (dosya in c("utils_common.R", "config_source_manifest.R", "helpers_process_ownership.R", "helpers_async_result_guard.R",
                     "helpers_llm_true_streaming_task.R"))
      source(file.path(kok, "R", dosya), local = TRUE, encoding = "UTF-8")
    .MB_PRESENCE_DIRECTORY <- list(chat_path = dizin)
    .MERGEN_CANCELLABLE_WORKERS <- new.env(parent = emptyenv())
    .DEFAULT_DB_CLIENT_ENCODING <- .DEFAULT_DB_NAME_ENCODING <- "UTF-8"
    safe_source <- function(...) stop("Ana süreçte DB açıldı")
    devam <- NULL
    tracked_future_promise <- function(...) promises::promise(function(resolve, reject) {
      stopifnot(file.create(bekle))
      devam <<- resolve
    })
    oturum <- list(token = "a", userData = new.env(parent = emptyenv()))
    sonuc <- mergen_stream_write(oturum, 42L, NULL, list(type = "user", content = "İstem"), "Başlık")
    for (i in 1:500) if (file.exists(bitir)) break else Sys.sleep(0.02)
    stopifnot(file.exists(bitir))
    devam(TRUE)
    for (i in 1:20) later::run_now(0)
    # İşlem sonlandıktan sonra süreç hâlâ canlıyken de kilit alınabilmeli.
    tek <- mergen_chat_mutation_lock(42L, exclusive = TRUE)
    filelock::unlock(tek$lock)
  }, args = list(kok, dizin, bekle, bitir))
  on.exit(if (isci$is_alive()) isci$kill(), add = TRUE)
  for (i in 1:500) if (file.exists(bekle) || !isci$is_alive()) break else Sys.sleep(0.02)
  expect_true(file.exists(bekle))
  expect_error(env$clear_all_chats_from_db(42L), "Söyleşi kilidi alınamadı")
  expect_identical(sayi, 0L)
  expect_identical(env$clear_all_chats_from_db(43L), 0L)
  expect_true(file.create(bitir))
  isci$wait(10000)
  expect_true(isci$get_result())
  expect_identical(env$clear_all_chats_from_db(42L), 0L)
  expect_identical(sayi, 2L)
  env$.MB_PRESENCE_DIRECTORY$chat_path <- ""
  expect_error(env$clear_all_chats_from_db(42L), "Söyleşi kilit dizini hazır değil")
  expect_identical(sayi, 2L)
})

test_that("Durdur sonrası ilk kayıt beklerken aynı görünüm ikinci söyleşiyi açamaz", {
  env <- .soylesi_ortami()
  source(file.path(resolve_repo_root_for_tests(), "R/server_send_message.R"), local = env, encoding = "UTF-8")
  env$SSO_ENABLED <- FALSE
  env$resolve_effective_user_id <- function(...) 42L
  env$log_info <- env$log_warn <- env$showToast <- function(...) NULL
  kabul <- 0L
  env$mergen_resolve_existing_prompt <- function(...) {
    kabul <<- kabul + 1L
    NULL
  }
  reddet <- NULL
  env$mergen_stream_write <- function(...) promises::promise(function(resolve, reject) reddet <<- reject)
  shiny::testServer(function(input, output, session) NULL, {
    values <- shiny::reactiveValues(is_sending = FALSE, current_chat_id = NULL)
    ctx <- list(session = session, values = values, current_user_id = 42L,
                user_prompt_msg = list(id = "i", content = "Soru", type = "user"))
    stream <- list2env(list(req_id = "ilk", user_prompt_id = "i", chat_epoch = 0L,
                            owner_guard = env$mergen_session_owner_guard(session)), parent = emptyenv())
    gonder <- env$sendMessageInit(session = session, values = values, current_user_id = 42L)$send_message
    env$mergen_stream_prompt_write(ctx, stream)
    gonder("", existing_prompt_id = "i")
    expect_identical(kabul, 0L)
    session$userData$pk_unsaved_chat_epoch <- 1L
    gonder("", existing_prompt_id = "i")
    expect_identical(kabul, 1L)
    reddet(simpleError("Kayıt başarısız"))
    for (i in 1:20) later::run_now(0)
    expect_length(session$userData$bekleyen_yanitlar, 0L)
  })
})

test_that("ilk makbuz görünür olduğunda kısmi yanıt sırası kalıcı kimlikte korunur", {
  env <- .soylesi_ortami()
  tamamla <- NULL
  env$mergen_stream_write <- function(...) promises::promise(function(resolve, reject) tamamla <<- resolve)
  env$log_warn <- env$showToast <- function(...) NULL
  shiny::testServer(function(input, output, session) NULL, {
    session$userData$llm_request_owner <- "ilk"
    istem <- list(id = "i", type = "user", content = "İstem")
    yanit <- list(id = "y", type = "ai", content = "Kısmi")
    values <- shiny::reactiveValues(messages = list(istem, yanit), saved_chats = list())
    ctx <- list(session = session, values = values, current_user_id = 42L, user_prompt_msg = istem,
                pending_chat_title = "Başlık")
    stream <- list2env(list(req_id = "ilk", user_prompt_id = "i", chat_epoch = 0L,
                            owner_guard = env$mergen_session_owner_guard(session)), parent = emptyenv())
    kaydet <- env$mergen_stream_record_write
    env$mergen_stream_record_write <- function(...) {
      kaydet(...)
      if (is.null(stream$user_prompt_db_id)) return()
      expect_identical(values$current_chat_id, 7L)
      expect_identical(session$userData$bekleyen_yanitlar[["7"]], "ilk")
    }
    env$mergen_stream_prompt_write(ctx, stream)
    env$mergen_stream_finish_write(ctx, stream, yanit, list(success = FALSE), function() NULL, function() NULL)
    expect_identical(session$userData$bekleyen_yanitlar$yeni_0, "ilk")
    tamamla(list(chat_id = 7L, db_id = 10L, message_count = 1L))
    for (i in 1:20) later::run_now(0)
    expect_identical(values$current_chat_id, 7L)
    expect_null(session$userData$bekleyen_yanitlar$yeni_0)
    expect_identical(session$userData$bekleyen_yanitlar[["7"]], "ilk")
    env$mergen_stream_record_write <- kaydet
    tamamla(list(chat_id = 7L, db_id = 11L, message_count = 2L))
    for (i in 1:20) later::run_now(0)
    expect_length(session$userData$bekleyen_yanitlar, 0L)
    expect_identical(values$messages[[2]]$db_id, 11L)
  })
})

test_that("kilitli nesil bağlamasında yeni söyleşi ilk istemin anahtarını paylaşmaz", {
  env <- .soylesi_ortami()
  for (dosya in c("helpers_pk_async_marker_store.R", "helpers_pk_async_request_markers.R", "helpers_pk_async_session_registry.R"))
    source(file.path(resolve_repo_root_for_tests(), "R", dosya), local = env, encoding = "UTF-8")
  oturum <- list(userData = new.env(), token = "oturum")
  oturum$userData$pk_unsaved_chat_epoch <- 0L
  lockBinding("pk_unsaved_chat_epoch", oturum$userData)
  ilk <- env$mergen_chat_epoch(oturum)
  env$mergen_pk_bump_chat_epoch(oturum)
  source(file.path(resolve_repo_root_for_tests(), "R/helpers_pk_async_session_registry.R"),
         local = env, encoding = "UTF-8")
  expect_identical(env$mergen_pending_chat_key(NULL, ilk), "yeni_0")
  expect_identical(env$mergen_pending_chat_key(NULL, env$mergen_chat_epoch(oturum)), "yeni_1")
  expect_identical(env$mergen_pk_chat_identity(oturum, list()), "<new-chat>:1")
})

test_that("ilk makbuz son yoklamadan önce gelirse yanıt yazılmayan bitiş de sırayı bırakır", {
  env <- .soylesi_ortami()
  env$mergen_stream_write <- function(...) promises::promise_resolve(list(chat_id = 7L, db_id = 10L))
  env$mergen_stream_record_write <- env$mergen_clear_request_state <- function(...) NULL
  ud <- new.env(parent = emptyenv())
  ctx <- list(session = list(userData = ud), user_prompt_msg = list(type = "user"))
  stream <- list2env(list(req_id = "ilk", user_prompt_id = "i", chat_epoch = 0L,
                          settled = TRUE, finalized = FALSE, owner_guard = function() TRUE,
                          stream_file = tempfile(), stop_file = tempfile()), parent = emptyenv())
  temizle <- env$mergen_stream_bind_cleanup(ctx, stream)
  env$mergen_stream_prompt_write(ctx, stream)
  for (i in 1:20) later::run_now(0)
  expect_identical(ud$bekleyen_yanitlar, list("7" = "ilk"))
  temizle()
  expect_length(ud$bekleyen_yanitlar, 0L)
  ud$bekleyen_yanitlar[["7"]] <- "sonraki"
  temizle()
  expect_identical(ud$bekleyen_yanitlar[["7"]], "sonraki")
})

test_that("istem başlığı SQL sözcükleri içerdiğinde de bağlı parametre olarak korunur", {
  env <- .soylesi_ortami()
  source(file.path(resolve_repo_root_for_tests(), "R/helpers_db_validation.R"), local = env, encoding = "UTF-8")
  source(file.path(resolve_repo_root_for_tests(), "R/helpers_db_chat_mutations.R"), local = env, encoding = "UTF-8")
  env$normalize_db_visible_value <- env$normalize_db_params <- identity
  env$get_connection <- function() list(conn = "bağlantı")
  env$release_connection <- function(...) NULL
  env$dbGetQuery <- function(conn, query, params) {
    expect_identical(query, "INSERT INTO MB_Chats (UserID, ChatTitle) OUTPUT INSERTED.ChatID AS ChatID VALUES (?, ?)")
    expect_identical(params, list(7L, beklenen))
    data.frame(ChatID = 9L)
  }
  for (metin in c("SELECT * FROM tablo", "Delete this message from my history", "Select cheap items from the menu",
                  "Döngü örneği", "a'; DROP TABLE x", "!!!")) {
    beklenen <- if (metin == "!!!") "Yeni Söyleşi" else metin
    for (ertele in c(TRUE, FALSE)) {
      durum <- new.env()
      sonuc <- env$mergen_prepare_send_message_chat(NULL, durum, metin, "coding", 7L, Sys.time(),
                                                    ertele, env$chat_generate_title_from_prompt)
      expect_true(sonuc$ok)
      expect_identical(if (ertele) sonuc$pending_chat_title else durum$saved_chats[["9"]]$title, beklenen)
    }
  }
  for (gecersiz in list("", NA_character_, c("a", "b"), strrep("a", 201)))
    expect_error(env$create_new_chat_in_db(7L, gecersiz), "Chat title")
  bildirim <- NULL
  env$create_new_chat_in_db <- function(...) stop("Sürücü bilgisi PWD=deney")
  env$showToast <- function(session, message, type) bildirim <<- message
  env$log_warn <- function(...) NULL
  sonuc <- env$mergen_prepare_send_message_chat(NULL, list(), "Soru", "coding", 7L, Sys.time(),
                                                FALSE, function(x, max_len) x)
  expect_false(sonuc$ok)
  expect_identical(bildirim, "Yeni söyleşi oluşturulamadı. Lütfen yeniden deneyin.")
})

test_that("kayıtlı söyleşide yanıtsız durdurma istem makbuzunu bekler", {
  env <- .soylesi_ortami()
  tamamla <- NULL
  env$mergen_stream_write <- function(...) promises::promise(function(resolve, reject) tamamla <<- resolve)
  env$mergen_stream_record_write <- env$mergen_clear_request_state <- function(...) NULL
  ud <- new.env(parent = emptyenv())
  ctx <- list(session = list(userData = ud), user_prompt_msg = list(type = "user"))
  stream <- list2env(list(req_id = "ilk", user_prompt_id = "i", chat_id = 7L,
                          settled = TRUE, owner_guard = function() TRUE,
                          stream_file = tempfile(), stop_file = tempfile()), parent = emptyenv())
  expect_true(env$mergen_stream_reserve_response(ctx, stream, 7L))
  env$mergen_stream_prompt_write(ctx, stream)
  env$mergen_stream_bind_cleanup(ctx, stream)()
  expect_identical(ud$bekleyen_yanitlar[["7"]], "ilk")
  tamamla(list(chat_id = 7L, db_id = 10L))
  for (i in 1:20) later::run_now(0)
  expect_length(ud$bekleyen_yanitlar, 0L)
})

test_that("geç makbuzda önizleme hatası kilit bırakmaz ve başka isteğin yanıt sırası korunur", {
  for (baska in c(FALSE, TRUE)) {
    env <- .soylesi_ortami()
    env$log_warn <- env$showToast <- function(...) NULL
    tamamla <- NULL
    yazilar <- list()
    env$mergen_stream_write <- function(session, user_id, chat_id, message, ..., prompt_id = NULL, usage = NULL) {
      yazilar[[length(yazilar) + 1L]] <<- list(message = message, prompt = prompt_id, usage = usage)
      if (!is.null(usage)) return(promises::promise_resolve(list(chat_id = 7L, db_id = 12L, message_count = 2L)))
      promises::promise(function(resolve, reject) tamamla <<- resolve)
    }
    shiny::testServer(function(input, output, session) NULL, {
      ud <- session$userData
      ud$llm_request_owner <- "yeni"
      values <- shiny::reactiveValues(saved_chats = list(), show_welcome = TRUE)
      ctx <- list(session = session, values = values, current_user_id = 42L,
                  user_prompt_msg = list(id = "i", type = "user", content = "Soru"))
      stream <- list2env(list(req_id = "ilk", user_prompt_id = "i", chat_epoch = 0L,
                              owner_guard = env$mergen_session_owner_guard(session)), parent = emptyenv())
      temizlik <- 0L
      env$mergen_stream_finish_write(ctx, stream, list(id = "y", type = "ai"), list(success = TRUE),
        function() temizlik <<- temizlik + 1L, function() fail("Eski öneri üretildi"))
      if (baska) expect_true(env$mergen_stream_reserve_response(ctx, list2env(list(req_id = "yeni")), 7L))
      else ud$refresh_recent_chats <- function(...) stop("Önizleme hatası")
      tamamla(list(chat_id = 7L, db_id = 11L, message_count = 1L))
      for (i in 1:25) later::run_now(0)
      expect_identical(temizlik, 1L)
      expect_length(yazilar, 2L)
      expect_identical(yazilar[[2]]$prompt, 11L)
      expect_true(yazilar[[2]]$usage$success)
      expect_true(yazilar[[2]]$message$prompt_guard$first_response)
      expect_null(ud$bekleyen_yanitlar$yeni_0)
      expect_identical(ud$bekleyen_yanitlar[["7"]], if (baska) "yeni" else NULL)
      expect_identical(isTRUE(stream$bayat_istem), baska)
    })
  }
})

test_that("bitmiş modelin kotası ilk makbuz beklenirken diğer oturuma açılır", {
  withr::local_envvar(c(MERGEN_MAX_CONCURRENT_LLM = "1"))
  env <- .soylesi_ortami()
  for (dosya in c("helpers_request_backpressure.R", "helpers_send_message_core.R"))
    source(file.path(resolve_repo_root_for_tests(), "R", dosya), local = env, encoding = "UTF-8")
  env$mergen_stream_write <- function(...) promises::promise(function(resolve, reject) NULL)
  ilk <- env$mergen_backpressure_try_acquire()
  expect_false(env$mergen_backpressure_try_acquire()$acquired)
  ud <- new.env(parent = emptyenv())
  values <- shiny::reactiveValues(backpressure_token = ilk$token, backpressure_request_id = "ilk")
  ctx <- list(session = list(userData = ud), values = values, user_prompt_msg = list(type = "user"))
  stream <- list2env(list(req_id = "ilk", user_prompt_id = "i", chat_epoch = 0L,
                          settled = TRUE, owner_guard = function() TRUE), parent = emptyenv())
  env$mergen_stream_finish_write(ctx, stream, list(type = "ai"), list(success = TRUE),
                                function() fail("Erken temizlik"), function() NULL)
  expect_identical(ud$bekleyen_yanitlar$yeni_0, "ilk")
  expect_true(env$mergen_backpressure_try_acquire()$acquired)
})
