# ==============================================================================
# Dosya Yolu: tests/testthat/test-dusunce-akisi-gorunumu-davranisi.R
# Açıklama: Bekleme satırı ile düşünce bloğunun; akarken, akış bitince ve
#           söyleşi yeniden açılınca aynı yerde ve aynı biçimde kaldığını sınar.
# ==============================================================================

testthat::local_edition(3)

.dusunce_env <- function() {
  testthat::skip_if_not_installed("shiny")
  env <- new.env(parent = asNamespace("shiny"))
  env$`%||%` <- function(a, b) if (is.null(a)) b else a
  for (dosya in c("helpers_brand_motif.R", "helpers_messaging.R", "helpers_send_message_thinking_panel.R")) {
    source(file.path(resolve_repo_root_for_tests(), "R", dosya), encoding = "UTF-8", local = env)
  }
  env$normalize_character_id <- identity
  env$get_character_record <- function(id) list(display_name = "ÖRNEK KİŞİ", avatar = "")
  env
}

.dusunce_yanit <- function(env, ...) {
  mesaj <- utils::modifyList(list(
    id = "m1", type = "ai", content = "Yanıt", html_content = "<p>Yanıt</p>", timestamp = "10:00"
  ), list(...))
  as.character(env$render_message_bubble_ui(
    mesaj, list(enable_timestamps = TRUE, user_config = list()),
    character_data = env$get_character_record("a")
  ))
}

.dusunce_konum <- function(html, metin) regexpr(metin, html, fixed = TRUE)[1]

test_that("düşünce akışı istemci davranışı gerçek JavaScript ile korunur", {
  node <- Sys.which("node")
  skip_if(!nzchar(node), "Node kullanılamıyor")
  skip_if_not_installed("withr")
  betik <- file.path(resolve_repo_root_for_tests(), "tests", "scripts", "dusunce_akisi_davranisi.js")
  cikti <- withr::with_envvar(c(NODE_OPTIONS = NA), suppressWarnings(
    system2(node, shQuote(betik), stdout = TRUE, stderr = TRUE, timeout = 60)
  ))
  expect_null(attr(cikti, "status"), info = paste(cikti, collapse = "\n"))
  expect_true(any(grepl("dusunce_akisi_davranisi: OK", cikti, fixed = TRUE)))
})

test_that("saklanan düşünce metni yanıt gövdesinin üstünde, kapalı ve kaçışlı çizilir", {
  env <- .dusunce_env()
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_chat_message_formatting.R"),
         encoding = "UTF-8", local = env)
  env$render_safe_markdown_html <- function(content_text, ...) htmltools::htmlEscape(content_text)
  kayit <- env$db_message_format_row(list(MessageID = 1L, MessageType = "ai",
    MessageContent = "Yanıt", MessageTimestamp = Sys.time(), ReasoningContent = "\n<b>adım</b> & sonuç\n"))
  expect_identical(kayit$content, "Yanıt")
  html <- .dusunce_yanit(env, reasoning_content = kayit$reasoning_content)

  expect_lt(.dusunce_konum(html, "message-header"), .dusunce_konum(html, "<details class=\"reasoning-block\">"))
  expect_lt(.dusunce_konum(html, "</details>"), .dusunce_konum(html, "class=\"message-content\""))
  expect_match(html, ">&lt;b&gt;adım&lt;/b&gt; &amp; sonuç</div>", fixed = TRUE)
  expect_false(grepl("reasoning-block", .dusunce_yanit(env), fixed = TRUE))
  # Akış sürerken blok istemcinindir.
  akan <- .dusunce_yanit(env, reasoning_content = "adım", is_streaming = TRUE)
  expect_false(grepl("reasoning-block", akan, fixed = TRUE))
})

test_that("sunucunun ve istemcinin bloğu aynı işaretlemeyi kullanır", {
  env <- .dusunce_env()
  arsiv <- env$build_reasoning_details_block("adım")
  istemci <- paste(readLines(
    file.path(resolve_repo_root_for_tests(), "www", "js", "premium_reasoning.js"),
    warn = FALSE, encoding = "UTF-8"
  ), collapse = "\n")
  for (sinif in c("reasoning-block", "reasoning-summary", "reasoning-summary-text",
                  "reasoning-summary-caret", "reasoning-archive-body", "reasoning-archive-text")) {
    expect_match(arsiv, sprintf("class=\"%s\"", sinif), fixed = TRUE)
    expect_match(istemci, sprintf("\"%s\"", sinif), fixed = TRUE)
  }
  expect_match(arsiv, ">Düşünce Akışı<", fixed = TRUE)
  expect_match(istemci, "var DONE_TITLE = \"Düşünce Akışı\";", fixed = TRUE)
})

test_that("bekleme kabuğu yanıtın başlığını taşır ve teknik model adı göndermez", {
  env <- .dusunce_env()
  kabuk <- as.character(env$mergen_thinking_shell_ui(list(selected_character = "a")))
  yanit <- .dusunce_yanit(env)
  for (parca in c("class=\"ai-avatar\"", "mb-brand-mark-svg", "ÖRNEK KİŞİ", "class=\"message-info\"")) {
    expect_match(kabuk, parca, fixed = TRUE)
    expect_match(yanit, parca, fixed = TRUE)
  }
  expect_match(as.character(env$mergen_thinking_shell_ui(NULL, "Görsel oluşturuluyor.")),
               "<span class=\"reasoning-status-text\">Görsel oluşturuluyor.</span>", fixed = TRUE)
  # Sabit durum satırı da yanıtın yerinde, başlığın altındadır.
  sabit <- as.character(env$mergen_thinking_shell_ui(NULL, "Görsel oluşturuluyor."))
  expect_lt(.dusunce_konum(sabit, "class=\"message-info\""), .dusunce_konum(sabit, "class=\"reasoning-status\""))
  expect_false(grepl("reasoning-status", kabuk, fixed = TRUE))
  # Persona bilgisi okunamasa da kabuk çizilir.
  env$get_character_record <- function(id) stop("okunamadı")
  expect_match(as.character(env$mergen_thinking_shell_ui(NULL)), "typing-animation-wrapper", fixed = TRUE)

  gonderilen <- NULL
  env$removeUI <- env$insertUI <- function(...) invisible(NULL)
  oturum <- list(sendCustomMessage = function(ad, veri) gonderilen <<- list(ad = ad, veri = veri))
  env$mergen_show_send_message_thinking_wrapper(oturum, list(
    show_thinking_wrapper = FALSE
  ), request_id = "r0")
  expect_identical(gonderilen, list(ad = "premiumReasoningStart", veri = list(requestId = "r0", panel = FALSE)))
  env$mergen_show_send_message_thinking_wrapper(oturum, list(
    show_thinking_wrapper = TRUE, panel_simulated = TRUE, panel_model_id = "teknik-ad"
  ), request_id = "r1")
  expect_identical(gonderilen, list(ad = "premiumReasoningStart", veri = list(simulated = TRUE, requestId = "r1")))
})

test_that("seçilen düşünme görünümü sayfa sınıfına çevrilir", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("shinyjs")
  env <- new.env(parent = asNamespace("shiny"))
  source(file.path(resolve_repo_root_for_tests(), "R", "server_observers_settings.R"),
         encoding = "UTF-8", local = env)
  siniflar <- character(0)
  local_mocked_bindings(
    toggleClass = function(selector, class, condition) {
      siniflar <<- if (isTRUE(condition)) union(siniflar, class) else setdiff(siniflar, class)
    },
    .package = "shinyjs"
  )
  gorunen <- function() siniflar[startsWith(siniflar, "dusunme-")]
  shiny::testServer(function(input, output, session) {
    ayarlar <- shiny::reactiveValues(font_size = "medium", thinking_view = "satir")
    env$settingsObserversInit(input, session, shiny::reactiveValues(), ayarlar)
    session$userData$ayarlar <- ayarlar
  }, {
    session$flushReact()
    expect_identical(gorunen(), character(0))
    for (secim in list(c("kart", "dusunme-kart"), c("tek_satir", "dusunme-tek-satir"))) {
      session$userData$ayarlar$thinking_view <- secim[1]
      session$flushReact()
      expect_identical(gorunen(), secim[2])
    }
    session$userData$ayarlar$thinking_view <- "satir"
    session$flushReact()
    expect_identical(gorunen(), character(0))
  })
})

test_that("üç görünüm de stil dosyasında tanımlıdır ve akış işareti marka yıldızıdır", {
  oku <- function(ad) paste(readLines(
    file.path(resolve_repo_root_for_tests(), "www", "css", ad), warn = FALSE, encoding = "UTF-8"
  ), collapse = "\n")
  css <- oku("premium_reasoning.css")
  for (parca in c("body.dusunme-kart .reasoning-status", "body.dusunme-tek-satir .reasoning-block[data-live]",
                  ".streaming-message .streaming-content::after", "prefers-reduced-motion: no-preference")) {
    expect_match(css, parca, fixed = TRUE)
  }
  # Eski akış çizgisi geri gelmez.
  expect_false(grepl(".ai-message.streaming-message::after", oku("chat_messages.css"), fixed = TRUE))
  # Bekleme kabuğu yanıtla aynı sütunu paylaşır; geniş ekranda yana kaymaz.
  expect_match(oku("layout_overrides.css"),
               ".chat-container .message-bubble,\n.chat-container #typing-animation-wrapper {", fixed = TRUE)
  expect_match(oku("responsive.css"), ".message-bubble,\n  #typing-animation-wrapper {", fixed = TRUE)
})
