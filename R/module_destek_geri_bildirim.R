# Dosya Yolu: R/module_destek_geri_bildirim.R
# Açıklama: Geri Bildirim & Hata Bildirimi alt sayfası modülü.
#            Bölümlü seçici (Geri bildirim / Hata bildir), sade form kartı,
#            dosya yükleme ve veritabanına kaydetme işlemlerini yönetir.

# ==============================================================================
# GERİ BİLDİRİM & HATA UI
# ==============================================================================

# Bölümlü seçici düğmesi; etkin durum sunucudan sınıf ve aria-pressed ile gelir.
.destek_sekme_dugmesi <- function(id, girdi, deger, etiket, etkin = FALSE) {
  tags$button(
    type = "button",
    id = id,
    class = paste("destek-tab-btn", if (etkin) "active"),
    `aria-pressed` = if (etkin) "true" else "false",
    onclick = sprintf("Shiny.setInputValue('%s', '%s', {priority: 'event'})", girdi, deger),
    etiket
  )
}

destekGeriBildirimUI <- function(id) {
  ns <- NS(id)
  tagList(
    div(
      class = "destek-feedback-container",

      div(
        # Seçili parça renkleri ortak bölümlü seçici belirteçlerinden gelir
        class = "destek-tabs mb-segmented",
        role = "group",
        `aria-label` = "Bildirim türü",
        .destek_sekme_dugmesi(ns("tab_btn_geri_bildirim"), ns("aktif_sekme"), "geri_bildirim",
                              "Geri bildirim", etkin = TRUE),
        .destek_sekme_dugmesi(ns("tab_btn_hata"), ns("aktif_sekme"), "hata", "Hata bildir")
      ),

      # ================================================================
      # SEKME 1: GERİ BİLDİRİM FORMU
      # ================================================================
      div(
        id = ns("sekme_geri_bildirim"),
        class = "destek-tab-content active",
        div(
          class = "destek-form-card",

          # Memnuniyet Puanı (Zorunlu): beş adımlı sözel ölçek
          div(
            class = "destek-form-group",
            tags$label(
              class = "destek-form-label destek-label-required",
              id = ns("memnuniyet_etiket"),
              "Genel memnuniyet"
            ),
            div(
              class = "destek-satisfaction-selector",
              id = ns("satisfaction_container"),
              role = "group",
              `aria-labelledby` = ns("memnuniyet_etiket"),
              lapply(1:5, function(i) {
                etiketler <- c("Çok kötü", "Kötü", "Orta", "İyi", "Çok iyi")
                tags$button(
                  type = "button",
                  class = "destek-satisfaction-item",
                  `data-value` = i,
                  `aria-pressed` = "false",
                  onclick = sprintf(
                    "destekSelectSatisfaction('%s', %d)",
                    ns("memnuniyet"), i
                  ),
                  etiketler[i]
                )
              })
            ),
            # Gizli input (Shiny'ye değer gönderir)
            tags$input(
              type = "hidden",
              id = ns("memnuniyet"),
              name = ns("memnuniyet"),
              value = ""
            ),
            div(id = ns("hata_memnuniyet"), class = "destek-error-msg", style = "display:none;",
              icon("circle-exclamation"),
              "Lütfen genel memnuniyetinizi belirtin."
            )
          ),

          # NPS Puanı (Opsiyonel)
          div(
            class = "destek-form-group",
            tags$label(class = "destek-form-label", id = ns("nps_etiket"),
              "Bizi bir arkadaşınıza veya meslektaşınıza tavsiye etme olasılığınız nedir?"
            ),
            div(
              class = "destek-nps-container",
              div(
                class = "destek-nps-buttons",
                id = ns("nps_container"),
                role = "group",
                `aria-labelledby` = ns("nps_etiket"),
                lapply(0:10, function(i) {
                  tags$button(
                    type = "button",
                    class = "destek-nps-btn",
                    `data-value` = i,
                    `aria-pressed` = "false",
                    onclick = sprintf(
                      "destekSelectNPS('%s', %d)",
                      ns("nps_puan"), i
                    ),
                    as.character(i)
                  )
                })
              ),
              div(
                class = "destek-nps-uclar",
                span(class = "destek-nps-label-left", "Kesinlikle hayır"),
                span(class = "destek-nps-label-right", "Kesinlikle evet")
              )
            ),
            tags$input(
              type = "hidden",
              id = ns("nps_puan"),
              name = ns("nps_puan"),
              value = ""
            )
          ),

          # Geri Bildirim Etiketleri (Opsiyonel)
          div(
            class = "destek-form-group",
            tags$label(class = "destek-form-label", id = ns("etiket_baslik"), "Etiketler"),
            div(
              class = "destek-tags-container",
              id = ns("feedback_tags_container"),
              role = "group",
              `aria-labelledby` = ns("etiket_baslik"),
              lapply(list(
                list(id = "yeni_ozellik", label = "Yeni özellik isteği"),
                list(id = "tasarim", label = "Tasarım önerisi"),
                list(id = "sikayet", label = "Şikâyet"),
                list(id = "performans", label = "Performans"),
                list(id = "diger", label = "Diğer")
              ), function(etiket) {
                tags$button(
                  type = "button",
                  class = "destek-tag-btn",
                  `data-tag` = etiket$id,
                  `aria-pressed` = "false",
                  onclick = sprintf(
                    "destekToggleTag(this, '%s')",
                    ns("secili_etiketler")
                  ),
                  etiket$label
                )
              })
            ),
            tags$input(
              type = "hidden",
              id = ns("secili_etiketler"),
              name = ns("secili_etiketler"),
              value = ""
            )
          ),

          # En çok neyi sevdiniz? (Opsiyonel)
          div(
            class = "destek-form-group",
            tags$label(class = "destek-form-label", `for` = ns("en_cok_sevilen"), "En çok neyi sevdiniz?"),
            div(
              class = "destek-textarea-wrapper",
              tags$textarea(
                id = ns("en_cok_sevilen"),
                class = "destek-textarea",
                placeholder = "Deneyiminizle ilgili beğendiğiniz şeyleri paylaşın...",
                maxlength = "500",
                rows = 3,
                oninput = sprintf("destekUpdateCharCount(this, '%s')", ns("sevilen_counter"))
              ),
              span(id = ns("sevilen_counter"), class = "destek-char-counter", "0 / 500")
            )
          ),

          # Neyi geliştirebiliriz? (Opsiyonel)
          div(
            class = "destek-form-group",
            tags$label(class = "destek-form-label", `for` = ns("gelistirme"), "Neyi geliştirebiliriz?"),
            div(
              class = "destek-textarea-wrapper",
              tags$textarea(
                id = ns("gelistirme"),
                class = "destek-textarea",
                placeholder = "Geliştirmemizi istediğiniz alanları belirtin...",
                maxlength = "500",
                rows = 3,
                oninput = sprintf("destekUpdateCharCount(this, '%s')", ns("gelistirme_counter"))
              ),
              span(id = ns("gelistirme_counter"), class = "destek-char-counter", "0 / 500")
            )
          ),

          # İletişim izni (klavyeyle de seçilebilen onay kutusu)
          div(
            class = "destek-form-group destek-checkbox-group",
            tags$button(
              type = "button",
              class = "destek-checkbox-wrapper",
              id = ns("iletisim_checkbox_wrapper"),
              role = "checkbox",
              `aria-checked` = "false",
              onclick = sprintf("destekToggleCheckbox('%s')", ns("iletisim_izni")),
              span(
                class = "destek-checkbox",
                id = ns("iletisim_checkbox_visual"),
                icon("check", class = "destek-checkbox-icon")
              ),
              span(class = "destek-checkbox-label",
                "Geri bildirimimle ilgili benimle iletişime geçebilirsiniz."
              )
            ),
            tags$input(
              type = "hidden",
              id = ns("iletisim_izni"),
              name = ns("iletisim_izni"),
              value = "0"
            )
          ),

          # Gönder butonu
          div(
            class = "destek-form-actions",
            actionButton(
              ns("gonder_geri_bildirim"),
              label = "Gönder",
              class = "btn-primary destek-submit-btn",
              title = "Ctrl + Enter ile gönder"
            )
          )
        )
      ),

      # ================================================================
      # SEKME 2: HATA BİLDİR FORMU
      # ================================================================
      div(
        id = ns("sekme_hata"),
        class = "destek-tab-content",
        style = "display: none;",
        # Hata Bildir alt modül UI'ı
        destekHataBildirUI(ns("hata_bildir_module"))
      ),

      # ================================================================
      # BAŞARI EKRANI
      # ================================================================
      div(
        id = ns("basari_ekrani"),
        class = "destek-success-screen",
        style = "display: none;",
        role = "status",
        div(
          class = "destek-success-content",
          icon("circle-check", class = "destek-success-icon"),
          h3("Teşekkür ederiz"),
          p(
            id = ns("basari_mesaji"),
            class = "destek-success-message",
            "Değerli geri bildiriminiz için teşekkürler. Fikirleriniz, ürünümüzün geleceğini şekillendiriyor."
          )
        )
      )
    )
  )
}

# ==============================================================================
# GERİ BİLDİRİM & HATA SERVER
# ==============================================================================

destekGeriBildirimServer <- function(id, current_user_id) {
  moduleServer(id, function(input, output, session) {
    ns <- session$ns

    resolve_current_user_id <- function() {
      resolve_effective_user_id(
        session = session,
        current_user_id = current_user_id
      )
    }

    hata_result <- destekHataBildirServer("hata_bildir_module", current_user_id = current_user_id)

    observeEvent(input$aktif_sekme, {
      sekmeler <- c("geri_bildirim", "hata")
      req(input$aktif_sekme %in% sekmeler)
      shinyjs::hide("basari_ekrani")

      for (s in sekmeler) {
        shinyjs::hide(paste0("sekme_", s))
        shinyjs::runjs(sprintf(
          "(function(d){d.classList.remove('active');d.setAttribute('aria-pressed','false');})(document.getElementById('%s'));",
          ns(paste0("tab_btn_", s))
        ))
      }

      shinyjs::show(paste0("sekme_", input$aktif_sekme))
      shinyjs::runjs(sprintf(
        "(function(d){d.classList.add('active');d.setAttribute('aria-pressed','true');})(document.getElementById('%s'));",
        ns(paste0("tab_btn_", input$aktif_sekme))
      ))
    }, ignoreInit = TRUE)

    observeEvent(input$gonder_geri_bildirim, {
      memnuniyet <- input$memnuniyet
      if (is.null(memnuniyet) || memnuniyet == "" || memnuniyet == "0") {
        shinyjs::show("hata_memnuniyet")
        showToast(session, "Lütfen zorunlu alanları doldurun: Genel memnuniyetinizi belirtmeniz gerekiyor.", "error")
        return(invisible(NULL))
      }
      shinyjs::hide("hata_memnuniyet")

      nps <- input$nps_puan
      etiketler <- input$secili_etiketler
      sevilen <- input$en_cok_sevilen
      gelistirme_metin <- input$gelistirme

      iletisim_degeri <- input$iletisim_izni
      iletisim <- identical(as.character(iletisim_degeri), "1")

      effective_user_id <- resolve_current_user_id()
      if (effective_user_id <= 0) {
        showToast(session, "Kimlik doğrulama tamamlanmadan geri bildirim gönderilemez.", "warning")
        return(invisible(NULL))
      }

      tryCatch({
        destek_geri_bildirim_kaydet(
          user_id = effective_user_id,
          memnuniyet = as.integer(memnuniyet),
          nps_puan = if (!is.null(nps) && nps != "") as.integer(nps) else NULL,
          etiketler = if (!is.null(etiketler) && etiketler != "") etiketler else NULL,
          en_cok_sevilen = if (!is.null(sevilen) && nzchar(sevilen)) sevilen else NULL,
          gelistirme = if (!is.null(gelistirme_metin) && nzchar(gelistirme_metin)) gelistirme_metin else NULL,
          iletisim_izni = iletisim
        )

        shinyjs::runjs(sprintf(
          "document.getElementById('%s').textContent = 'Değerli geri bildiriminiz için teşekkürler. Fikirleriniz, ürünümüzün geleceğini şekillendiriyor.';",
          ns("basari_mesaji")
        ))
        shinyjs::hide("sekme_geri_bildirim")
        shinyjs::hide("sekme_hata")
        shinyjs::show("basari_ekrani")

        shinyjs::delay(4000, {
          shinyjs::hide("basari_ekrani")
          if (identical(isolate(input$aktif_sekme) %||% "geri_bildirim", "geri_bildirim")) shinyjs::show("sekme_geri_bildirim")
          shinyjs::runjs(sprintf("destekResetFeedbackForm('%s');", ns("")))
        })

      }, error = function(e) {
        cat("[DESTEK] Geri bildirim kaydedilemedi:", conditionMessage(e), "\n")
        showToast(session, "Geri bildirim kaydedilemedi. Lütfen tekrar deneyin.", "error")
      })
    })

    observeEvent(hata_result$basarili(), {
      req(hata_result$basarili() > 0)

      shinyjs::runjs(sprintf(
        "document.getElementById('%s').textContent = 'Hata bildiriminiz başarıyla sistemimize kaydedildi. Ekibimiz en kısa sürede inceleyecektir.';",
        ns("basari_mesaji")
      ))
      shinyjs::hide("sekme_geri_bildirim")
      shinyjs::hide("sekme_hata")
      shinyjs::show("basari_ekrani")

      shinyjs::delay(4000, {
        shinyjs::hide("basari_ekrani")
        if (identical(isolate(input$aktif_sekme), "hata")) shinyjs::show("sekme_hata")
      })
    }, ignoreInit = TRUE)

    invisible(NULL)
  })
}