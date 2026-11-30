# ==============================================================================
# Dosya Yolu: R/helpers_db_chat_mutations.R
# Açıklama: MERGEN Bilge sohbet ve mesaj yazma/mutasyon veritabanı yardımcıları.
#
# Not:
# - Bağlantı yardımcıları R/helpers_db_connection.R içindedir.
# - Doğrulama yardımcıları R/helpers_db_validation.R içindedir.
# - Sohbet okuma/listeleme yardımcıları R/helpers_db_chat_readers.R içindedir.
# - Kullanıcı, geri bildirim ve kullanım log işlemleri R/helpers_database.R
#   içinde kalır.
# ==============================================================================

# Create new chat, return ChatID integer (UPDATED with validation)
create_new_chat_in_db <- function(user_id, initial_title = "Yeni Söyleşi") {
  stopifnot(!is.null(user_id))
  
  # ADDED: Input validation
  validate_chat_title(initial_title)

  initial_title <- normalize_db_visible_value(initial_title)
  
  conn_info <- get_connection()
  conn <- conn_info$conn
  on.exit(release_connection(conn_info))

  query <- "INSERT INTO MB_Chats (UserID, ChatTitle) OUTPUT INSERTED.ChatID AS ChatID VALUES (?, ?)"
  res <- dbGetQuery(conn, query, params = normalize_db_params(list(user_id, initial_title)))
  if (nrow(res) == 0) stop("Failed to create new chat session in DB.")
  return(as.integer(res$ChatID[1]))
}

# Başka bir sekmede yeni bir istem eklenmişse eski isteme yanıt ekleme.
chat_prompt_is_current <- function(chat_id, user_id, message_id) {
  ids <- vapply(list(chat_id, user_id, message_id), mergen_canonical_user_id, integer(1))
  if (any(ids <= 0L)) return(FALSE)
  conn_info <- get_connection()
  on.exit(release_connection(conn_info))
  row <- dbGetQuery(conn_info$conn, "
    SELECT m.MessageID FROM MB_Chats c
    JOIN MB_Messages m ON m.ChatID = c.ChatID
    WHERE c.ChatID = ? AND c.UserID = ? AND c.IsDeleted = 0
      AND m.MessageID = ? AND m.MessageType = 'user' AND m.MessageOrder IS NOT NULL
      AND NOT EXISTS (
        SELECT 1 FROM MB_Messages n
        WHERE n.ChatID = m.ChatID AND n.MessageType = 'user'
          AND (n.MessageOrder > m.MessageOrder
               OR (n.MessageOrder = m.MessageOrder AND n.MessageID > m.MessageID))
      )
  ", params = as.list(ids))
  nrow(row) == 1L
}

# Düzenleme yeni bir söyleşi açar. Özgün satırlar taşınmaz/silinmez:
# geri bildirim ve kullanım kayıtları özgün mesaj kimlikleriyle kalır.
fork_chat_at_edited_prompt <- function(chat_id, user_id, message_id, content, title) {
  ids <- vapply(list(chat_id, user_id, message_id), mergen_canonical_user_id, integer(1))
  if (any(ids <= 0L)) return(NULL)
  validate_chat_title(title)
  validate_message_content(content)
  content <- normalize_db_visible_value(content)

  conn_info <- db_acquire_tx_connection("primary")
  conn <- conn_info$conn
  on.exit(db_release_tx_connection(conn_info), add = TRUE)
  DBI::dbBegin(conn)
  committed <- FALSE
  on.exit(if (!committed) try(DBI::dbRollback(conn), silent = TRUE), add = TRUE, after = FALSE)

  # Ait olmayan, silinmiş veya kullanıcı istemi olmayan hedefi kopyalama.
  anchor <- dbGetQuery(conn, "
    SELECT m.MessageOrder FROM MB_Chats c WITH (HOLDLOCK)
    JOIN MB_Messages m WITH (HOLDLOCK) ON m.ChatID = c.ChatID
    WHERE c.ChatID = ? AND c.UserID = ? AND c.IsDeleted = 0
      AND m.MessageID = ? AND m.MessageType = 'user'
  ", params = as.list(ids))
  if (nrow(anchor) != 1L || is.na(anchor$MessageOrder[1])) return(NULL)

  new_chat <- dbGetQuery(conn, "
    INSERT INTO MB_Chats (UserID, ChatTitle)
    OUTPUT INSERTED.ChatID AS ChatID
    VALUES (?, ?)
  ", params = normalize_db_params(list(ids[2], normalize_db_visible_value(title))))
  new_chat_id <- mergen_canonical_user_id(new_chat$ChatID[1])
  if (new_chat_id <= 0L) stop("Edited chat creation failed.", call. = FALSE)

  # SQL içi kopya: eski metin ODBC sınırından tekrar geçirilmez; yeni istem
  # ise normal görünür metin kodlama denetiminden geçmeden commit edilemez.
  reasoning <- .mb_messages_has_reasoning_column(conn)
  if (is.na(reasoning)) stop("Message schema could not be checked.", call. = FALSE)
  reasoning_sql <- if (reasoning) ", ReasoningContent" else ""
  dbExecute(conn, paste0("
    INSERT INTO MB_Messages
      (ChatID, MessageContent, MessageType, MessageTimestamp, MessageOrder", reasoning_sql, ")
    SELECT ?, MessageContent, MessageType, MessageTimestamp, MessageOrder", reasoning_sql, "
    FROM MB_Messages
    WHERE ChatID = ? AND (MessageOrder < ? OR (MessageOrder = ? AND MessageID < ?))
  "), params = list(new_chat_id, ids[1], anchor$MessageOrder[1], anchor$MessageOrder[1], ids[3]))

  # Özgün istem sırası korunur; önceki eşit sıralı eski satırlar kimliğe göre
  # öndedir. Yeni istemi başlangıç dalıyla aynı işlemde yaz.
  new_prompt <- dbGetQuery(conn, "
    INSERT INTO MB_Messages
      (ChatID, MessageContent, MessageType, MessageTimestamp, MessageOrder)
    OUTPUT INSERTED.MessageID AS MessageID
    VALUES (?, ?, 'user', ?, ?)
  ", params = normalize_db_params(list(
    new_chat_id, content,
    format(Sys.time(), "%Y-%m-%d %H:%M:%S", tz = "Europe/Istanbul"),
    anchor$MessageOrder[1]
  )))
  prompt_id <- mergen_canonical_user_id(new_prompt$MessageID[1])
  if (prompt_id <= 0L) stop("Edited prompt creation failed.", call. = FALSE)
  assert_mb_message_visible_encoding_clean(conn, prompt_id, expected_content = content,
                                           reasoning_column_absent = !reasoning)
  DBI::dbCommit(conn)
  committed <- TRUE
  list(chat_id = new_chat_id, prompt_id = prompt_id)
}

sanitize_input <- function(text) {
  warning("sanitize_input() is deprecated when using parameterized queries")
  return(text)
}

# ------------------------------------------------------------------------------
# MESAJ REASONINGCONTENT GÜNCELLEME YARDIMCISI
# ------------------------------------------------------------------------------
# Not: save_message_to_db() eski şemalarla uyumlu kalabilir. Bu yardımcı,
# ReasoningContent sütunu varsa kaydı güvenli şekilde sonradan günceller.
update_message_reasoning_content <- function(message_id, reasoning_content) {
  if (is.null(message_id) || is.na(message_id)) {
    return(invisible(FALSE))
  }

  reasoning_text <- tryCatch({
    value <- as.character(reasoning_content %||% "")[1]
	normalize_db_visible_value(value)
  }, error = function(e) "")

  if (!nzchar(reasoning_text)) {
    return(invisible(FALSE))
  }

  conn_info <- NULL

  tryCatch({
    conn_info <- get_connection()
    conn <- conn_info$conn

    has_column <- tryCatch({
      cols <- DBI::dbGetQuery(
        conn,
        "
        SELECT COLUMN_NAME
        FROM INFORMATION_SCHEMA.COLUMNS
        WHERE TABLE_NAME = 'MB_Messages'
          AND COLUMN_NAME = 'ReasoningContent'
        "
      )
      nrow(cols) > 0
    }, error = function(e) {
      FALSE
    })

    if (!isTRUE(has_column)) {
      log_warn("MB_Messages.ReasoningContent sütunu bulunamadı; reasoning kaydı atlandı.")
      return(invisible(FALSE))
    }

    DBI::dbExecute(
      conn,
      "
      UPDATE MB_Messages
      SET ReasoningContent = ?
      WHERE MessageID = ?
      ",
	  params = normalize_db_params(
	    list(reasoning_text, message_id)
	  )
    )

    invisible(TRUE)
  }, error = function(e) {
    log_warn("ReasoningContent güncellenemedi (MessageID={message_id}): {conditionMessage(e)}")
    invisible(FALSE)
  }, finally = {
    release_connection(conn_info)
  })
}

# Save message (synchronous/main process or worker-safe if get_connection created a worker conn)
# msg is a list: list(content=..., type="user"/"assistant", timestamp=POSIXct or formatted string)
save_message_to_db <- function(chat_id, msg) {
  stopifnot(!is.null(chat_id))
  stopifnot(is.list(msg) && !is.null(msg$content) && !is.null(msg$type))

  # Validate message content
  validate_message_content(msg$content)

  msg$content <- normalize_db_visible_value(msg$content)
  msg$type <- normalize_db_technical_value(msg$type)

  # İşlem-güvenli bağlantı: havuz aktifse gerçek bağlantı ödünç alınır (havuz
  # nesnesi DEĞİL); havuz katmanı yoksa (izole test) doğrudan bağlantıya düşülür.
  use_pool_tx <- exists("db_acquire_tx_connection", mode = "function", inherits = TRUE)
  conn_info <- if (use_pool_tx) db_acquire_tx_connection("primary") else get_connection()
  conn <- conn_info$conn
  on.exit(if (use_pool_tx) db_release_tx_connection(conn_info) else release_connection(conn_info))

  # Düşünen modeller için biriken akıl yürütme metni, ReasoningContent
  # sütununda saklanır. Sütun yoksa (eski şema) sessizce yalnızca eski
  # alanlar yazılır; böylece geriye dönük uyumluluk korunur.
  reasoning_content <- msg$reasoning_content %||% msg$reasoning_trace
  if (!is.null(reasoning_content)) {
    reasoning_content <- normalize_db_visible_value(reasoning_content)
  }
  if (is.null(reasoning_content) || !nzchar(reasoning_content)) {
    reasoning_content <- NA_character_
  }

  ts <- format(Sys.time(), "%Y-%m-%d %H:%M:%S", tz = "Europe/Istanbul")

  next_order_query <- "
    SELECT ISNULL(MAX(MessageOrder), 0) + 1 AS next_order
    FROM MB_Messages WITH (UPDLOCK, HOLDLOCK)
    WHERE ChatID = ?
  "

  DBI::dbBegin(conn)
  committed <- FALSE
  # after = FALSE: rollback, bağlantı iadesinden (yukarıdaki on.exit) ÖNCE
  # çalışır; havuzlu bağlantı açık işlemle iade edilmez.
  on.exit({
    if (!committed) {
      try(DBI::dbRollback(conn), silent = TRUE)
    }
  }, add = TRUE, after = FALSE)

  next_order <- dbGetQuery(conn, next_order_query, params = list(chat_id))$next_order[1]
  next_order <- as.integer(next_order %||% 1L)

  query_with_reasoning <- "
    INSERT INTO MB_Messages (ChatID, MessageContent, MessageType, MessageTimestamp, MessageOrder, ReasoningContent)
    OUTPUT INSERTED.MessageID AS MessageID
    VALUES (?, ?, ?, ?, ?, ?)
  "
  query_legacy <- "
    INSERT INTO MB_Messages (ChatID, MessageContent, MessageType, MessageTimestamp, MessageOrder)
    OUTPUT INSERTED.MessageID AS MessageID
    VALUES (?, ?, ?, ?, ?)
  "

  # Legacy dal bu bayrağı `<<-` ile TRUE yapar; guard sütun yokluğunu KESİN
  # bilgi olarak kullanır (bkz. aşağıdaki fallback dalı).
  reasoning_column_absent <- FALSE

  res <- tryCatch({
    dbGetQuery(
      conn,
      query_with_reasoning,
	  params = normalize_db_params(
	    list(chat_id, msg$content, msg$type, ts, next_order, reasoning_content)
	  )
    )
  }, error = function(e) {
    hata <- conditionMessage(e)

    yalnizca_sema_uyumsuzlugu <- grepl(
      "ReasoningContent|Invalid column name|unknown column|no such column",
      hata,
      ignore.case = TRUE
    )

    if (!isTRUE(yalnizca_sema_uyumsuzlugu)) {
      stop(e)
    }

    log_warn("ReasoningContent sütunu bulunamadı; legacy mesaj kaydına düşülüyor.")
    reasoning_content <<- NULL  # legacy yolda YAZILMADI; guard beklememeli
    # Sütunun YOK olduğu bu dalda KANITLANDI. Guard'ın şema sondası BİLİNMEYEN
    # (NA) döndüğünde sütun VARMIŞ gibi sorgulaması legacy şemada hata veriyor ve
    # `dbRollback()` eklenen mesajın TAMAMINI düşürüyordu.
    reasoning_column_absent <<- TRUE

    dbGetQuery(
      conn,
      query_legacy,
	  params = normalize_db_params(
	    list(chat_id, msg$content, msg$type, ts, next_order)
	  )
    )
  })

	if (nrow(res) == 0) stop("Failed to save message to DB.")

	message_id <- as.integer(res$MessageID[1])

	if (exists("assert_mb_message_visible_encoding_clean", mode = "function", inherits = TRUE)) {
	  assert_mb_message_visible_encoding_clean(conn, message_id,
	                                           expected_content = msg$content,
	                                           expected_reasoning = reasoning_content,
	                                           reasoning_column_absent = reasoning_column_absent)
	}

	DBI::dbCommit(conn)
	committed <- TRUE

	return(message_id)
}

# Safe message saving with fallback logging
save_message_safely <- function(chat_id, message, user_id = NULL) {
  tryCatch({
    save_message_to_db(chat_id, message)
  }, error = function(e) {
    # Log failed messages to file for recovery
    log_file <- file.path(tempdir(), paste0("failed_messages_", Sys.Date(), ".log"))
    log_entry <- list(
      timestamp = Sys.time(),
      chat_id = chat_id,
      message = message,
      user_id = user_id,
      error = e$message
    )
    log_json <- as.character(jsonlite::toJSON(log_entry, auto_unbox = TRUE))
    if (exists("normalize_text_for_log", mode = "function", inherits = TRUE)) {
      log_json <- normalize_text_for_log(log_json)
    }
    if (exists("redact_sensitive_text", mode = "function", inherits = TRUE)) {
      log_json <- redact_sensitive_text(log_json)
    }

    cat(log_json, "\n", file = log_file, append = TRUE, useBytes = TRUE)
    warning(paste("Message save failed, logged to:", log_file))
    return(NULL)
  })
}                          

# Update an existing message's content in the database
update_message_content_in_db <- function(message_id, new_content) {
  stopifnot(!is.null(message_id), is.character(new_content))
  
  conn_info <- get_connection()
  conn <- conn_info$conn
  on.exit(release_connection(conn_info))
  
  new_content <- normalize_db_visible_value(new_content)

  query <- "UPDATE MB_Messages SET MessageContent = ? WHERE MessageID = ?"
  
  # Execute the update statement
  dbExecute(
    conn,
    query,
	params = normalize_db_params(
	  list(new_content, as.integer(message_id))
	)
  )
}

update_chat_title_in_db <- function(chat_id, new_title) {
  stopifnot(!is.null(chat_id))
  
  # ADDED: Input validation
  validate_chat_title(new_title)
  
  conn_info <- get_connection()
  conn <- conn_info$conn
  on.exit(release_connection(conn_info))

  new_title <- normalize_db_visible_value(new_title)

  query <- "UPDATE MB_Chats SET ChatTitle = ? WHERE ChatID = ?"
  dbExecute(
    conn,
    query,
    params = normalize_db_params(list(new_title, chat_id))
  )
}

# Görsel klasörünü siler ve sonucu DOĞRULAR (`unlink()` hata fırlatmaz).
#
# VARLIK DENETİMİ `file.exists()` iledir: `dir.exists()` normal bir DOSYA için
# FALSE döndüğü için `user_images/<uid>/<chat_id>` yolu bir dosya olduğunda
# yardımcı BAŞARI dönüp dosyayı diskte bırakıyordu (sohbet silinmiş görünürken
# artık dosya kalıyordu).
.db_chat_remove_image_dir <- function(dizin) {
  tryCatch({
    if (!file.exists(dizin) && !dir.exists(dizin)) return(invisible(TRUE))
    ok <- identical(as.integer(suppressWarnings(
      unlink(dizin, recursive = TRUE))), 0L) &&
      !file.exists(dizin) && !dir.exists(dizin)
    cat("[DATABASE] Görsel klasörü", if (ok) "silindi:" else "SİLİNEMEDİ:", dizin, "\n")
    invisible(ok)
  }, error = function(e) { cat("[DATABASE] Görsel klasörü silinemedi:", e$message, "\n"); invisible(FALSE) })
}

# Chat deletion
delete_chat_from_db <- function(chat_id, user_id) {
  # Kimlikler KANONİK pozitif tam sayı olmalıdır (`as.integer(1.9)` -> 1).
  chat_param <- mergen_canonical_user_id(chat_id %||% NA_integer_)
  user_param <- mergen_canonical_user_id(user_id %||% NA_integer_)
  if (chat_param <= 0L || user_param <= 0L) {
    warning("delete_chat_from_db: geçersiz chat_id/user_id; silme yapılmadı.", call. = FALSE)
    return(invisible(0L))
  }

  conn_info <- get_connection()
  conn <- conn_info$conn
  on.exit(release_connection(conn_info))

  # Görsel klasörü yalnızca satır gerçekten bu kullanıcıya aitse silinir.
  query <- "UPDATE MB_Chats SET IsDeleted = 1 WHERE ChatID = ? AND UserID = ?"
  affected <- dbExecute(conn, query, params = normalize_db_params(list(chat_param, user_param)))

  if (isTRUE(affected > 0)) .db_chat_remove_image_dir(
    file.path("user_images", as.character(user_param), as.character(chat_param)))

  invisible(affected)
}

clear_all_chats_from_db <- function(user_id) {
  # delete_chat_from_db() ile AYNI sözleşme (kanonik kimlik + doğrulanmış silme).
  user_param <- mergen_canonical_user_id(user_id %||% NA_integer_)
  if (user_param <= 0L) {
    warning("clear_all_chats_from_db: geçersiz user_id; silme yapılmadı.", call. = FALSE)
    return(invisible(0L))
  }

  conn_info <- get_connection()
  conn <- conn_info$conn
  on.exit(release_connection(conn_info))

  query <- "UPDATE MB_Chats SET IsDeleted = 1 WHERE UserID = ?"
  affected <- dbExecute(conn, query, params = normalize_db_params(list(user_param)))

  if (isTRUE(affected > 0)) .db_chat_remove_image_dir(file.path("user_images", user_param))

  invisible(affected)
}

# -------------------------
# Worker-safe convenience
# -------------------------
# Use inside future / worker. Do NOT reference Shiny reactives here.
# Example usage inside future:
#   future({
#     worker_save_assistant_response(chat_id = chat_id_val, response_text = resp, model_used = "<local-llm>", user_id = user_id)
#   })
worker_save_assistant_response <- function(chat_id, response_text,
                                           message_type = "assistant",
                                           timestamp = Sys.time(),
                                           log_usage = TRUE,
                                           user_id = NULL,
                                           model_used = "<local-llm>",
                                           duration = 0.0) {
  response_text <- normalize_db_visible_value(response_text)
  message_type <- normalize_db_technical_value(message_type)
  model_used <- normalize_db_technical_value(model_used)

  conn <- worker_db_connect()
  committed <- FALSE

  on.exit({
    if (!committed) {
      try(DBI::dbRollback(conn), silent = TRUE)
    }
    tryCatch({
      if (DBI::dbIsValid(conn)) {
        DBI::dbDisconnect(conn)
      }
    }, error = function(e) NULL)
  }, add = TRUE)

  next_order_q <- "
    SELECT ISNULL(MAX(MessageOrder), 0) + 1 AS next_order
    FROM MB_Messages WITH (UPDLOCK, HOLDLOCK)
    WHERE ChatID = ?
  "

  DBI::dbBegin(conn)

  next_order <- tryCatch(
    DBI::dbGetQuery(conn, next_order_q, params = list(chat_id))$next_order[1],
    error = function(e) NA_integer_
  )
  if (is.na(next_order)) next_order <- 1L
  next_order <- as.integer(next_order)

  timestamp_gmt3 <- format(timestamp, "%Y-%m-%d %H:%M:%S", tz = "Europe/Istanbul")

  insert_q <- "
    INSERT INTO MB_Messages (ChatID, MessageContent, MessageType, MessageTimestamp, MessageOrder)
    OUTPUT INSERTED.MessageID AS MessageID
    VALUES (?, ?, ?, ?, ?)
  "

  res <- DBI::dbGetQuery(
    conn,
    insert_q,
	params = normalize_db_params(
	  list(chat_id, response_text, message_type, timestamp_gmt3, next_order)
	)
  )

	response_message_id <- if (nrow(res) > 0) as.integer(res$MessageID[1]) else NA_integer_

	if (!is.na(response_message_id) &&
		exists("assert_mb_message_visible_encoding_clean", mode = "function", inherits = TRUE)) {
	  assert_mb_message_visible_encoding_clean(conn, response_message_id,
	                                           expected_content = response_text)
	}

	DBI::dbCommit(conn)
	committed <- TRUE

  if (isTRUE(log_usage) && !is.na(response_message_id)) {
    tryCatch({
      log_q <- "
        INSERT INTO MB_Usage_Log
          (ChatID, MessageID, UserID, ModelUsed, ResponseDuration, ResponseSuccess)
        VALUES (?, ?, ?, ?, ?, ?)
      "
      DBI::dbExecute(
        conn,
        log_q,
        params = normalize_db_params(list(
          chat_id, response_message_id, user_id, model_used, duration, 1
        ))
      )
    }, error = function(e) {
      log_warn("Worker usage log yazılamadı: {e$message}")
    })
  }

  response_message_id
}