# ==============================================================================
# Dosya Yolu: tests/testthat/test-pk-durdurma-ve-teslim-davranisi.R
# Açıklama: Durdurulan, kısaltılan ve kaydedilen analiz yanıtlarında doğrulama,
#           künye ve ek dosya sahipliğinin birlikte korunduğunu sınar.
# ==============================================================================

testthat::local_edition(3)

.teslim_env <- function() {
  e <- new.env(parent = globalenv())
  for (d in c("helpers_async_result_guard", "helpers_streaming_io", "helpers_streaming_poll_lifecycle",
              "helpers_streaming_abort_lifecycle", "helpers_pk_config", "helpers_pk_packet_keys", "helpers_pk_precision", "helpers_pk_packet_stats",
              "helpers_pk_packet_context_facts", "helpers_pk_packet_highlights", "helpers_pk_analysis_packet",
              "helpers_pk_fact_reference", "helpers_pk_fact_reference_scan", "helpers_pk_numeric_provenance",
              "helpers_pk_export_serve", "helpers_pk_answer_compose", "helpers_pk_async_artifact", "helpers_pk_provenance",
              "helpers_pk_provenance_peek", "helpers_pk_stream_slot_guard", "server_handler_true_streaming")) {
    source(file.path(resolve_repo_root_for_tests(), "R", paste0(d, ".R")), encoding = "UTF-8", local = e)
  }
  e$normalize_character_id <- e$normalize_llm_scalar_content <- e$strip_planner_text <- identity
  e$append_clickable_sources <- function(text, ...) text
  e$get_characters_data <- function() NULL
  e$format_timestamp <- function() "zaman"
  e$mergen_true_streaming_worker_globals <- function(...) list()
  e$mergen_true_streaming_task_fn <- function(...) { stream_env <- get("stream_env", envir = parent.frame()); function() NULL }
  e$log_info <- e$log_warn <- e$log_ai_usage <- e$mergen_log_chat_perf_summary <- function(...) NULL
  e$mb_api_key_invalidate_send_cache_on_auth_error <- e$mergen_stream_dispatch_followups <- function(...) NULL
  e$build_chartlab_message <- function(...) list(found = FALSE)
  e$process_message_content <- function(text, ...) list(html = text, has_code = FALSE)
  e$chat_store_message_in_saved_chats <- e$mergen_schedule_saved_chats_refresh <- function(...) NULL
  e$mergen_stream_reserve_response <- e$mergen_stream_response_write <- function(...) NULL
  e
}

.teslim_akisi <- function(e, metin, kip, olgular, altbilgi = "\n\nKünye", yedek = "Yedek özet",
                          dosya = NULL, durdur = FALSE) {
  kayit <- new.env()
  e$tracked_future_promise <- function(task_fn, task_type, ...) {
    if (identical(task_type, "chat_persistence")) return(promises::promise_resolve(NULL))
    kayit$akis <- environment(task_fn)$stream_env
    promises::promise(function(resolve, reject) { kayit$coz <- resolve; kayit$reddet <- reject })
  }
  sonuc <- NULL
  shiny::testServer(function(input, output, session) NULL, {
    session$userData$user_id <- 7L
    e$pk_provenance_clear(session, "A")
    e$pk_provenance_stash(session, altbilgi, "A", facts = olgular, fallback_text = yedek, mode = kip)
    if (length(dosya)) session$userData$pk_provenance_pending$artifact <- dosya
    aktif <- shiny::reactiveVal("A")
    durdu <- shiny::reactiveVal(FALSE)
    values <- shiny::reactiveValues(current_chat_id = 7L, messages = list(), is_sending = TRUE, typing = TRUE)
    ctx <- list(session = session, output = output, values = values, settings_data = list(), current_settings = list(),
                active_request_id = aktif, stop_generation = durdu, request_id = "A", model_selected = "m",
                perf_tracker = list(track_request = function(...) NULL, track_error = function(...) NULL),
                user_prompt_msg = list(id = "istem", db_id = 23L), chat_id_val = 7L, current_user_id = 7L,
                reset_chat_state_fn = function() values$is_sending <- FALSE)
    e$handle_true_streaming_mode(ctx)
    kayit$akis$ui_started <- TRUE
    kayit$akis$accumulated_text <- metin
    values$messages <- list(list(id = kayit$akis$msg_id, type = "ai", content = "", is_streaming = TRUE))
    if (durdur) {
      e$pk_provenance_release_artifact(session, "A")
      durdu(TRUE)
      aktif("cancelled_A")
      kayit$reddet(simpleError("iptal"))
    } else kayit$coz(list(success = TRUE, content = metin))
    for (i in 1:30) later::run_now(0)
    session$flushReact()
    for (i in 1:30) later::run_now(0)
    sonuc <<- shiny::isolate(values$messages[[1]]$content)
  })
  sonuc
}

.teslim_olgu <- function(e) e$pk_measure_facts(c(1000, 250), "Butce", list(label = "Bütçe", unit = "TL"), additive = TRUE)
.teslim_yuva <- function(f) {
  i <- which(vapply(f, function(x) identical(x$aggregation, "sum"), logical(1)))[1]
  paste0("{{fact:", f[[i]]$fact_id, "}}")
}

test_that("durdurulan yanıt olgularını ve künyesini korur, silinen eke bağlantı vermez", {
  e <- .teslim_env()
  f <- .teslim_olgu(e)
  for (kip in c("log", "block")) {
    yol <- file.path(withr::local_tempdir(), "Rapor.xlsx")
    writeLines("içerik", yol)
    dosya <- list(pk_attachment = list(status = "ok", files = list(list(name = "Rapor.xlsx", title = "Rapor", path = yol,
      format = "xlsx", rows = 2L, cols = 1L, url = "session/x/dataobj/rapor"))))
    kart <- e$pk_compose_attachment_card(dosya$pk_attachment)
    expect_match(kart, "session/x/dataobj/rapor", fixed = TRUE)
    metin <- paste0("Bütçe ", .teslim_yuva(f), " oldu.\nToplam 987654 TL.")
    cikti <- .teslim_akisi(e, metin, kip, f, paste0(kart, "\n\nKünye"), dosya = dosya, durdur = TRUE)
    expect_match(cikti, "1.250 TL", fixed = TRUE)
    expect_match(cikti, "Künye", fixed = TRUE)
    expect_match(cikti, "tamamlanmadı", fixed = TRUE)
    expect_false(grepl("dataobj|değer yok|fact:", cikti))
    expect_identical(grepl("987654", cikti, fixed = TRUE), identical(kip, "log"))
    expect_false(file.exists(yol))
  }
})

test_that("karakter sınırı olgulu yanıtta çözülen metne, olgusuz yanıtta gövdeye uygulanır", {
  e <- .teslim_env()
  f <- .teslim_olgu(e)
  j <- .teslim_yuva(f)
  sinir <- 1000L
  e$mergen_stream_text_char_limit <- function(kind) sinir
  # Ham yuva sınırı aşar, çözülen değer sığar.
  metin <- paste0(strrep("a", sinir - 30L), " toplam ", j, " tamam")
  expect_gt(nchar(metin), sinir)
  for (kip in c("log", "warn", "block")) {
    cikti <- .teslim_akisi(e, metin, kip, f)
    expect_match(cikti, "1.250 TL tamam", fixed = TRUE, info = kip)
    expect_false(grepl("kısaltıldı", cikti), info = kip)
  }
  for (kip in c("log", "block")) {
    cikti <- .teslim_akisi(e, strrep("metin ", 400), kip, NULL)
    expect_match(cikti, "kısaltıldı", fixed = TRUE, info = kip)
    expect_true(endsWith(cikti, "Künye"), info = kip)
    expect_lt(nchar(cikti), sinir + 150L)
  }
})

test_that("tarih aralığı künyede filtrenin uyguladığı sınırı gösterir", {
  e <- .teslim_env()
  yaz <- function(op, ...) e$.pk_footer_filter_text(list(column = "Gun", operation = op, values = c(...)))
  expect_match(yaz("from", "2025-06-01", "2025-01-01"), "2025.*01.*01")
  expect_false(grepl("06", yaz("from", "2025-06-01", "2025-01-01")))
  expect_false(grepl("01-01|01.01", yaz("to", "2025-01-01", "2025-06-02")))
  expect_false(grepl("09:00", yaz("to", "2025-06-01 09:00:00", "2025-06-01")))
  expect_match(yaz("in", "2025-06-01", "2025-01-01"), "06.*01.*, .*01")
})

test_that("oturum sahibi değişince bekleyen ek dosya da silinir", {
  e <- .teslim_env()
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_user_session_identity.R"), encoding = "UTF-8", local = e)
  yol <- file.path(withr::local_tempdir(), "Rapor.xlsx")
  writeLines("içerik", yol)
  ud <- new.env()
  ud$kimlik_sahibi <- 7L
  ud$pk_provenance_pending <- list(footer = "x", artifact = list(pk_attachment = list(files = list(list(path = yol)))))
  e$mergen_session_owner_transition(ud, 7L, 8L)
  expect_null(ud$pk_provenance_pending)
  expect_false(file.exists(yol))
})

test_that("yalnız düşünce metni bozulursa yanıt kaydedilir, yanıt bozulursa geri alınır", {
  skip_if_not_installed("RSQLite")
  e <- new.env(parent = globalenv())
  for (d in c("helpers_db_encoding", "helpers_db_chat_mutations"))
    source(file.path(resolve_repo_root_for_tests(), "R", paste0(d, ".R")), encoding = "UTF-8", local = e)
  bozuk <- "\u00c4\u00b1\u00c5\u0178lem"
  expect_true(e$db_visible_text_has_mojibake(bozuk))
  oku <- function(icerik, dusunce) testthat::with_mocked_bindings(
    tryCatch(e$assert_mb_message_visible_encoding_clean(structure(list(), class = "SahteBaglanti"), 1L), error = identity),
    dbGetQuery = function(conn, statement, ...) {
      if (grepl("INFORMATION_SCHEMA", statement, fixed = TRUE)) return(data.frame(COLUMN_NAME = "ReasoningContent"))
      data.frame(MessageContent = icerik, ReasoningContent = dusunce)
    }, .package = "DBI")
  expect_s3_class(oku("Temiz yanıt", bozuk), "mergen_reasoning_loss")
  expect_true(oku("Temiz yanıt", NA_character_))
  for (d in c(NA_character_, bozuk)) {
    hata <- oku(bozuk, d)
    expect_s3_class(hata, "error")
    expect_false(inherits(hata, "mergen_reasoning_loss"))
  }
})

test_that("ileti kaydı bozulan düşünce metnini çıkarır, bozulan yanıtı hiç yazmaz", {
  skip_if_not_installed("RSQLite")
  e <- new.env(parent = globalenv())
  for (d in c("helpers_db_encoding", "helpers_db_chat_mutations"))
    source(file.path(resolve_repo_root_for_tests(), "R", paste0(d, ".R")), encoding = "UTF-8", local = e)
  bozuk <- "\u00c4\u00b1\u00c5\u0178lem"
  dene <- function(boz) {
    conn <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
    on.exit(DBI::dbDisconnect(conn))
    DBI::dbExecute(conn, "CREATE TABLE MB_Messages (MessageID INTEGER PRIMARY KEY, ChatID INTEGER, MessageContent TEXT,
      MessageType TEXT, MessageTimestamp TEXT, MessageOrder INTEGER, ReasoningContent TEXT)")
    asil <- DBI::dbGetQuery
    e$validate_message_content <- function(...) TRUE
    e$dbGetQuery <- function(...) DBI::dbGetQuery(...)
    e$db_acquire_tx_connection <- function(...) list(conn = conn)
    e$db_release_tx_connection <- e$log_warn <- function(...) NULL
    # SQL Server yazımı SQLite'a çevrilir. Eklenen satırda yalnız istenen alan bozulur.
    sonuc <- testthat::with_mocked_bindings(
      tryCatch(e$save_message_to_db(1L, list(type = "ai", content = "Temiz yanıt", reasoning_content = "Kısa düşünce")),
               error = identity),
      dbGetQuery = function(conn, statement, ..., params = NULL) {
        if (grepl("INFORMATION_SCHEMA", statement, fixed = TRUE)) return(data.frame(COLUMN_NAME = "ReasoningContent"))
        statement <- sub("ISNULL(", "IFNULL(", sub(" WITH (UPDLOCK, HOLDLOCK)", "", statement, fixed = TRUE), fixed = TRUE)
        if (grepl("OUTPUT INSERTED.MessageID AS MessageID", statement, fixed = TRUE)) {
          statement <- paste(sub("OUTPUT INSERTED.MessageID AS MessageID", "", statement, fixed = TRUE), "RETURNING MessageID")
          params[[boz]] <- bozuk
        }
        if (is.null(params)) asil(conn, statement) else asil(conn, statement, params = unname(params))
      }, .package = "DBI")
    list(sonuc = sonuc, satir = asil(conn, "SELECT MessageContent, ReasoningContent FROM MB_Messages"))
  }
  dusunce <- dene(6L)
  expect_identical(dusunce$sonuc, 1L, info = if (inherits(dusunce$sonuc, "error")) conditionMessage(dusunce$sonuc))
  expect_identical(dusunce$satir$MessageContent, "Temiz yanıt")
  expect_true(is.na(dusunce$satir$ReasoningContent))
  # Yanıt metni bozulduysa işlem bütünüyle geri alınır.
  yanit <- dene(2L)
  expect_s3_class(yanit$sonuc, "error")
  expect_identical(nrow(yanit$satir), 0L)
})

test_that("yarım kalan akış önceki tam yanıtın kapsamını değiştirmez", {
  e <- .teslim_env()
  cagrilar <- list()
  e$pk_select_take_scope <- function(session, pending, answer = NULL) {
    cagrilar[[length(cagrilar) + 1L]] <<- list(istek = pending$request_id, tam = !is.null(answer))
    NULL
  }
  f <- .teslim_olgu(e)
  .teslim_akisi(e, "Yarım yanıt", "log", f, durdur = TRUE)
  # Bekleyen kapsam yanıta bağlanmadan tüketilir, künye adımı sonradan bulamaz.
  expect_false(cagrilar[[1]]$tam)
  expect_identical(cagrilar[[1]]$istek, "A")
  cagrilar <- list()
  .teslim_akisi(e, "Tam yanıt", "log", f)
  expect_true(all(vapply(cagrilar, `[[`, logical(1), "tam")))
  expect_length(cagrilar, 1L)
})

test_that("yuvanın ortasında durdurulan yanıtta değer yok notu görünmez", {
  e <- .teslim_env()
  f <- .teslim_olgu(e)
  j <- .teslim_yuva(f)
  for (son in c(1L, 2L, 9L, nchar(j) - 1L)) {
    cikti <- .teslim_akisi(e, paste0("Toplam bütçe ", j, " oldu. En yüksek ", substr(j, 1L, son)), "log", f, durdur = TRUE)
    expect_match(cikti, "Toplam bütçe 1.250 TL oldu. En yüksek", fixed = TRUE)
    expect_false(any(stringi::stri_detect_fixed(cikti, c("değer yok", "{"))))
  }
})
