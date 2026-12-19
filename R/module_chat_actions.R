# R/module_chat_actions.R
# Geri bildirim, alternatif yanıt ve istem düzenleme gözlemcileri.

chatActionsInit <- function(input, session, values,
                            current_user_id,
                            send_message_fn,
                            feedback_modal = NULL) {
  edit_target <- shiny::reactiveVal(NULL)

  # Etkin kullanıcı kimliğini her kullanım anında oturumdan çöz.
  resolve_current_user_id <- function() {
    resolve_effective_user_id(
      session = session,
      current_user_id = current_user_id
    )
  }

  # Optional: prevent accidental double-handling of the same click within 250ms
  .last_feedback <- shiny::reactiveVal(list(kind = NULL, id = NULL, at = 0))
  .is_recent_duplicate <- function(kind, id, window = 0.25) {
    last <- .last_feedback()
    recent <- is.list(last) && identical(last$kind, kind) && identical(last$id, id) &&
              (as.numeric(Sys.time()) - as.numeric(last$at)) < window
    if (!recent) .last_feedback(list(kind = kind, id = id, at = Sys.time()))
    recent
  }

  # Like
  shiny::observeEvent(input$like_message, {
    req(input$like_message)
    msg_id <- input$like_message
    if (.is_recent_duplicate("like", msg_id)) return()
    idx <- which(vapply(values$messages, function(m) identical(m$id, msg_id), logical(1)))
    if (!length(idx)) return()

    actual <- values$messages[[idx]]
    if (isTRUE(!is.null(actual$db_id)) && isTRUE(!is.na(actual$db_id))) {
      db_id <- as.integer(actual$db_id)
      if (db_id %in% as.integer(values$liked_messages)) {
        effective_user_id <- resolve_current_user_id()
        if (is.na(effective_user_id) || effective_user_id <= 0) {
          showToast(session, "Kullanıcı oturumu henüz hazır değil. Lütfen tekrar deneyin.", "warning")
          return()
        }

        values$liked_messages <- setdiff(values$liked_messages, as.character(db_id))
        remove_feedback_from_db(effective_user_id, db_id)
        session$sendCustomMessage("updateFeedback", list(messageId = msg_id, action = "remove_like"))
        showToast(session, "Beğeni kaldırıldı.", "info")
      } else {
        values$liked_messages    <- union(values$liked_messages,    as.character(db_id))
        values$disliked_messages <- setdiff(values$disliked_messages, as.character(db_id))
        session$sendCustomMessage("updateFeedback", list(messageId = msg_id, action = "like"))
		if (!is.null(feedback_modal) && is.function(feedback_modal$open)) {
          feedback_modal$open(db_id, "like", on_cancel = function() {
            values$liked_messages <- setdiff(values$liked_messages, as.character(db_id))
            session$sendCustomMessage("updateFeedback", list(messageId = msg_id, action = "remove_like"))
          })
        }
      }
    } else {
      showToast(session, "Lütfen yanıt tamamlandıktan sonra beğenin.", "warning")
    }
  }, ignoreInit = TRUE)

  # Dislike
  shiny::observeEvent(input$dislike_message, {
    req(input$dislike_message)
    msg_id <- input$dislike_message
    if (.is_recent_duplicate("dislike", msg_id)) return()
    idx <- which(vapply(values$messages, function(m) identical(m$id, msg_id), logical(1)))
    if (!length(idx)) return()

    actual <- values$messages[[idx]]
    if (isTRUE(!is.null(actual$db_id)) && isTRUE(!is.na(actual$db_id))) {
      db_id <- as.integer(actual$db_id)
      if (db_id %in% as.integer(values$disliked_messages)) {
        effective_user_id <- resolve_current_user_id()
        if (is.na(effective_user_id) || effective_user_id <= 0) {
          showToast(session, "Kullanıcı oturumu henüz hazır değil. Lütfen tekrar deneyin.", "warning")
          return()
        }

        values$disliked_messages <- setdiff(values$disliked_messages, as.character(db_id))
        remove_feedback_from_db(effective_user_id, db_id)
        session$sendCustomMessage("updateFeedback", list(messageId = msg_id, action = "remove_dislike"))
        showToast(session, "Geri bildirim kaldırıldı.", "info")
      } else {
        values$disliked_messages <- union(values$disliked_messages, as.character(db_id))
        values$liked_messages    <- setdiff(values$liked_messages,    as.character(db_id))
        session$sendCustomMessage("updateFeedback", list(messageId = msg_id, action = "dislike"))
		if (!is.null(feedback_modal) && is.function(feedback_modal$open)) {
          feedback_modal$open(db_id, "dislike", on_cancel = function() {
            values$disliked_messages <- setdiff(values$disliked_messages, as.character(db_id))
            session$sendCustomMessage("updateFeedback", list(messageId = msg_id, action = "remove_dislike"))
          })
        }
      }
    } else {
      showToast(session, "Lütfen yanıt tamamlandıktan sonra beğenmeyin.", "warning")
    }
  }, ignoreInit = TRUE)

  # Eski yanıtlar/geri bildirim kalır; yeni yanıt son kaydedilmiş isteme eklenir.
  shiny::observeEvent(input$regenerate_message, {
    msg_id <- input$regenerate_message
    if (!is.character(msg_id) || length(msg_id) != 1L || is.na(msg_id)) return()
    messages <- values$messages
    idx <- which(vapply(messages, function(m) identical(m$id, msg_id), logical(1)))
    if (length(idx) != 1L) return()
    users <- which(vapply(messages, function(m) identical(m$type, "user"), logical(1)))
    retry <- identical(messages[[idx]]$type, "user") && identical(idx, length(messages)) &&
      identical(edit_target()$id, msg_id)
    if (!retry && !messages[[idx]]$type %in% c("ai", "assistant")) return()
    if (!length(users) || (!retry && tail(users, 1L) >= idx)) {
      showToast(session, "Yalnızca son istemin yanıtı yeniden oluşturulabilir.", "warning")
      return()
    }
    if (retry) {
      hedef <- edit_target()
      if (!identical(hedef$chat, mergen_canonical_user_id(values$current_chat_id)) ||
          !identical(hedef$owner, mergen_canonical_user_id(resolve_current_user_id()))) return()
      edit_target(NULL)
      shiny::removeModal(session = session)
    }
    prompt <- messages[[tail(users, 1L)]]
    send_message_fn(prompt$content, existing_prompt_id = prompt$id)
  }, ignoreInit = TRUE)

  # Edit bir ayrılma noktasıdır; modal başka söyleşiye taşınamaz.
  shiny::observeEvent(input$edit_message_request, {
    msg_id <- input$edit_message_request
    if (!is.character(msg_id) || length(msg_id) != 1L || is.na(msg_id)) return()
    msg <- Find(function(m) identical(m$id, msg_id) && identical(m$type, "user"), values$messages)
    chat_id <- mergen_canonical_user_id(values$current_chat_id)
    db_id <- mergen_canonical_user_id(msg$db_id)
    uid <- mergen_canonical_user_id(resolve_current_user_id())
    if (any(c(chat_id, db_id, uid) <= 0L)) {
      showToast(session, "Düzenlemek için kaydedilmiş bir istem açın.", "warning")
      return()
    }

    edit_target(list(chat = chat_id, message = db_id, id = msg_id, owner = uid, content = msg$content))
    modal <- shiny::modalDialog(
      title = shiny::tags$span(id = "edit-message-dialog-title", "Mesajı Düzenle"),
      shiny::tags$p(class = "modal-lead", "Düzenlenen istem yeni bir söyleşide açılır. Özgün söyleşi ve geri bildirimler korunur."),
      shiny::textAreaInput("edited_message_text", label = "İstem", value = msg$content, width = "100%", rows = 6),
      # Rota düzeni: yan eylem solda; İptal ve birincil eylem sağda.
      footer = shiny::tagList(
        if (identical(utils::tail(values$messages, 1L)[[1L]]$id, msg_id) && !isTRUE(values$is_sending)) {
          shiny::tags$button(shiny::tags$i(class = "fas fa-arrows-rotate", `aria-hidden` = "true"),
            "Kayıtlı İstemi Yeniden Dene", type = "button", class = "btn-modern btn-secondary modal-footer-aside",
            onclick = sprintf("Shiny.setInputValue('regenerate_message', %s, {priority: 'event'})",
                              jsonlite::toJSON(msg_id, auto_unbox = TRUE)))
        },
        shiny::tags$button("İptal", type = "button", class = "btn-modern btn-secondary", `data-dismiss` = "modal"),
        shiny::actionButton("save_edited_message", "Yeni Söyleşide Gönder",
          icon = shiny::tags$i(class = "fas fa-paper-plane", `aria-hidden` = "true"),
          class = "btn-modern btn-primary")
      ),
      easyClose = TRUE
    )
    shiny::showModal(htmltools::tagAppendAttributes(
      modal, role = "dialog", `aria-modal` = "true",
      `aria-labelledby` = "edit-message-dialog-title"
    ), session = session)
  }, ignoreInit = TRUE)

  shiny::observeEvent(input$save_edited_message, {
    target <- edit_target()
    new_txt <- input$edited_message_text
    if (is.null(target) || !is.character(new_txt) || length(new_txt) != 1L || is.na(new_txt)) return()
    if (mergen_user_prompt_too_long(new_txt)) {
      showToast(session, "Mesaj çok uzun. Lütfen 20.000 karakterle sınırlayın.", "warning")
      return()
    }
    new_txt <- trimws(new_txt)
    messages <- values$messages
    hedef_indeksi <- which(vapply(messages, function(m) identical(m$id, target$id), logical(1)))
    if (!nzchar(new_txt) || identical(new_txt, trimws(target$content))) {
      showToast(session, "Yeni bir istem yazın.", "warning")
      return()
    }
    if (!identical(mergen_canonical_user_id(values$current_chat_id), target$chat) ||
        !identical(mergen_canonical_user_id(resolve_current_user_id()), target$owner) ||
        length(hedef_indeksi) != 1L ||
        !identical(mergen_canonical_user_id(messages[[hedef_indeksi]]$db_id), target$message)) {
      edit_target(NULL)
      shiny::removeModal(session = session)
      showToast(session, "Etkin söyleşi değişti. İstemi yeniden açın.", "warning")
      return()
    }
    if (isTRUE(values$is_sending) || isTRUE(values$typing)) {
      showToast(session, "Önceki yanıt tamamlandıktan sonra düzenlemeyi gönderin.", "warning")
      return()
    }
    gecmis <- messages[seq_len(hedef_indeksi - 1L)]
    if (any(vapply(gecmis, mergen_chat_message_unsaved, logical(1)))) {
      showToast(session, "Önceki mesajların tümü kaydedilemedi. Geçmiş eksik kalacağı için yeni söyleşi açılmadı.", "warning")
      return()
    }
    loader <- session$userData$mergen_open_edited_chat
    if (!is.function(loader)) return()

    # SQL hata ayrıntıları istemciye veya tanı günlüğüne taşınmaz.
    title <- paste("Düzenleme:", chat_generate_title_from_prompt(new_txt))
    if (!isTRUE(tryCatch(validate_chat_title(title), error = function(e) FALSE))) {
      title <- "Düzenlenen Söyleşi"
    }
    branch <- tryCatch(
      fork_chat_at_edited_prompt(target$chat, target$owner, target$message, new_txt, title),
      error = function(e) NULL
    )
    if (is.null(branch)) {
      showToast(session, "Düzenlenen söyleşi kaydedilemedi. Özgün söyleşi değişmedi.", "error")
      return()
    }
    edit_target(NULL)
    shiny::removeModal(session = session)
    loader(as.character(branch$chat_id), branch$yerel_olusturuldu)
    if (identical(mergen_canonical_user_id(values$current_chat_id), branch$chat_id)) {
      last <- utils::tail(values$messages, 1L)
      last <- if (length(last)) last[[1L]] else NULL
      if (identical(mergen_canonical_user_id(last$db_id), branch$prompt_id)) {
        send_message_fn(new_txt, existing_prompt_id = last$id, duzenleme = TRUE)
      }
    } else {
      showToast(session, "Düzenleme kaydedildi. Yeni söyleşiyi Kayıtlı Söyleşiler'den açın.", "info")
    }
  }, ignoreInit = TRUE)
}
