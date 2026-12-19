# ==============================================================================
# Dosya Yolu: tests/testthat/test-welcome-lifecycle-owner-contract.R
# Açıklama: Ana Söyleşi karşılama yaşam döngüsünün tek sahibi olduğunu ve
#           kaldırılan nöral animasyon, arka plan videosu, yazı animasyonlu
#           selamlama ve ipucu katmanından hayalet kod kalmadığını doğrular.
# ==============================================================================

source(test_path("helper_bootstrap.R"), encoding = "UTF-8")

.welcome_owner_root <- function() resolve_repo_root_for_tests()

.read_welcome_owner_text <- function(...) {
  yol <- file.path(.welcome_owner_root(), ...)
  readChar(yol, nchars = file.info(yol)$size, useBytes = TRUE)
}

.load_welcome_owner_asset_env <- function() {
  repo_root <- .welcome_owner_root()
  env <- new.env(parent = globalenv())
  source(file.path(repo_root, "R", "config_ui_assets.R"), encoding = "UTF-8", local = env)
  source(file.path(repo_root, "R", "config_ui_asset_validators.R"), encoding = "UTF-8", local = env)
  source(file.path(repo_root, "R", "config_ui_asset_zones.R"), encoding = "UTF-8", local = env)
  source(file.path(repo_root, "R", "config_ui_asset_zone_validators.R"), encoding = "UTF-8", local = env)
  env
}

.kaldirilan_karsilama_varliklari <- c(
  "js/modern_welcome_handler.js", "js/neural_welcome.js", "js/welcome_neural_modern.js",
  "js/welcome_video_player.js", "js/welcome_greeting.js", "js/welcome_greeting_personal.js",
  "js/welcome_tooltip_manager.js", "css/welcome_screen.css", "css/welcome_styles.css",
  "css/welcome_greeting_personal.css"
)

test_that("kaldırılan karşılama varlıkları manifestte ve diskte yer almaz", {
  env <- .load_welcome_owner_asset_env()
  varliklar <- c(env$ui_asset_all_js(), env$ui_asset_all_css())
  for (yol in .kaldirilan_karsilama_varliklari) {
    expect_false(yol %in% varliklar, info = yol)
    expect_false(file.exists(file.path(.welcome_owner_root(), "www", yol)), info = yol)
  }
  expect_true("css/welcome_modern.css" %in% varliklar)
})

test_that("karşılama çizimi tek sahiptedir ve animasyon başlatma mesajı göndermez", {
  sahip <- .read_welcome_owner_text("R", "server_welcome_handlers.R")
  expect_true(grepl("createWelcomeScreen(", sahip, fixed = TRUE, useBytes = TRUE))

  for (dosya in c("R/server_welcome_handlers.R", "R/server_observers_saved_chats.R",
                  "R/helpers_send_message_request_lifecycle.R", "R/server_observers_image_gallery.R",
                  "www/js/shiny_message_handlers.js", "www/js/character_manager.js")) {
    metin <- .read_welcome_owner_text(dosya)
    for (eski in c("initModernWelcome", "initPersonalGreeting", "WelcomeVideoPlayer",
                   "WelcomeNeuralNetwork", "showNeuralAnimation", "updateNeuralColor")) {
      expect_false(grepl(eski, metin, fixed = TRUE, useBytes = TRUE), info = paste(dosya, eski))
    }
  }
})

test_that("kapsamlı bakımcı sözleşmesi karşılama sahipliğini korur", {
  frontend_contract <- .read_welcome_owner_text(".claude", "rules", "frontend-ui.md")

  expect_true(grepl('"www/**"', frontend_contract, fixed = TRUE, useBytes = TRUE))
  expect_true(grepl('"tests/**/*welcome*.R"', frontend_contract, fixed = TRUE, useBytes = TRUE))
  expect_true(grepl("One lifecycle should have one owner.", frontend_contract, fixed = TRUE, useBytes = TRUE))
  expect_true(grepl("modern-welcome ownership", frontend_contract, fixed = TRUE, useBytes = TRUE))
})
