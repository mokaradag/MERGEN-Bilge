# Dosya Yolu: R/module_destek_yardim.R
# Açıklama: Yardım Merkezi (destek merkezi) alt sayfası modülü.
#            Ortada "Nasıl yardımcı olabiliriz?" ve Yardım Asistanı soru alanı;
#            yanıtlar alanın altında akar. Altında koordinatörün verdiği satır
#            grupları (iletişim, bildirim, ürün) durur.
#            Yapay zeka destekli asistanın bilgi kaynağı: ai_rehber.md.

# ==============================================================================
# YARDIM MERKEZİ UI
# ==============================================================================

destekYardimUI <- function(id, gruplar = NULL) {
  ns <- NS(id)
  div(
    class = "destek-merkez",
    div(
      class = "destek-merkez-ust",
      span(class = "destek-merkez-isaret", `aria-hidden` = "true", mb_brand_mark_svg()),
      h2(class = "destek-merkez-baslik", "Nasıl yardımcı olabiliriz?")
    ),

    # Yardım Asistanı: soru alanı ve altında akan yanıtlar
    div(
      class = "destek-asistan",
      div(
        class = "destek-asistan-alan",
        tags$label(class = "sr-only", `for` = ns("chatbot_input"), "Yardım Asistanı'na sorun"),
        tags$input(
          type = "text",
          id = ns("chatbot_input"),
          class = "destek-chatbot-input",
          placeholder = "MERGEN Bilge hakkında bir soru sorun\u2026",
          maxlength = "500",
          autocomplete = "off",
          onkeydown = sprintf(
            "if(event.key === 'Enter' && !event.shiftKey && !event.isComposing) { event.preventDefault(); if(!event.repeat) destekChatbotGonder('%s'); }",
            ns("")
          )
        ),
        tags$button(
          id = ns("chatbot_send_btn"),
          class = "destek-chatbot-send-btn",
          type = "button",
          `aria-label` = "Gönder",
          onclick = sprintf("destekChatbotGonder('%s')", ns("")),
          icon("arrow-up")
        )
      ),
      # Yanıt akışı ilk sorudan sonra görünür (JS .is-acik sınıfını ekler).
      div(
        class = "destek-asistan-akis",
        div(
          class = "destek-asistan-akis-ust",
          span(class = "destek-asistan-ad", "Yardım Asistanı"),
          tags$button(
            class = "destek-chatbot-clear-btn",
            type = "button",
            onclick = sprintf("destekChatbotTemizle('%s')", ns("")),
            "Temizle"
          )
        ),
        div(
          id = ns("chatbot_messages"),
          class = "destek-chatbot-messages",
          `aria-live` = "polite"
        ),
        div(
          id = ns("chatbot_thinking"),
          class = "destek-chatbot-thinking",
          style = "display: none;",
          role = "status",
          `aria-label` = "Yanıt hazırlanıyor",
          span(class = "destek-thinking-dot"),
          span(class = "destek-thinking-dot"),
          span(class = "destek-thinking-dot")
        )
      )
    ),
    gruplar
  )
}

# ==============================================================================
# YARDIM MERKEZİ SERVER
# ==============================================================================

destekYardimServer <- function(id, current_user_id = NULL) {
  moduleServer(id, function(input, output, session) {
    ns <- session$ns

    # Metni güvenli UTF-8'e dönüştür
    destek_guvenli_utf8 <- function(x) {
      if (is.null(x) || length(x) == 0) return("")
      if (!is.character(x)) x <- as.character(x)
      x <- paste(x, collapse = "\n")
      x <- sub("^\ufeff", "", x, perl = TRUE)
      x <- suppressWarnings(iconv(x, from = "", to = "UTF-8", sub = ""))
      if (is.na(x)) return("")
      enc2utf8(x)
    }

    # Bilgi tabanını farklı kodlamaları deneyerek oku
    destek_dosya_oku <- function(dosya_yolu) {
      if (!file.exists(dosya_yolu)) {
        return("Bilgi tabanı yüklenemedi.")
      }

      dosya_boyutu <- file.info(dosya_yolu)$size
      if (is.na(dosya_boyutu) || dosya_boyutu <= 0) {
        return("")
      }

      ham_icerik <- readBin(dosya_yolu, what = "raw", n = dosya_boyutu)
      aday_kodlamalar <- c("UTF-8", "WINDOWS-1254", "latin1")

      for (kodlama in aday_kodlamalar) {
        metin <- tryCatch(
          iconv(list(ham_icerik), from = kodlama, to = "UTF-8", sub = "")[[1]],
          error = function(e) NA_character_
        )

        if (!is.na(metin) && nzchar(metin)) {
          metin <- sub("^\ufeff", "", metin, perl = TRUE)
          return(enc2utf8(metin))
        }
      }

      "Bilgi tabanı yüklenemedi."
    }

    # Bilgi tabanını yükle (ai_rehber.md)
    bilgi_tabani <- tryCatch({
      destek_dosya_oku(file.path("ai_rehber.md"))
    }, error = function(e) {
      "Bilgi tabanı yüklenemedi."
    })

    # Sohbet geçmişi (LLM bağlamı için)
    sohbet_gecmisi <- reactiveVal(list())

    # Chatbot mesajı gönderildiğinde
    observeEvent(input$chatbot_mesaj, {
      kullanici_mesaji <- trimws(destek_guvenli_utf8(input$chatbot_mesaj %||% ""))
      if (!nzchar(kullanici_mesaji)) return()

      nesil <- as.integer(input$chatbot_temizle %||% 0L)[1]
      if (is.na(nesil)) return()
      goster <- function(kod) shinyjs::runjs(sprintf(
        "if ((document.getElementById('%s')?.nesil || 0) === %d) { %s }", ns("chatbot_messages"), nesil, kod
      ))

      # Kullanıcı mesajını ekrana ekle (JS ile)
      goster(sprintf(
        "destekChatbotMesajEkle('%s', %s, 'user');",
        ns(""),
        jsonlite::toJSON(kullanici_mesaji, auto_unbox = TRUE)
      ))

      # Düşünme animasyonunu göster
      goster(sprintf(
        "destekChatbotDusunmeGoster('%s');",
        ns("")
      ))

      # Sohbet geçmişini güncelle
      gecmis <- sohbet_gecmisi()
      gecmis[[length(gecmis) + 1]] <- list(role = "user", content = kullanici_mesaji)

      # LLM'e gönder (helpers_ai_expert.R ile aynı desen)
      tryCatch({
        # Destek chatbot modeli
        chatbot_model <- Sys.getenv("DESTEK_CHATBOT_MODEL", unset = "")
        if (!nzchar(chatbot_model)) {
          chatbot_model <- Sys.getenv("AI_EXPERT_MODEL", unset = "")
        }
        if (!nzchar(chatbot_model)) {
          chatbot_model <- Sys.getenv("FILTER_MODEL", unset = "")
        }

        # API uç noktası
        api_endpoint <- Sys.getenv("LOCAL_LLM_ENDPOINT", unset = "")
        if (!nzchar(api_endpoint)) {
          stop("LLM endpoint tanımlı değil.")
        }

        # API anahtarı - önce kullanıcının kişisel anahtarını dene (Ana Söyleşi ile aynı desen)
        # API gateway rate limiter kullanıcı anahtarına göre tanımlama yapar
        user_api_key <- NULL
        if (!is.null(session$userData$ai_api_key)) {
          user_api_key <- as.character(session$userData$ai_api_key)[1]
        }
        env_api_key <- Sys.getenv("LOCAL_LLM_API_KEY", unset = "")
        api_key <- if (!is.null(user_api_key) && nzchar(user_api_key)) user_api_key else env_api_key

        # Bilgi tabanını boyut sınırı ile kes (büyük sistem mesajı 500 hatasına yol açabilir)
        bilgi_icerigi <- destek_guvenli_utf8(bilgi_tabani)
        if (nchar(bilgi_icerigi) > 12000) {
          bilgi_icerigi <- substr(bilgi_icerigi, 1, 12000)
          bilgi_icerigi <- paste0(bilgi_icerigi, "\n\n[Bilgi tabani kisaltildi]")
        }

        # Sistem mesajı (kısa talimatlar - bilgi tabanı ayrı mesajda)
        sistem_mesaji <- paste0(
          "Sen MERGEN Bilge uygulamasinin Yardim Asistanisin. ",
          "Gorevin YALNIZCA sana verilen bilgi tabanindaki icerigi kullanarak kullanicinin sorularini yanitlamaktir. ",
          "Bilgi tabani disinda bir konuda soru sorulursa, kibar bir sekilde bu konuda bilginin olmadigini belirt ",
          "ve kullaniciyi E-posta Destek (destek@mergen.ai) veya Telefon Destek (+90 850 123 45 67) kanallarina yonlendir.\n\n",
          "KURALLAR:\n",
          "- Sadece bilgi tabanindaki icerigi kullanarak yanit ver.\n",
          "- Uydurma veya tahmine dayali bilgi verme.\n",
          "- Yanitlarini Turkce ver.\n",
          "- Kisa ve oz yanitlar ver, gereksiz uzatma.\n",
          "- Gerektiginde Markdown bicimlendirme kullanabilirsin (kalin, italik, liste, kod blogu).\n",
          "- Emoji kullanma."
        )

        # Mesaj listesini oluştur - bilgi tabanı ayrı user mesajı olarak
        mesajlar <- list(
          list(role = "system", content = sistem_mesaji),
          list(role = "user", content = paste0(
            "Asagidaki bilgi tabanini referans olarak kullan. ",
            "Bundan sonraki sorularimi bu bilgi tabanina dayanarak yanitla:\n\n",
            bilgi_icerigi
          )),
          list(role = "assistant", content = "Anladim, bilgi tabanini inceledim. MERGEN Bilge hakkindaki sorularinizi yanitmaya hazirim.")
        )

        # Son 10 mesajı ekle (bağlam penceresi)
        son_mesajlar <- tail(gecmis, 10)
        for (m in son_mesajlar) {
          mesajlar[[length(mesajlar) + 1]] <- m
        }

        # Başlıklar (helpers_ai_expert.R ile aynı desen)
        hds <- list(`Content-Type` = "application/json")
        if (nzchar(api_key)) hds$Authorization <- paste("Bearer", api_key)

        # İstek gövdesi
        body <- list(
          model = chatbot_model,
          messages = mesajlar,
          stream = FALSE,
          temperature = 0.3,
          max_tokens = 4096
        )

        # API çağrısı (httr encode = "json" kullan - kanıtlanmış yöntem)
        response <- httr::POST(
          url = api_endpoint,
          body = body,
          encode = "json",
          do.call(httr::add_headers, hds),
          httr::timeout(60)
        )

        if (httr::status_code(response) < 400) {
          parsed <- httr::content(response, "parsed")

          bot_yaniti <- NULL
          if (is.list(parsed$choices) && length(parsed$choices) > 0) {
            choice <- parsed$choices[[1]]
            if (!is.null(choice$message) && !is.null(choice$message$content)) {
              bot_yaniti <- trimws(destek_guvenli_utf8(choice$message$content))
            }
          }

          if (!is.null(bot_yaniti) && nzchar(bot_yaniti)) {
            # Geçmişe ekle
            gecmis[[length(gecmis) + 1]] <- list(role = "assistant", content = bot_yaniti)
            sohbet_gecmisi(gecmis)

            # Düşünme animasyonunu gizle ve yanıtı göster
            goster(sprintf(
              "destekChatbotDusunmeGizle('%s');", ns("")
            ))
            goster(sprintf(
              "destekChatbotMesajEkle('%s', %s, 'bot');",
              ns(""),
              jsonlite::toJSON(bot_yaniti, auto_unbox = TRUE)
            ))
          } else {
            sohbet_gecmisi(gecmis)
            goster(sprintf("destekChatbotDusunmeGizle('%s');", ns("")))
            goster(sprintf(
              "destekChatbotMesajEkle('%s', %s, 'bot');",
              ns(""),
              jsonlite::toJSON("Üzgünüm, yanıt oluşturulamadı. Lütfen daha sonra tekrar deneyin.", auto_unbox = TRUE)
            ))
          }
        } else {
          # Hata detayını logla (teşhis için)
          hata_detay <- tryCatch(
            httr::content(response, "text", encoding = "UTF-8"),
            error = function(e2) "yanit govdesi okunamadi"
          )
          cat(sprintf("[DESTEK CHATBOT] API HTTP hatasi: %d - %s\n",
                      httr::status_code(response), substr(hata_detay, 1, 500)))
          sohbet_gecmisi(gecmis)
          goster(sprintf("destekChatbotDusunmeGizle('%s');", ns("")))
          goster(sprintf(
            "destekChatbotMesajEkle('%s', %s, 'bot');",
            ns(""),
            jsonlite::toJSON("Üzgünüm, şu anda yanıt veremiyorum. Lütfen daha sonra tekrar deneyin veya E-posta Destek (destek@mergen.ai) kanalından bize ulaşın.", auto_unbox = TRUE)
          ))
        }

      }, error = function(e) {
        cat("[DESTEK CHATBOT] Hata:", conditionMessage(e), "\n")
        sohbet_gecmisi(gecmis)
        goster(sprintf("destekChatbotDusunmeGizle('%s');", ns("")))
        goster(sprintf(
          "destekChatbotMesajEkle('%s', %s, 'bot');",
          ns(""),
          jsonlite::toJSON("Üzgünüm, şu anda yanıt veremiyorum. Lütfen E-posta Destek (destek@mergen.ai) veya Telefon Destek (+90 850 123 45 67) kanallarından bize ulaşın.", auto_unbox = TRUE)
        ))
      })
    }, ignoreInit = TRUE)

    # Sohbet temizleme
    observeEvent(input$chatbot_temizle, {
      sohbet_gecmisi(list())
    }, ignoreInit = TRUE, priority = 1)

    invisible(NULL)
  })
}