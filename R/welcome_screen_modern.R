# R/welcome_screen_modern.R
# Ana Söyleşi karşılama ekranı: sade selamlama, hızlı başlangıç listesi ve
# son söyleşiler. Dekoratif öğeler yalnızca statik marka işareti ve kırpılmış
# yedigen köşesidir; sürekli hareket yoktur.

# Günün bölümüne göre selam (İstanbul saati; tarih gösterimiyle aynı düzlem).
mergen_welcome_greeting <- function(first_name = "", now = Sys.time()) {
  saat <- as.integer(format(now, "%H", tz = "Europe/Istanbul"))
  selam <- if (saat >= 5L && saat < 12L) {
    "Günaydın"
  } else if (saat >= 12L && saat < 17L) {
    "İyi günler"
  } else if (saat >= 17L && saat < 22L) {
    "İyi akşamlar"
  } else {
    "İyi geceler"
  }
  ad <- trimws(as.character(first_name %||% "")[1])
  if (is.na(ad) || !nzchar(ad)) selam else paste0(selam, ", ", ad)
}

# Hızlı başlangıç satırı: tek renkli ikon, başlık, tek satır açıklama.
create_modern_welcome_action <- function(action_data) {
  tags$button(
    type = "button",
    class = "modern-welcome-action-btn",
    title = action_data$description,
    `data-action-model` = action_data$model_value,
    `data-action-id` = action_data$id,
    onclick = "window._handleQuickAction(this); return false;",
    tags$i(class = sprintf("fas fa-%s modern-welcome-action-icon", action_data$icon_name), `aria-hidden` = "true"),
    span(class = "modern-welcome-action-text",
         span(class = "modern-welcome-action-title", action_data$title),
         span(class = "modern-welcome-action-desc", action_data$description)
    ),
    tags$i(class = "fas fa-arrow-right modern-welcome-action-go", `aria-hidden` = "true")
  )
}

create_modern_preview_button <- function(chat_data) {
  tags$button(
    type = "button",
    class = "modern-welcome-preview-btn",
    `data-chat-id` = chat_data$id,
    # Karşılama ekranından doğrudan ana session'a sohbet yükleme isteği gönder.
    # Tek tıklamada her zaman tetiklenmesi için istemci tarafı kilidi kullanılmıyor.
    onclick = sprintf("Shiny.setInputValue('welcome_load_chat_id', '%s', {priority: 'event'});", chat_data$id),
    span(class = "modern-welcome-preview-title", chat_data$title),
    span(class = "modern-welcome-preview-time", chat_data$time)
  )
}

# Karşılamada görünen "Son söyleşiler" öğeleri (kimlik, başlık, zaman).
# Çizimden ayrı tutulur: görünür dilim değişmediyse yeniden çizim atlanabilir.
mergen_welcome_recent_items <- function(saved_chats) {

  # Etkinlik zamanı ortak dönüştürücüyle tek saat düzlemine çevrilir: ODBC'nin
  # UTC etiketli İstanbul duvar saati ile yerel Sys.time() anı tutarlı sıralanır
  # (eksik son mesaj zamanında oluşturma zamanı kullanılır).
  eksik <- function(x) is.null(x) || length(x) == 0L || (length(x) == 1L && is.na(x))
  etkinlik <- function(chat) if (!eksik(chat$last_message_timestamp)) chat$last_message_timestamp else chat$timestamp

  sorted_chats <- Filter(Negate(is.null), saved_chats %||% list())
  saniyeler <- if (length(sorted_chats) > 0L) mergen_chat_activity_seconds_vec(lapply(sorted_chats, etkinlik)) else numeric()
  sira <- order(-ifelse(is.finite(saniyeler), saniyeler, -Inf), seq_along(saniyeler))
  recent_chats <- sorted_chats[sira]
  saniyeler <- saniyeler[sira]

  preview_chats <- list()

  if (length(recent_chats) > 0) {
    max_preview <- min(3, length(recent_chats))

    for (i in seq_len(max_preview)) {
      chat <- recent_chats[[i]]
      chat_id <- names(recent_chats)[i]

      # Tarih İstanbul saatinde gösterilir (oturum saat diliminden bağımsız).
      time_text <- if (is.finite(saniyeler[i])) {
        format(as.POSIXct(saniyeler[i], origin = "1970-01-01", tz = "Europe/Istanbul"), "%d.%m.%Y", tz = "Europe/Istanbul")
      } else "..."

      preview_chats[[i]] <- list(
        id = chat_id,
        title = chat$title %||% "Başlıksız Söyleşi",
        time = time_text
      )
    }
  }
  preview_chats
}

createModernRecentChatsSection <- function(saved_chats) {
  preview_chats <- mergen_welcome_recent_items(saved_chats)

  if (length(preview_chats) > 0) {
    div(
      class = "modern-welcome-footer-section",
      tags$h2(class = "modern-welcome-section-label", "Son söyleşiler"),
      div(class = "modern-welcome-recent-list",
          lapply(preview_chats, create_modern_preview_button)
      )
    )
  } else {
    div(class = "modern-welcome-footer-section", style = "display: none;")
  }
}

createModernWelcomeScreen <- function(saved_chats, main_actions, first_name = "") {
  div(
    class = "modern-welcome-root",
    # Dekoratif, kırpılmış yedigen köşesi (yalnız bir çeyrek kesiti görünür).
    div(class = "modern-welcome-motif", mb_hept_contour("sidebar")),
    div(class = "modern-welcome-content",
        div(class = "modern-welcome-hero",
            span(class = "modern-welcome-mark", mb_brand_mark_svg()),
            tags$h1(class = "modern-welcome-greeting", mergen_welcome_greeting(first_name)),
            tags$p(class = "modern-welcome-lead", "Bir soru sorun, belge ekleyin ya da bir başlangıç seçin.")
        ),
        div(class = "modern-welcome-actions-grid", role = "group", `aria-label` = "Hızlı başlangıç",
            lapply(main_actions, create_modern_welcome_action)
        ),
        # Son söyleşiler bölümü bu yuvaya çizilir ve yerinde yenilenir.
        div(class = "modern-welcome-recent-slot", createModernRecentChatsSection(saved_chats))
    )
  )
}
