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

# Yolları SQL karşılaştırmaz. Sahipliği doğrulanmış kayıt kimlikleri tek
# parametrede taşınır; küçük kümelerde de parametre sayısı sabittir.
.cc_db_sessions_resumable_clause <- function(eligible_session_ids = NULL, sqlite_yolu = FALSE) {
  cli <- "s.ClaudeCliSessionID IS NOT NULL AND LTRIM(RTRIM(s.ClaudeCliSessionID)) <> ''"
  if (is.null(eligible_session_ids)) return(list(sql = cli, params = list()))
  ids <- unique(as.character(eligible_session_ids))
  if (!length(ids)) return(list(sql = "1 = 0", params = list()))
  stopifnot(!anyNA(ids), all(grepl("^[1-9][0-9]*$", ids)))
  # SQL Server 120 düzeyinde de çalışan, yalnız ondalık kimlik içeren tek parametre.
  if (sqlite_yolu) {
    kaynak <- "SELECT value FROM json_each(?)"
    veri <- as.character(jsonlite::toJSON(ids))
  } else {
    kaynak <- paste("SELECT n.i.value('(text())[1]', 'bigint')",
      "FROM (SELECT CAST(CAST(? AS nvarchar(max)) AS xml) AS belge) x",
      "CROSS APPLY x.belge.nodes('/r/i') AS n(i)")
    veri <- paste0("<r>", paste0("<i>", ids, "</i>", collapse = ""), "</r>")
  }
  list(sql = paste0(cli, " AND s.ClaudeSessionRecordID IN (", kaynak, ")"), params = list(veri))
}

# Sayaç için yalnız aramayla eşleşen, arşiv dışındaki CLI adaylarını oku.
.cc_db_session_candidates_query <- function(uid, query, model, sabitle = FALSE) {
  arama <- .cc_db_sessions_search_where(query, model)
  kosul <- c("s.UserID = ?", "s.IsDeleted = 0", .cc_db_sessions_resumable_clause()$sql, arama$where)
  list(sql = paste(
    "SELECT CAST(s.ClaudeSessionRecordID AS varchar(20)) AS ClaudeSessionRecordID,",
    "s.ClaudeCliSessionID, s.SourceWorkdir, s.Workdir, s.RuntimeWorkdir",
    "FROM MB_ClaudeCode_Sessions s", if (sabitle) "WITH (REPEATABLEREAD)" else "",
    "WHERE", paste(kosul, collapse = " AND "), "ORDER BY s.ClaudeSessionRecordID"
  ), params = c(list(uid), arama$params))
}

# Durum sekmelerinin sayılarını tek toplu sorguyla üretir. Sekme anlamları
# liste süzgeçleriyle aynıdır: Tümü arşivi de kapsar; devam edilebilir ve
# başarısız yalnız arşivlenmemiş oturumları sayar.
.cc_db_sessions_count_query <- function(user_id, query, model, sqlite_yolu = FALSE,
                                        eligible_session_ids = NULL) {
  arama <- .cc_db_sessions_search_where(query, model)
  devam <- .cc_db_sessions_resumable_clause(eligible_session_ids, sqlite_yolu)
  where <- c("s.UserID = ?", arama$where)

  sql <- paste(
    "SELECT",
    "  COUNT(*) AS Tumu,",
    "  SUM(Devam) AS DevamEdilebilir,",
    "  SUM(CASE WHEN s.IsDeleted = 0 AND s.Status = 'failed' THEN 1 ELSE 0 END) AS Basarisiz,",
    "  SUM(CASE WHEN s.IsDeleted = 1 THEN 1 ELSE 0 END) AS Arsiv",
    "FROM (SELECT s.IsDeleted, s.Status, CASE WHEN s.IsDeleted = 0 AND (", devam$sql,
    ") THEN 1 ELSE 0 END AS Devam FROM MB_ClaudeCode_Sessions s",
    "WHERE", paste(where, collapse = " AND "), ") s"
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
                                       eligible_session_ids = NULL,
                                       with_counts = FALSE) {
  where <- c("s.UserID = ?")
  params <- list(user_id)

  # Arşiv görünümü süzgeci LIMIT'ten ÖNCE, SQL tarafında uygulanmalıdır; aksi
  # halde ilk N satır arşivsizse arşivlenmiş oturumlar hiç listelenmiyordu.
  if (isTRUE(with_counts)) {
    include_deleted <- TRUE
  } else if (isTRUE(only_deleted)) {
    where <- c(where, "s.IsDeleted = 1")
  } else if (!isTRUE(include_deleted)) {
    where <- c(where, "s.IsDeleted = 0")
  }

  arama <- .cc_db_sessions_search_where(query, model)
  where <- c(where, arama$where)
  params <- c(params, arama$params)

  if (!with_counts && !is.null(status) && nzchar(as.character(status)[1])) {
    if (identical(as.character(status)[1], "resumable")) {
      devam <- .cc_db_sessions_resumable_clause(eligible_session_ids, sqlite_yolu)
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

  kaynak <- paste("MB_ClaudeCode_Sessions s WHERE", paste(where, collapse = " AND "))
  ek <- ""
  if (with_counts) {
    # Önce aynı satır kümesi üzerinde say, sonra seçilen sekmeyi öne al.
    # Boş sekmede de ilk satır sayaçları taşır; eşleşmeyen kartlar gösterilmez.
    devam <- .cc_db_sessions_resumable_clause(eligible_session_ids, sqlite_yolu)
    durum <- as.character(status %||% "")[1]
    durum_param <- list()
    uygun <- if (identical(durum, "resumable")) {
      "s.Devam = 1"
    } else if (identical(durum, "archived") || only_deleted) {
      "s.IsDeleted = 1"
    } else if (nzchar(durum)) {
      durum_param <- list(durum)
      "s.IsDeleted = 0 AND s.Status = ?"
    } else {
      "1 = 1"
    }
    kaynak <- paste("(SELECT s.*, CASE WHEN s.IsDeleted = 0 AND (", devam$sql,
                    ") THEN 1 ELSE 0 END AS Devam FROM", kaynak, ") s")
    params <- c(durum_param, devam$params, params)
    # Son aday okumasından sonra eklenen CLI kaydını sayfa dışında da fark et.
    ek <- paste("SUM(CASE WHEN s.IsDeleted = 0 AND", .cc_db_sessions_resumable_clause()$sql,
                "THEN 1 ELSE 0 END) OVER () AS AdaySayisi,",
                "s.Devam, CASE WHEN", uygun, "THEN 1 ELSE 0 END AS Eslesme,",
                "COUNT(*) OVER () AS Tumu, SUM(s.Devam) OVER () AS DevamEdilebilir,",
                "SUM(CASE WHEN s.IsDeleted = 0 AND s.Status = 'failed' THEN 1 ELSE 0 END) OVER () AS Basarisiz,",
                "SUM(CASE WHEN s.IsDeleted = 1 THEN 1 ELSE 0 END) OVER () AS Arsiv,")
    order_by <- paste("Eslesme DESC,", order_by)
  }
  if (!with_counts && !is.null(eligible_session_ids)) {
    # Sayım hatasında da aynı arşiv ve CLI koşulları geçerli.
    devam <- .cc_db_sessions_resumable_clause(eligible_session_ids, sqlite_yolu)
    ek <- paste("CASE WHEN s.IsDeleted = 0 AND (", devam$sql, ") THEN 1 ELSE 0 END AS Devam,")
    params <- c(devam$params, params)
  }
  limit_sql <- if (isTRUE(sqlite_yolu)) {
    "LIMIT ?"
  } else {
    "OFFSET 0 ROWS FETCH NEXT ? ROWS ONLY"
  }
  params <- c(params, list(as.integer(limit)))

  sql <- paste(
    "SELECT", ek,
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
    "      AND r.GeneratedDownloadsJson <> '[]') AS RunsWithFiles",
    # Eski doğrudan çağrı sözleşmesi korunur. Kartlar istem metnini kullanmaz.
    if (is.null(eligible_session_ids)) paste(
    ", (SELECT r.Prompt FROM MB_ClaudeCode_Runs r",
    "    WHERE r.ClaudeSessionRecordID = s.ClaudeSessionRecordID",
    "      AND r.RunOrder = (SELECT MAX(r2.RunOrder) FROM MB_ClaudeCode_Runs r2",
    "                         WHERE r2.ClaudeSessionRecordID = s.ClaudeSessionRecordID)",
    "  ) AS LastPrompt") else "",
    "FROM", kaynak,
    "ORDER BY", order_by, ", s.ClaudeSessionRecordID DESC",
    limit_sql
  )

  list(sql = sql, params = params)
}
