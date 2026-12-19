# ui.R
# Dosya Yolu: ui.R
# Açıklama: MERGEN AI uygulamasının ana Kullanıcı Arayüzü (UI) tanımı.
#           shinydashboard kullanılarak başlık (header), yan menü (sidebar)
#           ve ana gövde (body) yapısı oluşturulmuştur. (Mesaj arama çubuğu güncellenmiştir)

ui <- dashboardPage(
  
  # --- Başlık (Header) ---
  dashboardHeader(
    titleWidth = 250,
    title = tags$span(
      class = "navbar-brand",
      # Statik marka işareti (dekoratif); ad yanındaki yazıdan okunur.
      # Daraltılmış rayda yalnız işaret görünür.
      span(class = "brand-logo", mb_brand_mark_svg()),
      span(class = "brand-copy",
        span(class = "brand-text",
          span("MERGEN", class = "brand-text-primary"),
          span("Bilge", class = "brand-text-secondary")
        ),
        span(class = "brand-sub", "Kurumsal Yapay Zekâ")
      ),
      span(class = "mb-topbar-motif", mb_hept_contour("masthead"))
    ),
    # Etkin sayfanın adı; metni layout-manager.js etkin menüden okur.
    tags$li(
      class = "dropdown mb-topbar-page",
      tags$div(
        class = "mb-topbar-page-copy",
        tags$span(class = "mb-topbar-title", id = "mb_topbar_title", "Ana Söyleşi"),
        tags$span(class = "mb-topbar-subtitle", id = "mb_topbar_subtitle",
          "Kurumsal yapay zekâ ile söyleşi ve analiz")
      )
    ),
    # Ayarlar, Destek ve Yönetici Paneli simge menüleri ile kurum logosu
    # (R/helpers_shell_chrome.R).
    mb_topbar_tools_ui(),
    mb_topbar_company_logo_ui()
  ),
  
  # --- Yan Menü (Sidebar) ---
  dashboardSidebar(
    width = 250,
    sidebarMenu(
      id = "tabs",
      # Her bir menuItem, ana gövdedeki bir sekmeye (tab) karşılık gelir.
      menuItem("Ana Söyleşi", tabName = "chat", icon = icon("comments")),
      menuItem("Söyleşi Yönetimi", icon = icon("folder-open"), startExpanded = FALSE,
        menuSubItem("Söyleşi Geçmişi", tabName = "history", icon = icon("history")),
        menuSubItem("Kayıtlı Söyleşiler", tabName = "saved_chats", icon = icon("bookmark")),
        menuSubItem("Ortak Söyleşiler", tabName = "ortak_sohbetler", icon = icon("users")),
        menuSubItem("Görsel Galerisi", tabName = "image_gallery", icon = icon("images"))
      ),
      menuItem("Bilge Yolaç", icon = icon("route"), startExpanded = FALSE,
        menuSubItem("Çalışma Alanı", tabName = "claude_code", icon = icon("terminal")),
        menuSubItem("Oturumlar", tabName = "claude_code_sessions", icon = icon("clock-rotate-left")),
        menuSubItem("Ortak Bilge Yolaç Oturumları", tabName = "ortak_bilge_yolac", icon = icon("users"))
      ),
      # Ortak Çalışmalarım: ekip tabanlı ortak oturumların merkez sayfası.
      # Kişisel geçmişten (Söyleşi Geçmişim / Bilge Yolaç Oturumlarım) ayrıdır.
      menuItem("Ortak Çalışmalarım", tabName = "ortak_calismalar", icon = icon("users")),
      menuItem("Dosya Yönetimi", tabName = "files", icon = icon("folder")),
      # Ayarlar, Destek ve yönetici grubu kenar çubuğunda görünmez; sekme
      # yönlendirmesi için burada kalır, üst çubuk simge menüleri bunları açar.
      tagAppendAttributes(
        menuItem("Ayarlar", icon = icon("cog"), startExpanded = FALSE,
          menuSubItem("Kişiselleştirme", tabName = "settings_kisisel", icon = icon("palette")),
          menuSubItem("Yapılandırma", tabName = "settings_yapilandirma", icon = icon("sliders-h"))
        ),
        class = "mb-nav-tool mb-nav-tool-ayarlar"
      ),
      tagAppendAttributes(
        menuItem("Destek", icon = icon("life-ring"), startExpanded = FALSE,
          menuSubItem("Yardım Merkezi", tabName = "destek_yardim", icon = icon("circle-question")),
          menuSubItem("Geri Bildirim & Hata", tabName = "destek_geri_bildirim", icon = icon("comment-dots")),
          menuSubItem("Yenilikler", tabName = "destek_surum", icon = icon("rocket")),
          menuSubItem("Hakkında", tabName = "destek_hakkinda", icon = icon("info-circle"))
        ),
        class = "mb-nav-tool mb-nav-tool-destek"
      ),
      menuItemOutput("admin_menu_item")
    ),
    # Yan menünün alt kısmındaki tek satırlık kullanıcı paneli (avatar, ad,
    # tema ve sabitleme düğmeleri); kullanıcı bilgisi merkezi helper'lardan gelir.
    mb_sidebar_user_panel_ui("sidebar_user_panel"),
    # Dekoratif, kırpılmış yedigen köşesi (yalnız bir çeyrek kesiti görünür).
    tags$div(class = "mb-sidebar-emblem-clip", mb_hept_contour("sidebar"))
  ),
  
  # --- Ana Gövde (Body) ---
  dashboardBody(
    useShinyjs(), # shinyjs'i başlat (JavaScript etkileşimleri için)

    # Modern çok aşamalı açılış yükleme ekranı (tüm boot süresince ekranı kaplar)
    appLoadingUI(),

    sttUI("stt_module"),
    
    # --- Gizli widget bağımlılık yükleyicisi (Metin olarak eklenen çıktılar için kritik) ---
    tags$div(
    style = "position:absolute; left:-9999px; width:1px; height:1px; overflow:hidden;",
    if (requireNamespace("highcharter", quietly = TRUE))
      highcharter::highchartOutput("deps_hc", height = "1px")
    ),

    # --- Başlık İçeriği (Head Content) ---
  tags$head(
    # Kabuk kapısı: gövde boyanmadan önce kenar çubuğu/başlık/içerik kabuğunu
    # gizler; yalnızca yükleme %100 olduğunda app_loading.js tarafından bırakılır.
    app_loading_shell_gate_head_tags(),
    tags$script(HTML("document.documentElement.lang = 'tr'")),
    # Tema önyüklemesi: tema_manager.js'den önce çalışır, FOUC azaltır.
    # localStorage'da kayıtlı tema varsa hemen <html data-theme="..."> uygulanır;
    # aksi halde varsayılan koyu tema korunur.
    tags$script(HTML(paste(
      "(function(){try{",
      "var raw=localStorage.getItem('mergen_settings');",
      "var t=null;",
      "if(raw){var s=JSON.parse(raw); if(s && (s.theme==='light'||s.theme==='dark')){t=s.theme;}}",
      "if(!t){var legacy=localStorage.getItem('mergen_theme');",
      "if(legacy==='light'||legacy==='dark'){t=legacy;}}",
      "if(!t){t='dark';}",
      "document.documentElement.setAttribute('data-theme', t);",
      "document.documentElement.classList.add('theme-'+t);",
      "}catch(e){document.documentElement.setAttribute('data-theme','dark');",
      "document.documentElement.classList.add('theme-dark');}})();",
      sep = ""
    ))),
    tags$meta(charset = "UTF-8"),
    tags$meta(name = "viewport", content = "width=device-width, initial-scale=1.0"),
	tags$link(rel = "icon", type = "image/svg+xml", href = "assets/brand/mergen-bilge-mark.svg"),

	# SSO ön kapısı: Geçerli token yoksa Shiny istemcisi ve açılış yükleme
	# katmanı başlamadan önce Keycloak'a gider. Bu, SSO dönüşünde 0% -> 6%
	# -> tekrar 0% görünen çift başlangıcı engeller.
	ssoPreflightScriptUI(),

	# --- Yerel UI varlıkları ---
	ui_asset_tags(),

	tags$div(id = "toast-container", class = "toast-container")
  ),
      
    # SSO kimlik doğrulama katmanı (SSO_ENABLED=TRUE ise görünür)
    ssoAuthUI("sso_module"),

    # Derin uzay giriş ekranı
    createStartupScreenUI(),
    
    # Geri bildirim modalı
    feedbackUI("feedback_module"),

    # AI Uzman altyazı seridi (tüm sayfalarda sabit konumlu)
    aiExpertSubtitleUI("ai_expert_module"),

    # --- TTS Görselleştirici (tüm sayfalarda sabit konumlu) ---
    # AI Uzman konuşması veya TTS seslendirmesi sırasında animasyon gösterir
    tags$div(
      id = "tts_visualizer_floating",
      class = "tts-visualizer-floating-wrapper",
      ttsVisualizerUI("tts_viz")
    ),

    # --- Sekme İçerikleri (Tab Content) ---
    # Yan menüde tanımlanan her bir sekme için gösterilecek içerikler.
    tabItems(
      # Ana Söyleşi Sekmesi (Çekirdek UI, modül değil)
      tabItem(
        tabName = "chat",
        div(
          id = "chat_main_wrapper",
          # Araç bağlamlı arka plan animasyon katmanı (heptagon + parçacık).
          # İstemci tarafı (www/js/tool_backgrounds.js) içeriği yönetir;
          # araç aktifken görünür, aksi halde gizli kalır. pointer-events yok.
          div(class = "tool-bg-layer", `aria-hidden` = "true"),
          div(id = "welcome_fullscreen_container", class = "welcome-fullscreen-wrapper"),
          div(
            class = "chat-header",
            div(
              class = "chat-header-left",
              # Açık söyleşinin başlığı (server_observers_misc.R).
              h4(class = "page-title", textOutput("current_chat_title", inline = TRUE)),
              # MCP modu göstergesi (Excel veya RData aktifse gösterilir) - sola taşındı
              uiOutput("mcp_mode_indicator"),
              conditionalPanel(
                condition = "!output.show_welcome_screen",
                # Karakter avatarı, karakter adı ve model adını göster
                uiOutput("current_model_display")
              ),
              conditionalPanel(
                condition = "!output.show_welcome_screen",
                div(
                  class = "chat-stats",
                  tags$span(class = "stat-item", textOutput("message_count", inline = TRUE))
                )
              )
            ),

            div(
              class = "chat-header-right chat-actions",
              actionButton(
                "new_chat_btn",
                label = tagList(icon("plus"), span("Yeni Söyleşi", class = "btn-text")), `aria-label` = "Yeni Söyleşi",
                class = "btn-modern btn-secondary"
              ),
              conditionalPanel(
                condition = "!output.show_welcome_screen",
                actionButton(
                  "copy_chat_btn",
                  label = tagList(icon("clipboard"), span("Sohbeti Kopyala", class = "btn-text")),
                  class = "btn-modern btn-info chat-icon-btn", title = "Sohbeti Kopyala"
                )
              ),
              conditionalPanel(
                condition = "!output.show_welcome_screen",
                downloadButton("export_current_chat_txt", span("Sohbeti Dışa Aktar", class = "btn-text"),
                               class = "btn-modern btn-success chat-icon-btn", title = "Sohbeti Dışa Aktar")
              )
            )
          ),
          div(id = "chat_content_container", class = "chat-container"),
          div(class = "floating-actions", div(id = "scroll_to_bottom_container", actionButton(inputId = "scroll_to_bottom", label = "", icon = icon("angles-down"), class = "fab-button scroll-btn"))),
          div(
            class = "input-container",
            uiOutput("file_prompt_indicator_ui"),
            div(
              class = "input-area",
              div(
                id = "chat_input_wrapper",
                class = "input-wrapper",
                div(id = "drop_zone", class = "drop-zone hidden", role = "status", `aria-live` = "polite", `aria-label` = "Dosya bırakma alanı", tags$i(class = "fas fa-cloud-upload-alt fa-3x", `aria-hidden` = "true"), p("Dosyaları buraya sürükleyin")),
                tags$textarea(id = "user_input", class = "chat-input", `aria-label` = "Mesaj giriş alanı", placeholder = "MERGEN Bilge'ye bir mesaj yazın…", rows = 1, autofocus = "autofocus"),
                div(
                  class = "input-actions",
                  # Görsel oluşturma kontrolleri (Görsel Uzmanı aktifken görünür)
                  div(
                    id = "image_chat_controls",
                    class = "image-chat-controls hidden",
                    div(
                      class = "image-control-item",
                      tags$select(
                        id = "chat_image_size",
                        class = "image-size-select",
                        title = "Görsel Boyutu",
                        `aria-label` = "Görsel boyutu seçimi",
                        tags$option(value = "1024x1024", "Kare"),
                        tags$option(value = "1792x1024", "Yatay"),
                        tags$option(value = "1024x1792", "Dikey")
                      )
                    ),
                    div(
                      class = "image-control-item",
                      tags$label(
                        class = "quality-mini-switch",
                        title = "HD Kalite",
                        tags$input(
                          type = "checkbox",
                          id = "chat_image_quality_hd",
                          class = "quality-mini-input"
                        ),
                        tags$span(class = "quality-mini-slider"),
                        tags$span(class = "quality-mini-label", "HD")
                      )
                    )
                  ),
                  # Özetleme kontrolleri (Dosya Özetleme aktifken görünür)
                  div(
                    id = "summary_chat_controls",
                    class = "summary-chat-controls hidden",
                    div(
                      class = "summary-control-item",
                      tags$select(
                        id = "chat_summary_detail",
                        class = "summary-detail-select",
                        title = "Detay Seviyesi: Özetin ne kadar ayrıntılı olacağını belirler",
                        `aria-label` = "Özet detay seviyesi",
                        tags$option(value = "brief", "Kısa Özet"),
                        tags$option(value = "standard", selected = "selected", "Standart"),
                        tags$option(value = "detailed", "Detaylı")
                      )
                    ),
                    div(class = "summary-control-separator"),
                    div(
                      class = "summary-control-item",
                      tags$select(
                        id = "chat_summary_focus",
                        class = "summary-focus-select",
                        title = "Odak Modu: Özetin hangi konulara ağırlık vereceğini belirler",
                        `aria-label` = "Özet odak modu",
                        tags$option(value = "general", selected = "selected", "Genel"),
                        tags$option(value = "numerical", "Sayısal Veri"),
                        tags$option(value = "decisions", "Karar & Öneri"),
                        tags$option(value = "comparison", "Karşılaştırma")
                      )
                    )
                  ),
                  # Analiz kontrolleri (Proje ve Kaynak Analizi aktifken görünür)
                  div(
                    id = "analysis_chat_controls",
                    class = "analysis-chat-controls hidden",
                    div(
                      class = "analysis-control-item",
                      tags$button(
                        id = "chat_deep_thinking_toggle",
                        class = "deep-thinking-toggle",
                        type = "button",
                        title = "Derin Düşünme: Pasif - Tek sorgu analizi yapılacak",
                        tags$i(class = "fas fa-brain toggle-icon", `aria-hidden` = "true"),
                        tags$span(class = "toggle-label", "Derin Düşünme")
                      )
                    ),
                    div(class = "analysis-control-separator"),
                    div(
                      class = "analysis-control-item",
                      tags$select(
                        id = "chat_analysis_detail",
                        class = "analysis-detail-select",
                        title = "Detay Seviyesi: Yanıtın ne kadar ayrıntılı olacağını belirler",
                        `aria-label` = "Analiz detay seviyesi",
                        disabled = "disabled",
                        tags$option(value = "ozet", "Özet"),
                        tags$option(value = "standart", selected = "selected", "Standart"),
                        tags$option(value = "detayli", "Detaylı")
                      )
                    )
                  ),
                  # Excel Analizi: Derin Düşünme düğmesi + Düşük/Yüksek seviye dropdown
                  div(
                    id = "excel_chat_controls",
                    class = "excel-chat-controls hidden",
                    div(
                      class = "excel-control-item",
                      tags$button(
                        id = "chat_excel_deep_thinking_toggle",
                        class = "deep-thinking-toggle excel-deep-thinking-toggle",
                        type = "button",
                        title = "Derin Düşünme: Pasif - Excel için temel düşünen modeli kullan",
                        tags$i(class = "fas fa-brain toggle-icon", `aria-hidden` = "true"),
                        tags$span(class = "toggle-label", "Derin Düşünme")
                      )
                    ),
                    div(class = "excel-control-separator"),
                    div(
                      class = "excel-control-item",
                      tags$select(
                        id = "chat_excel_deep_level",
                        class = "deep-thinking-level-select",
                        title = "Derin Düşünme Seviyesi: Düşük/Yüksek alternatif düşünen modeli seçer",
                        `aria-label` = "Excel derin düşünme seviyesi",
                        disabled = "disabled",
                        tags$option(value = "low", selected = "selected", "Düşük"),
                        tags$option(value = "high", "Yüksek")
                      )
                    )
                  ),
                  # Kod Uzmanı: Derin Düşünme düğmesi + Düşük/Yüksek seviye dropdown
                  div(
                    id = "coding_chat_controls",
                    class = "coding-chat-controls hidden",
                    div(
                      class = "coding-control-item",
                      tags$button(
                        id = "chat_coding_deep_thinking_toggle",
                        class = "deep-thinking-toggle coding-deep-thinking-toggle",
                        type = "button",
                        title = "Derin Düşünme: Pasif - Kod için temel düşünen modeli kullan",
                        tags$i(class = "fas fa-brain toggle-icon", `aria-hidden` = "true"),
                        tags$span(class = "toggle-label", "Derin Düşünme")
                      )
                    ),
                    div(class = "coding-control-separator"),
                    div(
                      class = "coding-control-item",
                      tags$select(
                        id = "chat_coding_deep_level",
                        class = "deep-thinking-level-select",
                        title = "Derin Düşünme Seviyesi: Düşük/Yüksek alternatif düşünen modeli seçer",
                        `aria-label` = "Kod derin düşünme seviyesi",
                        disabled = "disabled",
                        tags$option(value = "low", selected = "selected", "Düşük"),
                        tags$option(value = "high", "Yüksek")
                      )
                    )
                  ),
                  # Süreç Yönetimi: kullanılacak Langflow süreç akışı seçici
                  # (yalnızca Süreç Yönetimi aktifken görünür). Seçenekler ortam
                  # değişkenlerinden yapılandırılan çoklu akışlardan üretilir.
                  div(
                    id = "process_chat_controls",
                    class = "process-chat-controls hidden",
                    div(
                      class = "process-control-item",
                      do.call(
                        tags$select,
                        c(
                          list(
                            id = "chat_process_flow",
                            class = "process-flow-select",
                            title = "Süreç Akışı: Kullanılacak süreç akışını seçin",
                            `aria-label` = "Süreç akışı seçimi"
                          ),
                          lapply(
                            if (exists("mergen_langflow_process_flows", mode = "function")) {
                              mergen_langflow_process_flows()
                            } else {
                              list()
                            },
                            function(fl) tags$option(value = fl$key, fl$name)
                          )
                        )
                      )
                    )
                  ),
                  div(class = "model-selector-wrapper",
                      uiOutput("chat_model_selector_ui", style = "display:inline-block;")
                  ),
				  div(id = "file_btn_container", class = "action-btn file-btn", title = "Dosya Ekle (Ctrl+Alt+U)", tags$label(`for` = "file_upload", `aria-label` = "Dosya ekle", tags$i(class = "fas fa-paperclip", `aria-hidden` = "true"))),
                  actionButton(inputId = "voice_btn", label = "", icon = icon("microphone"), class = "action-btn voice-btn", title = "Sesli Giriş", `aria-label` = "Sesli giriş"),
                  actionButton(
                    inputId = "send_stop_btn",
                    label = "",
                    icon = icon("arrow-up"),
                    class = "send-button",
                    title = "Gönder (Enter)",
                    `aria-label` = "Mesajı gönder"
                  )
                ),
                div(style = "display: none;", fileInput("file_upload", label = NULL, multiple = FALSE))
              )
            ),
            div(
              class = "char-counter-wrapper",
              tags$span(class = "composer-note", "Yanıtlar hatalı olabilir; önemli bilgileri doğrulayın."),
              tags$span(id = "char_counter", "0 / 10000")
            )
          )
        )
      ),
      
      # --- Modül UI Çağrıları ---
      
      # Geçmiş Sekmesi
      tabItem(tabName = "history", historyUI("history_module")),
      
      # Kaydedilmiş Söyleşiler Sekmesi
      tabItem(tabName = "saved_chats", savedChatsUI("saved_chats_module")),

      # Görsel Galerisi Sekmesi
      tabItem(tabName = "image_gallery", imageGalleryUI("image_gallery_module")),
      
      # Claude Code Sekmesi (Bilge Yolaç > Çalışma Alanı)
      tabItem(tabName = "claude_code", claudeCodeUI("claude_code_module")),

      # Bilge Yolaç Oturumları Sekmesi (kalıcı ajan oturum geçmişi)
      tabItem(tabName = "claude_code_sessions", claudeCodeSessionsUI("claude_code_sessions_module")),

      # Ortak Oturumlar Sekmeleri: tek modül kimliği, üç yüzey (destek deseni).
      # Oda yalnızca hub yüzeyine gömülür; diğer yüzeyler filtreli listelerdir.
      tabItem(tabName = "ortak_calismalar", ortakCalismalarUI("ortak_calismalar_module", sayfa = "hub")),
      tabItem(tabName = "ortak_sohbetler", ortakCalismalarUI("ortak_calismalar_module", sayfa = "sohbet")),
      tabItem(tabName = "ortak_bilge_yolac", ortakCalismalarUI("ortak_calismalar_module", sayfa = "bilge_yolac")),

      # Dosya Yönetimi Sekmesi
      tabItem(tabName = "files", fileManagerUI("file_manager_module")),
      
      # Ayarlar Alt Sekmeleri
      tabItem(tabName = "settings_kisisel", settingsKisiselUI("settings_kisisel_module")),
      tabItem(tabName = "settings_yapilandirma", settingsYapilandirmaUI("settings_yapilandirma_module")),

      # Destek Sayfaları
      tabItem(tabName = "destek_yardim", destekUI("destek_module", sayfa = "yardim")),
      tabItem(tabName = "destek_geri_bildirim", destekUI("destek_module", sayfa = "geri_bildirim")),
      tabItem(tabName = "destek_surum", destekUI("destek_module", sayfa = "surum")),
      tabItem(tabName = "destek_hakkinda", destekUI("destek_module", sayfa = "hakkinda")),

      # Yönetici Paneli Alt Sekmeleri (Sadece yöneticiler için)
      tabItem(tabName = "admin_analytics", adminAnalyticsUI("admin_analytics_module")),
      tabItem(tabName = "admin_geri_bildirim", adminGeriBildirimUI("admin_geri_bildirim_module")),
      tabItem(tabName = "admin_hata_analizi", adminHataAnaliziUI("admin_hata_analizi_module")),
      tabItem(tabName = "admin_yanit_analizi", adminYanitAnaliziUI("admin_yanit_analizi_module")),
      tabItem(tabName = "admin_dokumantasyon", adminDokumantasyonUI("admin_dokumantasyon_module")),

      # Sistem Durumu Sekmesi (Yönetici paneli altında)
      tabItem(tabName = "health", healthUI("health_module"))
    ),
    
    # JavaScript iletişimi için gizli girdiler (Hidden inputs)
    tags$div(
      style = "display: none;",
      textInput("keyboard_nav", ""),
      textInput("quick_template", ""),
      textInput("loaded_settings", "")
    ),

    # Bağlantı kesilme durumu için kaplama (overlay) ekranı
    tags$div(
      id = "disconnect-overlay",
      class = "disconnect-overlay",
      div(
        class = "disconnect-message",
        h3("Bağlantı Kesildi"),
        p("Sunucu ile bağlantı koptu. Lütfen sayfayı yeniden yükleyin."),
        tags$button("Sayfayı Yeniden Yükle", class = "btn-modern btn-primary", onClick = "window.location.reload();")
      )
    )
  )
)

# --- KÖK SAYFA (GET /) HTML ÖNBELLEKLEME (PERFORMANS) ---
# Yukarıdaki `ui` tamamen STATİK bir Shiny etiket nesnesidir (önyüklemede bir
# kez kurulur, her istek/kullanıcı için aynıdır, bookmark kullanılmaz). Shiny
# yine de her GET / isteğinde tüm etiket ağacını HTML'e yeniden serileştirir
# (üretim VM'inde boşta ~0.64 sn/GET /). Aşağıdaki sarmalayıcı, kök sayfayı ilk
# istekte bir kez render edip httpResponse'u önbelleğe alır; sonraki istekler
# serileştirme olmadan sunulur. Render başarısız olursa statik UI'ye güvenli
# biçimde geri döner (mevcut davranışla bayt-bayt aynı) ve MERGEN_CACHE_INDEX_HTML
# bayrağıyla kapatılabilir. Ayrıntılar: R/helpers_index_page_cache.R.
if (exists("mergen_build_index_ui", mode = "function")) {
  ui <- mergen_build_index_ui(ui)
}

# --- SAĞLIK / HAZIRLIK UÇ NOKTALARI (YATAY ÖLÇEKLEME İÇİN) ---
# Yukarıdaki (gerekirse önbellekli) kök sayfa UI'si, GET /healthz ve GET /readyz
# uç noktalarını da sunan hafif bir yönlendiriciyle sarılır. Bu uç noktalar
# DB/oturum işi yapmaz ve yük-dengeleyicinin birden çok MERGEN worker'ını güvenle
# havuza alıp çıkarmasını sağlar. Sağlık uç noktaları MERGEN_HEALTH_ENDPOINT ile
# kapatılırsa `ui` DEĞİŞMEDEN kalır. Ayrıntılar: R/helpers_app_http_routes.R.
if (exists("mergen_build_app_ui", mode = "function")) {
  ui <- mergen_build_app_ui(ui)
}