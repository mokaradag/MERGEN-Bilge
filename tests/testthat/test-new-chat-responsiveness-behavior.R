.soylesi_ortami <- function() {
  env <- new.env(parent = baseenv())
  env$removeUI <- shiny::removeUI
  env$mergen_db_error_log_summary <- function(e) class(e)[1]
  for (file in c("utils_common.R", "helpers_saved_chats_merge.R", "helpers_chat_runtime.R",
                 "server_welcome_handlers.R", "helpers_async_result_guard.R",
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
    promises::promise_resolve(list("7" = list(title = "Eski"), "8" = list(title = "Diğer sekme"),
                                   "9" = list(title = "Silindi")))
  }
  env$load_chats_preview_from_db <- function(...) { kaydet("sorgu"); list() }
  env$session_user_data_reset_lists <- env$showToast <- function(...) NULL
  env$createWelcomeScreen <- function(chats) {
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
      expect_identical(values$saved_chats[["7"]]$title, "Ölçüm")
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
    expect_true(values$saved_chats[["7"]]$transkript_yenile)
  })
})

test_that("ilk istem reddedilirse başlık ve mesaj aynı işlemde geri alınır", {
  env <- .soylesi_ortami()
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_db_chat_mutations.R"),
         local = env, encoding = "UTF-8")
  olaylar <- character()
  kaydet <- function(ad) olaylar <<- c(olaylar, ad)
  env$validate_message_content <- env$validate_chat_title <- identity
  env$normalize_db_visible_value <- env$normalize_db_technical_value <- env$normalize_db_params <- identity
  env$db_acquire_tx_connection <- function(...) list(conn = "işlem")
  env$db_release_tx_connection <- function(...) kaydet("iade")
  env$get_connection <- function() fail("İkinci bağlantı açıldı")
  env$dbGetQuery <- function(conn, query, params) {
    expect_identical(conn, "işlem")
    if (grepl("INSERT INTO MB_Chats", query, fixed = TRUE)) {
      kaydet("başlık")
      return(data.frame(ChatID = 9L))
    }
    if (grepl("MAX(MessageOrder)", query, fixed = TRUE)) return(data.frame(next_order = 1L, message_count = 1L))
    kaydet("istem")
    stop("İstem reddedildi")
  }
  testthat::with_mocked_bindings({
    expect_error(env$save_message_to_db(NULL, list(content = "İçerik", type = "user"),
      new_chat = list(user_id = 42L, title = "İlk sohbet"), receipt = TRUE), "İstem reddedildi")
    expect_identical(olaylar, c("başlat", "başlık", "istem", "geri al", "iade"))
  }, dbBegin = function(...) kaydet("başlat"), dbCommit = function(...) kaydet("onayla"),
     dbRollback = function(...) kaydet("geri al"), .package = "DBI")
})
