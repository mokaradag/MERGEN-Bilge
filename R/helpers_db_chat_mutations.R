# ==============================================================================
# Dosya Yolu: R/helpers_db_chat_mutations.R
# Açıklama: MERGEN Bilge sohbet ve mesaj yazma/mutasyon veritabanı yardımcıları.
#
# Not:
# - Bağlantı yardımcıları R/helpers_db_connection.R içindedir.
# - Doğrulama yardımcıları R/helpers_db_validation.R içindedir.
# - Sohbet okuma/listeleme yardımcıları R/helpers_db_chat_readers.R içindedir.
# ==============================================================================

# İlk istemle birlikte çağrıldığında aynı işlemin bağlantısını kullan.
create_new_chat_in_db <- function(user_id, initial_title = "Yeni Söyleşi", conn = NULL) {
  stopifnot(!is.null(user_id))
  validate_chat_title(initial_title)
  initial_title <- normalize_db_visible_value(initial_title)
  if (is.null(conn)) {
    conn_info <- get_connection()
    conn <- conn_info$conn
    on.exit(release_connection(conn_info))
  }
  query <- "INSERT INTO MB_Chats (UserID, ChatTitle) OUTPUT INSERTED.ChatID AS ChatID VALUES (?, ?)"
  res <- dbGetQuery(conn, query, params = normalize_db_params(list(user_id, initial_title)))
  if (nrow(res) == 0) stop("Failed to create new chat session in DB.")
  return(as.integer(res$ChatID[1]))
}

sanitize_input <- function(text) {
  warning("sanitize_input() is deprecated when using parameterized queries")
  return(text)
}

# ReasoningContent sütunu varsa kaydı sonradan günceller.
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

# Yeni söyleşi ve ilk istem aynı işlemde kalıcılaşır.
save_message_to_db <- function(chat_id, msg, new_chat = NULL, receipt = FALSE) {
  stopifnot(is.list(msg), !is.null(msg$content), !is.null(msg$type))
  if (is.null(chat_id)) stopifnot(identical(msg$type, "user"), !is.null(new_chat$user_id))
  validate_message_content(msg$content)
  msg$content <- normalize_db_visible_value(msg$content)
  msg$type <- normalize_db_technical_value(msg$type)

  # İşlem-güvenli bağlantı: havuz aktifse gerçek bağlantı ödünç alınır (havuz
  # nesnesi DEĞİL); havuz katmanı yoksa (izole test) doğrudan bağlantıya düşülür.
  use_pool_tx <- exists("db_acquire_tx_connection", mode = "function", inherits = TRUE)
  conn_info <- tryCatch(if (use_pool_tx) db_acquire_tx_connection("primary") else get_connection(),
    error = function(e) {
      class(e) <- c("mergen_connection_unavailable", class(e))
      stop(e)
    })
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

  next_order_query <- paste0(
    "SELECT ISNULL(MAX(MessageOrder), 0) + 1 AS next_order",
    if (receipt) ", COUNT(*) + 1 AS message_count" else "",
    " FROM MB_Messages WITH (UPDLOCK, HOLDLOCK) WHERE ChatID = ?"
  )

  DBI::dbBegin(conn)
  committed <- FALSE
  # after = FALSE: rollback, bağlantı iadesinden (yukarıdaki on.exit) ÖNCE
  # çalışır; havuzlu bağlantı açık işlemle iade edilmez.
  on.exit({
    if (!committed) try(DBI::dbRollback(conn), silent = TRUE)
  }, add = TRUE, after = FALSE)
  if (is.null(chat_id)) {
    chat_id <- create_new_chat_in_db(new_chat$user_id, new_chat$title, conn)
  } else if (receipt) {
    # Silme ile aynı satırı işlem bitene kadar tut; kayıp sahiplikte yazma.
    sahip <- dbGetQuery(conn, "SELECT ChatID FROM MB_Chats WITH (UPDLOCK, HOLDLOCK)
      WHERE ChatID = ? AND UserID = ? AND IsDeleted = 0", params = list(chat_id, new_chat$user_id))
    if (nrow(sahip) != 1L) stop(errorCondition("Söyleşi geçersiz.", class = "mergen_stale_prompt"))
  }
  order_info <- dbGetQuery(conn, next_order_query, params = list(chat_id))
  next_order <- as.integer(order_info$next_order[1] %||% 1L)
  # Sıra aralığı işlem sonuna kadar kilitli; başka sekme denetim ile yazma arasına giremez.
  guard <- msg$prompt_guard
  if (!is.null(guard) && (
      (!is.null(guard$message_count) && !isTRUE(order_info$message_count == guard$message_count + 1L)) ||
      !chat_prompt_is_current(chat_id, guard$user_id, guard$message_id, conn = conn))) {
    stop(errorCondition("Son istem değişti. Söyleşiyi yeniden açın.", class = "mergen_stale_prompt"))
  }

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

    # Bağlantı hatası sorgu metnini de taşıyabilir. Sütun adı tek başına kanıt değildir.
    yalnizca_sema_uyumsuzlugu <- grepl("ReasoningContent", hata, ignore.case = TRUE) &&
      grepl("42S22|Invalid column name|unknown column|no such column|has no column named|geçersiz sütun adı",
            hata, ignore.case = TRUE)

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
  if (receipt) return(list(chat_id = chat_id, db_id = message_id, message_count = as.integer(order_info$message_count[1]),
                           last_message_timestamp = as.POSIXct(ts, tz = "Europe/Istanbul")))
  message_id
}

# Safe message saving with fallback logging
save_message_safely <- function(chat_id, message, user_id = NULL) {
  tryCatch({
    save_message_to_db(chat_id, message)
  }, error = function(e) {
    if (inherits(e, "mergen_stale_prompt")) stop(e)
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
    if (inherits(e, "mergen_connection_unavailable") && identical(message$type, "user")) stop(e)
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

  kilit <- mergen_chat_mutation_lock(user_param, exclusive = TRUE)
  on.exit(filelock::unlock(kilit$lock))
  conn_info <- get_connection()
  conn <- conn_info$conn
  on.exit(release_connection(conn_info), add = TRUE, after = FALSE)
  query <- "UPDATE MB_Chats WITH (NOWAIT) SET IsDeleted = 1 WHERE UserID = ?"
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