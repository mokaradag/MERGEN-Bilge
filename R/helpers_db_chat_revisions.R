# Kayıtlı söyleşi düzenleme dalları ve mevcut istemin yeniden kullanımı.

# Başka bir sekmede yeni bir istem eklenmişse eski isteme yanıt ekleme.
chat_prompt_is_current <- function(chat_id, user_id, message_id, conn = NULL, first_response = FALSE) {
  ids <- vapply(list(chat_id, user_id, message_id), mergen_canonical_user_id, integer(1))
  if (any(ids <= 0L)) return(FALSE)
  if (is.null(conn)) {
    conn_info <- get_connection()
    on.exit(release_connection(conn_info))
    conn <- conn_info$conn
  }
  # Tanı satırı yanıt değildir. Açık yeniden deneme önceki yanıtı geçebilir.
  turler <- if (isTRUE(first_response)) "('user','ai','assistant')" else "('user')"
  row <- dbGetQuery(conn, paste0("
    SELECT m.MessageID FROM MB_Chats c
    JOIN MB_Messages m ON m.ChatID = c.ChatID
    WHERE c.ChatID = ? AND c.UserID = ? AND c.IsDeleted = 0
      AND m.MessageID = ? AND m.MessageType = 'user' AND m.MessageOrder IS NOT NULL
      AND NOT EXISTS (
        SELECT 1 FROM MB_Messages n
        WHERE n.ChatID = m.ChatID AND n.MessageType IN ", turler, "
          AND (n.MessageOrder > m.MessageOrder
               OR (n.MessageOrder = m.MessageOrder AND n.MessageID > m.MessageID))
      )
  "), params = as.list(ids))
  nrow(row) == 1L
}

# Dalın görselleri özgün söyleşi silindikten sonra da ayrı dizinde kalır.
chat_link_branch_images <- function(conn, chat_id, user_id, created) {
  rows <- dbGetQuery(conn, "
    SELECT MessageID, LEFT(MessageContent, CHARINDEX(']', MessageContent)) AS Marker
    FROM MB_Messages WHERE ChatID = ? AND MessageType IN ('ai', 'assistant')
      AND MessageContent LIKE '%\\[%]%' ESCAPE '\\'
  ", params = list(chat_id))
  owner <- file.path("user_images", as.character(user_id))
  target <- file.path(owner, as.character(chat_id))
  for (i in seq_len(nrow(rows))) {
    marker <- trimws(normalize_db_read_visible_value(rows$Marker[i], repair_mojibake = TRUE))
    if (is.na(marker) || !startsWith(marker, "[GÖRSEL:") || !endsWith(marker, "]")) next
    path <- substr(marker, 9L, nchar(marker) - 1L)
    source <- db_message_resolve_image_path(path, user_id)
    if (is.null(source)) next
    source <- normalizePath(source, winslash = "/", mustWork = TRUE)
    ext <- tolower(tools::file_ext(source))
    if (!(ext %in% c("png", "jpg", "jpeg", "webp", "gif", "bmp")) ||
        !utils::file_test("-f", source) || !mergen_path_inside_root(source, owner)) {
      stop("Görsel dal için doğrulanamadı.", call. = FALSE)
    }
    if (is.null(created$dir)) {
      expected <- file.path(normalizePath("user_images", winslash = "/", mustWork = TRUE), as.character(user_id))
      if (!identical(normalizePath(owner, winslash = "/", mustWork = TRUE), expected) ||
          !mergen_path_inside_root(target, owner) || !dir.create(target, showWarnings = FALSE)) {
        stop("Dalın görsel dizini oluşturulamadı.", call. = FALSE)
      }
      created$dir <- target
    }
    dest <- file.path(target, paste0("gorsel_", rows$MessageID[i], ".", ext))
    if (!mergen_path_inside_root(dest, owner) || file.exists(dest)) {
      stop("Dalın hedef görsel yolu doğrulanamadı.", call. = FALSE)
    }
    created$files <- c(created$files, dest)
    if (!isTRUE(suppressWarnings(file.link(source, dest))) &&
        !isTRUE(suppressWarnings(file.copy(source, dest, overwrite = FALSE)))) {
      stop("Görsel yeni söyleşiye aktarılamadı.", call. = FALSE)
    }
    dbExecute(conn, "UPDATE MB_Messages SET MessageContent = STUFF(MessageContent, 1, CHARINDEX(']', MessageContent), ?) WHERE MessageID = ? AND ChatID = ?",
              params = normalize_db_params(list(paste0("[GÖRSEL:", dest, "]"), rows$MessageID[i], chat_id)))
  }
}

# Düzenleme yeni bir söyleşi açar. Özgün satırlar taşınmaz/silinmez:
# geri bildirim ve kullanım kayıtları özgün mesaj kimlikleriyle kalır.
fork_chat_at_edited_prompt <- function(chat_id, user_id, message_id, content, title) {
  ids <- vapply(list(chat_id, user_id, message_id), mergen_canonical_user_id, integer(1))
  if (any(ids <= 0L)) return(NULL)
  validate_chat_title(title)
  validate_message_content(content)
  if (mergen_user_prompt_too_long(content)) {
    stop("Mesaj çok uzun. Lütfen 20.000 karakterle sınırlayın.", call. = FALSE)
  }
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
    SELECT ?, MessageContent, MessageType, MessageTimestamp, ROW_NUMBER() OVER (ORDER BY MessageOrder, MessageID)", reasoning_sql, "
    FROM MB_Messages
    WHERE ChatID = ? AND (MessageOrder IS NULL OR MessageOrder < ? OR (MessageOrder = ? AND MessageID < ?))
  "), params = list(new_chat_id, ids[1], anchor$MessageOrder[1], anchor$MessageOrder[1], ids[3]))

  created <- new.env(parent = emptyenv())
  on.exit(if (!committed && !is.null(created$dir)) {
    if (length(created$files)) unlink(created$files)
    if (!length(list.files(created$dir, all.files = TRUE, no.. = TRUE))) unlink(created$dir, recursive = TRUE)
  }, add = TRUE)
  chat_link_branch_images(conn, new_chat_id, ids[2], created)

  # Yeni istem yeniden numaralanan geçmişin sonuna eklenir.
  new_prompt <- dbGetQuery(conn, "
    INSERT INTO MB_Messages
      (ChatID, MessageContent, MessageType, MessageTimestamp, MessageOrder)
    OUTPUT INSERTED.MessageID AS MessageID
    SELECT ?, ?, 'user', ?, COALESCE(MAX(MessageOrder), 0) + 1 FROM MB_Messages WHERE ChatID = ?
  ", params = normalize_db_params(list(
    new_chat_id, content,
    format(Sys.time(), "%Y-%m-%d %H:%M:%S", tz = "Europe/Istanbul"),
    new_chat_id
  )))
  prompt_id <- mergen_canonical_user_id(new_prompt$MessageID[1])
  if (prompt_id <= 0L) stop("Edited prompt creation failed.", call. = FALSE)
  assert_mb_message_visible_encoding_clean(conn, prompt_id, expected_content = content,
                                           reasoning_column_absent = !reasoning)
  DBI::dbCommit(conn)
  committed <- TRUE
  list(chat_id = new_chat_id, prompt_id = prompt_id, yerel_olusturuldu = as.numeric(Sys.time()))
}
