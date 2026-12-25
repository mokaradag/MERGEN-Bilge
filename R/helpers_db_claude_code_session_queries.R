# ==============================================================================
# Dosya Yolu: R/helpers_db_claude_code_session_queries.R
# Açıklama: Bilge Yolaç kalıcı oturum katmanının SAF yardımcıları: oturum
#           başlığı üretimi, ham stream metni boyut sınırı, güvenli JSON
#           serileştirme ve kullanıcı-izole liste sorgusu üretici.
#
#           Bu dosya DB bağlantısı AÇMAZ; yalnızca metin/SQL üretir. DB
#           orkestrasyonu R/helpers_db_claude_code_sessions.R içindedir ve
#           bu dosyadan SONRA yüklenir (source manifest sözleşmesi).
# ==============================================================================

#' İlk prompttan okunabilir bir oturum başlığı üretir (saf fonksiyon).
cc_db_generate_session_title <- function(prompt,
                                         fallback_time = Sys.time(),
                                         max_chars = 80L) {
  text <- tryCatch(as.character(prompt %||% "")[1], error = function(e) "")
  if (is.na(text)) text <- ""

  # Tek satıra indir, ardışık boşlukları sadeleştir.
  text <- gsub("[\r\n\t]+", " ", text)
  text <- trimws(gsub("\\s+", " ", text))

  if (!nzchar(text)) {
    return(paste("Bilge Yolaç Oturumu", format(fallback_time, "%d.%m.%Y %H:%M")))
  }

  max_chars <- max(as.integer(max_chars %||% 80L), 20L)

  if (nchar(text) > max_chars) {
    text <- paste0(substr(text, 1L, max_chars - 3L), "...")
  }

  text
}

#' Ham stream-json metnini boyut sınırına indirir (saf fonksiyon).
#'
#' Taşan içerik açık bir kesme işaretiyle sonlandırılır; böylece kalıcı
#' kayıtta kesme durumu her zaman görünür kalır.
#'
#' @return list(text = <sınırlı metin veya NULL>, truncated = TRUE/FALSE)
cc_db_truncate_raw_stream <- function(raw_text, max_chars = NULL) {
  if (is.null(raw_text) || !length(raw_text)) {
    return(list(text = NULL, truncated = FALSE))
  }

  text <- paste(as.character(raw_text), collapse = "\n")
  if (!nzchar(text)) {
    return(list(text = NULL, truncated = FALSE))
  }

  if (is.null(max_chars)) {
    max_chars <- getOption("mergen.claude_code.raw_stream_max_chars", 400000L)
  }
  max_chars <- max(as.integer(max_chars), 1000L)

  if (nchar(text) <= max_chars) {
    return(list(text = text, truncated = FALSE))
  }

  marker <- "\n[[MERGEN-RAW-STREAM-TRUNCATED]]"
  list(
    text = paste0(substr(text, 1L, max_chars - nchar(marker)), marker),
    truncated = TRUE
  )
}

# Liste/metadata değerlerini güvenli JSON metnine çevirir. Başarısızlıkta
# boş JSON döner; persist yolu asla bu yüzden kırılmaz.
.cc_db_sessions_json <- function(x, empty = "[]") {
  if (is.null(x) || length(x) == 0L) {
    return(empty)
  }

  tryCatch(
    as.character(jsonlite::toJSON(x, auto_unbox = TRUE, null = "null")),
    error = function(e) empty
  )
}

# Arama metni ve model süzgecini liste ile sayım sorgularında ortak üretir.
.cc_db_sessions_search_where <- function(query, model) {
  where <- character(0)
  params <- list()

  if (nzchar(trimws(as.character(query)[1]), keepNA = TRUE) %in% TRUE) {
    aranan <- paste0("%", trimws(as.character(query)[1]), "%")
    where <- c(where, "(s.SessionTitle LIKE ? OR s.Workdir LIKE ? OR s.SourceWorkdir LIKE ?)")
    params <- c(params, list(aranan, aranan, aranan))
  }

  if (nzchar(as.character(model)[1], keepNA = TRUE) %in% TRUE) {
    where <- c(where, "(s.ModelUsed = ? OR s.RuntimeModel = ?)")
    params <- c(params, list(as.character(model)[1], as.character(model)[1]))
  }

  list(where = where, params = params)
}

# Devam edilebilirlik SQL koşulunu üretir. `eligible_runtime_dirs` verildiğinde
# yalnızca mevcut uygulama sürecine ait (veya doğrudan/runtime'sız) kayıtlar
# devam edilebilir sayılır; başka sürecin çalışma alanı elenir.
.cc_db_sessions_resumable_clause <- function(eligible_runtime_dirs = NULL) {
  base_sql <- "s.ClaudeCliSessionID IS NOT NULL AND s.ClaudeCliSessionID <> ''"
  if (is.null(eligible_runtime_dirs)) {
    return(list(sql = base_sql, params = list()))
  }
  norm <- unique(tolower(sub(
    "/+$", "",
    gsub("\\", "/", as.character(eligible_runtime_dirs), fixed = TRUE)
  )))
  norm <- norm[nzchar(norm)]
  if (!length(norm)) {
    return(list(
      sql = paste0(base_sql, " AND (s.RuntimeWorkdir IS NULL OR s.RuntimeWorkdir = '')"),
      params = list()
    ))
  }
  yer_tutucu <- paste(rep("?", length(norm)), collapse = ", ")
  list(
    sql = paste0(
      base_sql,
      " AND (s.RuntimeWorkdir IS NULL OR s.RuntimeWorkdir = '' OR LOWER(REPLACE(s.RuntimeWorkdir, '\\', '/')) IN (",
      yer_tutucu, "))"
    ),
    params = as.list(norm)
  )
}

# Durum sekmelerinin sayılarını tek toplu sorguyla üretir. Sekme anlamları
# liste süzgeçleriyle aynıdır: Tümü arşivi de kapsar; devam edilebilir ve
# başarısız yalnız arşivlenmemiş oturumları sayar.
.cc_db_sessions_count_query <- function(user_id, query, model, sqlite_yolu = FALSE,
                                        eligible_runtime_dirs = NULL) {
  arama <- .cc_db_sessions_search_where(query, model)
  devam <- .cc_db_sessions_resumable_clause(eligible_runtime_dirs)
  where <- c("s.UserID = ?", arama$where)

  sql <- paste(
    "SELECT",
    "  COUNT(*) AS Tumu,",
    "  SUM(CASE WHEN s.IsDeleted = 0 AND (", devam$sql, ") THEN 1 ELSE 0 END) AS DevamEdilebilir,",
    "  SUM(CASE WHEN s.IsDeleted = 0 AND s.Status = 'failed' THEN 1 ELSE 0 END) AS Basarisiz,",
    "  SUM(CASE WHEN s.IsDeleted = 1 THEN 1 ELSE 0 END) AS Arsiv",
    "FROM MB_ClaudeCode_Sessions s",
    "WHERE", paste(where, collapse = " AND ")
  )

  list(sql = sql, params = c(devam$params, list(user_id), arama$params))
}

# Kullanıcı bazlı oturum listeleme sorgusunu ve parametrelerini üretir.
# Güvenlik filtresi (UserID + IsDeleted) burada tek noktadan uygulanır.
# sqlite_yolu YALNIZCA çevrimdışı testlerde TRUE olur; üretim T-SQL kalır.
.cc_db_sessions_list_query <- function(user_id,
                                       limit,
                                       include_deleted,
                                       query,
                                       status,
                                       model,
                                       workdir,
                                       date_from,
                                       date_to,
                                       sort,
                                       sqlite_yolu,
                                       only_deleted = FALSE,
                                       eligible_runtime_dirs = NULL) {
  where <- c("s.UserID = ?")
  params <- list(user_id)

  # Arşiv görünümü süzgeci LIMIT'ten ÖNCE, SQL tarafında uygulanmalıdır; aksi
  # halde ilk N satır arşivsizse arşivlenmiş oturumlar hiç listelenmiyordu.
  if (isTRUE(only_deleted)) {
    where <- c(where, "s.IsDeleted = 1")
  } else if (!isTRUE(include_deleted)) {
    where <- c(where, "s.IsDeleted = 0")
  }

  arama <- .cc_db_sessions_search_where(query, model)
  where <- c(where, arama$where)
  params <- c(params, arama$params)

  if (!is.null(status) && nzchar(as.character(status)[1])) {
    if (identical(as.character(status)[1], "resumable")) {
      devam <- .cc_db_sessions_resumable_clause(eligible_runtime_dirs)
      where <- c(where, paste0("(", devam$sql, ")"))
      params <- c(params, devam$params)
    } else {
      where <- c(where, "s.Status = ?")
      params <- c(params, list(as.character(status)[1]))
    }
  }

  if (!is.null(workdir) && nzchar(as.character(workdir)[1])) {
    hedef <- paste0("%", as.character(workdir)[1], "%")
    where <- c(where, "(s.Workdir LIKE ? OR s.SourceWorkdir LIKE ?)")
    params <- c(params, list(hedef, hedef))
  }

  if (!is.null(date_from) && nzchar(as.character(date_from)[1])) {
    where <- c(where, "COALESCE(s.LastRunAt, s.CreatedAt) >= ?")
    params <- c(params, list(as.character(date_from)[1]))
  }

  if (!is.null(date_to) && nzchar(as.character(date_to)[1])) {
    where <- c(where, "COALESCE(s.LastRunAt, s.CreatedAt) <= ?")
    params <- c(params, list(paste0(as.character(date_to)[1], " 23:59:59")))
  }

  order_by <- switch(
    as.character(sort %||% "last_activity")[1],
    "created" = "s.CreatedAt DESC",
    "run_count" = "RunCount DESC, COALESCE(s.LastRunAt, s.CreatedAt) DESC",
    "COALESCE(s.LastRunAt, s.CreatedAt) DESC"
  )

  limit_sql <- if (isTRUE(sqlite_yolu)) {
    "LIMIT ?"
  } else {
    "OFFSET 0 ROWS FETCH NEXT ? ROWS ONLY"
  }
  params <- c(params, list(as.integer(limit)))

  sql <- paste(
    "SELECT",
    "  s.ClaudeSessionRecordID, s.UserID, s.ClaudeCliSessionID, s.SessionTitle,",
    "  s.Workdir, s.SourceWorkdir, s.RuntimeWorkdir, s.ModelUsed, s.RuntimeModel,",
    "  s.CharacterID, s.Status, s.CreatedAt, s.LastRunAt, s.IsDeleted,",
    "  (SELECT COUNT(*) FROM MB_ClaudeCode_Runs r",
    "    WHERE r.ClaudeSessionRecordID = s.ClaudeSessionRecordID) AS RunCount,",
    "  (SELECT COUNT(*) FROM MB_ClaudeCode_Runs r",
    "    WHERE r.ClaudeSessionRecordID = s.ClaudeSessionRecordID",
    "      AND r.Status = 'failed') AS FailedRunCount,",
    "  (SELECT COUNT(*) FROM MB_ClaudeCode_Runs r",
    "    WHERE r.ClaudeSessionRecordID = s.ClaudeSessionRecordID",
    "      AND r.GeneratedDownloadsJson IS NOT NULL",
    "      AND r.GeneratedDownloadsJson <> ''",
    "      AND r.GeneratedDownloadsJson <> '[]') AS RunsWithFiles,",
    "  (SELECT r.Prompt FROM MB_ClaudeCode_Runs r",
    "    WHERE r.ClaudeSessionRecordID = s.ClaudeSessionRecordID",
    "      AND r.RunOrder = (SELECT MAX(r2.RunOrder) FROM MB_ClaudeCode_Runs r2",
    "                         WHERE r2.ClaudeSessionRecordID = s.ClaudeSessionRecordID)",
    "  ) AS LastPrompt",
    "FROM MB_ClaudeCode_Sessions s",
    "WHERE", paste(where, collapse = " AND "),
    "ORDER BY", order_by,
    limit_sql
  )

  list(sql = sql, params = params)
}
