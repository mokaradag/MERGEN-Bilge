# ==============================================================================
# Dosya Yolu: R/helpers_llm_api.R
# Açıklama:   Temel LLM API çağrı fonksiyonları (call_local_llm, call_llm_with_retry).
#              Kimlik doğrulama, istek gönderme, yanıt ayrıştırma ve Kaynakça oluşturma
#              işlemlerini kapsar. global.R tarafından config_api.R'den sonra source() ile çağrılır.
# ==============================================================================

# --- DEBUG LOG YARDIMCISI ---
# mergen.debug seçeneği TRUE ise konsola yazar, değilse sessizce geçer
mergen_debug_cat <- function(...) {
  if (isTRUE(getOption("mergen.debug", FALSE))) {
    cat(...)
  }
}

# --- ANA LLM API ÇAĞRI FONKSİYONU ---
# İşçi güvenli (worker-safe) LLM çağrısı - orijinal çalışan sürümden korunmuştur
call_local_llm <- function(chat_history, current_settings) {
  llm_start_time <- Sys.time()
  selected_model <- current_settings$model_selection

  creds <- resolve_local_llm_credentials(selected_model)
  api_url <- creds$endpoint
  if (!nzchar(api_url)) {
    stop("API endpoint not found in configuration")
  }

	default_api_key <- creds$default_api_key %||% ""
	allow_user_key <- isTRUE(creds$allow_user_key)

	# Sunucu tarafindan yonetilen endpoint'lerde kullanici anahtari veya
	# api_key_override kesinlikle kullanilmaz. Bu endpoint'lerde sadece
	# .Renviron icinden cozulenen varsayilan endpoint anahtari kullanilir.
	api_key <- ""

	if (allow_user_key) {
	  api_key <- as.character(current_settings$api_key %||% current_settings$api_key_override %||% "")
	  if (!nzchar(api_key)) {
		sess <- current_settings$shiny_session %||% NULL
		if (!is.null(sess) && !is.null(sess$userData$ai_api_key)) {
		  api_key <- as.character(sess$userData$ai_api_key)[1]
		}
	  }
	} else {
	  api_key <- as.character(default_api_key)[1] %||% ""
	}

	if (!nzchar(api_key) && nzchar(default_api_key)) {
	  api_key <- as.character(default_api_key)[1]
	}
	
  # Yerel uçlar (Ollama/LM Studio vb.) için anahtar zorunlu değil
  is_local_noauth <- grepl("(?i)(localhost|127\\.0\\.0\\.1|ollama)", api_url)
  if (!nzchar(api_key) && !is_local_noauth) {
    stop("AUTH_MISSING_KEY: Kullanıcı API anahtarı bulunamadı. Lütfen Ayarlar > Model Ayarları > API Anahtarı Güncelleme üzerinden girin.")
  }

  messages_payload <- lapply(chat_history, function(msg) {
    role_val <- NULL
    if (!is.null(msg$type)) {
      role_val <- if (identical(msg$type, "user")) "user"
        else if (identical(msg$type, "system")) "system"
        else "assistant"
    } else if (!is.null(msg$role)) {
      role_val <- tolower(as.character(msg$role))
      if (!(role_val %in% c("user", "assistant", "system"))) {
        role_val <- "user"
      }
    } else {
      role_val <- "user"
    }

    content_val <- NULL
    if (!is.null(msg$content)) {
      content_val <- msg$content
    } else if (!is.null(msg$message)) {
      content_val <- msg$message
    } else {
      content_val <- as.character(msg)
    }

    list(role = role_val, content = content_val)
  })

  # Sıcaklık ve maksimum token ayarları
  temp_value <- if (!is.null(current_settings$temperature)) current_settings$temperature else 0.4
  # Varsayilan cikti token limiti yuksek tutulur; uzun kod bloklari/yanitlar
  # kesilmesin (modeller >=128k baglam). Onceki 4096 limiti uzun kod bloklarini
  # kesiyordu (issue #7). MERGEN_MAX_OUTPUT_TOKENS ile ayarlanabilir.
  # Worker-guvenli: yalnizca base fonksiyonlar (helper worker'a tasinmaz).
  max_tokens_val <- current_settings$max_output_tokens
  if (is.null(max_tokens_val)) {
    max_tokens_val <- suppressWarnings(as.integer(Sys.getenv("MERGEN_MAX_OUTPUT_TOKENS", "")))
    if (is.na(max_tokens_val) || max_tokens_val < 256L) max_tokens_val <- 32768L
  }

  body <- list(
    model = selected_model,
    messages = messages_payload,
    stream = FALSE,
    max_tokens = max_tokens_val
  )

  # Düşünmeli modeller bazı uçlarda temperature alanını reddedebiliyor
  if (!should_omit_temperature(selected_model)) {
    body$temperature <- temp_value
  }

  # Yalnızca JSON bekleyen çağrılar düşünmeyi kapatır ve bütçesini korur
  # (bkz. R/helpers_llm_structured_output.R).
  yapisal <- isTRUE(current_settings$structured_output)
  dusunebilir <- yapisal && llm_structured_may_think(selected_model)
  if (dusunebilir) body <- llm_structured_request_body(body, thinking = TRUE)

  # İşletmen sınırları ayrılan düşünme payından önce gelir.
  if (exists("apply_model_request_overrides", mode = "function", inherits = TRUE)) {
    body <- apply_model_request_overrides(body, selected_model)
    if (dusunebilir && is.list(body$chat_template_kwargs)) body$chat_template_kwargs$enable_thinking <- FALSE
  }

  # Yerel uçlarda boş Authorization başlığını GÖNDERME
  hds <- list(`Content-Type` = "application/json")
  if (nzchar(api_key)) hds$Authorization <- paste("Bearer", api_key)

	# Non-streaming LLM istekleri icin zaman asimi suresi.
	# Dusunen modeller yogunluk altinda daha uzun surebilecegi icin
	# varsayilan sureyi tek noktadan yonetiyoruz.
	request_timeout_sec <- suppressWarnings(as.numeric(
	  current_settings$request_timeout_sec %||%
		getOption("mergen.llm_timeout_sec", Sys.getenv("MERGEN_LLM_TIMEOUT_SEC", "1800"))
	))

	if (is.na(request_timeout_sec) || request_timeout_sec <= 0) {
	  request_timeout_sec <- 1800
	}

  log_info(sprintf(
    "[LLM REQUEST FINAL] path=local_llm stream=%s payload_model=%s",
    as.character(body$stream %||% NA),
    as.character(body$model %||% "")
  ))

  # Faz 6 (§5.10): PK analizinde bloklayan LLM çağrısı GERÇEKTEN iptal
  # edilebilir olmalıdır. curl'ün ilerleme geri çağrısı `FALSE` döndüğünde
  # aktarım anında kesilir; böylece Durdur, çağrı bitene kadar beklemek yerine
  # tek bir yoklama aralığında gözlenir. Aktif bir PK kapısı yoksa BOŞ
  # yapılandırma döner ve diğer LLM yolları etkilenmez.
  # Arka plan işleri (ör. dosya özeti) `mergen.llm.stop_check` kapısıyla
  # süren aktarımı keser; oturum kapanınca/sahip değişince işçi serbest kalır.
  genel_kapi <- getOption("mergen.llm.stop_check", NULL)
  iptal_cfg <- if (exists("pk_http_cancel_config", mode = "function", inherits = TRUE)) {
    tryCatch(pk_http_cancel_config(if (is.function(genel_kapi)) genel_kapi), error = function(e) NULL)
  } else {
    NULL
  }

  istek_gonder <- function(govde) {
    mergen_perf_time(
      "llm.http_post",
      tryCatch(
        httr::POST(
          url = api_url,
          body = govde,
          encode = "json",
          do.call(httr::add_headers, hds),
          httr::timeout(request_timeout_sec),
          # Etkin iptal kapısı yoksa boş yapılandırma hiçbir ayar eklemez.
          iptal_cfg %||% httr::config()
        ),
        error = function(e) {
          stop(sprintf("API_CONNECTION_ERROR: %s", conditionMessage(e)))
        }
      ),
      fields = list(model = selected_model, stream = FALSE, timeout_sec = request_timeout_sec)
    )
  }

  son_an <- proc.time()[["elapsed"]] + request_timeout_sec
  response <- istek_gonder(body)

  # Düşünme anahtarını tanımayan uç nokta isteği reddeder; anahtarsız TEK yineleme.
  anahtarsiz <- NULL
  if (yapisal && httr::status_code(response) %in% c(400L, 422L)) {
    tani <- tryCatch(httr::content(response, "text", encoding = "UTF-8"), error = function(e) NULL)
    if (identical(body$chat_template_kwargs$enable_thinking, FALSE) &&
        llm_structured_switch_rejected(tani)) {
      iptal <- (is.function(genel_kapi) && isTRUE(tryCatch(genel_kapi(), error = function(e) TRUE))) ||
        (exists("pk_stage_halted", mode = "function") && isTRUE(pk_stage_halted()))
      request_timeout_sec <- son_an - proc.time()[["elapsed"]]
      if (!iptal && request_timeout_sec >= 0.001) {
        anahtarsiz <- llm_structured_body_without_switch(body, max_tokens_val)
        # İşletmenin belirlediği belirteç sınırı yinelemede de geçerlidir.
        if (exists("apply_model_request_overrides", mode = "function", inherits = TRUE))
          anahtarsiz$max_tokens <- apply_model_request_overrides(anahtarsiz, selected_model)$max_tokens
        response <- istek_gonder(anahtarsiz)
      }
    }
  }

  if (httr::status_code(response) >= 400) {
    error_content <- try(httr::content(response, "text", encoding = "UTF-8"), silent = TRUE)
    stop(sprintf("API_HTTP_ERROR_%d: %s",
                 httr::status_code(response),
                 if(!inherits(error_content, "try-error")) substr(error_content, 1, 200) else ""))
  }

  response_content <- mergen_perf_time(
    "llm.parse_response",
    httr::content(response, "parsed"),
    fields = list(model = selected_model, status = httr::status_code(response))
  )

  # İçerik ve kaynakları çıkar
  if (yapisal) {
    ai_content <- llm_structured_answer_text(response_content,
      allow_reasoning_fallback = should_allow_reasoning_fallback(selected_model))
    log_info(llm_structured_log_line(
      response_content, ai_content, switch_dropped = !is.null(anahtarsiz)
    ))
  } else {
    yanit <- extract_llm_content_and_sources(response_content, model_id = selected_model)
    ai_content <- append_clickable_sources(yanit$content, yanit$sources)
  }

  if (!(is.character(ai_content) && length(ai_content) > 0 && nzchar(ai_content[1]))) {
    stop("EMPTY_RESPONSE: AI yanıtı boş veya geçersiz (content yok).")
  }

  if (!yapisal) ai_content <- strip_planner_text(ai_content)

  # --- Sağlamlaştırma: her zaman scalar string döndür ---
  if (!is.character(ai_content) || length(ai_content) == 0 || is.na(ai_content[1])) {
    ai_content <- ""
  } else {
    ai_content <- as.character(ai_content)[1]
  }
  if (!nzchar(ai_content)) ai_content <- ""

  # Dönüş özeti
  mergen_debug_cat("[LOCAL_LLM] returning shape=list content_nchar=", nchar(ai_content),
      " duration_s=", as.numeric(difftime(Sys.time(), llm_start_time, units = "secs")),
      "\n", sep = "")

  return(list(
    content  = ai_content,
    duration = as.numeric(difftime(Sys.time(), llm_start_time, units = "secs"))
  ))
}

# --- YENİDEN DENEME MEKANİZMASI ---
# API çağrılarında hata durumunda üstel geri çekilmeyle yeniden dener
# İPTAL EDİLMİŞ İSTEK YENİDEN DENENMEZ.
#
# PK iptali (`pk_http_cancel_config()`) aktarımı curl'ün ilerleme geri
# çağrısından koparır; bu kopma buraya sıradan bir `API_CONNECTION_ERROR`
# olarak ulaşır. Her hatayı yeniden denenebilir sayan eski döngü, kullanıcı
# Durdur'a bastıktan SONRA 2 sn bekleyip yeni bir POST atıyor, sonra 4 sn daha
# bekleyip bir tane daha atıyordu: iptal, terminal duruma ulaşmayı ~6 sn
# geciktiriyor ve iptal edilmiş isteğin arkasından ek LLM çağrıları
# başlatıyordu.
.pk_llm_retry_cancelled <- function(e) {
  ileti <- tryCatch(conditionMessage(e), error = function(err) "")
  genel_kapi <- getOption("mergen.llm.stop_check", NULL)
  if (is.function(genel_kapi) && isTRUE(try(genel_kapi(), silent = TRUE))) return(TRUE)

  if (exists("pk_http_cancelled_error", mode = "function", inherits = TRUE) &&
      isTRUE(tryCatch(pk_http_cancelled_error(ileti), error = function(err) FALSE))) {
    return(TRUE)
  }

  # Aşama kapısı GERÇEKTEN durmuşsa (Durdur ya da son tarih) yeniden deneme
  # anlamsızdır: yeni çağrı da aynı kapıdan dönerdi.
  exists("pk_stage_halted", mode = "function", inherits = TRUE) &&
    isTRUE(tryCatch(pk_stage_halted(), error = function(err) FALSE))
}

call_llm_with_retry <- function(chat_history, settings, max_retries = 3) {
  for (i in 1:max_retries) {
    sonuc <- tryCatch({
      res <- call_local_llm(chat_history, settings)
      # Geriye uyumluluk: eski çağrılar character bekliyorsa list'e sar
      if (is.character(res)) {
        res <- list(content = as.character(res)[1] %||% "", duration = NA_real_)
      }
      list(ok = TRUE, value = res)
    }, error = function(e) {
      if (i == max_retries || .pk_llm_retry_cancelled(e)) stop(e)
      Sys.sleep(2^i)
      # BEKLEME SIRASINDA DURDUR'A BASILABİLİR: kapı yalnızca hata anında
      # yoklandığında, geri çekilme süresi boyunca gelen iptal görülmez ve
      # ZATEN iptal edilmiş bir analiz için yeni bir POST atılırdı.
      if (.pk_llm_retry_cancelled(e)) stop(e)
      list(ok = FALSE, value = NULL)
    })

    if (isTRUE(sonuc$ok)) return(sonuc$value)
  }
}