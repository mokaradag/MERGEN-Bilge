# SQLite runs only the portable statements; the fixture translates SQL Server's
# lock hint and INSERT OUTPUT syntax. Production driver/locking is a separate gate.
.chat_revision_fixture <- function(reasoning = TRUE) {
  testthat::skip_if_not_installed("RSQLite")
  conn <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  DBI::dbExecute(conn, "CREATE TABLE MB_Chats (ChatID INTEGER PRIMARY KEY, UserID INTEGER, ChatTitle TEXT, IsDeleted INTEGER DEFAULT 0)")
  DBI::dbExecute(conn, paste0("CREATE TABLE MB_Messages (MessageID INTEGER PRIMARY KEY, ChatID INTEGER, MessageContent TEXT, MessageType TEXT, MessageTimestamp TEXT, MessageOrder INTEGER", if (reasoning) ", ReasoningContent TEXT" else "", ")"))
  DBI::dbExecute(conn, "INSERT INTO MB_Chats (ChatID, UserID, ChatTitle, IsDeleted) VALUES (1,7,'Original',0),(2,7,'Deleted',1)")
  DBI::dbExecute(conn, paste(
    "INSERT INTO MB_Messages (MessageID,ChatID,MessageContent,MessageType,MessageOrder)",
    "VALUES (1,1,'Prior','user',1),(2,1,'Prior answer','ai',2),(3,1,'Old draft','user',2),",
    "(4,1,'Old answer','ai',3),(5,2,'Deleted prompt','user',1)"
  ))
  if (reasoning) DBI::dbExecute(conn, "UPDATE MB_Messages SET ReasoningContent = 'Original trace' WHERE MessageID = 2")
  DBI::dbExecute(conn, "CREATE TABLE MB_Feedback (MessageID INTEGER, FeedbackComment TEXT)")
  DBI::dbExecute(conn, "INSERT INTO MB_Feedback VALUES (4,'Keep with original')")
  env <- new.env(parent = globalenv())
  root <- resolve_repo_root_for_tests()
  for (name in c("utils_common.R", "helpers_db_validation.R", "helpers_db_chat_revisions.R", "helpers_send_message_request_lifecycle.R", "helpers_saved_chats_merge.R")) {
    source(file.path(root, "R", name), encoding = "UTF-8", local = env, keep.source = FALSE)
  }
  env$db_acquire_tx_connection <- env$get_connection <- function(...) list(conn = conn)
  env$db_release_tx_connection <- env$release_connection <- function(...) invisible(NULL)
  env$normalize_db_visible_value <- env$normalize_db_params <- identity
  env$normalize_db_read_visible_value <- function(x, ...) x
  env$.mb_messages_has_reasoning_column <- function(...) reasoning
  env$assert_mb_message_visible_encoding_clean <- function(conn, message_id, expected_content, ...) {
    row <- DBI::dbGetQuery(conn, "SELECT MessageContent FROM MB_Messages WHERE MessageID = ?", params = list(message_id))
    stopifnot(identical(row$MessageContent, expected_content))
  }
  env$dbExecute <- function(conn, statement, ...) {
    statement <- sub("STUFF(MessageContent, 1, CHARINDEX(']', MessageContent), ?)",
                     "? || substr(MessageContent,instr(MessageContent,']') + 1)",
                     statement, fixed = TRUE)
    DBI::dbExecute(conn, statement, ...)
  }
  env$dbGetQuery <- function(conn, statement, ...) {
    statement <- sub("LEFT(MessageContent, CHARINDEX(']', MessageContent))",
                     "substr(MessageContent,1,instr(MessageContent,']'))", statement, fixed = TRUE)
    statement <- gsub(" WITH (HOLDLOCK)", "", statement, fixed = TRUE)
    for (id in c("ChatID", "MessageID")) {
      output <- paste0("OUTPUT INSERTED.", id, " AS ", id)
      if (grepl(output, statement, fixed = TRUE)) {
        statement <- paste(sub(output, "", statement, fixed = TRUE), "RETURNING", id)
        break
      }
    }
    DBI::dbGetQuery(conn, statement, ...)
  }
  list(conn = conn, env = env)
}

testthat::test_that("edit forks the ordered prefix atomically without altering original feedback", {
  for (reasoning in c(TRUE, FALSE)) {
    f <- .chat_revision_fixture(reasoning)
    DBI::dbExecute(f$conn, "UPDATE MB_Messages SET MessageOrder = 2 WHERE MessageID = 1")
    new_text <- paste("Yeni istem", intToUtf8(0x1F642))
    result <- f$env$fork_chat_at_edited_prompt(1L, 7L, 3L, new_text, "Edited")
    fork <- DBI::dbGetQuery(f$conn,
      "SELECT * FROM MB_Messages WHERE ChatID = ? ORDER BY MessageOrder, MessageID",
      params = list(result$chat_id))
    testthat::expect_identical(fork$MessageContent, c("Prior", "Prior answer", new_text))
    testthat::expect_identical(fork$MessageOrder, 1:3)
    testthat::expect_identical(tail(fork$MessageID, 1L), result$prompt_id)
    if (reasoning) testthat::expect_identical(fork$ReasoningContent[2], "Original trace")
    original <- DBI::dbGetQuery(f$conn, "SELECT MessageID FROM MB_Messages WHERE ChatID = 1 ORDER BY MessageID")
    testthat::expect_identical(original$MessageID, 1:4)
    testthat::expect_identical(DBI::dbGetQuery(f$conn, "SELECT MessageID FROM MB_Feedback")$MessageID, 4L)
    DBI::dbDisconnect(f$conn)
  }
})

testthat::test_that("edit rejects wrong owner or role and rolls back on failed prompt encoding check", {
  f <- .chat_revision_fixture()
  on.exit(DBI::dbDisconnect(f$conn))
  fork <- f$env$fork_chat_at_edited_prompt
  testthat::expect_null(fork(1L, 9L, 3L, "New", "Edited"))
  testthat::expect_null(fork(1L, 7L, 4L, "New", "Edited"))
  testthat::expect_null(fork(2L, 7L, 5L, "New", "Edited"))
  f$env$assert_mb_message_visible_encoding_clean <- function(...) stop("fixture encoding error")
  testthat::expect_error(fork(1L, 7L, 3L, "New", "Edited"), "fixture encoding error")
  testthat::expect_equal(DBI::dbGetQuery(f$conn, "SELECT COUNT(*) AS n FROM MB_Chats")$n, 2)
  testthat::expect_equal(DBI::dbGetQuery(f$conn, "SELECT COUNT(*) AS n FROM MB_Messages")$n, 5)
})

testthat::test_that("alternative response only reuses the current user's latest durable prompt", {
  f <- .chat_revision_fixture()
  on.exit(DBI::dbDisconnect(f$conn))
  current <- f$env$chat_prompt_is_current
  testthat::expect_true(current(1L, 7L, 3L))
  testthat::expect_false(current(1L, 7L, 1L))
  testthat::expect_false(current(1L, 7L, 4L))
  testthat::expect_false(current(1L, 9L, 3L))
  testthat::expect_false(current(2L, 7L, 5L))
})

testthat::test_that("reusing a prompt excludes later answers and fails closed on stale state", {
  f <- .chat_revision_fixture()
  on.exit(DBI::dbDisconnect(f$conn))
  messages <- list(
    list(id = "1", db_id = 1L, type = "user"),
    list(id = "2", db_id = 2L, type = "ai"),
    list(id = "3", db_id = 3L, type = "user", content = "Old draft"),
    list(id = "4", db_id = 4L, type = "ai")
  )
  resolve <- f$env$mergen_resolve_existing_prompt
  values <- list(messages = messages, current_chat_id = 1L)
  testthat::expect_identical(resolve("3", values, 7L),
                             list(prompt = messages[[3L]], context = messages[1:3]))
  testthat::expect_null(resolve("1", values, 7L))
  testthat::expect_null(resolve("3", values, 9L))
  f$env$chat_prompt_is_current <- function(...) stop("database unavailable")
  testthat::expect_null(resolve("3", values, 7L))
})

testthat::test_that("yeniden oluşturulan yanıt sonraki model bağlamında eski yanıtın yerini alır", {
  env <- new.env(parent = globalenv())
  env$mergen_new_send_message_request_id <- function() "test"
  sys.source(file.path(resolve_repo_root_for_tests(), "R/helpers_send_message_core.R"), env)
  mesajlar <- Map(function(tur, metin) list(type = tur, content = metin),
                  c("user", "ai", "assistant", "user"), c("ilk", "eski", "yeni", "devam"))
  baglam <- env$mergen_prepare_context_messages(unname(mesajlar))
  testthat::expect_identical(vapply(baglam, `[[`, character(1), "content"), c("ilk", "yeni", "devam"))
  testthat::expect_length(mesajlar, 4L)
})

testthat::test_that("dal görseli kaynak söyleşinin silinmesinden sonra da okunur", {
  f <- .chat_revision_fixture()
  on.exit(DBI::dbDisconnect(f$conn))
  withr::local_dir(withr::local_tempdir())
  dizin <- file.path("user_images", "7", "1")
  dir.create(dizin, recursive = TRUE)
  kaynak <- file.path(dizin, "resim.png")
  writeBin(as.raw(1:3), kaynak)
  f$env$file.link <- function(...) FALSE
  DBI::dbExecute(f$conn, "UPDATE MB_Messages SET MessageContent = ?, MessageOrder = NULL WHERE MessageID = 2",
                 params = list(paste0("  [GÖRSEL:", kaynak, "] açıklama")))
  dal <- f$env$fork_chat_at_edited_prompt(1L, 7L, 3L, "Yeni", "Dal")
  unlink(dizin, recursive = TRUE)
  satir <- DBI::dbGetQuery(f$conn, "SELECT MessageContent FROM MB_Messages WHERE ChatID = ? AND MessageType = 'ai'",
                           params = list(dal$chat_id))
  yol <- sub("^\\[GÖRSEL:([^]]+)\\] açıklama$", "\\1", satir$MessageContent)
  testthat::expect_identical(dirname(yol), file.path("user_images", "7", as.character(dal$chat_id)))
  testthat::expect_identical(readBin(yol, "raw", 3L), as.raw(1:3))
})

testthat::test_that("yanıt yazma işlemi başka sekmenin yeni isteminden sonra geri alınır", {
  f <- .chat_revision_fixture()
  on.exit(DBI::dbDisconnect(f$conn))
  env <- f$env
  sys.source(file.path(resolve_repo_root_for_tests(), "R/helpers_db_chat_mutations.R"), env)
  env$normalize_db_technical_value <- identity
  query <- env$dbGetQuery
  env$dbGetQuery <- function(conn, statement, ...) {
    statement <- sub(" WITH (UPDLOCK, HOLDLOCK)", "", statement, fixed = TRUE)
    statement <- sub("ISNULL(", "COALESCE(", statement, fixed = TRUE)
    query(conn, statement, ...)
  }
  msg <- list(type = "ai", content = "alternatif", prompt_guard = list(user_id = 7L, message_id = 3L))
  testthat::expect_gt(env$save_message_to_db(1L, msg), 0L)
  # Aynı istem yeniden yanıtlandıktan sonra eski makbuzla gelen yazı geri alınır.
  eski <- msg
  eski$content <- "gecikmiş"
  eski$prompt_guard$message_count <- 4L
  testthat::expect_error(env$save_message_to_db(1L, eski, new_chat = list(user_id = 7L), receipt = TRUE),
                         class = "mergen_stale_prompt")
  son <- DBI::dbGetQuery(f$conn, "SELECT MessageContent FROM MB_Messages WHERE ChatID = 1 ORDER BY MessageOrder DESC LIMIT 1")
  testthat::expect_identical(son$MessageContent, "alternatif")
  DBI::dbExecute(f$conn, "INSERT INTO MB_Messages (ChatID, MessageType, MessageOrder) VALUES (1, 'user', 9)")
  testthat::expect_error(env$save_message_to_db(1L, msg), class = "mergen_stale_prompt")
  n <- DBI::dbGetQuery(f$conn, "SELECT COUNT(*) AS n FROM MB_Messages WHERE MessageContent = 'alternatif'")$n
  testthat::expect_equal(n, 1L)
  devam <- DBI::dbGetQuery(f$conn, "SELECT MAX(MessageID) AS id FROM MB_Messages")$id
  msg$prompt_guard <- list(user_id = 7L, message_id = devam, first_response = TRUE)
  DBI::dbExecute(f$conn, "INSERT INTO MB_Messages (ChatID, MessageType, MessageOrder) VALUES (1, 'ai_diagnostic', 10)")
  testthat::expect_gt(env$save_message_to_db(1L, msg), 0L)
  testthat::expect_error(env$save_message_to_db(1L, msg), class = "mergen_stale_prompt")
  msg$prompt_guard$first_response <- FALSE
  testthat::expect_gt(env$save_message_to_db(1L, msg), 0L)
  sys.source(file.path(resolve_repo_root_for_tests(), "R/helpers_db_feedback.R"), env)
  DBI::dbExecute(f$conn, "CREATE TABLE MB_Usage_Log (ChatID,MessageID,UserID,ModelUsed,ResponseDuration,ResponseSuccess)")
  for (id in list(c(1, devam, 7), c(1, devam, 8), c(1, 2, 7), c(2, 5, 7))) {
    env$log_ai_usage(id[1], id[2], id[3], "yerel", 1, TRUE, prompt = TRUE)
  }
  testthat::expect_equal(DBI::dbGetQuery(f$conn, "SELECT MessageID FROM MB_Usage_Log")$MessageID, devam)
})

testthat::test_that("düzenleme işlemi ham istem uzunluğu aşılırsa yeni söyleşi yazmaz", {
  f <- .chat_revision_fixture()
  on.exit(DBI::dbDisconnect(f$conn))
  metin <- paste0("İstem", strrep(" ", 20000L))
  testthat::expect_error(f$env$fork_chat_at_edited_prompt(1L, 7L, 3L, metin, "Dal"), "20.000", fixed = TRUE)
  testthat::expect_equal(DBI::dbGetQuery(f$conn, "SELECT COUNT(*) AS n FROM MB_Chats")$n, 2)
  testthat::expect_true(mergen_user_prompt_too_long(strrep("ğ", 20001L)))
  testthat::expect_false(mergen_user_prompt_too_long(strrep("ğ", 20000L)))
})

testthat::test_that("kayıtlı görsel üretim uyarısı son başarılı yanıtı bağlamdan çıkarmaz", {
  env <- new.env(parent = globalenv())
  root <- resolve_repo_root_for_tests()
  sys.source(file.path(root, "R/helpers_send_message_core.R"), env)
  sys.source(file.path(root, "R/helpers_chat_message_formatting.R"), env)
  env$render_safe_markdown_html <- function(metin, ...) htmltools::htmlEscape(metin)
  satir <- function(id, tur, metin) list(
    MessageID = id, MessageType = tur, MessageContent = metin,
    MessageTimestamp = as.POSIXct("2026-01-01", tz = "UTC")
  )
  mesajlar <- lapply(list(satir(1L, "user", "görsel isteği"),
                         satir(2L, "ai", "başarılı görsel"),
                         satir(3L, "ai_diagnostic", "görsel oluşturulamadı")),
                    env$db_message_format_row)
  testthat::expect_identical(mesajlar[[3L]]$type, "ai")
  testthat::expect_false(mesajlar[[3L]]$include_in_context)
  baglam <- env$mergen_prepare_context_messages(mesajlar)
  testthat::expect_identical(vapply(baglam, `[[`, character(1), "content"),
                             c("görsel isteği", "başarılı görsel"))
})
