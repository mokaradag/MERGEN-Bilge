# ==============================================================================
# Dosya Yolu: R/helpers_llm_true_streaming_task.R
# Açıklama: Gerçek SSE işçi görev kapanışı fabrikası ve açılış ısıtması.
#           Kapanışın gövdesi ve ortam şekli her istekte birebir aynıdır;
#           böylece otomatik bağımlılık taraması önbelleği açılışta ısıtılan
#           kayıtla eşleşir ve ilk istem ~3 sn'lik taramayı olay döngüsünde
#           ödemez. helpers_llm_true_streaming_worker.R (globals sözleşmesi)
#           bütçesini korumak için ayrı dosyadadır; ondan SONRA yüklenir.
# ==============================================================================

mergen_true_streaming_task_fn <- function(chat_history_for_sse, settings_for_sse,
                                          stream_file_for_sse, stop_file_for_sse) {
  # Argümanlar hemen değerlendirilir: kapanış çağıranın çerçevesine bağlı
  # tembel argüman (promise) taşımaz; serileştirilen yük yalnızca veridir.
  force(chat_history_for_sse)
  force(settings_for_sse)
  force(stream_file_for_sse)
  force(stop_file_for_sse)
  function() {
    call_local_llm_sse_worker(
      chat_history = chat_history_for_sse,
      current_settings = settings_for_sse,
      stream_file = stream_file_for_sse,
      stop_file = stop_file_for_sse
    )
  }
}

# Açılışta (oturumlar gelmeden) gerçek SSE görevinin bağımlılık taramasını ısıtır.
# Sonuç YALNIZCA önbellek kaydı gerçekten oluştuysa TRUE'dur: tarama başarılı
# olsa da kayıt reddedilebilir (ör. sağlayıcısı olmayan bağımlılık); bu durumda
# ilk istem taramayı olay döngüsünde yeniden yapacağı için ısıtma başarısızdır.
mergen_true_streaming_warm_dependencies <- function() {
  if (!exists("worker_monitor_auto_globals", mode = "function", inherits = TRUE)) {
    return(invisible(FALSE))
  }
  gorev <- mergen_true_streaming_task_fn(list(), list(), "", "")
  globaller <- mergen_true_streaming_worker_globals(list(), list(), "", "")
  sonuc <- worker_monitor_auto_globals("llm_true_streaming", gorev, globaller)
  if (!isTRUE(sonuc$ok) || !exists("worker_monitor_dep_cache_get", mode = "function", inherits = TRUE)) {
    return(invisible(FALSE))
  }
  invisible(!is.null(worker_monitor_dep_cache_get("llm_true_streaming", gorev, globaller)))
}

# Yazı işçisi canlı havuz, oturum, model ayarları veya sohbet geçmişi almaz.
# Yalnızca tek yazının verisi ve manifestteki DB yardımcıları taşınır.
mergen_stream_write <- function(session, user_id, chat_id, message, title = NULL,
                                prompt_id = NULL, usage = NULL) {
  stopifnot(mergen_canonical_user_id(user_id) > 0L)
  dosyalar <- c(source_manifest_sections$foundation, source_manifest_sections$database)
  gerekli <- c("utils_common.R", "utils_text_encoding.R", "helpers_db_unicode_escape.R",
               "helpers_db_encoding.R", "helpers_db_connection.R", "helpers_db_pool.R",
               "helpers_db_validation.R", "helpers_db_chat_mutations.R",
               "helpers_db_chat_revisions.R", "helpers_db_feedback.R")
  yollar <- dosyalar[basename(dosyalar) %in% gerekli]
  stopifnot(identical(unname(basename(yollar)), gerekli))
  alanlar <- c("content", "type", "reasoning_content", "prompt_guard")
  veri <- list(user_id = user_id, chat_id = chat_id, title = title, prompt_id = prompt_id,
               message = message[intersect(names(message), alanlar)], usage = usage)
  # Gönderim bu yazıyı bekler. Uzun dosya alımıyla aynı yuvaya
  # kilitlenmemesi için sınırlı etkileşimli şeritte çalışır.
  yeni <- is.null(chat_id)
  oturum <- session$userData
  nesil <- oturum$saved_chats_temizleme_nesli
  tracked_future_promise(
    task_fn = function() {
      options(mergen.db.client_encoding = encoding, mergen.db.name_encoding = name_encoding)
      db <- new.env(parent = globalenv())
      for (path in paths) safe_source(path, envir = db)
      msg <- record$message
      kullanim_yazildi <- TRUE
      if (!is.null(record$usage)) {
        stopifnot(db$mergen_canonical_user_id(record$prompt_id) > 0L)
        msg$prompt_guard <- list(user_id = record$user_id, message_id = record$prompt_id)
        # Yanıt yazısı reddedilse de tamamlanmış model çağrısını say.
        kullanim_yazildi <- tryCatch({
          db$log_ai_usage(record$chat_id, record$prompt_id, record$user_id, record$usage$model,
                          record$usage$duration, record$usage$success)
          TRUE
        }, error = function(e) FALSE)
      }
      sonuc <- db$save_message_to_db(record$chat_id, msg, new_chat = record[c("user_id", "title")],
                                      receipt = TRUE)
      sonuc$kullanim_yazildi <- kullanim_yazildi
      sonuc
    },
    task_type = "chat_persistence", session_token = session$token,
    dependency_mode = "explicit", packages = c("DBI", "logger"),
    globals = list(record = veri, safe_source = safe_source, paths = file.path(getwd(), yollar),
                   encoding = .DEFAULT_DB_CLIENT_ENCODING, name_encoding = .DEFAULT_DB_NAME_ENCODING),
    cancel_check = function() !yeni || identical(nesil, oturum$saved_chats_temizleme_nesli),
    execution_timeout = 90, queue_timeout = 60
  )
}

# Yalnız kaydın sahibi olan mesajı güncelle; liste konumu kimlik değildir.
# Başka bir söyleşiye geçildiyse etkin transkripte hiç dokunma.
mergen_stream_record_write <- function(ctx, stream, message, result, prompt = FALSE) {
  if (!isTRUE(stream$owner_guard())) return(invisible(NULL))
  session <- ctx$session
  values <- ctx$values
  key <- as.character(result$chat_id)
  if (key %in% session$userData$saved_chats_silinenler) return(invisible(NULL))
  current <- mergen_stream_request_current(ctx, stream, completed = TRUE)
  # Başka bir söyleşinin silinmesi, henüz kimliği alınmamış ilk istemi
  # geçersiz kılmaz. Tekil silmeler yukarıda kimlikle denetlenir.
  if (!identical(stream$clear_generation, session$userData$saved_chats_temizleme_nesli)) return(invisible(NULL))
  message$db_id <- result$db_id
  if (current) {
    idx <- which(vapply(values$messages, function(m) identical(m$id, message$id), logical(1)))
    if (length(idx) != 1L) return(invisible(NULL))
    if (prompt) {
      stream$chat_id <- values$current_chat_id <- result$chat_id
      stream$user_prompt_db_id <- result$db_id
    }
    values$messages[[idx]]$db_id <- result$db_id
    message <- values$messages[[idx]]
  }
  entry <- values$saved_chats[[key]]
  if (!current && !is.null(entry)) {
    # Arada A -> B -> A yapılmış veya tam liste okunmuş olabilir. Eski
    # transkripti eklemek yerine bir sonraki açılışta DB ile uzlaştır.
    entry$transkript_yenile <- TRUE
    entry$message_count <- max(entry$message_count %||% 0L, result$message_count %||% 0L)
    zaman <- result$last_message_timestamp
    onceki <- mergen_chat_activity_seconds(entry$last_message_timestamp %||% entry$timestamp)
    if (!is.null(zaman) && (is.na(onceki) || as.numeric(zaman) > onceki)) {
      entry$last_message_timestamp <- zaman
    }
    values$saved_chats[[key]] <- entry
  } else {
    chat_store_message_in_saved_chats(values, message, result$chat_id, ctx$pending_chat_title)
  }
  if (!current && isTRUE(values$show_welcome) && is.function(session$userData$refresh_recent_chats)) {
    session$userData$refresh_recent_chats(values$saved_chats)
  }
  invisible(NULL)
}

# Hızlı akışta ertelenen istem tek kez yazılır. Sonlandırma aynı sözü
# bekler; ikinci bir sohbet veya ikinci bir istem oluşturmaz.
mergen_stream_prompt_write <- function(ctx, stream) {
  if (!is.null(stream$prompt_write)) return(stream$prompt_write)
  if (!is.null(stream$user_prompt_db_id) || is.null(stream$user_prompt_id)) {
    return(promises::promise_resolve(list(chat_id = stream$chat_id, db_id = stream$user_prompt_db_id)))
  }
  prompt <- ctx$user_prompt_msg
  nesil <- ctx$session$userData$saved_chats_temizleme_nesli
  work <- tryCatch(mergen_stream_write(ctx$session, ctx$current_user_id, stream$chat_id,
                                       prompt, title = ctx$pending_chat_title),
                   error = function(e) promises::promise_reject(e))
  stream$prompt_write <- promises::then(work, function(result) {
    shiny::isolate(mergen_stream_record_write(ctx, stream, prompt, result, prompt = TRUE))
    result
  }, onRejected = function(e) {
    if (!identical(nesil, ctx$session$userData$saved_chats_temizleme_nesli)) return(NULL)
    log_warn(sprintf("[CHAT] İstem kaydı doğrulanamadı: %s", mergen_db_error_log_summary(e)))
    if (isTRUE(stream$owner_guard())) {
      showToast(ctx$session, "İstem kaydı doğrulanamadı. Yanıt kaydedilmeyecek. Ayrılmadan önce metni kopyalayın.", "error")
    }
    NULL
  })
  stream$prompt_write
}

mergen_stream_finish_write <- function(ctx, stream, message, usage, cleanup, followups) {
  force(message)
  force(usage)
  save_response <- function(prompt) {
    if (is.null(prompt)) return(NULL)
    kayit <- message
    if (!usage$success) kayit$type <- "ai_diagnostic"
    mergen_stream_write(ctx$session, ctx$current_user_id, prompt$chat_id, kayit,
                        prompt_id = prompt$db_id, usage = usage)
  }
  finish <- function(result) {
    on.exit(cleanup(), add = TRUE)
    if (is.null(result)) return(invisible(NULL))
    if (isFALSE(result$kullanim_yazildi)) log_warn("[CHAT] Yanıt kaydedildi, kullanım kaydı yazılamadı.")
    shiny::isolate({
      mergen_stream_record_write(ctx, stream, message, result)
      if (usage$success && isTRUE(stream$pk_validated) &&
          mergen_stream_may_publish(ctx, stream)) followups()
    })
    invisible(NULL)
  }
  failed <- function(e) {
    on.exit(cleanup(), add = TRUE)
    log_warn(sprintf("[CHAT] Yanıt kaydı doğrulanamadı: %s", mergen_db_error_log_summary(e)))
    if (!isTRUE(stream$owner_guard())) return(invisible(NULL))
    shiny::isolate({
      if (mergen_stream_request_current(ctx, stream)) {
        idx <- which(vapply(ctx$values$messages, function(m) identical(m$id, message$id), logical(1)))
        if (length(idx) == 1L && inherits(e, "mergen_stale_prompt")) {
          ctx$values$messages[[idx]]$bayat_istem <- TRUE
          ctx$values$messages[[idx]]$include_in_context <- FALSE
          mergen_saved_chats_mark_transcript_stale(ctx$values)
        } else if (length(idx) == 1L) {
          # Yazı doğrulanamadığında yanıtı oturumda koru, ikinci kez yazma.
          chat_store_message_in_saved_chats(ctx$values, message)
        }
      }
      showToast(ctx$session, "Yanıt kaydı doğrulanamadı. Kayıt durumunu denetleyin.", "error")
    })
    invisible(NULL)
  }
  work <- promises::then(mergen_stream_prompt_write(ctx, stream), save_response)
  promises::then(work, finish, onRejected = failed)
  invisible(NULL)
}
