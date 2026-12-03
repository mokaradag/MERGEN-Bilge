# ==============================================================================
# Dosya Yolu: R/server_handler_image_generation.R
# Açıklama: Görsel oluşturma modunun (DALL-E-3) işleyici fonksiyonu.
#           server_send_message.R'den ayrıştırılarak modülerlik artırılmıştır.
# ==============================================================================

mergen_resolve_image_api_key <- function(session) {
  tryCatch(
    mb_api_key_get_feature_key_value(
      session = session,
      require_auth = TRUE,
      clear_on_mismatch = TRUE
    ),
    error = function(e) ""
  )
}

# Görsel oluşturma işçi görevi fabrikası. Kapanış yalnızca kullandığı skaler
# değerleri taşır: işleyici çerçevesinde üretilen kapanış ortamıyla birlikte
# `ctx`'i (oturum, reaktif değerler) otomatik modda işçiye serileştiriyordu.
mergen_image_generation_task_fn <- function(prompt, api_key, size, quality, user_id, chat_id) {
  force(prompt); force(api_key); force(size); force(quality); force(user_id); force(chat_id)
  function() {
    generate_image(
      prompt = prompt,
      api_key = api_key,
      size = size,
      quality = quality,
      user_id = user_id,
      chat_id = chat_id
    )
  }
}

# Görsel oluşturma modunu işle
# ctx: mesaj gönderme bağlamındaki tüm gerekli değişkenleri içeren liste
# Döndürür: TRUE (işlendi ve erken dönüş yapılmalı)
handle_image_generation_mode <- function(ctx) {

  log_debug("[IMAGE_MODE] Görsel Uzmanı modu aktif - görsel oluşturma başlatılıyor")

  chat_size <- ctx$input$chat_image_size
  chat_quality_hd <- isTRUE(ctx$input$chat_image_quality_hd)

  image_size <- if (!is.null(chat_size) && nzchar(chat_size)) {
    chat_size
  } else {
    ctx$settings_data$image_size %||% "1024x1024"
  }

  image_quality <- if (chat_quality_hd) "hd" else {
    if (isTRUE(ctx$settings_data$image_quality_hd)) "hd" else "standard"
  }

  api_key_for_image <- mergen_resolve_image_api_key(ctx$session)

  if (!nzchar(api_key_for_image)) {
    removeUI(selector = "#typing-animation-wrapper", immediate = TRUE)
    ctx$values$typing <- FALSE
    ctx$add_message_fn("\U000026A0\U0000FE0F Görsel oluşturmak için API anahtarı gerekli. Lütfen Ayarlar sayfasından API anahtarınızı girin.", "ai_diagnostic")
    ctx$reset_chat_state_fn()
    return(TRUE)
  }

  # Yükleme göstergesi güncelle
  removeUI(selector = "#typing-animation-wrapper", immediate = TRUE)
  insertUI(
    selector = "#chat_content_container",
    where = "beforeEnd",
    ui = div(
      id = "typing-animation-wrapper",
      class = "message-bubble",
      style = "display: flex; justify-content: center; padding: 20px;",
      div(class = "image-generating",
        div(class = "image-generating-spinner"),
        div(class = "image-generating-text", "Görsel oluşturuluyor... Bu işlem 30 saniye ile 2 dakika arasında sürebilir.")
      )
    ),
    immediate = TRUE
  )
  shinyjs::runjs("window.smartScrollToBottom();")

  # Asenkron görsel oluşturma için değişkenleri yakala
  current_user_id_local <- ctx$current_user_id
  current_chat_id_local <- ctx$values$current_chat_id
  user_prompt_local <- ctx$user_message_text
  image_size_local <- image_size
  image_quality_local <- image_quality
  api_key_local <- api_key_for_image

  # Yarış koruması: bu isteğin kimliğini yakala. Görsel oluşturma 30 sn ile
  # 2 dk arası sürebildiğinden, kullanıcı durdurup yeni bir istek başlatırsa
  # bayat sonucun yeni isteğin yazma alanını/sohbetini ezmemesi gerekir.
  active_request_id_local <- ctx$active_request_id
  stop_generation_local <- ctx$stop_generation
  req_id_local <- tryCatch(
    if (is.function(active_request_id_local)) active_request_id_local() else NULL,
    error = function(e) NULL
  )

  # Bayatlık kontrolü: yalnızca aktif istek kimliği bilinebiliyor ve istek
  # gerçekten bayatlamışsa TRUE döner. Kimlik yoksa eski davranış korunur.
  is_stale_image_request <- function() {
    if (!is.function(active_request_id_local) || is.null(req_id_local)) {
      return(FALSE)
    }
    !mergen_is_current_request(active_request_id_local, req_id_local, stop_generation_local)
  }
  # Söyleşi sahipliği: istek sürerken söyleşi silinir/sıfırlanır ya da başka
  # söyleşi açılırsa sonuç o görünüme eklenmez (görsel galeride kalır).
  # Sahiplik denetimi hata verirse KAPALI-BAŞARISIZ: söyleşi değişmiş sayılır.
  sohbet_sahibi <- tryCatch(mergen_chat_owner_guard(ctx$session, ctx$values),
                            error = function(e) function() FALSE)
  sohbet_degisti <- function() !isTRUE(tryCatch(sohbet_sahibi(), error = function(e) FALSE))
  # Sahipsiz sonuç: gönderme durumu yalnızca oturum hâlâ açıksa serbest bırakılır
  # (kapanmış oturumda UI/girdi temizliği yapılmaz).
  sahipsiz_sonucu_birak <- function() {
    kapali <- is.function(ctx$session$isClosed) &&
      tryCatch(isTRUE(ctx$session$isClosed()), error = function(e) TRUE)
    if (!kapali) {
      ctx$values$typing <- FALSE
      try(ctx$reset_chat_state_fn(), silent = TRUE)
    }
    invisible(NULL)
  }

	tracked_future_promise(
	  task_fn = mergen_image_generation_task_fn(
		prompt = user_prompt_local,
		api_key = api_key_local,
		size = image_size_local,
		quality = image_quality_local,
		user_id = current_user_id_local,
		chat_id = current_chat_id_local
	  ),
	  task_type = "image_generation",
	  session_token = ctx$session$token,
	  meta = list(
		size = image_size_local,
		quality = image_quality_local
	  )
	) %...>% (function(result) {
    # Bayat sonuç: kullanıcı durdurup yeni istek başlattıysa hiçbir UI
    # mutasyonu yapma. Görsel zaten galeriye kaydedildiği için kaybolmaz.
    if (isTRUE(is_stale_image_request())) {
      return(invisible(NULL))
    }
    if (isTRUE(sohbet_degisti())) {
      # İstek hâlâ etkin: gönderme durumu serbest bırakılır, mesaj eklenmez.
      return(sahipsiz_sonucu_birak())
    }

    removeUI(selector = "#typing-animation-wrapper", immediate = TRUE)
    ctx$values$typing <- FALSE

    if (isTRUE(result$success)) {
      image_html <- render_generated_image_html(result, paste0("img_", floor(as.numeric(Sys.time()) * 1000)))

      image_description <- result$revised_prompt %||% "[Görsel oluşturuldu]"
      image_path_marker <- if (!is.null(result$local_path) && nzchar(result$local_path)) {
        paste0("[GÖRSEL:", result$local_path, "]")
      } else {
        "[GÖRSEL]"
      }
      content_text <- paste0(image_path_marker, " ", image_description)

      ctx$add_message_fn(content_text, "ai", html = image_html)
      showToast(ctx$session, "Görsel oluşturuldu!", "success")
    } else {
      error_msg <- result$error %||% "Görsel oluşturulamadı"
      error_html <- render_generated_image_html(result, "error")
      ctx$add_message_fn(paste0("\U0000274C ", error_msg), "ai_diagnostic", html = error_html)
      showToast(ctx$session, error_msg, "error")
    }

    ctx$reset_chat_state_fn()
  }) %...!% (function(err) {
    # Bayat hata sonucu da yeni isteğin durumunu etkilememeli.
    if (isTRUE(is_stale_image_request())) {
      return(invisible(NULL))
    }
    if (isTRUE(sohbet_degisti())) return(sahipsiz_sonucu_birak())

    removeUI(selector = "#typing-animation-wrapper", immediate = TRUE)
    ctx$values$typing <- FALSE
    ctx$add_message_fn(paste0("\U0000274C Görsel oluşturma hatası: ", err$message), "ai_diagnostic")
    showToast(ctx$session, paste("Hata:", err$message), "error")
    ctx$reset_chat_state_fn()
  })

  TRUE
}