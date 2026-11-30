# ============================================================================== 
# Dosya Yolu: R/server_send_message.R
# Açıklama: Ana mesaj gönderme fonksiyonunu içerir. Kullanıcı mesajlarını işler,
#           araç ailesini belirler (özetleme, görsel, MCP Excel, SQL analizi),
#           LLM API çağrılarını yönetir ve yanıtları işler.
# ==============================================================================

# Mesaj gönderme fonksiyonunu oluşturur
# Tüm bağımlılıkları parametre olarak alır ve send_message fonksiyonunu döndürür
sendMessageInit <- function(
  session,
  input,
  output,
  values,
  settings_data,
  session_files,
  file_manager_data,
  current_user_id,
  stop_generation,
  active_request_id,
  quick_action_skip_mcp,
  perf_tracker,
  ai_processor,
  tts_processor,
  followup_tools,
  fallback_followup_tool,
  api_config,
  add_message_fn,
  reset_chat_state_fn,
  simulate_streaming_stoppable_fn,
  cache_mcp_file_locally_fn,
  update_mcp_registry_snapshot_fn,
  saved_chats_data,
  generate_non_streaming_stoppable_fn
) {
	resolve_current_user_id <- function() {
	  uid <- resolve_effective_user_id(
		session = session,
		current_user_id = current_user_id
	  )
	  if (is.na(uid)) uid <- 0L
	  uid
	}

	cleanup_send_message <- function(remove_typing_wrapper = TRUE) {
	  mergen_send_message_release_values_token(values)  # backpressure slotu (varsayılan no-op)
	  mergen_cleanup_send_message(
		values = values,
		reset_chat_state_fn = reset_chat_state_fn,
		remove_typing_wrapper = remove_typing_wrapper
	  )
	}

	abort_send_message <- function(message = NULL, type = "warning", remove_typing_wrapper = TRUE) {
	  mergen_send_message_release_values_token(values)  # backpressure slotu (varsayılan no-op)
	  mergen_abort_send_message(
		session = session,
		values = values,
		reset_chat_state_fn = reset_chat_state_fn,
		toast_message = message,
		toast_type = type,
		remove_typing_wrapper = remove_typing_wrapper
	  )
	}

  # Ana mesaj gönderme fonksiyonu
  send_message <- function(prompt_text, is_summarization_request = FALSE,
                           existing_prompt_id = NULL) {
    if (isTRUE(SSO_ENABLED) && !isTRUE(session$userData$auth_initialized)) {
      showToast(session, "Kimlik doğrulama tamamlanmadan mesaj gönderilemez.", "warning")
      return(invisible(NULL))
    }

    effective_user_id <- resolve_current_user_id()
    if (effective_user_id <= 0) {
      showToast(session, "Kullanıcı kimliği alınamadı. Lütfen sayfayı yenileyin.", "error")
      return(invisible(NULL))
    }

    mergen_clear_welcome_for_send_message(session, values)

    # Performans izleme için istek başlangıç zamanını kaydet
    request_start_time <- Sys.time()
    log_info(sprintf("[CHAT PERF] send_message giriş yaptı - %.3f sn", 0))

    # Hızlı istekleri engelle
    if (values$is_sending) {
      showToast(session, "Lütfen önceki isteğin tamamlanmasını bekleyin.", "warning")
      return()
    }

    # Alternatif yanıt aynı istemi yeniden kaydetmez. İstemden sonraki
    # yanıtlar model bağlamına taşınmaz; özgün yanıt ve geri bildirim korunur.
    existing_prompt <- NULL
    existing_context <- NULL
    if (!is.null(existing_prompt_id)) {
      messages <- values$messages
      users <- which(vapply(messages, function(m) identical(m$type, "user"), logical(1)))
      if (length(users)) {
        last_user <- tail(users, 1L)
        candidate <- messages[[last_user]]
        if (identical(candidate$id, existing_prompt_id) &&
            isTRUE(tryCatch(
              chat_prompt_is_current(values$current_chat_id, effective_user_id, candidate$db_id),
              error = function(e) FALSE
            ))) {
          existing_prompt <- candidate
          existing_context <- messages[seq_len(last_user)]
        }
      }
      if (is.null(existing_prompt)) {
        showToast(session, "Yanıtı yeniden oluşturmak için kaydedilmiş son istemi açın.", "warning")
        return(invisible(NULL))
      }
      prompt_text <- existing_prompt$content
    }

    # Son istek zamanı kontrolü
    if (!is.null(values$last_request_time)) {
      time_since_last <- as.numeric(difftime(Sys.time(), values$last_request_time, units = "secs"))
      if (time_since_last < 1) {
        showToast(session, "Çok hızlı istek gönderiyorsunuz.", "warning")
        return()
      }
    }
    values$last_request_time <- Sys.time()
    # Önceki istekten kalmış olabilecek bayat backpressure slotunu temizle.
    mergen_send_message_release_values_token(values)

    prompt_snapshot <- mergen_build_send_message_prompt_snapshot(
      prompt_text = prompt_text,
      session_files = function() isolate(session_files())
    )

    user_message_text <- prompt_snapshot$user_message_text
    current_session_files <- prompt_snapshot$current_session_files
    uploaded_names <- prompt_snapshot$uploaded_names
    uploaded_count <- prompt_snapshot$uploaded_count

    if (nchar(user_message_text) == 0 && uploaded_count == 0) {
      showToast(session, "Lütfen bir mesaj yazın.", "warning")
      return()
    }

    current_settings <- reactiveValuesToList(settings_data)

    skip_mcp_once <- isTRUE(quick_action_skip_mcp())
    if (skip_mcp_once) quick_action_skip_mcp(FALSE)

    routing_info <- mergen_determine_tool_family(
      settings_data = settings_data,
      uploaded_count = uploaded_count,
      skip_mcp_once = skip_mcp_once,
      current_settings = current_settings
    )

    tool_family <- routing_info$tool_family
    current_settings <- routing_info$current_settings
    cfg_excel_on <- routing_info$cfg_excel_on
    cfg_sql_analysis_on <- routing_info$cfg_sql_analysis_on

    # Süreç-geneli kabul-denetimi (backpressure; varsayılan KAPALI). Tür araç ailesinden çözülür.
    bp_admission <- mergen_send_message_acquire_slot(mergen_send_message_backpressure_kind(tool_family))
    if (!isTRUE(bp_admission$acquired)) {
      showToast(session, "Sunucu şu anda yoğun. Lütfen birkaç saniye sonra tekrar deneyin.", "warning")
      return(invisible(NULL))
    }
    bp_handoff <- FALSE
    on.exit(if (!isTRUE(bp_handoff)) mergen_send_message_release_slot(bp_admission$token), add = TRUE)

    log_info(sprintf(
      "[CHAT PERF] Yol seçildi - araç=%s, dosya=%d, gecen=%.3f sn",
      tool_family,
      uploaded_count,
      as.numeric(difftime(Sys.time(), request_start_time, units = "secs"))
    ))

    pending_chat_title <- NULL
    defer_chat_creation <- is.null(values$current_chat_id) &&
      mergen_should_defer_chat_creation(
        tool_family = tool_family,
        uploaded_count = uploaded_count,
        current_settings = current_settings,
        settings_data = settings_data
      )

    chat_prepare <- mergen_prepare_send_message_chat(
      session = session,
      values = values,
      user_message_text = user_message_text,
      tool_family = tool_family,
      effective_user_id = effective_user_id,
      request_start_time = request_start_time,
      defer_chat_creation = defer_chat_creation,
      generate_title_from_prompt = chat_generate_title_from_prompt
    )

    if (!isTRUE(chat_prepare$ok)) {
      return(invisible(NULL))
    }

    pending_chat_title <- chat_prepare$pending_chat_title

    # Kullanıcı mesajını ekle
    display_text <- if (nchar(user_message_text) > 0) user_message_text else "Seçili dosyaların özeti istendi."
    user_prompt_msg <- existing_prompt %||% add_message_fn(display_text, "user")

    req_id <- mergen_new_send_message_request_id()
    active_request_id(req_id)

    request_callbacks <- mergen_build_send_message_request_callbacks(
      session = session,
      values = values,
      reset_chat_state_fn = reset_chat_state_fn,
      active_request_id = active_request_id,
      req_id = req_id
    )

    cleanup_send_message <- request_callbacks$cleanup
    abort_send_message <- request_callbacks$abort

    runtime_model <- mergen_prepare_send_message_model_runtime(
      input = input,
      settings_data = settings_data,
      current_settings = current_settings,
      tool_family = tool_family,
      req_id = req_id
    )

    current_settings <- runtime_model$current_settings
    model_selected <- runtime_model$model_selected
    excel_deep_on <- runtime_model$excel_deep_on
    excel_deep_level <- runtime_model$excel_deep_level
    coding_deep_on <- runtime_model$coding_deep_on
    coding_deep_level <- runtime_model$coding_deep_level
    mcp_reasoning_stream_on <- runtime_model$mcp_reasoning_stream_on

    # Langflow araçları için standart (simüle) düşünme paneli kullanılır (spinner değil).
    values$typing <- TRUE
    thinking_panel_plan <- mergen_build_thinking_panel_plan(
      tool_family = tool_family,
      settings_data = settings_data,
      resolved_model_id = model_selected,
      reasoning_will_stream_override = if (isTRUE(mcp_reasoning_stream_on)) TRUE else NULL,
      force_simulated_panel = is_langflow_tool_family(tool_family, api_config, require_config = FALSE)
    )
    mergen_show_send_message_thinking_wrapper(session, thinking_panel_plan, request_id = req_id)

    # Durdur butonunu göster
    shinyjs::runjs("$('#send_stop_btn i').attr('class', 'fa-solid fa-stop');")
    shinyjs::runjs("$('#send_stop_btn').addClass('stop-mode');")
    # Erişilebilirlik: durdur kipinde ekran okuyucu etiketi (aria-label) de güncellenir.
    shinyjs::runjs("$('#send_stop_btn').attr('title', 'Durdur').attr('aria-label', 'Üretimi durdur');")
    if (is.function(session$userData$mergen_istem_kabul_bildir)) session$userData$mergen_istem_kabul_bildir(user_prompt_msg)  # kabul, eşzamanlı analizden ÖNCE iletilir

    values$is_sending <- TRUE
    # Slotu asenkron yaşam döngüsüne devret (artık cleanup/abort + TTL bırakır).
    values$backpressure_token <- bp_admission$token
    values$backpressure_request_id <- req_id
    bp_handoff <- TRUE
    stop_generation(FALSE)

    recent_history_limit <- if ((identical(tool_family, "none") || identical(tool_family, "coding")) &&
                                uploaded_count == 0) 3 else 5

    # include_in_context filtresi + Langflow imzalı Kaynakça işaretleyicisini LLM
    # bağlamından söker (mesajda/DB'de kalır, model geçmişine taşınmaz).
    context_messages <- mergen_prepare_context_messages(existing_context %||% isolate(values$messages))

    recent_messages <- tail(context_messages, recent_history_limit)
    recent_messages <- Filter(function(m) {
      is.null(m$content) || !grepl("[ Toplam Dosya Sayısı:", m$content, fixed = TRUE)
    }, recent_messages)

    log_debug("[FILE CONTEXT] Oturumdaki dosya sayısı: {uploaded_count} - {paste(uploaded_names, collapse = ', ')}")

    messages_to_process <- recent_messages

    # ------------------------------------------------------------------------
    # Faz 6 (§5.10): analiz sonrası LLM gönderim aşaması, ADLANDIRILMIŞ bir
    # devam (continuation) kapanışıdır. Senkron yol bunu doğrudan çağırır;
    # asenkron PK yolu ise işçi geri çağrısından, istek-kimliği koruması
    # geçtikten SONRA çağırır. Tek bir gövde olması bilinçlidir: iki ayrı
    # kopya, MERGEN_PK_ASYNC açıldığında sessiz davranış farkı üretirdi.
    #
    # Kapanış lexical kapsam kullanır; hiçbir bağımlılık elle taşınmaz.
    # `return()` çağrıları burada kapanıştan döner ve kapanış send_message'ın
    # SON ifadesi olduğu için davranış birebir korunur.
    # ------------------------------------------------------------------------
    # PK asenkron yolu doldurur; diğer akışlarda NULL kalır ve davranış değişmez.
    mergen_send_message_api_key_snapshot <- NULL

    run_llm_request_stage <- function(messages_to_process, analysis_max_tokens = NULL) {
      if (!is.null(analysis_max_tokens)) {
        current_settings$max_output_tokens <- analysis_max_tokens
      }

      prompt_plan <- mergen_prepare_send_message_prompting(
        tool_family = tool_family,
        uploaded_count = uploaded_count,
        settings_data = settings_data,
        messages_to_process = messages_to_process
      )

      messages_to_process <- prompt_plan$messages_to_process
      system_msg <- prompt_plan$system_msg
      selected_char_id <- prompt_plan$selected_char_id
      temperature_value <- prompt_plan$temperature_value

      log_debug("[STYLE] Karakter: {selected_char_id} (sıcaklık: {sprintf('%.2f', temperature_value)})")

      # DOSYA ÖZETLEME MODU
      if (identical(tool_family, "summarization")) {
        summarization_ctx <- list(
          session = session,
          input = input,
          output = output,
          values = values,
          settings_data = settings_data,
          ai_processor = ai_processor,
          stop_generation = stop_generation,
          active_request_id = active_request_id,
          perf_tracker = perf_tracker,
          api_config = api_config,
          current_user_id = effective_user_id,
          uploaded_count = uploaded_count,
          user_message_text = user_message_text,
          current_session_files = current_session_files,
          user_prompt_msg = user_prompt_msg,
          chat_id_val = isolate(values$current_chat_id),
          saved_chats_data = saved_chats_data,
          followup_tools = followup_tools,
          fallback_followup_tool = fallback_followup_tool,
          request_start_time = request_start_time,
          add_message_fn = add_message_fn,
          reset_chat_state_fn = reset_chat_state_fn
        )
        handle_summarization_mode(summarization_ctx)
        return(invisible(NULL))

      # GÖRSEL OLUŞTURMA MODU
      } else if (identical(tool_family, "image")) {
        image_ctx <- list(
          session = session, input = input, values = values,
          settings_data = settings_data,
          user_message_text = user_message_text,
          current_user_id = effective_user_id,
          stop_generation = stop_generation,
          active_request_id = active_request_id,
          add_message_fn = add_message_fn, reset_chat_state_fn = reset_chat_state_fn
        )
        handle_image_generation_mode(image_ctx)
        return(invisible(NULL))

      # LANGFLOW MODU: runtime==langflow ise her koşulda buraya girer; yapılandırma
      # eksikse handler net hata verir (normal LLM'ye SESSİZCE düşülmez).
      } else if (is_langflow_tool_family(tool_family, api_config, require_config = FALSE)) {
        handle_langflow_chat_mode(mergen_build_langflow_ctx(
          session = session, input = input, values = values, settings_data = settings_data,
          tool_family = tool_family, user_message_text = user_message_text,
          effective_user_id = effective_user_id, stop_generation = stop_generation,
          active_request_id = active_request_id, add_message_fn = add_message_fn,
          reset_chat_state_fn = reset_chat_state_fn, api_config = api_config
        ))
        return(invisible(NULL))

      } else {
        context_plan <- mergen_build_uploaded_files_context_messages(
          tool_family = tool_family,
          uploaded_count = uploaded_count,
          uploaded_names = uploaded_names,
          recent_messages = recent_messages,
          system_msg = system_msg,
          session = session,
          messages_to_process = messages_to_process,
          model_selected = model_selected,
          api_config = api_config
        )

        messages_to_process <- context_plan$messages_to_process
      }

      # API anahtarı kontrolü
      api_key_plan <- NULL
      {
        # PK asenkron yolunda anahtar GÖNDERİM ANINDA dondurulmuştur (işçi de
        # aynı planı taşır); burada yeniden çözmek, analiz başarılıyken "API
        # anahtarı eksik" ile bitmesine yol açardı.
        api_key_plan <- mergen_send_message_api_key_snapshot %||% tryCatch(
          mb_api_key_get_cached_for_send(
            session = session, require_auth = TRUE,
            allow_default = NULL, clear_on_mismatch = TRUE
          ),
          error = function(e) list(key = "", source = "missing", owner = NULL)
        )

        api_key_val <- as.character(api_key_plan$key %||% "")[1]

        # Plan DONDURULAMADIYSA canlı çözüme DÜŞÜLMEZ: aynı istek iki farklı
        # yapılandırma durumundan derlenirdi.
        if (identical(as.character(api_key_plan$source %||% "")[1], "snapshot_failed")) {
          abort_send_message(message = paste0(
            "API anahtarı gönderim anında çözümlenemedi; istek durduruldu."
          ), type = "error")
          return(invisible(NULL))
        }
        if (is.na(api_key_val) || !nzchar(api_key_val)) {
          abort_send_message(
            message = "API anahtarı eksik. Ayarlar > Model Ayarları > API Anahtarı Güncelleme üzerinden girin.",
            type = "error"
          )
          return(invisible(NULL))
        }
      }

      chat_id_val <- isolate(values$current_chat_id)

      # Model daha önce tek noktadan çözüldü; burada yalnızca ayarlara sabitlenir.
      log_info(sprintf(
        "[DERIN DUSUNME] arac=%s excel=%s/%s coding=%s/%s -> model=%s",
        tool_family,
        excel_deep_on,
        excel_deep_level,
        coding_deep_on,
        coding_deep_level,
        model_selected
      ))

      current_settings$current_user_id <- effective_user_id
      current_settings$tool_family <- tool_family

      # Yalnızca gerçek MCP araç çağrısı için MCP aktif edilir
      current_settings$enable_mcp_tools <- identical(tool_family, "mcp_excel")

      current_settings$temperature      <- temperature_value
      current_settings$uploaded_files   <- uploaded_names
      current_settings$shiny_session    <- session
      current_settings$api_key_override <- api_key_val
      current_settings$api_key_source <- api_key_plan$source %||% "unknown"

      # Düz hızlı sohbette ilk-token öncesi MCP/dosya hazırlığı atlanır; oturum
      # snapshot'ı yine de güvenle boşaltılır (önceki MCP isteğinden artık kalmasın).
      plain_fast_chat <- mergen_is_plain_fast_chat(
        tool_family, uploaded_count, current_settings, settings_data
      )
      if (isTRUE(plain_fast_chat)) {
        current_settings$mcp_registry_snapshot <- update_mcp_registry_snapshot_fn(list())
      } else {
        current_settings$mcp_registry_snapshot <- mergen_prepare_mcp_session_files(
          session = session, file_manager_data = file_manager_data,
          uploaded_names = uploaded_names, effective_user_id = effective_user_id,
          current_settings = current_settings,
          cache_mcp_file_locally_fn = cache_mcp_file_locally_fn,
          update_mcp_registry_snapshot_fn = update_mcp_registry_snapshot_fn,
          tool_family = tool_family
        )$mcp_snapshot
      }

      # Dosya yollarını Excel modunda ilet
      current_settings$file_paths <- list()
      if (identical(tool_family, "mcp_excel") && length(uploaded_names) > 0) {
        registry_paths <- session_user_data_get_list(session, "current_session_files")
        for (fname in uploaded_names) {
          file_obj <- registry_paths[[fname]]
          if (!is.list(file_obj)) next

          full_path <- file_obj$path %||% file_obj$datapath
          if (is.null(full_path) || !nzchar(full_path)) next

          current_settings$file_paths[[fname]] <- as.character(full_path)
          log_debug("[FILE PATH ADDED] {fname} -> {full_path}")
        }
      }

      # Model seçilmemişse varsayılanı kullan
      if (is.null(model_selected) || model_selected == "") {
        model_selected <- api_config$local_models[1]
      }

      current_settings$model_selection <- model_selected

  	# Düşünmeli SQL/Proje analizi akış planı. Model yetenekleri R/config_api.R
  	# içindeki local_model_capabilities tarafından bildirilir; regex tahmini yok.
  	# Düşünmeli SQL/Proje analizi artık canlı Düşünce Akışı için gerçek SSE ile
  	# akıtılır; işçi tarafı non-streaming geri dönüşü güvenlik ağı olarak açılır.
  	# TTS açıkken veya streaming kapalıyken eski güvenli non-streaming korunur.
  	thinking_model_detected <- tryCatch(
  	  isTRUE(is_thinking_model(model_selected)),
  	  error = function(e) FALSE
  	)
  	sql_stream_plan <- mergen_sql_analysis_stream_plan(
  	  tool_family = tool_family,
  	  thinking_model = thinking_model_detected,
  	  enable_streaming = isTRUE(current_settings$enable_streaming),
  	  enable_mcp_tools = isTRUE(current_settings$enable_mcp_tools),
  	  enable_tts_audio = isTRUE(settings_data$enable_tts_audio)
  	)
  	force_non_streaming_sql <- isTRUE(sql_stream_plan$force_non_streaming)
  	if (isTRUE(sql_stream_plan$allow_non_streaming_fallback)) {
  	  current_settings$allow_non_streaming_fallback <- TRUE
  	}

      stream_profile <- mergen_build_stream_profile(
        tool_family = tool_family,
        uploaded_count = uploaded_count,
        settings_data = settings_data,
        force_non_streaming_sql = force_non_streaming_sql
      )

      log_debug("Mesaj gönderiliyor, model: {model_selected}")
  	if (isTRUE(sql_stream_plan$allow_non_streaming_fallback)) {
  	  log_debug("[MONITORING] Düşünmeli SQL/Proje analizi: canlı SSE Düşünce Akışı + non-streaming güvenlik ağı")
  	}
  	if (isTRUE(force_non_streaming_sql)) {
  	  log_debug("[MONITORING] SQL analizi için düşünmeli model tespit edildi; streaming kapatılıp non-streaming kullanılacak")
  	}

      log_info(sprintf(
        "[CHAT PERF] LLM isteği hazırlanıyor - yol=%s, profil=%s, gecen=%.3f sn",
        tool_family,
        stream_profile$label,
        as.numeric(difftime(Sys.time(), request_start_time, units = "secs"))
      ))

      # LLM çağrısı: Streaming veya Non-streaming
      if (isTRUE(current_settings$enable_streaming) &&
          !isTRUE(current_settings$enable_mcp_tools) &&
          !isTRUE(settings_data$enable_tts_audio) &&
          !isTRUE(force_non_streaming_sql)) {
        # GERÇEK SSE modu
        log_debug("[MONITORING] AI isteği başlatılıyor (GERÇEK SSE modu)")

        # Kritik yol dostu: varsayılan olarak yalnızca hafif sayım/boyut özeti
        # yazılır. Tam istem/ayar dökümü yalnızca açık tanılama bayrağıyla üretilir.
        mergen_log_llm_request_debug(
          "LLM_REQUEST_TRUE_STREAMING", model_selected, messages_to_process, current_settings
        )

        true_stream_ctx <- list(
          session = session,
          input = input,
          output = output,
          values = values,
          settings_data = settings_data,
          stop_generation = stop_generation,
          active_request_id = active_request_id,
          perf_tracker = perf_tracker,
          api_config = api_config,
          current_user_id = effective_user_id,
          current_settings = current_settings,
          model_selected = model_selected,
          messages_to_process = messages_to_process,
          user_message_text = user_message_text,
          user_prompt_msg = user_prompt_msg,
          chat_id_val = chat_id_val,
          pending_chat_title = pending_chat_title,
          saved_chats_data = saved_chats_data,
          add_message_fn = add_message_fn,
          reset_chat_state_fn = reset_chat_state_fn,
          followup_tools = followup_tools,
          fallback_followup_tool = fallback_followup_tool,
          request_start_time = request_start_time,
          stream_profile = stream_profile,
          request_id = req_id
        )

        handle_true_streaming_mode(true_stream_ctx)

      } else if (isTRUE(current_settings$enable_streaming) &&
                 !isTRUE(current_settings$enable_mcp_tools) &&
                 !isTRUE(force_non_streaming_sql)) {
        # TTS (Yanıtları Seslendir) açık streaming yolu ayrı işleyiciye taşındı;
        # gerçek SSE (handle_true_streaming_mode) ve non-streaming dalları gibi
        # simetriktir. Stale-istek/durdurma kararları istek kimliği kapsamlı kalır.
        streaming_tts_ctx <- list(
          session = session,
          values = values,
          settings_data = settings_data,
          stop_generation = stop_generation,
          active_request_id = active_request_id,
          perf_tracker = perf_tracker,
          api_config = api_config,
          ai_processor = ai_processor,
          tts_processor = tts_processor,
          followup_tools = followup_tools,
          fallback_followup_tool = fallback_followup_tool,
          simulate_streaming_stoppable_fn = simulate_streaming_stoppable_fn,
          cleanup_send_message = cleanup_send_message,
          abort_send_message = abort_send_message,
          current_settings = current_settings,
          model_selected = model_selected,
          messages_to_process = messages_to_process,
          user_message_text = user_message_text,
          user_prompt_msg = user_prompt_msg,
          chat_id_val = chat_id_val,
          current_user_id = effective_user_id,
          request_id = req_id
        )
        handle_streaming_tts_mode(streaming_tts_ctx)

      } else {
        # NON-STREAMING modu
        log_debug("[MONITORING] AI isteği başlatılıyor (NON-STREAMING modu)")
        generate_non_streaming_stoppable_fn(
          messages_to_process,
          current_settings,
          user_prompt_msg,
          chat_id_val,
          model_selected,
          last_user_text = user_message_text,
          current_user_id = effective_user_id,
          request_id = req_id
        )
      }

      invisible(NULL)
    }

    # SQL Analizi modu: yürütme senkron (MERGEN_PK_ASYNC=false) veya asenkron
    # olabilir. Karar ve yaşam döngüsü R/server_handler_pk_async.R'dedir; bu
    # dosya yalnızca delege eder ve devamı sağlar.
    if (identical(tool_family, "sql_analysis")) {
      # GÖNDERİM ANI anlık görüntüleri (ayarlar + etkin API anahtarı planı):
      # asenkron kipte devam kapanışı dakikalar sonra çalışır ve canlı reaktif
      # nesneyi yeniden okumak aynı isteği İKİ farklı durumdan derlerdi.
      pk_dispatch_snapshot <- mergen_pk_send_snapshot(session, settings_data)
      # BOŞ ANLIK GÖRÜNTÜ KABUL EDİLMEZ. `mergen_pk_send_snapshot()` hem
      # `reactiveValuesToList()` hem `as.list()` başarısız olduğunda `list()`
      # döner; `list()` `NULL` OLMADIĞI için `%||%` onu korur ve `settings_data`
      # isteğin geri kalanı boyunca BOŞ kalırdı: derin düşünme, detay seviyesi
      # ve TTS gibi gönderim-anı ayarları sessizce varsayılana düşerdi.
      if (is.list(pk_dispatch_snapshot$settings) &&
          length(pk_dispatch_snapshot$settings) > 0L) {
        settings_data <- pk_dispatch_snapshot$settings
      }
      mergen_send_message_api_key_snapshot <- pk_dispatch_snapshot$api_key_plan

      pk_outcome <- mergen_pk_analysis_execute(list(
        session = session,
        values = values,
        user_message_text = user_message_text,
        messages_to_process = messages_to_process,
        deep_thinking = isTRUE(settings_data$analysis_deep_thinking),
        analysis_detail = settings_data$analysis_detail_level %||% "standart",
        req_id = req_id,
        active_request_id = active_request_id,
        stop_generation = stop_generation,
        cleanup_send_message = cleanup_send_message,
        add_message_fn = add_message_fn,
        continue_fn = run_llm_request_stage
      ))

      # `deferred` = işçi gönderildi; devam GERİ ÇAĞRIDA çalışır (hemen dönülür).
      if (!identical(pk_outcome$action, "continue")) {
        if (!identical(pk_outcome$action, "deferred")) cleanup_send_message()
        if (identical(pk_outcome$action, "answer")) {
          # Çipler SOHBET MESAJI kimliğini hedefler: tarayıcı `message_wrapper_<id>`
          # arar, `req_id` böyle bir düğüme KARŞILIK GELMEZ. Çipler yanıtla BİRLİKTE.
          pk_message_id <- add_message_fn(pk_outcome$answer, "ai")  # KİMLİK ALANI AŞAĞIDA ÇIKARILIR: `add_message_fn()` bir mesaj NESNESİ döndürür (`list(id=, db_id=, ...)`) ve nesnenin kendisi hiçbir DOM düğümüne karşılık gelmez; çıkarılmadığında çipler HER doğrudan-yanıt PK sonucunda DÜŞÜYORDU (`R/server_handler_pk_async.R` aynı tüketici için zaten `id` çıkarır).
          if (exists("mergen_pk_emit_chips", mode = "function", inherits = TRUE)) {
            try(mergen_pk_emit_chips(list(session = session, req_id = req_id),
                                     pk_outcome$chips,
                                     message_id = as.character((if (is.list(pk_message_id)) pk_message_id$id else pk_message_id) %||% "")[1]), silent = TRUE)
          }
        }
        return(invisible(NULL))
      }

      return(run_llm_request_stage(
        pk_outcome$messages_to_process,
        pk_outcome$max_output_tokens
      ))
    }

    run_llm_request_stage(messages_to_process)
  }

  # Başlık üreticisi olarak doğrudan paylaşılan yardımcı kullanılır;
  # yerel sarmalayıcı fonksiyon eklenmez (regex tabanlı fonksiyon sayım
  # bütçesini gereksiz yere şişirmemek için).

  # Fonksiyonları döndür
  list(
    send_message = send_message
  )
}