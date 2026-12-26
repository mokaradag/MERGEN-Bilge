# ==============================================================================
# Dosya Yolu: R/module_claude_code_ui.R
# Açıklama: Bilge Yolaç sayfasının UI tanımını içerir.
#           Sunucu mantığı R/module_claude_code.R içinde kalır.
# ==============================================================================

# Bağlam çipi: komut kutusundaki küçük düğme, ilgili açılır paneli açar.
cc_context_chip <- function(hedef_id, tur, ikon, etiket, aciklama, rozet = NULL) {
  tags$button(
    type = "button",
    class = "cc-chip",
    `data-cc-chip` = tur,
    `data-cc-popover` = hedef_id,
    `aria-controls` = hedef_id,
    `aria-expanded` = "false",
    `aria-haspopup` = "dialog",
    title = aciklama,
    tags$i(class = paste0("fas fa-", ikon), `aria-hidden` = "true"),
    span(class = "cc-chip-label", etiket),
    rozet,
    tags$i(class = "fas fa-chevron-down cc-chip-caret", `aria-hidden` = "true")
  )
}

# Proje klasörü paneli: yol alanı, yükleme/yerel klasör düğmeleri ve dizin içeriği.
cc_folder_popover_ui <- function(ns) {
  div(
    id = ns("folder_popover"),
    class = "cc-popover cc-folder-popover cc-folder-panel",
    role = "dialog",
    `aria-label` = "Proje klasörü",
    div(class = "cc-popover-title", "Proje klasörü"),
    div(
      class = "cc-workdir-row",
      textInput(
        ns("workdir"),
        label = NULL,
        value = claude_code_config$default_workdir,
        placeholder = "Proje klasör yolunu girin..."
      ),
      actionButton(
        ns("go_upload_folder"),
        label = NULL,
        icon = icon("folder-open"),
        class = "cc-browse-btn",
        title = "Yükleme klasörüne git",
        `aria-label` = "Yükleme klasörüne git"
      ),
      div(
        style = "display:none;",
        fileInput(ns("yerel_klasor"), label = NULL, multiple = TRUE)
      ),
      actionButton(
        ns("yerel_klasor_btn"),
        label = NULL,
        icon = icon("laptop"),
        class = "cc-browse-btn",
        title = "Yerel klasörü Bilge Yolaç çalışma alanına kopyala",
        `aria-label` = "Yerel klasörü Bilge Yolaç çalışma alanına kopyala",
        onclick = sprintf(
          "document.getElementById('%s').click();",
          ns("yerel_klasor")
        )
      ),
      tags$script(HTML(sprintf("
$(function(){
  var fi = document.getElementById('%s');
  if(fi){
    fi.setAttribute('webkitdirectory','');
    fi.setAttribute('directory','');
    fi.addEventListener('change', function(e){
      var yollar = [];
      for(var i = 0; i < e.target.files.length; i++){
        yollar.push(e.target.files[i].webkitRelativePath || e.target.files[i].name);
      }
      Shiny.setInputValue('%s', JSON.stringify(yollar), {priority:'event'});
    });
  }
});", ns("yerel_klasor"), ns("yerel_klasor_yollar"))))
    ),
    div(
      class = "cc-dir-nav",
      actionButton(
        ns("dir_go_up"),
        label = NULL,
        icon = icon("arrow-up"),
        class = "btn-sm cc-dir-up-btn",
        title = "Üst dizine git",
        `aria-label` = "Üst dizine git"
      ),
      span(
        id = ns("dir_current_path"),
        class = "cc-dir-current-path"
      ),
      actionButton(
        ns("refresh_dir"),
        label = NULL,
        icon = icon("sync"),
        class = "btn-sm cc-refresh-btn",
        title = "Yenile",
        `aria-label` = "Dizin içeriğini yenile"
      )
    ),
    div(class = "cc-dir-scroll", uiOutput(ns("dir_contents_ui")))
  )
}

# Varsayılan model değerini Shiny bağlantısı hazır olunca bir kez gönderir.
cc_model_default_script <- function(ns, varsayilan_model) {
	tags$script(HTML(sprintf(
				"
				(function() {
				  // Bilge Yolaç varsayılan model değeri yalnızca Shiny bağlantısı hazırken gönderilir.
				  // DOM hazır olsa bile SSO/varlık yükleme sırası nedeniyle Shiny.setInputValue gecikebilir.
				  var inputId = %s;
				  var defaultModel = %s;
				  var sent = false;

				  function aktifKademeDegeri() {
					// Varsayılan model boşken UI 'Dengeli' kademesini AKTİF gösteriyor
					// ama input$model hiç gönderilmiyordu: çalıştırma --model olmadan
					// gidiyor ve CLI başka bir varsayılan model kullanabiliyordu.
					// Görünen kademe ile çalışan model hizalanır.
					var btn = document.querySelector('.cc-model-tier-btn.active');
					return btn ? (btn.getAttribute('data-value') || '') : '';
				  }

				  function sendDefaultModel() {
					if (sent) return true;

					var deger = defaultModel || aktifKademeDegeri();

					// Gönderilecek geçerli bir değer yoksa boş dize gönderilmez;
					// boş dize input$model'i geçerli bir seçim gibi gösteriyordu.
					if (!deger) {
					  sent = true;
					  return true;
					}

					if (window.Shiny && typeof window.Shiny.setInputValue === 'function') {
					  window.Shiny.setInputValue(inputId, deger, { priority: 'event' });
					  sent = true;
					  return true;
					}

					return false;
				  }

				  if (!sendDefaultModel()) {
					$(document).one('shiny:connected', sendDefaultModel);
				  }
				})();
				",
				  jsonlite::toJSON(ns("model"), auto_unbox = TRUE),
				  jsonlite::toJSON(
					if (nzchar(varsayilan_model)) varsayilan_model else "",
					auto_unbox = TRUE
				  )
				)))
}

# Model kademesi paneli: kademe düğmeleri açıklamalarıyla birlikte listelenir.
cc_model_popover_ui <- function(ns, model_meta, varsayilan_model) {
  div(
    id = ns("model_popover"),
    class = "cc-popover cc-model-popover",
    role = "dialog",
    `aria-label` = "Model kademesi",
    div(class = "cc-popover-title", "Model"),
    div(
      class = "cc-model-tier-group",
      lapply(model_meta, function(m) {
        secili <- if (nzchar(varsayilan_model)) {
          identical(m$deger, varsayilan_model)
        } else {
          identical(m$etiket, "Dengeli")
        }

        tags$button(
          type = "button",
          class = paste0(
            "cc-model-tier-btn",
            if (secili) " active" else ""
          ),
          `data-value` = m$deger,
          `data-ikon` = m$ikon,
          title = m$aciklama,
          onclick = sprintf(
            "document.querySelectorAll('.cc-model-tier-btn').forEach(function(b){b.classList.remove('active')});this.classList.add('active');Shiny.setInputValue('%s',this.getAttribute('data-value'),{priority:'event'});",
            ns("model")
          ),
          tags$i(class = paste0("fas ", m$ikon), `aria-hidden` = "true"),
          span(
            class = "cc-tier-text",
            tags$span(class = "cc-tier-label", m$etiket),
            tags$span(class = "cc-tier-desc", m$aciklama)
          )
        )
      })
    ),
    cc_model_default_script(ns, varsayilan_model)
  )
}

claudeCodeUI <- function(id) {
  ns <- NS(id)

  # settings.json'dan model listesini oku ve katman etiketleriyle eşleştir
  ayarlar <- read_claude_settings_json()
  model_secenekleri <- ayarlar$models
  varsayilan_model <- ayarlar$default_model

  # Model katmanlarını oluştur
  katmanlar <- build_model_tier_choices(model_secenekleri)

  # Açıklama ve ikon verilerini JavaScript'e iletmek için hazırla
  model_meta <- lapply(katmanlar, function(k) {
    list(
      deger = k$deger,
      etiket = k$etiket,
      ikon = k$ikon,
      aciklama = k$aciklama
    )
  })

  tagList(
    div(
      class = "claude-code-container",

      div(
        class = "chat-header settings-header-fixed",
        div(
          class = "chat-header-left",
          h4("Bilge Yolaç", class = "page-title")
        ),
        div(
          class = "chat-header-right",
          actionButton(
            ns("open_sessions_page"),
            label = tagList(icon("clock-rotate-left"), span("Oturumlar")),
            class = "btn-modern",
            title = "Bilge Yolaç Oturumları sayfasını aç",
            `aria-label` = "Bilge Yolaç Oturumları sayfasını aç"
          ),
          uiOutput(ns("connection_status_badge"))
        )
      ),

      div(
        class = "cc-main-content",

        div(
          class = "cc-terminal-panel",

          div(
            class = "cc-output-wrapper",
            # Sade karşılama (Ana Söyleşi düzeni): marka işareti, başlık ve
            # hazır senaryoların sessiz iki sütunlu listesi. İlk komutla gizlenir.
            div(
              id = ns("welcome_screen"),
              class = "cc-welcome-screen cc-welcome-active",
              div(class = "cc-welcome-motif", `aria-hidden` = "true", mb_hept_contour("sidebar")),
              div(
                class = "cc-welcome-inner",
                span(class = "cc-welcome-mark", `aria-hidden` = "true", mb_brand_mark_svg()),
                tags$h2(class = "cc-welcome-title", "Bilge Yolaç"),
                tags$p(
                  class = "cc-welcome-lead",
                  "Proje klasörünüzdeki dosyalarla çalışan yapay zekâ ajanı. ",
                  "Çıktılar klasörünüzdeki output/ alanına yazılır."
                ),
                tags$details(open = NA,
                  tags$summary(class = "cc-welcome-label", "Hazır senaryolar"),
                div(
                  class = "cc-scenario-list",
                  lapply(claude_code_scenarios, function(senaryo) {
                    actionButton(
                      ns(paste0("scenario_", senaryo$id)),
                      label = tagList(
                        icon(senaryo$ikon),
                        span(
                          class = "cc-scenario-text",
                          span(class = "cc-scenario-title", senaryo$baslik),
                          span(class = "cc-scenario-desc", senaryo$aciklama)
                        )
                      ),
                      class = "cc-scenario-btn"
                    )
                  })
                ))
              )
            ),
            div(
              id = ns("output_area"),
              class = "cc-output-area"
            )
          ),

          # Düşünme göstergesi: durağan nokta + dönen kısa durum metni.
          div(
            id = ns("thinking_overlay"),
            class = "cc-thinking-mini cc-hidden",
            span(class = "cc-thinking-dot", `aria-hidden` = "true"),
            div(
              id = ns("thinking_text"),
              class = "cc-thinking-text-mini"
            )
          ),

          div(
            class = "cc-input-area",
            cc_folder_popover_ui(ns),
            cc_model_popover_ui(ns, model_meta, varsayilan_model),
            claudeCodePluginsUI(ns),
            div(
              class = "cc-input-wrapper",
              tags$textarea(
                id = ns("prompt_input"),
                class = "cc-prompt-input",
                placeholder = "Bilge Yolaç'a bir komut yazın...",
                `aria-label` = "Bilge Yolaç komutu",
                rows = 2
              ),
              div(
                class = "cc-input-actions",
                div(
                  class = "cc-context-chips",
                  cc_context_chip(
                    ns("folder_popover"), "folder", "folder",
                    "Proje klasörü seçin", "Proje klasörü"
                  ),
                  cc_context_chip(
                    ns("model_popover"), "model", "gauge-simple",
                    "Model", "Model kademesi"
                  ),
                  cc_context_chip(
                    ns("plugins_wrapper"), "plugins", "puzzle-piece",
                    "Eklentiler", "Eklentiler",
                    rozet = tags$span(
                      id = ns("plugins_count_badge"),
                      class = "cc-plugins-count-badge cc-hidden"
                    )
                  )
                ),
                actionButton(
                  ns("clear_output"),
                  label = NULL,
                  icon = icon("eraser"),
                  class = "cc-action-btn cc-clear-btn",
                  title = "Çıktıyı temizle",
                  `aria-label` = "Çıktıyı temizle"
                ),
                actionButton(
                  ns("stop_command"),
                  label = tagList(icon("stop"), "Durdur"),
                  class = "cc-stop-btn cc-hidden",
                  title = "İşlemi durdur"
                ),
                actionButton(
                  ns("run_command"),
                  label = NULL,
                  icon = icon("play"),
                  class = "cc-run-btn",
                  title = "Çalıştır (Ctrl+Enter)",
                  `aria-label` = "Çalıştır"
                )
              )
            ),
            div(
              class = "cc-status-bar",
              span(id = ns("status_text"), class = "cc-status-text"),
              span(class = "cc-status-hint", "Ctrl+Enter ile çalıştır"),
              span(id = ns("duration_text"), class = "cc-duration-text")
            )
          )
        )
      )
    )
  )
}
