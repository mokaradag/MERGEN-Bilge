# ==============================================================================
# Dosya Yolu: R/server_handler_true_streaming.R
# Açıklama: TTS kapalıyken gerçek SSE akışı ile AI yanıtını istemciye
#           parça parça ileten sunucu tarafı işleyiciyi içerir.
#           TTS açık akış davranışına dokunmaz.
# ==============================================================================

handle_true_streaming_mode <- function(ctx) {
  session <- ctx$session
  output <- ctx$output
  values <- ctx$values
  settings_data <- ctx$settings_data
  stop_generation <- ctx$stop_generation
  active_request_id <- ctx$active_request_id
  perf_tracker <- ctx$perf_tracker

  baslangic_zamani <- Sys.time()
  istek_baslangici <- ctx$request_start_time %||% baslangic_zamani
  stream_profile <- ctx$stream_profile %||% list()
  use_delta_transport <- mergen_stream_use_delta_transport(stream_profile)
  poll_interval_ms <- mergen_stream_poll_interval_ms(stream_profile)
  poll_backoff <- mergen_stream_poll_backoff_config()

  req_id <- ctx$request_id %||% mergen_new_send_message_request_id()

  active_request_id(req_id)
  stop_generation(FALSE)
  values$is_sending <- TRUE

  stream_env <- new.env(parent = emptyenv())
  stream_env$req_id <- req_id
  stream_env$owner_guard <- mergen_session_owner_guard(session)
  stream_env$chat_id <- shiny::isolate(values$current_chat_id)
  stream_env$chat_epoch <- session$userData$pk_unsaved_chat_epoch %||% 0L
  stream_env$settled <- FALSE
  session$userData$llm_request_owner <- req_id
  stream_env$msg_id <- paste0("msg_", floor(as.numeric(Sys.time()) * 1000), "_", sample(1000:9999, 1))
  stream_env$stream_file <- tempfile(pattern = paste0("llm_sse_", req_id, "_"), fileext = ".jsonl")
  stream_env$stop_file <- tempfile(pattern = paste0("llm_sse_stop_", req_id, "_"), fileext = ".flag")
  stream_env$file_read_state <- mergen_stream_read_state_new()
  stream_env$current_poll_interval_ms <- poll_interval_ms
  stream_env$accumulated_text <- ""
  stream_env$accumulated_reasoning <- ""
  stream_env$reasoning_stream_started <- FALSE
  stream_env$result <- NULL
  stream_env$resolved <- FALSE
  stream_env$finalized <- FALSE
  stream_env$ui_started <- FALSE
  stream_env$poll_observer <- NULL
  stream_env$first_delta_logged <- FALSE
  stream_env$first_ui_logged <- FALSE
  stream_env$user_prompt_id <- ctx$user_prompt_msg$id %||% NULL
  stream_env$user_prompt_db_id <- ctx$user_prompt_msg$db_id %||% NULL
  stream_env$chat_persist_scheduled <- FALSE
  # Köken doğrulaması sonucu: `FALSE` olduğunda takip önerileri ÜRETİLMEZ.
  stream_env$pk_validated <- TRUE
  stream_env$validated_final_text <- NULL

  cleanup_streaming_state <- mergen_stream_bind_cleanup(ctx, stream_env)
  handed_off <- FALSE
  on.exit(if (!handed_off) {
    stream_env$settled <- TRUE
    cleanup_streaming_state()
  }, add = TRUE)

  stream_env$timestamp <- format_timestamp()
  selected_char_id <- normalize_character_id(settings_data$selected_character)
  chars_data <- get_characters_data()
  character_data <- if (!is.null(chars_data)) {
    Find(function(x) x$id == selected_char_id, chars_data$styles)
  } else {
    NULL
  }

  if (is.null(settings_data$user_config) && !is.null(session$userData$user_config)) {
    settings_data$user_config <- session$userData$user_config
  }

  log_info(sprintf("[CHAT PERF] True streaming başladı - profil=%s, yoklama=%dms",
    stream_profile$label %||% "standard", poll_interval_ms))


  # `block` kipinde köken doğrulaması TAMAMLANMA anında çalışır ve desteklenmeyen
  # sayısal iddiada model düzyazısını deterministik yedekle DEĞİŞTİRİR; karar bu
  # yüzden akış BAŞLAMADAN verilir (ilk delta gittikten sonra geri alınamaz).
  # KAPALI BAŞARISIZ: kip OKUNAMAZSA metin ERTELENİR. Eski `FALSE` yedeği, bozuk
  # bir bekleyen kayıt kip sorgusunu düşürdüğünde ham delta'ları doğrulamadan
  # ÖNCE gönderiyordu; kullanıcı onaylanmayan sayıları GÖRÜRDÜ (geri alınamaz).
  stream_env$pk_block_mode <- isTRUE(tryCatch(
    exists("pk_provenance_blocks_streaming", mode = "function", inherits = TRUE) &&
      pk_provenance_blocks_streaming(session, request_id = req_id),
    error = function(e) TRUE
  ))
  stream_env$defer_visible_text <- stream_env$pk_block_mode || (exists("pk_provenance_defers_streaming", mode = "function", inherits = TRUE) && isTRUE(pk_provenance_defers_streaming(session, request_id = req_id)))  # §5.11: yuvalı kaydın ham delta'sı `{{fact:...}}` taşır; HER kipte tamponlanır (kapalı başarısızlık kararı yine yalnızca `block`).

  find_message_index <- function() {
    which(vapply(values$messages, function(m) identical(m$id, stream_env$msg_id), logical(1)))
  }

  ensure_chat_ready <- function() {
    if (!mergen_stream_request_current(ctx, stream_env)) return(invisible(FALSE))
    if (is.null(values$current_chat_id) && nzchar(ctx$pending_chat_title %||% "")) {
      new_chat_id <- tryCatch({
        create_new_chat_in_db(ctx$current_user_id, initial_title = ctx$pending_chat_title)
      }, error = function(e) {
        log_warn("[CHAT PERF] Ertelenen sohbet kaydı oluşturulamadı: {e$message}")
        NULL
      })

      if (!is.null(new_chat_id)) {
        values$current_chat_id <- new_chat_id
        stream_env$chat_id <- new_chat_id

        log_info(sprintf(
          "[CHAT PERF] Ertelenen sohbet kaydı oluşturuldu - %.3f sn",
          as.numeric(difftime(Sys.time(), istek_baslangici, units = "secs"))
        ))
      }
    }

    if (!is.null(values$current_chat_id) &&
        is.null(stream_env$user_prompt_db_id) &&
        !is.null(stream_env$user_prompt_id)) {
      user_idx <- which(vapply(values$messages, function(m) identical(m$id, stream_env$user_prompt_id), logical(1)))

      if (length(user_idx) > 0) {
        new_db_id <- tryCatch({
          save_message_safely(values$current_chat_id, values$messages[[user_idx]], ctx$current_user_id)
        }, error = function(e) {
          if (exists("log_error_with_context", mode = "function")) {
            log_error_with_context(e, "TRUE_STREAM_SAVE_USER_MSG")
          }
          NULL
        })

        if (!is.null(new_db_id)) {
          values$messages[[user_idx]]$db_id <- new_db_id
          stream_env$user_prompt_db_id <- new_db_id
          chat_store_message_in_saved_chats(values, values$messages[[user_idx]])

          log_info(sprintf(
            "[CHAT PERF] Kullanıcı mesajı kalıcı kaydedildi - %.3f sn",
            as.numeric(difftime(Sys.time(), istek_baslangici, units = "secs"))
          ))
        }
      }
    }

    invisible(!is.null(values$current_chat_id) || !nzchar(ctx$pending_chat_title %||% ""))
  }

  schedule_chat_persist <- function() {
    if (isTRUE(stream_env$chat_persist_scheduled)) {
      return(invisible(NULL))
    }

    stream_env$chat_persist_scheduled <- TRUE

    persist_delay <- mergen_stream_persist_delay(stream_profile$label %||% "")

    later::later(function() {
      stream_env$chat_persist_scheduled <- FALSE

      if (!mergen_stream_request_current(ctx, stream_env) ||
          !mergen_should_run_deferred_stream_persist(active_request_id, stream_env$req_id, stream_env)) {
        return(invisible(NULL))
      }

      try(ensure_chat_ready(), silent = TRUE)
    }, delay = persist_delay)
  }

  ensure_stream_ui_started <- function() {
    if (!mergen_stream_request_current(ctx, stream_env)) return(invisible(NULL))
    if (isTRUE(stream_env$ui_started)) {
      return(invisible(NULL))
    }

    stream_env$ui_started <- TRUE

    if (!isTRUE(stream_env$first_ui_logged)) {
      stream_env$first_ui_logged <- TRUE
      stream_env$first_ui_ms <- as.numeric(difftime(Sys.time(), istek_baslangici, units = "secs")) * 1000
      log_info(sprintf("[CHAT PERF] İlk UI kabuğu gönderildi - %.3f sn", stream_env$first_ui_ms / 1000))
    }

    removeUI(selector = "#typing-animation-wrapper", immediate = TRUE)
    values$typing <- FALSE

    initial_msg <- list(
      id = stream_env$msg_id,
      db_id = NULL,
      content = "",
      html_content = '<div class="streaming-content" data-streaming="true"></div>',
      has_code = FALSE,
      type = "ai",
      timestamp = stream_env$timestamp, prompt_guard = ctx$user_prompt_msg$prompt_guard,
      is_streaming = TRUE
    )

    values$messages <- append(values$messages, list(initial_msg))

    ui_to_insert <- render_message_bubble_ui(
      initial_msg,
      settings_data,
      is_last_user_message = FALSE,
      character_data = character_data,
      liked_ids = isolate(values$liked_messages),
      disliked_ids = isolate(values$disliked_messages)
    )

    insertUI(
      selector = "#chat_content_container",
      where = "beforeEnd",
      ui = ui_to_insert,
      immediate = TRUE
    )

    # Premium akıl yürütme kartı aktifse sakin bir geçişle akış durumuna alınır.
    session$sendCustomMessage("premiumReasoningStreamStart", list(id = stream_env$msg_id, requestId = stream_env$req_id))
    session$sendCustomMessage("initStreamingMessage", list(id = stream_env$msg_id, content = "", requestId = stream_env$req_id))

    invisible(NULL)
  }


  remove_placeholder_message <- function() {
    chat_discard_stream_placeholder(session, values, stream_env$msg_id)
  }

  finalize_stream_message <- function(final_text,
                                      followups = NULL,
                                      request_success = TRUE,
                                      duration_value = NULL) {
    if (!mergen_stream_request_current(ctx, stream_env)) {
      cleanup_streaming_state()
      return(invisible(NULL))
    }
    if (isTRUE(stream_env$finalized)) {
      return(invisible(NULL))
    }

    stream_env$finalized <- TRUE
    on.exit(cleanup_streaming_state(), add = TRUE)

    ensure_stream_ui_started()

    idx <- find_message_index()
    if (length(idx) == 0) {
      # KAPALI BASARISIZ: koken dogrulamasi HIC calismadi (asagida, bu erken donusten SONRA yapilir). `pk_validated` baslangicta TRUE oldugu icin takip onerileri HAM model duzyazisindan uretilebiliyordu.
      stream_env$pk_validated <- FALSE; stream_env$validated_final_text <- NULL
      cleanup_streaming_state()
      return(invisible(NULL))
    }

    final_text <- enc2utf8(normalize_llm_scalar_content(final_text))

    # Savunmacı üst sınır (aşırı uzun yanıt UTF-8 sınırında kırpılır; <=0 = sınırsız).
    final_text <- mergen_stream_apply_text_cap(
      final_text, mergen_stream_text_char_limit("text"),
      note = "\n\n*(Yanıt çok uzun olduğu için yapılandırılmış üst sınırda kısaltıldı.)*",
      metric_name = "stream_text_truncated"
    )$text

    # PK köken alt bilgisi (sahibi R, model değil); üst sınırdan SONRA eklenir.
    #
    # Köken doğrulaması hata verse de akış güvenli biçimde sonlandırılır.
    pk_akis <- tryCatch(
      mergen_pk_stream_validated_text(
        final_text, session, stream_env$req_id,
        isTRUE(stream_env$pk_block_mode)
      ),
      error = function(e) {
        try(log_warn(sprintf("[PK] Koken dogrulamasi hazirlanamadi: %s", conditionMessage(e)[1])), silent = TRUE)
        # KAPALI BASARISIZ: `defer_visible_text` TRUE iken delta'lar BASTIRILDI, yani tamponlanan metin HIC dogrulanmadi ve yayimlanamaz.
        if (!isTRUE(stream_env$pk_block_mode)) { notr <- if (exists("pk_block_mode_fallback_text", mode = "function", inherits = TRUE)) pk_block_mode_fallback_text(FALSE, final_text) else final_text; return(list(display = notr, tts = notr, validated = FALSE)) }
        yedek <- if (exists("PK_PROVENANCE_BLOCK_REFUSAL_TR", inherits = TRUE)) as.character(get("PK_PROVENANCE_BLOCK_REFUSAL_TR", inherits = TRUE))[1] else paste0("\U000026A0\U0000FE0F **Analiz Kayna\u011f\u0131 Do\u011frulanamad\u0131:** Yan\u0131t yay\u0131mlanmad\u0131.")
        list(display = yedek, tts = yedek, validated = FALSE)
      }  # dis `if (!is.list(pk_akis))` yedegi asagida
    )
    if (!is.list(pk_akis)) {  # KAPALI BAŞARISIZ: bu DIŞ yedek de `block` kipini UYGULAR. İçteki `tryCatch` işleyicisi `defer_visible_text` TRUE iken reddetme metnini döndürüyordu; bu dal ise `mergen_pk_stream_validated_text()` HATA FIRLATMADAN liste dışı bir değer (ör. `NULL`) döndürdüğünde `display = final_text` atıyordu. `final_text` tamponlanmış, HİÇ doğrulanmamış model metnidir: bastırılan deltalar tek seferde ham hâlde yayımlanıyor, `validated = FALSE` ise yalnızca takip önerilerini susturuyordu -- `block` kipinin tam da engellemek için var olduğu çıktı.
      yedek <- if (!isTRUE(stream_env$pk_block_mode)) { if (exists("pk_block_mode_fallback_text", mode = "function", inherits = TRUE)) pk_block_mode_fallback_text(FALSE, final_text) else final_text } else if (exists("PK_PROVENANCE_BLOCK_REFUSAL_TR", inherits = TRUE)) as.character(get("PK_PROVENANCE_BLOCK_REFUSAL_TR", inherits = TRUE))[1] else paste0("\U000026A0\U0000FE0F **Analiz Kaynağı Doğrulanamadı:** Yanıt yayımlanmadı.")
      pk_akis <- list(display = yedek, tts = yedek, validated = FALSE)
    }
    final_text <- pk_akis$display
    stream_env$pk_validated <- pk_akis$validated
    stream_env$validated_final_text <- pk_akis$tts

    chart_info <- build_chartlab_message(final_text, stream_env$msg_id, session)
    if (isTRUE(chart_info$found)) {
      final_html <- chart_info$html
      final_hascode <- FALSE
    } else {
      final_processed <- process_message_content(final_text, "ai")
      final_html <- final_processed$html
      final_hascode <- final_processed$has_code
    }

    # Düşünen modeller için biriken akıl yürütme metni ayrı bir alan olarak
    # tutulur. Canlı panel istemci tarafında görünür kalır; DB'de ise ayrı
    # bir sütunda (MB_Messages.ReasoningContent) saklanır ve geçmişten
    # yüklenen mesajlarda <details> arşivi olarak geri üretilir.
    reasoning_trace <- mergen_stream_apply_text_cap(
      mergen_pk_neutral_text(stream_env$accumulated_reasoning %||% ""), mergen_stream_text_char_limit("reasoning"),
      metric_name = "stream_reasoning_truncated"
    )$text
    reasoning_trace_value <- if (nzchar(reasoning_trace)) reasoning_trace else NULL

    values$messages[[idx]]$content <- final_text
    values$messages[[idx]]$html_content <- final_html
    values$messages[[idx]]$has_code <- final_hascode
    values$messages[[idx]]$is_streaming <- FALSE
    values$messages[[idx]]$reasoning_trace <- reasoning_trace_value
    values$messages[[idx]]$reasoning_content <- reasoning_trace_value

    if (!is.null(followups) && length(followups) > 0) {
      values$messages[[idx]]$followups <- followups
    }

    session$sendCustomMessage("finalizeStreamingMessage", list(
      id = stream_env$msg_id,
      html = final_html,
      hasCode = final_hascode,
      enableActions = TRUE,
      requestId = stream_env$req_id
    ))

    if (!is.null(followups) && length(followups) > 0) {
      push_followup_update(session, stream_env$msg_id, followups, pending = FALSE)
      try(
        shinyjs::runjs(sprintf(
          "(function(){var box=document.getElementById('followup_container_%s'); if(box){box.classList.remove('pending');}})();",
          stream_env$msg_id
        )),
        silent = TRUE
      )
    }

    if (isTRUE(chart_info$found) && length(chart_info$renderers)) {
      for (r in chart_info$renderers) {
        try(wire_chart_output(output, r$output_id, r$spec), silent = TRUE)
      }
    }

    sure_degeri <- duration_value %||% as.numeric(difftime(Sys.time(), baslangic_zamani, units = "secs"))

    ensure_chat_ready()

    chat_id_for_log <- values$current_chat_id %||% ctx$chat_id_val
    user_prompt_db_id_for_log <- stream_env$user_prompt_db_id %||% ctx$user_prompt_msg$db_id

    try(
      log_ai_usage(
        chat_id_for_log,
        user_prompt_db_id_for_log,
        ctx$current_user_id,
        ctx$model_selected,
        sure_degeri,
        request_success
      ),
      silent = TRUE
    )

    tryCatch({
      if (!is.null(values$current_chat_id)) {
        new_db_id <- save_message_to_db(values$current_chat_id, values$messages[[idx]])
        values$messages[[idx]]$db_id <- new_db_id

        if (!is.null(reasoning_trace_value) &&
            exists("update_message_reasoning_content", mode = "function", inherits = TRUE)) {
          try(update_message_reasoning_content(new_db_id, reasoning_trace_value), silent = TRUE)
        }
      }
      chat_store_message_in_saved_chats(values, values$messages[[idx]])
      mergen_schedule_saved_chats_refresh(session, ctx$saved_chats_data)
    }, error = function(e) {
      if (inherits(e, "mergen_stale_prompt")) values$messages[[idx]]$include_in_context <- FALSE
      showToast(session, paste("Mesaj kaydedilemedi:", e$message), "error")
    })

    if (isTRUE(request_success)) {
      perf_tracker$track_request(sure_degeri)
    }

    log_info(sprintf(
      "[CHAT PERF] Akış sonlandırıldı - basarili=%s, sure=%.3f sn",
      if (isTRUE(request_success)) "TRUE" else "FALSE",
      sure_degeri
    ))

    # Tek satırlık birleşik özet: ilk akıl yürütme/yanıt/UI ve toplam süre.
    mergen_log_chat_perf_summary(
      stream_env$req_id, ctx$model_selected, stream_profile$label %||% "standard",
      stream_env$first_reasoning_ms, stream_env$first_answer_ms, stream_env$first_ui_ms,
      as.numeric(difftime(Sys.time(), istek_baslangici, units = "secs")) * 1000)

    cleanup_streaming_state()
    invisible(NULL)
  }

  finalize_error_or_abort <- function(result) {
    if (!mergen_stream_request_current(ctx, stream_env)) {
      cleanup_streaming_state()
      return(invisible(NULL))
    }
    if (isTRUE(stream_env$finalized)) {
      return(invisible(NULL))
    }

    on.exit(cleanup_streaming_state(), add = TRUE)
    # 401/403/AUTH hatasında gönderim anahtarı önbelleği geçersiz kılınır.
    mb_api_key_invalidate_send_cache_on_auth_error(session, result$error %||% "")

    abort_plan <- mergen_stream_abort_cleanup_plan(
      accumulated_text = stream_env$accumulated_text,
      result = result,
      normalize_fn = normalize_llm_scalar_content
    )

    sure_degeri <- abort_plan$duration %||% as.numeric(difftime(Sys.time(), baslangic_zamani, units = "secs"))

    if (identical(abort_plan$action, "finalize_partial")) {
      finalize_stream_message(
        final_text = abort_plan$final_text,
        followups = NULL,
        request_success = abort_plan$request_success,
        duration_value = sure_degeri
      )

      if (isTRUE(abort_plan$track_error)) {
        perf_tracker$track_error()
        showToast(session, abort_plan$error, abort_plan$toast_type)
      }

      return(invisible(NULL))
    }

    remove_placeholder_message()

    if (isTRUE(abort_plan$track_error)) {
      perf_tracker$track_error()
      showToast(session, abort_plan$error, abort_plan$toast_type)
    }

    cleanup_streaming_state()
    invisible(NULL)
  }

  chat_history_for_sse <- ctx$messages_to_process
  stream_file_for_sse <- stream_env$stream_file
  stop_file_for_sse <- stream_env$stop_file

  # Worker yükü küçültülür (oturum çıkarılır; düz hızlı sohbette ağır alanlar atılır).
  settings_for_sse <- mergen_sanitize_llm_settings_for_worker(
    ctx$current_settings, plain_fast = identical(stream_profile$label %||% "", "plain_fast"))
  settings_for_sse$model_selection <- ctx$model_selected
  settings_for_sse$request_start_unix <- as.numeric(istek_baslangici)

  future_submit_time <- Sys.time()
  settings_for_sse$future_submit_unix <- as.numeric(future_submit_time)

  log_info(sprintf(
    "[CHAT PERF] future_promise gönderiliyor - %.3f sn",
    as.numeric(difftime(future_submit_time, istek_baslangici, units = "secs"))
  ))

  sse_promise <- tryCatch(tracked_future_promise(
    task_fn = mergen_true_streaming_task_fn(
      chat_history_for_sse, settings_for_sse, stream_file_for_sse, stop_file_for_sse
    ),
    task_type = "llm_true_streaming",
    cancel_check = mergen_stream_worker_guard(ctx, stream_env),
    session_token = session$token,
    meta = list(
      model = ctx$model_selected
    ),
    # Worker-export sözleşmesi (reasoning delta / stop-file / model request
    # override yardımcıları işçi tarafında görünür kalmalı) tek yerde toplanır.
    # Liste içeriği birebir korunur; yalnızca isteğe-özel 4 nesne argümandır.
    globals = mergen_true_streaming_worker_globals(
      chat_history_for_sse = chat_history_for_sse,
      settings_for_sse = settings_for_sse,
      stream_file_for_sse = stream_file_for_sse,
      stop_file_for_sse = stop_file_for_sse
    )
  ), error = mergen_stream_dispatch_error(ctx, stream_env, cleanup_streaming_state))

  sse_promise <- promises::then(
    sse_promise,
    onFulfilled = function(res) {
      stream_env$settled <- TRUE
      if (isTRUE(stream_env$finalized) || !mergen_stream_request_current(ctx, stream_env)) {
        cleanup_streaming_state()
        return(NULL)
      }
      stream_env$result <- res
      stream_env$resolved <- TRUE
      NULL
    },
    onRejected = function(err) {
      stream_env$settled <- TRUE
      if (isTRUE(stream_env$finalized) || !mergen_stream_request_current(ctx, stream_env)) {
        cleanup_streaming_state()
        return(NULL)
      }
      stream_env$result <- list(
        success = FALSE,
        aborted = isTRUE(.mergen_request_state_read(stop_generation)),
        content = "",
        sources = NULL,
        duration = as.numeric(difftime(Sys.time(), baslangic_zamani, units = "secs")),
        error = if (isTRUE(.mergen_request_state_read(stop_generation))) NULL else conditionMessage(err)
      )
      stream_env$resolved <- TRUE
      NULL
    }
  )

  stream_env$poll_observer <- observe({
    if (!mergen_stream_request_current(ctx, stream_env)) {
      cleanup_streaming_state()
      return(invisible(NULL))
    }
    req(!isTRUE(stream_env$finalized))
    # Yoklama eşzamanlı etkileşimli iş sayısıyla ölçeklenir (tek akışta profil
    # aralığı aynen; N işte ~N kat seyrek, en çok 250 ms): tek döngü doymaz.
    yuk <- tryCatch(length(.mergen_cancellable_live_jobs("interactive")), error = function(e) 1L)
    aralik <- stream_env$current_poll_interval_ms %||% poll_interval_ms
    invalidateLater(max(aralik, min(250L, aralik * max(1L, yuk))), session)

    if (isTRUE(stop_generation()) && !file.exists(stream_env$stop_file)) {
      file.create(stream_env$stop_file)
    }

    # Artımlı okuma: tüm dosyayı yeniden okumak yerine yalnızca eklenen satırlar
    # (yarım satır tamponlanır; UTF-8/kesme uçları yardımcıda güvenle ele alınır).
    read_result <- mergen_stream_read_new_lines(stream_env$stream_file, stream_env$file_read_state)
    stream_env$file_read_state <- read_result$state
    had_new_lines <- length(read_result$lines) > 0L

    if (had_new_lines) {
      yeni_satirlar <- read_result$lines

      # Yeni JSONL satırları saf sınıflandırma yardımcısıyla delta /
      # akıl yürütme / debug gruplarına ayrılır; bozuk satırlar yardımcı
      # içinde sessizce atlanır.
      batches <- mergen_stream_classify_poll_lines(
        yeni_satirlar,
        decode_fn = decode_stream_delta_payload
      )

      for (debug_text in batches$debug_lines) {
        log_info(debug_text)
      }

      if (batches$delta_count > 0) {
        stream_env$accumulated_text <- paste0(stream_env$accumulated_text, batches$delta_text)

        if (!isTRUE(stream_env$first_delta_logged)) {
          stream_env$first_delta_logged <- TRUE
          ilk_delta_ms <- as.numeric(difftime(Sys.time(), istek_baslangici, units = "secs")) * 1000
          stream_env$first_answer_ms <- ilk_delta_ms
          log_info(sprintf("[CHAT PERF] İlk delta gözlendi - %.3f sn", ilk_delta_ms / 1000))
          # Grep-dostu, sır-redakteli, varsayılan KAPALI perf işareti
          # (MERGEN_PERF_LOG=1): modelin ilk-token gecikmesini izler.
          mergen_perf_log("stream.first_delta", fields = list(
            request_id = stream_env$req_id,
            elapsed_ms = round(ilk_delta_ms, 1)
          ))
        }
      }

      # Düşünce akışı parçalarını ayrı kanalla istemciye ilet.
      if (batches$reasoning_count > 0) {
        stream_env$first_reasoning_ms <- stream_env$first_reasoning_ms %||% (as.numeric(difftime(Sys.time(), istek_baslangici, units = "secs")) * 1000)
        stream_env$accumulated_reasoning <- paste0(stream_env$accumulated_reasoning, batches$reasoning_text)
        # §5.11: parça nötrlenir; kapanmamış yuva açıcısı tamamlanana kadar tutulur.
        parca <- mergen_pk_stream_reasoning_step(stream_env, FALSE)
        if (nzchar(parca)) {
          session$sendCustomMessage("streamingReasoningDelta", list(id = stream_env$msg_id, delta = parca,
            started = !isTRUE(stream_env$reasoning_stream_started), requestId = stream_env$req_id))
          stream_env$reasoning_stream_started <- TRUE
        }
      }

      if (batches$delta_count > 0) {
        # §5.11: ham `{{fact:` kayıt olmasa da ertelemeyi tetikler; yarım açıcı tutulur.
        gorunur <- mergen_pk_stream_visible_step(stream_env)
        # TAMPON AKTİFKEN BALONCUK AÇILMAZ.
        #
        # `ensure_stream_ui_started()` yazma animasyonunu KALDIRIR ve BOŞ bir
        # mesaj baloncuğu ekler. `block` kipinde görünür metin sonlandırmaya
        # kadar tamponlandığı için kullanıcı, uzun bir üretim boyunca ne
        # animasyon ne de metin görüyordu: ilerleme göstergesi TAMAMEN
        # kayboluyordu. Kabuk, ilk GÖRÜNÜR metinle birlikte açılır.
        if (!isTRUE(stream_env$ui_started) && !isTRUE(stream_env$defer_visible_text)) {
          ensure_stream_ui_started()
        }

        idx <- find_message_index()
        if (length(idx) > 0) {
          values$messages[[idx]]$content <- stream_env$accumulated_text
        }

        # `block` kipinde DOĞRULANMAMIŞ metin gönderilmez: ham delta'lar gidince
        # kullanıcı desteklenmeyen sayıları GÖRMÜŞ olur ve geri alınamaz. Metin
        # tamponlanır; `finalize_stream_message` doğrulanmış HTML'i tek seferde
        # gönderir. Tampon aktifken istemciye "üretiliyor" durumu kalır.
        if (is.null(gorunur)) {
        } else if (isTRUE(use_delta_transport)) {
          session$sendCustomMessage("streamingDelta", list(
            id = stream_env$msg_id,
            delta = gorunur$delta,
            requestId = stream_env$req_id
          ))
        } else {
          session$sendCustomMessage("streamingUpdate", list(
            id = stream_env$msg_id,
            text = gorunur$text,
            isPartial = TRUE,
            requestId = stream_env$req_id
          ))
        }

        if (is.null(stream_env$user_prompt_db_id) || nzchar(ctx$pending_chat_title %||% "")) {
          schedule_chat_persist()
        }
      }
    }

    stream_env$current_poll_interval_ms <- mergen_stream_next_poll_interval_ms(
      stream_env$current_poll_interval_ms, had_new_lines, poll_backoff
    )

    if (!isTRUE(stream_env$resolved)) {
      return(invisible(NULL))
    }

    result <- stream_env$result %||% list(
      success = FALSE,
      aborted = FALSE,
      content = "",
      sources = NULL,
      duration = as.numeric(difftime(Sys.time(), baslangic_zamani, units = "secs")),
      error = "Beklenmeyen bir hata oluştu."
    )

    # Durdurulan istek (işçi Stop'tan önce bitse de) tam yanıtı yayımlamaz; kısmi metin abort yolunda kalır.
    if (isTRUE(result$success) && !mergen_stream_may_publish(ctx, stream_env))
      result <- list(success = FALSE, aborted = TRUE, content = "", duration = result$duration)

    if (!isTRUE(result$success)) {
      finalize_error_or_abort(result)
      return(invisible(NULL))
    }

    # Worker dönüşünde reasoning alanı varsa ama polling sırasında stream_env'e
    # düşmemişse saf geri kazanım planıyla geri kazan. Bu özellikle reasoning'in
    # final chunk'ta geldiği veya <think> ayrıştırmasının worker tarafında
    # tamamlandığı uçlarda DB'de ReasoningContent'in NULL kalmasını engeller.
    recovery_plan <- mergen_stream_reasoning_recovery_plan(
      accumulated_reasoning = stream_env$accumulated_reasoning,
      result_reasoning = result$reasoning,
      stream_started = stream_env$reasoning_stream_started,
      normalize_fn = normalize_llm_scalar_content
    )

    if (!identical(recovery_plan$action, "none")) {
      stream_env$accumulated_reasoning <- recovery_plan$accumulated
    }
    # Akışta tutulan ve geri kazanılan kuyruk (canlı metnin devamı) nötrlenerek gönderilir.
    parca <- mergen_pk_stream_reasoning_step(stream_env, TRUE)
    if (nzchar(parca)) {
      session$sendCustomMessage("streamingReasoningDelta", list(id = stream_env$msg_id, delta = parca,
        started = !isTRUE(stream_env$reasoning_stream_started), requestId = stream_env$req_id))
      stream_env$reasoning_stream_started <- TRUE
    }

    base_final_text <- enc2utf8(normalize_llm_scalar_content(result$content))
    base_final_text <- strip_planner_text(base_final_text)
    base_final_text <- append_clickable_sources(base_final_text, result$sources)

    final_text <- base_final_text
    if (nzchar(ctx$final_text_suffix %||% "")) {
      final_text <- paste0(final_text, ctx$final_text_suffix)
    }

    # Takip üretimi yanıtın sonlandırılmasını bekletmez.
    finalize_stream_message(
      final_text = final_text,
      followups = NULL,
      request_success = TRUE,
      duration_value = result$duration
    )

    # Takip (follow-up) önerileri: kritik yolun DIŞINDA, bloklamayan bir later()
    # döngüsünde üretilip push edilir (yük denetimi yardımcısına delege edilir).
    if (isTRUE(stream_env$pk_validated)) {
      mergen_stream_dispatch_followups(
        session = session,
        msg_id = stream_env$msg_id,
        user_message_text = ctx$user_message_text,
        final_text = stream_env$validated_final_text %||% base_final_text,
        settings_data = settings_data,
        api_config = ctx$api_config,
        followup_tools = ctx$followup_tools,
        fallback_followup_tool = ctx$fallback_followup_tool,
        apply_guard = function() mergen_stream_request_current(ctx, stream_env, completed = TRUE)
      )
    }

    invisible(NULL)
  })

  handed_off <- TRUE
  invisible(NULL)
}
