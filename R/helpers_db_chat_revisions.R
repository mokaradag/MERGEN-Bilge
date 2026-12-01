# Kayıtlı söyleşi düzenleme dalları ve mevcut istemin yeniden kullanımı.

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
