# ==============================================================================
# Dosya Yolu: tests/testthat/test-bilge-yolac-akis-ayraci-davranisi.R
# Açıklama: Araç turundan sonra gelen yeni model iletisinin metni, önceki
#           metne yapışmadan ayrı paragrafta başlamalıdır; aksi hâlde
#           "…bakıyorum.## Başlık" gibi Markdown başlıkları kaybolur.
# ==============================================================================

.akis_ayraci_yardimcisi <- function() {
  akis_env <- new.env(parent = globalenv())
  akis_env$`%||%` <- function(x, y) if (is.null(x)) y else x
  sys.source(file.path(resolve_repo_root_for_tests(), "R", "module_claude_code_akis.R"),
             envir = akis_env, keep.source = FALSE)
  giden <- new.env(parent = emptyenv())
  giden$liste <- list()
  oturum <- list(sendCustomMessage = function(type, message) {
    giden$liste[[length(giden$liste) + 1L]] <- message
  })
  yardimci <- akis_env$create_akis_yardimcilari(oturum, function(x) paste0("cc-", x), new.env())
  akis <- new.env(parent = emptyenv())
  akis$karakter_renk <- "#000"
  akis$karakter_adi <- "Test"
  akis$zaman_damgasi <- "10:00"
  list(gonder = function(parca) yardimci$send_parca(parca, akis), giden = giden)
}

test_that("araç turundan sonraki yeni ileti metni ayrı paragrafta başlar", {
  y <- .akis_ayraci_yardimcisi()
  y$gonder(list(tip = "message_start", model = "m"))
  y$gonder(list(tip = "text_delta", icerik = "Önce dosyalara bakıyorum."))
  y$gonder(list(tip = "message_stop"))
  y$gonder(list(tip = "message_start", model = "m"))
  y$gonder(list(tip = "text_delta", icerik = "## Klasör özeti"))
  y$gonder(list(tip = "text_delta", icerik = " devam"))

  metinler <- vapply(y$giden$liste, function(m) m$html, character(1))
  expect_identical(metinler, c("Önce dosyalara bakıyorum.", "\n\n## Klasör özeti", " devam"))
})

test_that("ilk iletinin metnine ve aynı iletinin parçalarına ayraç eklenmez", {
  y <- .akis_ayraci_yardimcisi()
  y$gonder(list(tip = "message_start", model = "m"))
  y$gonder(list(tip = "text_delta", icerik = "Merhaba"))
  y$gonder(list(tip = "text_delta", icerik = " dünya"))

  metinler <- vapply(y$giden$liste, function(m) m$html, character(1))
  expect_identical(metinler, c("Merhaba", " dünya"))
})

test_that("son yanıt ayrıştırması da yeni ileti metnini ayrı paragrafta başlatır", {
  env <- new.env(parent = globalenv())
  env$`%||%` <- function(x, y) if (is.null(x)) y else x
  env$ensure_utf8 <- function(x) x
  sys.source(file.path(resolve_repo_root_for_tests(), "R", "helpers_claude_code_process.R"),
             envir = env, keep.source = FALSE)

  olay <- function(e) jsonlite::toJSON(list(type = "stream_event", event = e), auto_unbox = TRUE)
  metin <- function(t) olay(list(type = "content_block_delta", index = 0L,
                                  delta = list(type = "text_delta", text = t)))
  satirlar <- c(
    olay(list(type = "message_start", message = list(model = "m"))),
    metin("Önce dosyalara bakıyorum."),
    olay(list(type = "message_stop")),
    olay(list(type = "message_start", message = list(model = "m"))),
    metin("## Klasör özeti"),
    metin(" — çğıİöşü")
  )

  sonuc <- env$parse_claude_code_json_output(paste(satirlar, collapse = "\n"))
  expect_identical(
    sonuc$text_output,
    "Önce dosyalara bakıyorum.\n\n## Klasör özeti — çğıİöşü"
  )
})
