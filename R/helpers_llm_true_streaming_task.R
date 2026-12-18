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
  oturum <- session$userData
  nesil <- oturum$saved_chats_temizleme_nesli
  gecerli <- function() identical(nesil, oturum$saved_chats_temizleme_nesli)
  attr(gecerli, "soylesi_yazisi") <- TRUE
  belirsiz <- NULL
  if (is.null(chat_id)) {
    sahibi <- mergen_request_owner_guard(session)
    gorunum <- mergen_chat_epoch(session)
    belirsiz <- function(e) {
      if (sahibi() && gecerli() && identical(gorunum, mergen_chat_epoch(session))) showToast(session,
        "İlk istemin kaydı henüz doğrulanamadı. Ayrılmadan önce metni kopyalayın. Yeniden göndermeyin.", "warning")
    }
    attr(gecerli, "ilk_istem_sahibi") <- mergen_canonical_user_id(user_id)
    kilit <- mergen_chat_mutation_lock(user_id, exclusive = FALSE)
    # Karantinadaki işin kapanışı kilidi süreç ölümüne kadar taşır.
    birak <- function() {
      for (is in .MERGEN_CANCELLABLE_WORKERS$jobs)
        if (identical(is$current, gecerli)) return(invisible(NULL))
      filelock::unlock(kilit$lock)
    }
    on.exit(birak())
    veri$kilit <- list(path = kilit$path, pid = Sys.getpid(), start = ps::ps_create_time())
  }
  sonuc <- tracked_future_promise(
    task_fn = function() {
      # Ana süreç kaybolursa yetim iş silme sonrasında yazmaya başlayamaz.
      if (!is.null(record$kilit)) {
        sahip <- record$kilit
        ortak <- filelock::lock(sahip$path, exclusive = FALSE, timeout = 0)
        if (is.null(ortak)) stop("Söyleşi kilidi alınamadı.")
        on.exit(filelock::unlock(ortak))
        stopifnot(ps::ps_is_running(ps::ps_handle(sahip$pid, sahip$start)))
      }
      options(mergen.db.client_encoding = encoding, mergen.db.name_encoding = name_encoding)
      db <- new.env(parent = globalenv())
      for (path in paths) safe_source(path, envir = db)
      msg <- record$message
      kullanim_yazildi <- TRUE
      if (!is.null(record$usage)) {
        stopifnot(db$mergen_canonical_user_id(record$prompt_id) > 0L)
        msg$prompt_guard$user_id <- record$user_id
        msg$prompt_guard$message_id <- record$prompt_id
        # Yanıt yazısı reddedilse de tamamlanmış model çağrısını say.
        kullanim_yazildi <- tryCatch({
          db$log_ai_usage(record$chat_id, record$prompt_id, record$user_id, record$usage$model,
                          record$usage$duration, record$usage$success, prompt = TRUE) == 1L
        }, error = function(e) FALSE)
        if (is.null(record$message)) return(list(kullanim_yazildi = kullanim_yazildi))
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
    cancel_check = gecerli, on_uncertain = belirsiz,
    execution_timeout = 90, queue_timeout = 60
  )
  if (is.null(chat_id) && promises::is.promise(sonuc)) {
    sonuc <- promises::finally(sonuc, birak)
    on.exit(NULL)
  }
  sonuc
}

# Kuyruk, çalışan süreç ve henüz durduğu doğrulanmamış iş aynı defterdedir.
# Bu denetim yalnız bu Shiny sürecinin kabul ettiği işleri kapsar.
mergen_stream_creation_pending <- function(user_id) {
  uid <- mergen_canonical_user_id(user_id)
  for (job in .MERGEN_CANCELLABLE_WORKERS$jobs) {
    if (identical(attr(job$current, "ilk_istem_sahibi"), uid)) return(TRUE)
  }
  FALSE
}

mergen_stream_write_valid <- function(ctx, stream, chat_id) {
  ud <- ctx$session$userData
  isTRUE(stream$owner_guard()) &&
    identical(stream$clear_generation, ud$saved_chats_temizleme_nesli) &&
    !any(as.character(chat_id) %in% ud$saved_chats_silinenler)
}

# Başarısız yazıyı yalnız bilinen söyleşide, yeniden INSERT denemeden koru.
mergen_stream_keep_unsaved <- function(ctx, stream, chat_id, message) {
  key <- as.character(chat_id)
  if (mergen_canonical_user_id(chat_id) <= 0L || !mergen_stream_write_valid(ctx, stream, chat_id) ||
      is.null(ctx$values$saved_chats[[key]])) return(invisible(NULL))
  message["db_id"] <- list(NULL)
  message$yalnizca_gorunum <- NULL
  chat_store_message_in_saved_chats(ctx$values, message, chat_id)
  ctx$values$saved_chats[[key]]$transkript_yenile <- TRUE
}

# Yalnız tekil yerel kimliğe DB kimliği ver. Yeniden açılmış veya ayrılmış
# söyleşide aynı makbuz özeti kullanılır; etkin transkript değiştirilmez.
mergen_stream_record_write <- function(ctx, stream, message, result, prompt = FALSE) {
  if (mergen_canonical_user_id(result$chat_id) <= 0L || mergen_canonical_user_id(result$db_id) <= 0L ||
      !mergen_stream_write_valid(ctx, stream, result$chat_id)) return(invisible(NULL))
  session <- ctx$session
  values <- ctx$values
  key <- as.character(result$chat_id)
  if (!is.null(stream$chat_id) && !identical(as.character(stream$chat_id), key)) return(invisible(NULL))
  current <- mergen_stream_request_current(ctx, stream, completed = TRUE)
  if (current) {
    idx <- which(vapply(values$messages, function(m) identical(m$id, message$id), logical(1)))
    current <- length(idx) == 1L
  }
  once <- values$saved_chats[[key]]
  if (current) {
    if (prompt) {
      stream$chat_id <- values$current_chat_id <- result$chat_id
      stream$user_prompt_db_id <- result$db_id
    }
    values$messages[[idx]]$db_id <- result$db_id
    message <- values$messages[[idx]]
  }
  # Bağlantı alınamadığında yerel kalan istem, ayrıldıktan sonra da tek kopya kalır.
  if (current || is.null(once) || (prompt && isTRUE(message$baglanti_alinamadi))) {
    message$db_id <- result$db_id
    chat_store_message_in_saved_chats(values, message, result$chat_id, ctx$pending_chat_title)
  }
  entry <- values$saved_chats[[key]]
  kayitsiz <- sum(vapply(entry$messages, mergen_chat_message_unsaved, logical(1)))
  entry$message_count <- max(once$message_count, length(entry$messages),
                             result$message_count + kayitsiz, na.rm = TRUE)
  if (!current || entry$message_count > length(entry$messages)) entry$transkript_yenile <- TRUE
  zaman <- result$last_message_timestamp
  onceki <- mergen_chat_activity_seconds(once$last_message_timestamp)
  if (!is.null(zaman)) {
    entry$last_message_timestamp <- if (isTRUE(onceki > as.numeric(zaman))) once$last_message_timestamp else zaman
  }
  values$saved_chats[[key]] <- entry
  if (current && !prompt) shiny::withReactiveDomain(session, {
    shinyjs::enable(paste0("like_", message$id))
    shinyjs::enable(paste0("dislike_", message$id))
  })
  if (!current && isTRUE(values$show_welcome) && is.function(session$userData$refresh_recent_chats)) {
    tryCatch(session$userData$refresh_recent_chats(values$saved_chats),
             error = function(e) log_warn("[CHAT] Söyleşi önizlemesi yenilenemedi."))
  }
  invisible(NULL)
}

# Bayat yanıt görünümde kaldığı sürece eksik bağlamla yeni istem gönderme.
mergen_chat_submission_warning <- function(session, values) {
  key <- mergen_pending_chat_key(values$current_chat_id, mergen_chat_epoch(session))
  if (values$is_sending || !is.null(session$userData$bekleyen_yanitlar[[key]]))
    return("Lütfen önceki isteğin tamamlanmasını bekleyin.")
  if (isTRUE(values$saved_chats[[key]]$bayat_istem) ||
      any(vapply(values$messages, function(m) isTRUE(m$bayat_istem), logical(1))))
    return("Yanıt başka bir sekmede değişti. Göndermeden önce söyleşiyi yeniden açın.")
  NULL
}

# Makbuz ve kısmi yanıt farklı sıralarda gelebilir. Tek sahip, tek kalıcı anahtar.
mergen_stream_reserve_response <- function(ctx, stream, chat_id) {
  if (is.null(chat_id)) return(invisible(NULL))
  key <- mergen_pending_chat_key(chat_id, NULL)
  ud <- ctx$session$userData
  sahip <- ud$bekleyen_yanitlar[[key]]
  if (!is.null(sahip) && !identical(sahip, stream$req_id)) {
    stream$bayat_istem <- TRUE
    return(invisible(FALSE))
  }
  if (isTRUE(stream$bayat_istem)) return(invisible(FALSE))
  stream$response_key <- key
  ud$bekleyen_yanitlar[[key]] <- stream$req_id
  invisible(TRUE)
}

mergen_stream_release_response <- function(ctx, stream, key = stream$response_key) {
  if (!is.null(key) && identical(ctx$session$userData$bekleyen_yanitlar[[key]], stream$req_id))
    ctx$session$userData$bekleyen_yanitlar[[key]] <- NULL
  stream$response_key <- NULL
}

# Hızlı akışta ertelenen istem tek kez yazılır. Sonlandırma aynı sözü
# bekler; ikinci bir sohbet veya ikinci bir istem oluşturmaz.
mergen_stream_prompt_write <- function(ctx, stream) {
  if (!is.null(stream$prompt_write)) return(stream$prompt_write)
  if (!is.null(stream$user_prompt_db_id) || is.null(stream$user_prompt_id)) {
    return(promises::promise_resolve(list(chat_id = stream$chat_id, db_id = stream$user_prompt_db_id)))
  }
  prompt <- ctx$user_prompt_msg
  if (!mergen_stream_write_valid(ctx, stream, stream$chat_id)) return(promises::promise_resolve(NULL))
  work <- tryCatch({
    if (isTRUE(prompt$kayit_belirsiz)) stop("İstem daha önce yazılmaya çalışıldı.")
    mergen_stream_write(ctx$session, ctx$current_user_id, stream$chat_id, prompt, title = ctx$pending_chat_title)
  }, error = function(e) promises::promise_reject(e))
  stream$prompt_pending <- TRUE
  stream$prompt_write <- promises::then(work, function(result) {
    # İlk makbuz Durdur ile son yoklama arasında da gelebilir.
    if (is.null(stream$chat_id) && (!isTRUE(stream$finalized) || isTRUE(stream$response_pending)) &&
        mergen_stream_write_valid(ctx, stream, result$chat_id))
      mergen_stream_reserve_response(ctx, stream, result$chat_id)
    shiny::isolate(mergen_stream_record_write(ctx, stream, prompt, result, prompt = TRUE))
    result
  }, onRejected = function(e) {
    if (!mergen_stream_write_valid(ctx, stream, stream$chat_id)) return(NULL)
    stream$bayat_istem <- inherits(e, "mergen_stale_prompt")
    if (!stream$bayat_istem) shiny::isolate(mergen_stream_keep_unsaved(ctx, stream, stream$chat_id, prompt))
    log_warn(sprintf("[CHAT] İstem kaydı doğrulanamadı: %s", mergen_db_error_log_summary(e)))
    if (mergen_stream_request_current(ctx, stream, completed = TRUE))
      showToast(ctx$session, "İstem kaydı doğrulanamadı. Yanıt kaydedilmeyecek. Ayrılmadan önce metni kopyalayın.", "error")
    NULL
  })
  # Durdur, ilk yazının makbuzundan önce gönderim kilidini bırakabilir.
  # Aynı görünüm ikinci bir söyleşi açmasın. Yeni Söyleşi kendi neslini kullanır.
  if (is.null(stream$chat_id)) {
    ud <- ctx$session$userData
    key <- mergen_pending_chat_key(stream$chat_id, stream$chat_epoch)
    ud$bekleyen_yanitlar[[key]] <- stream$req_id
    stream$prompt_write <- promises::finally(stream$prompt_write, function() {
      if (identical(ud$bekleyen_yanitlar[[key]], stream$req_id))
        ud$bekleyen_yanitlar[[key]] <- NULL
    })
  }
  stream$prompt_write <- promises::finally(stream$prompt_write, function() {
    stream$prompt_pending <- FALSE
    if (isTRUE(stream$finalized) && !isTRUE(stream$response_pending))
      mergen_stream_release_response(ctx, stream)
  })
  stream$prompt_write
}

mergen_stream_finish_write <- function(ctx, stream, message, usage, cleanup, followups) {
  force(message)
  force(usage)
  chat_id <- stream$chat_id
  # Gezinme etkin isteği bıraksa da aynı söyleşinin yazı sırası korunur.
  stream$response_pending <- TRUE
  mergen_stream_reserve_response(ctx, stream, chat_id)
  if (isTRUE(stream$settled)) mergen_send_message_release_values_token(ctx$values, stream$req_id)
  save_response <- function(prompt) {
    if (is.null(prompt)) return(NULL)
    chat_id <<- prompt$chat_id
    if (!mergen_stream_write_valid(ctx, stream, chat_id)) return(NULL)
    # Geç ilk yanıt başka isteğin kilidini alamaz. Asıl kararı işlemdeki sıra denetimi verir.
    koruma <- ctx$user_prompt_msg$prompt_guard
    ilk <- is.null(koruma) || isTRUE(koruma$first_response)
    kayit <- NULL
    if (isTRUE(mergen_stream_reserve_response(ctx, stream, chat_id)) || (ilk && isTRUE(usage$success))) {
      kayit <- message
      kayit$prompt_guard <- list(first_response = ilk)
      if (!usage$success) kayit$type <- "ai_diagnostic"
    }
    mergen_stream_write(ctx$session, ctx$current_user_id, prompt$chat_id, kayit,
                        prompt_id = prompt$db_id, usage = usage)
  }
  finish <- function(result, error = NULL) {
    on.exit(cleanup(), add = TRUE)
    stream$response_pending <- FALSE
    mergen_stream_release_response(ctx, stream, stream$response_key %||% mergen_pending_chat_key(chat_id, NULL))
    if (!mergen_stream_write_valid(ctx, stream, chat_id)) return(invisible(NULL))
    if (isFALSE(result$kullanim_yazildi)) log_warn("[CHAT] Kullanım kaydı yazılamadı.")
    if (!is.null(error)) {
      log_warn(sprintf("[CHAT] Yanıt kaydı doğrulanamadı: %s", mergen_db_error_log_summary(error)))
      if (mergen_stream_request_current(ctx, stream, completed = TRUE)) {
        uyari <- if (inherits(error, "mergen_stale_prompt")) "Yanıt değişti. Söyleşiyi yeniden açın." else
          "Yanıt kaydı doğrulanamadı. Geri bildirim kullanılamıyor."
        showToast(ctx$session, uyari, "error")
      }
    }
    shiny::isolate({
      if (inherits(error, "mergen_stale_prompt") || isTRUE(stream$bayat_istem)) {
        if (mergen_stream_request_current(ctx, stream, completed = TRUE)) {
          idx <- which(vapply(ctx$values$messages, function(m) identical(m$id, message$id), logical(1)))
          if (length(idx) == 1L) {
            ctx$values$messages[[idx]]$bayat_istem <- TRUE
            ctx$values$messages[[idx]]$include_in_context <- FALSE
          }
        }
        if (inherits(error, "mergen_stale_prompt") && !is.null(ctx$values$saved_chats[[as.character(chat_id)]]))
          ctx$values$saved_chats[[as.character(chat_id)]]$bayat_istem <- TRUE
        mergen_saved_chats_mark_transcript_stale(ctx$values, chat_id)
        return(invisible(NULL))
      }
      if (is.null(result)) {
        mergen_stream_keep_unsaved(ctx, stream, chat_id, message)
      } else {
        mergen_stream_record_write(ctx, stream, message, result)
      }
      if (usage$success && isTRUE(stream$pk_validated) && mergen_stream_may_publish(ctx, stream) &&
          sum(vapply(ctx$values$messages, function(m) identical(m$id, message$id), logical(1))) == 1L) followups()
    })
    !is.null(result) && !isTRUE(stream$bayat_istem)
  }
  work <- promises::then(mergen_stream_prompt_write(ctx, stream), save_response)
  invisible(promises::then(work, finish, onRejected = function(e) finish(NULL, e)))
}
