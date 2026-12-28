# ==============================================================================
# Dosya Yolu: tests/testthat/test-yanit-gorseli-tercihi-davranisi.R
# Açıklama: Ayarlar > Persona görseli tercihinin yanıt başlıklarına yansıdığını
#           sınar. Başlık iki görseli de taşır; tercih sayfa sınıfıyla uygulanır,
#           böylece açık söyleşi yeniden çizilmeden değişir.
# ==============================================================================

testthat::local_edition(3)

test_that("yanıt başlığı persona görselini ve marka işaretini birlikte taşır", {
  skip_if_not_installed("shiny")
  env <- new.env(parent = asNamespace("shiny"))
  env$`%||%` <- function(a, b) if (is.null(a)) b else a
  for (dosya in c("helpers_brand_motif.R", "helpers_messaging.R")) {
    source(file.path(resolve_repo_root_for_tests(), "R", dosya), encoding = "UTF-8", local = env)
  }
  html <- as.character(env$build_ai_message_header(
    list(display_name = "ÖRNEK KİŞİ", avatar = "ornek/avatar.png")
  ))
  expect_match(html, "src=\"ornek/avatar.png\"", fixed = TRUE)
  expect_match(html, "ai-avatar-mark", fixed = TRUE)
  # Yüklenemeyen görsel kaldırılır, altındaki marka işareti görünür.
  expect_match(html, "onerror=\"this.remove();\"", fixed = TRUE)
})

test_that("tercih değişince sayfa sınıfı hemen güncellenir", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("shinyjs")
  env <- new.env(parent = asNamespace("shiny"))
  source(file.path(resolve_repo_root_for_tests(), "R", "server_observers_settings.R"),
         encoding = "UTF-8", local = env)
  kapali <- NULL
  local_mocked_bindings(
    toggleClass = function(selector, class, condition) {
      if (identical(class, "persona-gorseli-kapali")) {
        expect_identical(selector, "body")
        kapali <<- condition
      }
    },
    .package = "shinyjs"
  )
  shiny::testServer(function(input, output, session) {
    ayarlar <- shiny::reactiveValues(font_size = "medium", enable_persona_avatar = TRUE)
    env$settingsObserversInit(input, session, shiny::reactiveValues(), ayarlar)
    session$userData$ayarlar <- ayarlar
  }, {
    session$flushReact()
    expect_false(kapali)
    session$userData$ayarlar$enable_persona_avatar <- FALSE
    session$flushReact()
    expect_true(kapali)
  })
})

test_that("kapalı tercihte hem söyleşide hem ortak oturumda görsel gizlenir", {
  css <- paste(readLines(
    file.path(resolve_repo_root_for_tests(), "www", "css", "chat_messages.css"),
    warn = FALSE, encoding = "UTF-8"
  ), collapse = "\n")
  expect_match(css, "body\\.persona-gorseli-kapali \\.ai-avatar img,\\s*body\\.persona-gorseli-kapali \\.oo-mesaj-avatar-yz \\.oo-mesaj-avatar-img\\s*\\{\\s*display:\\s*none;")
  expect_match(css, "body.persona-gorseli-kapali .oo-mesaj-avatar-yz .oo-mesaj-avatar-img", fixed = TRUE)
  expect_match(css, "body:not(.persona-gorseli-kapali) .ai-avatar:has(img) .ai-avatar-mark", fixed = TRUE)
})
