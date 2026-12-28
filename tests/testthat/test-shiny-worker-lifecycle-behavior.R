suppressMessages(library(promises))

.lifecycle_env <- function(files) {
  env <- new.env(parent = globalenv())
  for (file in files) source(file.path(resolve_repo_root_for_tests(), "R", file),
                            encoding = "UTF-8", local = env)
  env
}

.lifecycle_drain <- function() {
  for (i in 1:50) later::run_now(0)
}

test_that("geç SSE sonucu yeni isteği, sohbeti veya sahibi değiştirmez", {
  for (change in c("request", "chat", "owner")) {
    env <- .lifecycle_env(c("helpers_async_result_guard.R", "helpers_streaming_io.R",
                            "helpers_streaming_poll_lifecycle.R", "helpers_llm_true_streaming_task.R",
                            "helpers_pk_stream_slot_guard.R", "server_handler_true_streaming.R"))
    env$normalize_character_id <- identity
    env$get_characters_data <- function() NULL
    env$format_timestamp <- function() "zaman"
    env$mergen_true_streaming_worker_globals <- function(...) list()
    # Görev kapanışı fabrikası: test, işleyici çerçevesindeki stream_env'e erişir.
    env$mergen_true_streaming_task_fn <- function(...) { stream_env <- get("stream_env", envir = parent.frame()); function() NULL }
    env$log_info <- env$log_warn <- function(...) NULL
    rec <- new.env()
    rec$resets <- 0L
    rec$writes <- 0L
    env$save_message_safely <- function(...) { rec$writes <- rec$writes + 1L; 1L }
    env$tracked_future_promise <- function(task_fn, ...) {
      rec$stream <- environment(task_fn)$stream_env
      promises::promise(function(resolve, reject) { rec$resolve <- resolve })
    }
    shiny::testServer(function(input, output, session) {
      session$userData$user_id <- 7L
      session$userData$kimlik_sahibi <- 7L
      values <- shiny::reactiveValues(current_chat_id = "chat_A", messages = list(),
                                     typing = TRUE, is_sending = TRUE)
      active <- shiny::reactiveVal("A")
      stopped <- shiny::reactiveVal(FALSE)
      ctx <- list(session = session, output = output, values = values,
                  settings_data = list(), current_settings = list(), active_request_id = active,
                  stop_generation = stopped, request_id = "A", model_selected = "m",
                  stream_profile = list(), chat_history = list(),
                  reset_chat_state_fn = function() { rec$resets <- rec$resets + 1L })
      shiny::isolate(env$handle_true_streaming_mode(ctx))
      if (change == "request") { active("B"); session$userData$llm_request_owner <- "B" }
      if (change == "chat") values$current_chat_id <- "chat_B"
      if (change == "owner") { session$userData$user_id <- 8L; session$userData$kimlik_nesli <- 1L }
      values$messages <- list(
        list(id = rec$stream$msg_id, content = "Yarım eski yanıt", is_streaming = TRUE),
        list(id = "B", content = "Yeni sohbet", is_streaming = TRUE))
      rec$resolve(list(success = TRUE, content = "A kullanıcısının özel yanıtı"))
      .lifecycle_drain()
      session$flushReact()
      expect_length(shiny::isolate(values$messages), 1L)
      expect_identical(shiny::isolate(values$messages[[1]]$content), "Yeni sohbet")
      expect_true(shiny::isolate(values$is_sending))
      expect_true(shiny::isolate(values$typing))
      expect_identical(rec$resets, if (change == "chat") 1L else 0L)
      expect_identical(rec$writes, 0L)
      expect_false(file.exists(rec$stream$stream_file))
      expect_false(file.exists(rec$stream$stop_file))
    }, {})
  }
})

test_that("Yolaç sahip geçişi süreci durdurur ve eski devam bağlarını siler", {
  env <- .lifecycle_env(c("helpers_user_session_identity.R", "helpers_async_result_guard.R",
                          "helpers_claude_code_run_lifecycle.R", "helpers_claude_code_session_persistence.R",
                          "helpers_claude_code_workbench_session_api.R"))
  env$cc_release_runtime_lease <- function(...) NULL
  rv <- new.env()
  killed <- FALSE
  rv$active_process <- list(kill = function(...) killed <<- TRUE, is_alive = function() !killed)
  rv$is_running <- TRUE
  rv$cli_session_id <- "A-cli"
  rv$conversation_context <- list("A-gizli")
  rv$output_history <- list("A-gecmis")
  rv$active_runtime_workdir <- "A-runtime"
  rv$active_runtime_source <- "A-source"
  rv$claude_session_record_id <- 42L
  rv$stream_env <- new.env()
  rv$stream_env$output_sync_guard <- tempfile()
  file.create(rv$stream_env$output_sync_guard)
  old_stream <- rv$stream_env
  refresh <- 0L
  shiny::testServer(function(input, output, session) {
    session$userData$user_id <- 7L
    session$userData$kimlik_sahibi <- 7L
    env$cc_mark_active_run(rv, "A", session)
    env$cc_bind_workbench_owner_lifecycle(session, identity, rv,
                                        list(next_id = function() refresh <<- refresh + 1L))
    session$userData$user_id <- 8L
    env$mergen_session_owner_transition(session$userData, 7L, 8L)
    expect_true(killed)
    expect_false(env$cc_is_active_run(rv, "A"))
    expect_false(rv$is_running)
    expect_null(rv$active_runtime_workdir)
    expect_null(rv$active_runtime_source)
    expect_null(rv$cli_session_id)
    expect_null(rv$claude_session_record_id)
    expect_length(rv$output_history, 0L)
    expect_length(rv$conversation_context, 0L)
    expect_false(file.exists(old_stream$output_sync_guard))
    expect_gt(refresh, 0L)
  }, {})
})

test_that("çalışan Yolaç kaydı görünüm detach edilse de aynı kayda yazılır", {
  env <- .lifecycle_env("helpers_claude_code_session_persistence.R")
  saved <- list()
  env$cc_db_claude_tables_available <- function(...) TRUE
  env$cc_db_save_run <- function(...) { saved[[length(saved) + 1L]] <<- list(...); 1L }
  env$cc_db_update_session_resume_state <- function(...) TRUE
  for (status in c("success", "failed", "stopped")) {
    rv <- new.env()
    rv$claude_session_record_id <- 42L
    rv$active_persist_record_id <- 42L
    run <- list(persist_record_id = 42L, user_id = 7L, prompt = "soru")
    env$cc_persist_detach_session(rv)
    rv$claude_session_record_id <- 99L
    expect_true(env$cc_persist_run_result(rv, run, status, "yanıt"))
    expect_identical(tail(saved, 1)[[1]]$session_record_id, 42L)
  }
})

test_that("non-streaming işçi canlı oturum taşımaz ve grafikleri erken uygulamaz", {
  env <- .lifecycle_env("module_ai_processing.R")
  env$resolve_local_llm_credentials <- function(...) list(endpoint = "http://localhost", allow_user_key = FALSE)
  env$api_config <- list(local_models = "m")
  globals_names <- c("call_llm_worker", "call_local_llm_sse_worker", "llm_worker_run_mcp_second_pass",
    "llm_worker_second_pass_messages", "llm_worker_second_pass_body", "llm_worker_second_pass_headers",
    "llm_worker_second_pass_fallback_response", "llm_worker_call_second_pass_non_streaming",
    "llm_worker_stream_content_looks_like_reasoning", "format_answer_from_tool_results",
    "get_local_model_capabilities", "should_omit_temperature", "should_allow_reasoning_fallback",
    "apply_model_request_overrides", "normalize_llm_text_node", "extract_first_nonempty_llm_text",
    "extract_llm_text_bundle", "extract_llm_delta_bundle", "resolve_local_llm_endpoint",
    "extract_llm_content_and_sources", "normalize_llm_scalar_content", "strip_planner_text",
    "decode_utf8_raw_chunk", "create_utf8_stream_decoder", "find_last_utf8_boundary", "parse_llm_sse_event",
    "extract_llm_delta_text", "extract_llm_event_sources", "append_stream_delta_line",
    "append_stream_reasoning_line", "streaming_should_stop")
  for (name in globals_names) env[[name]] <- function(...) NULL
  rec <- new.env()
  env$tracked_future_promise <- function(task_fn, globals = NULL, ...) {
    rec$globals <- globals
    rec$task_env <- environment(task_fn)
    promises::promise(function(resolve, reject) rec$resolve <- resolve)
  }
  shiny::testServer(env$aiProcessingServer, {
    session$userData$chart_store <- list(existing = "B-chart")
    p <- session$returned$call_llm_non_streaming(list(), list(model_selection = "m", shiny_session = session))
    expect_null(rec$globals$settings_copy$shiny_session)
    expect_false("session" %in% ls(rec$task_env, all.names = TRUE))
    rec$resolve(list(ai_text = list(content = "A", chart_store = list(private = "A-chart")), duration = 1))
    .lifecycle_drain()
    expect_identical(session$userData$chart_store, list(existing = "B-chart"))
    session$returned$call_llm_streaming(list(), list(model_selection = "m", shiny_session = session))
    expect_null(rec$task_env$settings_for_llm$shiny_session)
    rec$resolve(list(ai_text = "TTS yanıtı", duration = 1, error = FALSE))
    .lifecycle_drain()
  })
})

test_that("tek işçi meşgulken büyük DOCX gönderimi olay döngüsünü açık tutar", {
  env <- .lifecycle_env(c("helpers_worker_monitor.R", "helpers_async_result_guard.R"))
  cl <- parallel::makePSOCKcluster(1L)
  withr::defer(parallel::stopCluster(cl))
  old_plan <- future::plan(future::cluster, workers = cl)
  withr::defer(future::plan(old_plan))
  future::value(future::future(Sys.getpid()))
  path <- tempfile(fileext = ".docx")
  withr::defer(unlink(path))
  writeBin(as.raw(rep(65L, 11L * 1024L * 1024L)), path)
  busy <- future::future(Sys.sleep(2))
  started <- Sys.time()
  done <- NULL
  failure <- NULL
  p <- env$mergen_dispatch_docx_preview(path, "docx-test")
  promises::then(p, function(value) done <<- value, function(error) failure <<- error)
  expect_lt(as.numeric(difftime(Sys.time(), started, units = "secs")), 1.3)
  heartbeat <- FALSE
  later::later(function() heartbeat <<- TRUE, 0)
  later::run_now(0)
  expect_true(heartbeat)
  expect_false(future::resolved(busy))
  future::value(busy)
  deadline <- Sys.time() + 15
  while (is.null(done) && is.null(failure) && Sys.time() < deadline) later::run_now(0.05)
  expect_null(failure)
  expect_gt(nchar(done %||% ""), 10L * 1024L * 1024L)
})

test_that("indeks kilidini bekleyen işçi UI ve alım yuvasını erken bırakmaz", {
  env <- .lifecycle_env(c("helpers_worker_monitor.R", "helpers_file_ingestion_index_worker.R"))
  cl <- parallel::makePSOCKcluster(1L)
  withr::defer(parallel::stopCluster(cl))
  old_plan <- future::plan(future::cluster, workers = cl)
  withr::defer(future::plan(old_plan))
  future::value(future::future(Sys.getpid()))
  marker <- tempfile()
  withr::defer(unlink(marker))
  env$file_ingestion_worker_globals <- function() list(
    file_ingestion_commit_index = function(results, user_id) {
      writeLines(as.character(Sys.getpid()), results[[1]]$marker)
      Sys.sleep(0.8)
      list(indexed = "rapor.txt", ms = 800)
    }
  )
  bundle <- env$file_ingestion_worker_globals()
  environment(bundle$file_ingestion_commit_index) <- baseenv()
  env$file_ingestion_worker_globals <- function() bundle
  released <- FALSE
  applied <- FALSE
  env$file_ingestion_release_slot <- function() released <<- TRUE
  env$file_ingestion_pump <- function() NULL
  env$file_ingestion_fail_job <- function(job, error) stop(error)
  env$file_ingestion_apply_commit <- function(...) { applied <<- TRUE; released <<- TRUE }
  controller <- new.env()
  controller$epoch <- 1L
  controller$active <- TRUE
  job <- list(controller = controller, epoch = 1L, user_id = "7", session_token = "index-test")
  env$file_ingestion_finish_job(job, list(list(ok = TRUE, marker = marker)))
  heartbeat <- FALSE
  later::later(function() heartbeat <<- TRUE, 0)
  later::run_now(0)
  expect_true(heartbeat)
  expect_false(released)
  expect_false(applied)
  deadline <- Sys.time() + 15
  while (!applied && Sys.time() < deadline) later::run_now(0.05)
  expect_true(applied)
  expect_false(identical(readLines(marker), as.character(Sys.getpid())))
})

test_that("takip üretimi ayrı süreçte çalışır ve bayat öneriler uygulanmaz", {
  env <- .lifecycle_env(c("helpers_worker_monitor.R", "helpers_streaming_io.R",
                          "helpers_runtime_metrics.R", "helpers_request_backpressure.R",
                          "helpers_stream_load_control.R", "helpers_followup_questions.R"))
  env$mb_api_key_get_effective_key_value <- function(...) "kişisel-anahtar"
  env$mergen_perf_now <- function() 0
  env$mergen_perf_log <- function(...) NULL
  env$mergen_send_message_release_slot <- function(...) NULL
  updates <- list()
  env$push_followup_update <- function(session, msg_id, suggestions, ...) updates[[length(updates) + 1L]] <<- suggestions
  builder <- function(...) { Sys.sleep(3); c(as.character(Sys.getpid()), "öneri") }
  environment(builder) <- baseenv()
  cl <- parallel::makePSOCKcluster(1L)
  withr::defer(parallel::stopCluster(cl))
  old_plan <- future::plan(future::cluster, workers = cl)
  withr::defer(future::plan(old_plan))
  future::value(future::future(Sys.getpid()))
  ud <- new.env()
  ud$user_id <- 7L
  ud$llm_request_owner <- "A"
  session <- list(userData = ud, token = "followup-test", input = list())
  settled <- 0L
  dispatch_worker <- function(...) {
    promises::then(env$tracked_future_promise(...),
      function(value) { settled <<- settled + 1L; value },
      function(error) { settled <<- settled + 1L; stop(error) })
  }
  dispatch <- function() env$mergen_stream_dispatch_followups(
    session, "msg", "soru", "yanıt", list(enable_followups = TRUE), list(), NULL, NULL,
    plan = list(enabled = TRUE, delay_seconds = 0, disable_under_backpressure = TRUE),
    build_fn = builder, dispatch_fn = dispatch_worker
  )
  dispatch()
  started <- Sys.time()
  later::run_now(0)
  expect_lt(as.numeric(difftime(Sys.time(), started, units = "secs")), 2)
  deadline <- Sys.time() + 15
  while (!length(updates) && Sys.time() < deadline) later::run_now(0.05)
  expect_length(updates, 1L)
  expect_false(identical(updates[[1]][1], as.character(Sys.getpid())))
  dispatch()
  later::run_now(0)
  ud$llm_request_owner <- "B"
  deadline <- Sys.time() + 15
  while (settled < 2L && Sys.time() < deadline) later::run_now(0.05)
  expect_identical(settled, 2L)
  .lifecycle_drain()
  expect_length(updates, 1L)
})

test_that("dizin işçisi reddedilince ana süreç dosya sistemini yeniden taramaz", {
  env <- .lifecycle_env(c("helpers_claude_code_server_setup.R", "helpers_user_session_identity.R",
                          "helpers_claude_code_workbench_session_api.R", "helpers_claude_code_session_persistence.R"))
  env$claude_code_scenarios <- list()
  env$SSO_ENABLED <- FALSE
  env$claude_code_config <- list(cli_path = "", default_workdir = "")
  env$CLAUDE_CODE_LOG_PREFIX <- "[TEST]"
  env$resolve_claude_cli_path <- function(...) ""
  env$cc_create_active_character_reactive <- function(...) function() list(id = "emre", accent = "blue", display_name = "Emre")
  env$cc_create_user_first_name_reactive <- function(...) function() "Ali"
  env$cc_require_ready_user_id <- function(...) list(ok = TRUE, user_id = 7L)
  env$cc_resolve_effective_user_id <- function(...) 7L
  env$cc_dir_listing_async_available <- function() TRUE
  env$cc_dir_listing_worker_globals <- function() list()
  env$cc_log_warn <- function(...) NULL
  klasor <- normalizePath(withr::local_tempdir(), winslash = "/")
  env$get_user_workspace <- function(...) klasor
  env$cc_setup_yerel_yukleme_hedefi <- function(...) file.path(klasor, "not.txt")
  env$log_info <- env$log_warn <- function(...) NULL
  scanned <- 0L
  env$list_directory_contents <- function(...) { scanned <<- scanned + 1L; stop("Ana süreçte tarama") }
  for (dispatch_error in c(FALSE, TRUE)) {
    env$tracked_future_promise <- function(...) {
      if (dispatch_error) stop("Gönderim hatası")
      promises::promise_reject(simpleError("İşçi hatası"))
    }
    shiny::testServer(function(input, output, session) {
      rv <- shiny::reactiveValues(connection_ok = TRUE)
      generation <- 0L
      api <- env$cc_bind_server_setup(input, output, session, identity, rv, function() 7L,
        dir_refresh_guard = list(next_id = function() { generation <<- generation + 1L; generation },
                                 is_latest = function(id) identical(id, generation)))
      api$observe_dir_contents("//sunucu/yavaş/dizin")
      .lifecycle_drain()
      expect_identical(scanned, 0L)
    }, {
      session$flushReact()
      session$setInputs(workdir = klasor, model = "ilk")
      rv$claude_session_loaded <- TRUE
      rv$claude_session_owner_id <- 7L
      rv$cli_session_id <- "eski"
      session$setInputs(model = "ikinci")
      expect_true(rv$claude_session_loaded)
      expect_null(rv$claude_session_workdir)
      expect_null(rv$cli_session_id)
      for (kopyala in c(FALSE, TRUE)) {
        env$cc_yerel_yukleme_yaz <- function(...) kopyala
        session$setInputs(yerel_klasor = data.frame(name = "not.txt", datapath = tempfile()))
        expect_identical(rv$claude_session_loaded, !kopyala)
      }
    })
  }
})

test_that("Yolaç hazırlığı sırasında detach çalışan kayıt bağını değiştirmez", {
  env <- .lifecycle_env(c("helpers_claude_code_run_lifecycle.R", "helpers_claude_code_session_persistence.R"))
  env$cc_db_claude_tables_available <- function(...) TRUE
  env$cc_db_create_session <- function(...) 77L
  env$cc_db_generate_session_title <- function(...) "Başlık"
  rv <- new.env()
  rv$claude_session_record_id <- 42L
  env$cc_mark_active_run(rv, "A")
  env$cc_persist_detach_session(rv)
  expect_identical(env$cc_persist_session_begin(rv, 7L, "soru"), 42L)
  expect_null(rv$claude_session_record_id)
  env$cc_mark_active_run(rv, "B")
  expect_identical(env$cc_persist_session_begin(rv, 7L, "yeni"), 77L)
})

test_that("Yolaç promise koruması reaktif bağlam dışında güncel isteği okuyabilir", {
  env <- .lifecycle_env("helpers_claude_code_run_lifecycle.R")
  rv <- shiny::reactiveValues(active_request_id = "A")
  expect_true(env$cc_is_active_run(rv, "A"))
  expect_false(env$cc_is_active_run(rv, "B"))
})

test_that("hata veren sıfırlama sahipliği ve kabul jetonunu açık bırakmaz", {
  env <- .lifecycle_env("helpers_async_result_guard.R")
  for (terminal in c("owner", "finish")) shiny::testServer(function(input, output, session) {
    session$userData$user_id <- 7L
    session$userData$llm_request_owner <- "A"
    active <- shiny::reactiveVal("A")
    values <- shiny::reactiveValues(backpressure_request_id = "A", backpressure_token = "jeton",
                                   typing = TRUE, is_sending = TRUE)
    releases <- 0L
    env$mergen_send_message_release_values_token <- function(values, req_id) {
      expect_identical(req_id, "A")
      expect_null(shiny::isolate(active()))
      releases <<- releases + 1L
    }
    reset <- function() stop("UI alanı kapalı")
    guard <- env$mergen_session_owner_guard(session)
    remove <- env$mergen_bind_request_owner_cleanup(session, active, "A", reset, values)
    if (terminal == "owner") {
      callbacks <- as.list(session$userData$kimlik_kancalari)
      for (callback in callbacks) callback()
      for (callback in callbacks) callback()
    } else {
      for (i in 1:2) env$mergen_finish_request_owner_cleanup(session, active, "A", remove, reset, guard, values)
    }
    expect_null(shiny::isolate(active()))
    expect_identical(releases, 1L)
    expect_false(shiny::isolate(values$is_sending))
    expect_false(shiny::isolate(values$typing))
  }, {})
})

test_that("durdurulan SSE kısmi yanıtı geçerlidir fakat yeni istek bayat sonucu reddeder", {
  env <- .lifecycle_env("helpers_async_result_guard.R")
  shiny::testServer(function(input, output, session) {
    session$userData$user_id <- 7L
    session$userData$llm_request_owner <- "A"
    values <- shiny::reactiveValues(current_chat_id = "chat_A")
    active <- shiny::reactiveVal("A")
    stopped <- shiny::reactiveVal(FALSE)
    stream <- list(req_id = "A", chat_id = "chat_A", chat_epoch = 0L,
                   owner_guard = env$mergen_session_owner_guard(session))
    ctx <- list(session = session, values = values, active_request_id = active, stop_generation = stopped)
    stopped(TRUE)
    active("cancelled_1")
    expect_true(env$mergen_stream_request_current(ctx, stream))
    active("B")
    expect_false(env$mergen_stream_request_current(ctx, stream))
    active("cancelled_1")
    session$userData$kimlik_nesli <- 1L
    expect_false(env$mergen_stream_request_current(ctx, stream))
  }, {})
})

# Gerçek yazı sıralamasını çalıştır, yalnız işçi sınırındaki DB çağrısını taklit et.
.akis_kayit_iscisi <- function(env) {
  env$.MB_PRESENCE_DIRECTORY <- list(chat_path = tempdir())
  for (file in c("config_source_manifest.R", "helpers_process_ownership.R", "helpers_chat_message_formatting.R",
                 "helpers_llm_true_streaming_task.R")) {
    source(file.path(resolve_repo_root_for_tests(), "R", file), encoding = "UTF-8", local = env)
  }
  env$.DEFAULT_DB_CLIENT_ENCODING <- env$.DEFAULT_DB_NAME_ENCODING <- "UTF-8"
  env$safe_source <- function(path, envir) {
    if (basename(path) == "helpers_db_chat_mutations.R") {
      envir$mergen_canonical_user_id <- mergen_canonical_user_id
      envir$log_ai_usage <- function(...) 1L
      envir$save_message_to_db <- function(chat, message, new_chat, receipt) {
        expect_true(receipt)
        expect_identical(chat, 7L)
        expect_identical(message$prompt_guard, list(first_response = TRUE, user_id = 7L, message_id = 23L))
        list(chat_id = chat, db_id = env$save_message_to_db(chat, message), message_count = 2L)
      }
    }
  }
  env$kaydi_calistir <- function(task_fn, globals) {
    environment(task_fn) <- list2env(globals, parent = baseenv())
    eski <- options(mergen.db.client_encoding = "UTF-8", mergen.db.name_encoding = "UTF-8")
    on.exit(options(eski))
    promises::promise_resolve(task_fn())
  }
}

test_that("SSE açık Stop kısmi yanıtı saklar ve gönderim kaynaklarını bırakır", {
  env <- .lifecycle_env(c("helpers_async_result_guard.R", "helpers_streaming_io.R",
    "helpers_streaming_poll_lifecycle.R", "helpers_streaming_abort_lifecycle.R",
    "helpers_pk_stream_slot_guard.R", "server_handler_true_streaming.R"))
  .akis_kayit_iscisi(env)
  env$normalize_character_id <- env$normalize_llm_scalar_content <- identity
  env$get_characters_data <- function() NULL
  env$format_timestamp <- function() "zaman"
  env$mergen_true_streaming_worker_globals <- function(...) list()
  # Görev kapanışı fabrikası: test, işleyici çerçevesindeki stream_env'e erişir.
  env$mergen_true_streaming_task_fn <- function(...) { stream_env <- get("stream_env", envir = parent.frame()); function() NULL }
  env$log_info <- env$log_warn <- env$log_ai_usage <- env$mergen_log_chat_perf_summary <- function(...) NULL
  env$mb_api_key_invalidate_send_cache_on_auth_error <- function(...) NULL
  env$build_chartlab_message <- function(...) list(found = FALSE)
  env$process_message_content <- function(text, ...) list(html = text, has_code = FALSE)
  env$mergen_pk_stream_validated_text <- function(text, ...) list(display = text, tts = text, validated = TRUE)
  env$mergen_pk_neutral_text <- identity
  env$chat_store_message_in_saved_chats <- env$mergen_schedule_saved_chats_refresh <- function(...) NULL
  rec <- new.env()
  rec$saved <- list()
  env$save_message_to_db <- function(chat, message) {rec$saved <- c(rec$saved, list(message)); 1L}
  env$tracked_future_promise <- function(task_fn, cancel_check, task_type, globals, ...) {
    if (identical(task_type, "chat_persistence")) return(env$kaydi_calistir(task_fn, globals))
    rec$stream <- environment(task_fn)$stream_env
    rec$current <- cancel_check
    promises::promise(function(resolve, reject) rec$reject <- reject)
  }
  shiny::testServer(function(input, output, session) NULL, {
    session$userData$user_id <- 7L
    active <- shiny::reactiveVal("A")
    stopped <- shiny::reactiveVal(FALSE)
    values <- shiny::reactiveValues(current_chat_id = 7L, messages = list(), is_sending = TRUE, typing = TRUE)
    resets <- 0L
    ctx <- list(session = session, output = output, values = values,
      settings_data = list(), current_settings = list(), active_request_id = active,
      stop_generation = stopped, request_id = "A", model_selected = "m",
      user_prompt_msg = list(id = "istem", db_id = 23L), chat_id_val = 7L, current_user_id = 7L,
      reset_chat_state_fn = function() {resets <<- resets + 1L; values$is_sending <- FALSE; values$typing <- FALSE})
    env$handle_true_streaming_mode(ctx)
    rec$stream$ui_started <- TRUE
    rec$stream$accumulated_text <- "kısmi yanıt"
    values$messages <- list(list(id = rec$stream$msg_id, content = "kısmi yanıt", is_streaming = TRUE))
    stopped(TRUE)
    active("cancelled_A")
    expect_false(rec$current())
    rec$reject(simpleError("iptal"))
    .lifecycle_drain()
    session$flushReact()
    .lifecycle_drain()
    expect_length(rec$saved, 1L)
    expect_identical(rec$saved[[1]]$content, "*Yanıt tamamlanmadı.*\n\nkısmi yanıt")
    expect_identical(rec$saved[[1]]$type, "ai_diagnostic")
    expect_null(rec$saved[[1]]$include_in_context)
    expect_false(values$messages[[1]]$include_in_context)
    expect_false(values$messages[[1]]$is_streaming)
    expect_null(shiny::isolate(active()))
    expect_false(shiny::isolate(values$is_sending))
    expect_identical(resets, 1L)
    expect_length(ls(session$userData$kimlik_kancalari), 0L)
    expect_null(rec$stream$poll_observer)
    expect_false(file.exists(rec$stream$stream_file))
    expect_false(file.exists(rec$stream$stop_file))
  })
})

test_that("Stop'tan önce biten SSE işçisi sonradan yoklansa da tam yanıtı yayımlamaz", {
  for (change in c("stop", "none")) {
    env <- .lifecycle_env(c("helpers_async_result_guard.R", "helpers_streaming_io.R",
      "helpers_streaming_poll_lifecycle.R", "helpers_streaming_abort_lifecycle.R",
      "helpers_pk_stream_slot_guard.R", "server_handler_true_streaming.R"))
    .akis_kayit_iscisi(env)
    env$normalize_character_id <- env$normalize_llm_scalar_content <- env$strip_planner_text <- identity
    env$append_clickable_sources <- function(text, ...) text
    env$get_characters_data <- function() NULL
    env$format_timestamp <- function() "zaman"
    env$mergen_true_streaming_worker_globals <- function(...) list()
    # Görev kapanışı fabrikası: test, işleyici çerçevesindeki stream_env'e erişir.
    env$mergen_true_streaming_task_fn <- function(...) { stream_env <- get("stream_env", envir = parent.frame()); function() NULL }
    env$log_info <- env$log_warn <- env$log_ai_usage <- env$mergen_log_chat_perf_summary <- function(...) NULL
    env$mb_api_key_invalidate_send_cache_on_auth_error <- function(...) NULL
    env$build_chartlab_message <- function(...) list(found = FALSE)
    env$process_message_content <- function(text, ...) list(html = text, has_code = FALSE)
    env$mergen_pk_stream_validated_text <- function(text, ...) list(display = text, tts = text, validated = TRUE)
    env$mergen_pk_neutral_text <- identity
    env$mergen_pk_stream_reasoning_step <- function(...) ""
    env$chat_store_message_in_saved_chats <- env$mergen_schedule_saved_chats_refresh <- function(...) NULL
    rec <- new.env()
    rec$saved <- list()
    rec$followups <- 0L
    env$mergen_stream_dispatch_followups <- function(...) rec$followups <- rec$followups + 1L
    env$save_message_to_db <- function(chat, message) {rec$saved <- c(rec$saved, list(message)); 1L}
    env$tracked_future_promise <- function(task_fn, cancel_check, task_type, globals, ...) {
      if (identical(task_type, "chat_persistence")) return(env$kaydi_calistir(task_fn, globals))
      rec$stream <- environment(task_fn)$stream_env
      promises::promise(function(resolve, reject) rec$resolve <- resolve)
    }
    shiny::testServer(function(input, output, session) NULL, {
      session$userData$user_id <- 7L
      active <- shiny::reactiveVal("A")
      stopped <- shiny::reactiveVal(FALSE)
      values <- shiny::reactiveValues(current_chat_id = 7L, messages = list(), is_sending = TRUE, typing = TRUE)
      ctx <- list(session = session, output = output, values = values,
        settings_data = list(), current_settings = list(), active_request_id = active,
        stop_generation = stopped, request_id = "A", model_selected = "m",
        perf_tracker = list(track_request = function(...) NULL, track_error = function(...) NULL),
        user_prompt_msg = list(id = "istem", db_id = 23L), chat_id_val = 7L, current_user_id = 7L,
        reset_chat_state_fn = function() {values$is_sending <- FALSE; values$typing <- FALSE})
      env$handle_true_streaming_mode(ctx)
      rec$stream$ui_started <- TRUE
      rec$stream$accumulated_text <- "kısmi yanıt"
      values$messages <- list(list(id = rec$stream$msg_id, type = "ai", content = "kısmi yanıt",
                                   is_streaming = TRUE, include_in_context = TRUE))
      # İşçi başarıyla biter; yoklayıcı sonucu henüz tüketmemiştir.
      rec$resolve(list(success = TRUE, content = "tam yanıt", reasoning = "Türkçe ölçüm"))
      .lifecycle_drain()
      if (change == "stop") { stopped(TRUE); active("cancelled_A") }
      session$flushReact()
      .lifecycle_drain()
      expect_length(rec$saved, 1L)
      if (change == "stop") {
        expect_identical(rec$saved[[1]]$content, "*Yanıt tamamlanmadı.*\n\nkısmi yanıt")
        expect_identical(rec$saved[[1]]$type, "ai_diagnostic")
        expect_false(values$messages[[1]]$include_in_context)
      } else {
        expect_identical(rec$saved[[1]]$content, "tam yanıt")
        expect_identical(rec$saved[[1]]$type, "ai")
        expect_identical(rec$saved[[1]]$reasoning_content, "Türkçe ölçüm")
        expect_true(values$messages[[1]]$include_in_context)
      }
      expect_identical(rec$followups, if (change == "stop") 0L else 1L, info = change)
      expect_null(shiny::isolate(active()))
      expect_false(shiny::isolate(values$is_sending))
    })
  }
})

test_that("özet işçisi kendi isteğine bağlıdır ve grafikleri yalnız güncel sonuca yazar", {
  for (change in c("success", "stop", "newer", "chat", "auth", "dispatch")) {
    env <- .lifecycle_env(c("helpers_async_result_guard.R", "server_handler_summarization.R"))
    env$log_debug <- env$showToast <- function(...) NULL
    env$mb_api_key_get_effective_key_value <- function(...) "test-key"
    env$prepare_summarization_request <- function(...) list(success = TRUE, messages = list(),
      current_settings = list(), selected_model = "m", metadata_block = "", file_count = 1L)
    shiny::testServer(function(input, output, session) NULL, {
      session$userData$user_id <- 7L
      session$userData$chart_store <- list(existing = "old")
      values <- shiny::reactiveValues(current_chat_id = "chat_A", is_sending = TRUE)
      active <- shiny::reactiveVal("A")
      stopped <- shiny::reactiveVal(FALSE)
      resolve_worker <- current <- NULL
      added <- 0L
      ctx <- list(session = session, values = values, active_request_id = active,
        stop_generation = stopped, uploaded_count = 1L, user_message_text = "",
        current_session_files = list(), input = list(), settings_data = list(),
        reset_chat_state_fn = function() values$is_sending <- FALSE,
        add_message_fn = function(...) added <<- added + 1L,
        ai_processor = list(call_llm_non_streaming = function(...) {
          current <<- session$userData$llm_worker_guard
          if (change == "dispatch") stop("gönderim hatası")
          promises::promise(function(resolve, reject) resolve_worker <<- resolve)
        }))
      env$handle_summarization_mode(ctx)
      expect_true(current())
      if (change == "stop") { stopped(TRUE); active("cancelled_A") }
      if (change == "newer") { active("B"); session$userData$llm_request_owner <- "B" }
      if (change == "chat") values$current_chat_id <- "chat_B"
      if (change == "auth") session$userData$kimlik_nesli <- 1L
      if (change %in% c("stop", "newer", "chat", "auth")) expect_false(current())
      if (change != "dispatch") resolve_worker(list(success = TRUE, content = "özet", chart_store = list(summary = "chart")))
      .lifecycle_drain()
      expect_identical(added, if (change == "success") 1L else 0L)
      expect_identical(session$userData$chart_store,
        if (change == "success") list(existing = "old", summary = "chart") else list(existing = "old"))
      if (change == "newer") {
        expect_identical(shiny::isolate(active()), "B")
        expect_true(shiny::isolate(values$is_sending))
      } else if (change != "auth") {
        expect_null(shiny::isolate(active()))
        expect_false(shiny::isolate(values$is_sending))
      }
      expect_length(ls(session$userData$kimlik_kancalari), 0L)
    })
  }
})

test_that("Yolaç tarayıcı kapanınca başlayan süreci ve run metadata bilgisini korur", {
  env <- .lifecycle_env(c("helpers_user_session_identity.R", "helpers_async_result_guard.R",
    "helpers_claude_code_run_lifecycle.R", "helpers_claude_code_workbench_session_api.R"))
  ended <- NULL
  ud <- new.env()
  ud$user_id <- 7L
  ud$kimlik_nesli <- 1L
  closed <- FALSE
  session <- list(userData = ud, isClosed = function() closed,
    onSessionEnded = function(fn) { ended <<- fn; function() NULL })
  rv <- new.env()
  kills <- 0L
  rv$active_process <- list(is_alive = function() TRUE, kill = function(...) kills <<- kills + 1L)
  rv$active_request_id <- "A"
  rv$is_running <- TRUE
  rv$stream_env <- new.env()
  rv$stream_env$runtime_lease <- "lease_A"
  rv$active_persist_record_id <- 42L
  rv$run_owner_guard <- env$mergen_session_owner_guard(session)
  env$cc_bind_workbench_owner_lifecycle(session, identity, rv, list(next_id = function() NULL))
  closed <- TRUE
  ended()
  expect_identical(kills, 0L)
  expect_true(rv$is_running)
  expect_identical(rv$active_persist_record_id, 42L)
  expect_identical(rv$stream_env$runtime_lease, "lease_A")
  expect_true(env$cc_is_active_run(rv, "A"))
  ud$kimlik_nesli <- 2L
  expect_false(env$cc_is_active_run(rv, "A"))
})

test_that("Yolaç hazırlık ya da özet aşamasında tarayıcı kapanışı çalıştırmayı sıfırlamaz", {
  env <- .lifecycle_env(c("helpers_user_session_identity.R", "helpers_async_result_guard.R",
    "helpers_process_ownership.R", "helpers_claude_code_run_lifecycle.R", "helpers_claude_code_workbench_session_api.R"))
  ended <- NULL
  ud <- new.env()
  ud$user_id <- 7L
  ud$kimlik_nesli <- 1L
  session <- list(userData = ud, isClosed = function() TRUE,
    onSessionEnded = function(fn) { ended <<- fn; function() NULL })
  rv <- new.env()
  rv$active_process <- NULL
  rv$active_request_id <- "A"
  rv$is_running <- TRUE
  rv$stream_env <- NULL
  rv$active_persist_record_id <- 42L
  env$cc_bind_workbench_owner_lifecycle(session, identity, rv, list(next_id = function() NULL))
  ended()
  ref <- env$cc_run_state_reference(rv)
  expect_true(ref$rv$is_running)
  expect_identical(ref$rv$active_request_id, "A")
  expect_true(env$cc_is_active_run(ref$rv, "A"))
  ud$kimlik_nesli <- 2L
  expect_false(env$cc_is_active_run(ref$rv, "A"))
})

test_that("benzetimli akışta okunamayan sohbet kimliği aynı sohbet sayılmaz", {
  env <- .lifecycle_env("helpers_chat_runtime.R")
  env$format_timestamp <- function() "zaman"
  env$normalize_character_id <- identity
  env$get_character_record <- function(...) list()
  okuma <- 0L
  env$mergen_pk_chat_identity <- function(...) {
    okuma <<- okuma + 1L
    if (okuma == 1L) "chat_A" else stop("kimlik okunamadı")
  }
  env$render_message_bubble_ui <- function(...) stop("bayat yanıt eklenmemeli")
  env$chat_reset_state <- function(...) NULL
  env$pk_provenance_blocks_streaming <- function(...) FALSE
  shiny::testServer(function(input, output, session) NULL, {
    session$userData$user_id <- 7L
    session$userData$llm_request_owner <- "A"
    values <- shiny::reactiveValues(messages = list(), current_chat_id = "chat_A")
    completed <- "bekleniyor"
    shiny::isolate(env$chat_simulate_streaming("eski yanıt", session, values,
      list(selected_character = "bilge"), output, shiny::reactiveVal(FALSE), request_id = "A",
      on_complete = function(msg) completed <<- msg))
    expect_null(completed)
    expect_length(shiny::isolate(values$messages), 0L)
  })
})

test_that("benzetimli Stop yalnızca gerçekten birikmiş parçayı kaydeder", {
  for (mode in c("empty", "partial")) {
  env <- .lifecycle_env("helpers_chat_runtime.R")
  env$format_timestamp <- function() "zaman"
  env$normalize_character_id <- identity
  env$get_character_record <- function(...) list()
  env$mergen_pk_chat_identity <- function(...) "chat_A"
  env$render_message_bubble_ui <- function(...) shiny::div()
  env$push_followup_update <- env$chat_reset_state <- function(...) NULL
  env$mergen_pk_block_mode_texts <- function(text, ...) list(display = text, tts = text, validated = TRUE)
  env$mergen_pk_stream_validated_text <- env$mergen_pk_block_mode_texts
  env$pk_provenance_blocks_streaming <- function(...) FALSE
  env$process_message_content <- function(text, ...) list(html = text, has_code = FALSE)
  env$build_chartlab_message <- function(...) list(found = FALSE)
  saved <- 0L
  env$save_message_to_db <- function(...) saved <<- saved + 1L
  env$chat_store_message_in_saved_chats <- function(...) saved <<- saved + 1L
  shiny::testServer(function(input, output, session) NULL, {
    session$userData$user_id <- 7L
    session$userData$llm_request_owner <- "A"
    values <- shiny::reactiveValues(messages = list(), current_chat_id = "chat_A",
      liked_messages = character(), disliked_messages = character())
    stopped <- shiny::reactiveVal(FALSE)
    completed <- FALSE
    shiny::isolate(env$chat_simulate_streaming("tam yanıt", session, values,
      list(selected_character = "bilge"), output, stopped, request_id = "A",
      on_complete = function(msg) {
        if (mode == "empty") expect_null(msg) else expect_identical(msg$content, "tam ")
        completed <<- TRUE }))
    if (mode == "partial") session$flushReact()
    stopped(TRUE)
    if (mode == "partial") session$elapse(26)
    session$flushReact()
    expect_true(completed)
    expect_length(shiny::isolate(values$messages), if (mode == "empty") 0L else 1L)
    # Durdurulan kısmi metin tam yanıtın doğrulamasını devralmaz.
    if (mode == "partial") expect_false(shiny::isolate(values$messages)[[1]]$followup_validated)
    expect_identical(saved, if (mode == "empty") 0L else 2L)
  })
  }
})

test_that("özet kaynağa yalnızca geçerli terfi işçisiyle yazılır", {
  for (change in c("current", "owner", "stop")) {
    env <- .lifecycle_env(c("helpers_user_session_identity.R", "helpers_async_result_guard.R",
      "helpers_claude_code_run_lifecycle.R", "helpers_document_output_publication.R"))
    work <- NULL; current <- NULL; resolve_work <- NULL; reject_work <- NULL
    budgets <- NULL
    env$cc_run_output_worker_globals <- function() list(cc_apply_output_sync_plan = function(plan, active_guard) {
      if (!file.exists(active_guard)) stop("iptal")
      item <- plan$items[[1L]]
      list(list(success = file.copy(item$source_path, item$dest_path, overwrite = TRUE)))
    })
    env$tracked_future_promise <- function(task_fn, globals, cancel_check,
                                          execution_timeout, queue_timeout, ...) {
      budgets <<- c(queue_timeout, execution_timeout)
      expect_false(any(c("session", "rv", "result") %in% names(globals)))
      environment(task_fn) <- list2env(globals, parent = baseenv())
      work <<- task_fn; current <<- cancel_check
      promises::promise(function(resolve, reject) { resolve_work <<- resolve; reject_work <<- reject })
    }
    output_dir <- withr::local_tempdir()
    target_dir <- withr::local_tempdir()
    src <- file.path(output_dir, "dosya_aciklamalari.txt")
    dest <- file.path(target_dir, "dosya_aciklamalari.txt")
    writeLines("yeni özet", src); writeLines("önceki özet", dest)
    shiny::testServer(function(input, output, session) NULL, {
      session$userData$user_id <- 7L
      rv <- shiny::reactiveValues(is_running = TRUE, active_request_id = "A",
        run_owner_guard = env$mergen_session_owner_guard(session))
      resolved <- NULL; failure <- NULL
      promise <- env$cc_publish_document_summary_async(list(success = TRUE,
        generated_summary_path = src), target_dir, output_dir, session, rv, "A")
      expect_gte(budgets[[1]], budgets[[2]])
      promises::then(promise, function(value) resolved <<- value, function(e) failure <<- e)
      expect_identical(readLines(dest), "önceki özet")
      if (change == "owner") session$userData$kimlik_nesli <- 1L
      if (change == "stop") rv$is_running <- FALSE
      if (change == "current") resolve_work(work()) else {
        expect_false(current())
        expect_error(work(), "iptal")
        reject_work(simpleError("iptal"))
      }
      .lifecycle_drain()
      expect_null(shiny::isolate(rv$summary_sync_guard))
      expect_length(ls(session$userData$kimlik_kancalari), 0L)
      if (change == "current") {
        expect_identical(readLines(dest), "yeni özet")
        expect_identical(resolved$generated_summary_path, normalizePath(dest, winslash = "/"))
      } else {
        expect_identical(readLines(dest), "önceki özet")
        expect_s3_class(failure, "error")
      }
    })
  }
})

test_that("ayrılmış doküman özeti tarayıcı kapanışında kalıcılaşır ve sonlanır", {
  timeouts <- list(60, 14400, "120", c(45, 90), NULL, numeric(), NA_real_,
                   NaN, Inf, -Inf, 0, -1, "invalid", list(list()))
  expected <- c(60, 14400, 120, 45, rep(600, 10))
  for (i in seq_along(timeouts)) for (outcome in c("success", "failed", "rejected")) for (race in c(FALSE, TRUE)) {
    requested <- timeouts[[i]]
    env <- .lifecycle_env(c("helpers_user_session_identity.R", "helpers_async_result_guard.R",
      "helpers_process_ownership.R", "helpers_claude_code_runtime_lease.R",
      "helpers_claude_code_run_lifecycle.R"))
    rec <- new.env()
    rec$published <- 0L
    rec$persisted <- character()
    rec$finalized <- character()
    rec$observed <- 0L
    observe_if_active <- env$cc_observe_dir_if_active
    env$cc_observe_dir_if_active <- function(...) {
      rec$observed <- rec$observed + 1L
      observe_if_active(...)
    }
    env$log_info <- env$log_error <- env$log_warn <- function(...) NULL
    env$mb_api_key_get_effective_key_value <- function(...) ""
    env$format_claude_code_output <- identity
    env$tracked_future_promise <- function(task_fn, cancel_check, execution_timeout, ...) {
      rec$cancel_check <- cancel_check
      rec$work <- task_fn
      rec$timeout <- execution_timeout
      promises::promise(function(resolve, reject) { rec$resolve <- resolve; rec$reject <- reject })
    }
    env$summarize_claude_code_documents_with_local_llm <- function(..., request_timeout_sec) {
      rec$request_timeout <- request_timeout_sec
    }
    env$cc_publish_document_summary_async <- function(sonuc, ...) {
      rec$published <- rec$published + 1L
      sonuc
    }
    env$cc_persist_run_result <- function(rv, env, status, ...) rec$persisted <- c(rec$persisted, status)
    ud <- new.env()
    ud$user_id <- 7L
    closed <- FALSE
    session <- list(token = "tok", userData = ud, isClosed = function() closed,
      sendCustomMessage = function(...) if (closed) stop("oturum kapalı"))
    rv <- shiny::reactiveValues(active_request_id = "A", is_running = TRUE,
                                run_owner_guard = env$mergen_session_owner_guard(session))
    run_ref <- env$cc_run_state_reference(rv)
    finalize <- function(durum, ...) {
      rec$finalized <- c(rec$finalized, durum)
      run_ref$rv$is_running <- FALSE
      run_ref$rv$active_request_id <- NULL
      # Durum temizliğinden sonraki UI gönderimi oturum kapanınca hata verebilir.
      if (race) session$sendCustomMessage(type = "cc-finalize-ui", message = list())
    }
    out <- withr::local_tempdir()
    shiny::isolate(env$cc_handle_document_summary_run(session, identity, rv, "A",
      dokuman_baglami = list(text_sidecars_ready = TRUE), model = "m", zaman_asimi = requested,
      kaynak_calisma_dizini = out, calisma_dizini = out, effective_user_id = 7L,
      kullanici_prompt = "özetle", karakter = list(display_name = "K"), karakter_id = "k",
      karakter_renk = "#fff", cikti_dizini = out, finalize_streaming = finalize,
      observe_dir_contents = function(...) NULL))
    expect_identical(rec$timeout, expected[[i]])
    rec$work()
    expect_identical(rec$request_timeout, expected[[i]])
    # Tarayıcı kapanır: kabul edilmiş çalıştırma ortak duruma ayrılır.
    closed <- TRUE
    shiny::isolate(env$cc_detach_run_state(run_ref, session))
    expect_false(isTRUE(shiny::isolate(rv$run_owner_guard)()))
    expect_true(rec$cancel_check())
    if (outcome == "rejected") rec$reject(simpleError("işçi hatası")) else
      rec$resolve(list(success = outcome == "success", output = "özet", error = "özet hatası", duration = 1))
    .lifecycle_drain()
    expect_identical(rec$published, 1L - (outcome == "rejected"), info = outcome)
    expect_identical(rec$persisted, if (outcome == "success") "completed" else "failed", info = outcome)
    expect_length(rec$finalized, 1L)
    expect_identical(rec$observed, 1L)
    expect_length(run_ref$rv$output_history, if (outcome == "rejected") 0L else 1L)
    expect_false(isTRUE(run_ref$rv$is_running))
  }
})

test_that("65 saniyelik model tek veya iki yuvada kendi istemini zaman aşımına uğratmaz", {
  for (yuva in 1:2) {
    withr::local_options(list(mergen.cancellable_workers = yuva))
    env <- .lifecycle_env(c("helpers_async_result_guard.R", "helpers_streaming_io.R",
      "helpers_streaming_poll_lifecycle.R", "helpers_worker_cancellation.R", "helpers_pk_stream_slot_guard.R", "server_handler_true_streaming.R"))
    .akis_kayit_iscisi(env)
    env$normalize_character_id <- identity
    env$get_characters_data <- function() NULL
    env$format_timestamp <- function() "zaman"
    env$mergen_true_streaming_worker_globals <- function(...) list()
    env$log_info <- env$log_warn <- env$showToast <- env$chat_store_message_in_saved_chats <- function(...) NULL
    env$mergen_db_error_log_summary <- function(e) class(e)[1]
    env$mergen_cancellable_worker_schedule <- function(...) NULL
    baslayan <- character()
    env$mergen_cancellable_worker_launch <- function(payload) {
      tur <- as.character(payload)
      baslayan <<- c(baslayan, tur)
      list(is_alive = function() tur == "llm_true_streaming",
           get_result = function() list(chat_id = 7L, db_id = 23L, message_count = 1L))
    }
    env$mergen_stream_pair_ready <- function() yuva == 2L
    env$tracked_future_promise <- function(task_type, cancel_check, queue_timeout = 300, ...) {
      if (task_type == "llm_true_streaming") {
        expect_true(env$mergen_stream_creation_pending(7L))
        # Ayrı süreçte Tümünü Temizle, model teslimi sırasında özel kilidi alamaz.
        yol <- file.path(env$.MB_PRESENCE_DIRECTORY$chat_path, "soylesi-7.lock")
        expect_true(callr::r(function(yol) {
          is.null(filelock::lock(yol, exclusive = TRUE, timeout = 0))
        }, args = list(yol)))
      }
      env$mergen_cancellable_worker_promise(task_type, cancel_check, queue_timeout = queue_timeout)
    }
    shiny::testServer(function(input, output, session) NULL, {
      session$userData$user_id <- 7L
      istem <- list(id = "i", content = "Ölçüm", type = "user")
      values <- shiny::reactiveValues(messages = list(istem), saved_chats = list())
      ctx <- list(session = session, output = output, values = values, settings_data = list(),
        current_settings = list(), active_request_id = shiny::reactiveVal("A"),
        stop_generation = shiny::reactiveVal(FALSE), request_id = "A", model_selected = "m",
        user_prompt_msg = istem, current_user_id = 7L, pending_chat_title = "İlk", reset_chat_state_fn = function() NULL)
      env$handle_true_streaming_mode(ctx)
      env$mergen_cancellable_worker_tick()
      expect_length(baslayan, yuva)
      env$mergen_cancellable_worker_tick()
      .lifecycle_drain()
      for (is in env$.MERGEN_CANCELLABLE_WORKERS$jobs) is$created <- is$created - 65
      env$mergen_cancellable_worker_tick()
      .lifecycle_drain()
      expect_identical(baslayan, c("chat_persistence", "llm_true_streaming"))
      expect_identical(values$messages[[1]]$db_id, 23L)
    })
  }
})
