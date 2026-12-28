# ==============================================================================
# Dosya Yolu: tests/testthat/test-liste-sayfalari-behavior.R
# Açıklama: Söyleşi Geçmişi, Kayıtlı Söyleşiler, Görsel Galerisi ve Dosya
#           Yönetimi sayfalarının ortak liste davranışı: kısa tarih, güvenli
#           satır olayları, ay başına sınır olmaması ve dosya adı kaçırma.
# ==============================================================================

testthat::local_edition(3)

testthat::test_that("kısa tarih bugün saat, bu yıl gün ve ay, eski yıllarda tam tarih verir", {
  simdi <- as.POSIXct("2026-12-22 15:00:00", tz = "UTC")
  zaman <- as.POSIXct(c("2026-12-22 09:05:00", "2026-08-03 10:00:00", "2025-12-22 09:05:00", NA), tz = "UTC")
  testthat::expect_identical(
    mb_kisa_tarih(zaman, simdi = simdi),
    c("09:05", "3 Ağu", "22.12.2025", "")
  )
})

testthat::test_that("satır olayı tırnak içeren kimlikle betik sınırını aşamaz", {
  olay <- mb_girdi_olayi("ns-ac", list(kimlik = "x'); alert(1); //\"", ad = "çğış"))
  dugme <- as.character(htmltools::tags$button(onclick = olay))
  testthat::expect_false(grepl("\"\");", dugme, fixed = TRUE))
  # Nitelik tek bir düğmede kalır; değer JSON metni olarak kodlanır.
  testthat::expect_match(olay, "\\\\\"", perl = TRUE)
  testthat::expect_match(dugme, "&quot;kimlik&quot;", fixed = TRUE)
  testthat::expect_identical(lengths(regmatches(dugme, gregexpr("onclick=", dugme, fixed = TRUE))), 1L)
})

testthat::test_that("sayfadaki bütün söyleşiler çizilir; ay grubu satır sınırı koymaz", {
  testthat::skip_if_not_installed("shiny")
  paketler <- new.env(parent = globalenv())
  list2env(mget(getNamespaceExports("shiny"), envir = asNamespace("shiny"), inherits = TRUE), envir = paketler)
  env <- new.env(parent = paketler)
  env$`%||%` <- function(a, b) if (is.null(a)) b else a
  env$TARGET_TZ <- "Europe/Istanbul"
  env$saat <- as.POSIXct("2026-03-20 20:59:59", tz = "UTC")
  env$Sys.time <- function() env$saat
  source(file.path(resolve_repo_root_for_tests(), "R", "module_saved_chats.R"), encoding = "UTF-8", local = env)
  zaman <- as.POSIXct("2026-03-20 10:00:00", tz = "UTC")
  sohbetler <- lapply(seq_len(34L), function(i) {
    list(title = sprintf("Söyleşi <b>%02d</b>", i), timestamp = zaman - i,
         last_message_timestamp = zaman - i, message_count = 2L)
  })
  names(sohbetler) <- as.character(seq_len(34L))
  shiny::testServer(env$savedChatsServer, args = list(saved_chats = shiny::reactive(sohbetler)), {
    session$flushReact()
    html <- output$saved_chats_list$html
    satir <- lengths(regmatches(html, gregexpr("data-chat-id=", html, fixed = TRUE)))
    testthat::expect_identical(satir, nrow(paginated_chats()))
    testthat::expect_identical(satir, 30L)
    testthat::expect_match(html, "Bugün", fixed = TRUE)
    env$saat <- env$saat + 2
    session$elapse(2000)
    html <- output$saved_chats_list$html
    testthat::expect_false(grepl("Bugün", html, fixed = TRUE))
    testthat::expect_match(html, "Mart 2026", fixed = TRUE)
    testthat::expect_match(html, "<span>34</span>", fixed = TRUE)
    # Başlık metin olarak yazılır; HTML çalışmaz.
    testthat::expect_false(grepl("<b>01</b>", html, fixed = TRUE))
    testthat::expect_match(html, "aria-label=\"Söyleşiyi sil:", fixed = TRUE)
  })
})

testthat::test_that("dosya listesi dosya adını kaçırır ve en yeni dosyayı üstte gösterir", {
  testthat::skip_if_not_installed("DT")
  env <- new.env(parent = globalenv())
  for (dosya in c("helpers_file_manager_attach_client.R", "helpers_file_manager_table_runtime.R")) {
    source(file.path(resolve_repo_root_for_tests(), "R", dosya), encoding = "UTF-8", local = env)
  }
  testthat::local_mocked_bindings(runjs = function(...) invisible(NULL), .package = "shinyjs")
  yakalanan <- new.env(parent = emptyenv())
  testthat::local_mocked_bindings(
    renderDT = function(expr, ...) {
      yakalanan$tablo <- eval(substitute(expr), parent.frame())
      shiny::renderText("")
    },
    .package = "DT"
  )
  dosyalar <- data.frame(
    Dosya_Adi = c("eski.txt", "<img src=x onerror=alert(1)>.txt"), Boyut = c("2 KB", "3 KB"),
    Tur = "<i class='fa-file'></i>TXT", Yuklenme_Tarihi = c("2026-01-02 03:04", "2026-05-02 03:04"),
    Islemler = "<button>Sil</button>", Model_Baglam = "<input type='checkbox'>", stringsAsFactors = FALSE
  )
  shiny::testServer(function(input, output, session) {
    session$sendCustomMessage <- function(...) invisible(NULL)
    env$fm_register_file_manager_table_runtime(
      session, output, function(x = "") paste0("fm-", x),
      function() list(files = dosyalar, file_contents = list())
    )
  }, session$flushReact())
  tablo <- yakalanan$tablo$x
  expect_identical(tail(names(tablo$data), 2L), c("Model_Baglam", "Islemler"))
  expect_identical(tablo$options$columnDefs[[5]]$className, "dosya-sec")
  testthat::expect_identical(tablo$data$Yuklenme_Tarihi, c("2026-05-02 03:04", "2026-01-02 03:04"))
  # Ad, boyut ve tarih kaçırılır; yalnız uygulamanın ürettiği üç sütun ham HTML'dir.
  testthat::expect_identical(
    as.character(jsonlite::fromJSON(attr(tablo$options, "escapeIdx"))), "1,2,4"
  )
})

testthat::test_that("liste tablosu betiği tarihleri ve önizlemeyi doğru biçimler", {
  node <- Sys.which("node")
  testthat::skip_if(!nzchar(node), "Node kullanılamıyor")
  betik <- file.path(resolve_repo_root_for_tests(), "tests", "scripts", "liste_tablo_regressions.js")
  sonuc <- system2(node, shQuote(betik), stdout = TRUE, stderr = TRUE, timeout = 30)
  testthat::expect_null(attr(sonuc, "status"), info = paste(sonuc, collapse = "\n"))
  testthat::expect_match(paste(sonuc, collapse = "\n"), "liste_tablo_regressions: OK", fixed = TRUE)
})

testthat::test_that("geçmişte yalnız gerçekten kesilen yanıta üç nokta eklenir", {
  veri <- data.frame(Tarih = c("22.12.2026 - 00:15", "03.08.2026 - 10:15", "02.01.2025 - 21:30"),
                     Cevap = strrep("Ş", 99:101))
  tablo <- mb_gecmis_tablosu(veri, as.POSIXct("2026-12-21 21:30:00", tz = "UTC"))
  expect_identical(tablo$KisaTarih, c("00:15", "3 Ağu 10:15", "02.01.2025 21:30"))
  expect_identical(tablo$Cevap, c(veri$Cevap[1:2], paste0(strrep("Ş", 100), "\u2026")))
  expect_identical(nrow(mb_gecmis_tablosu(veri[0, ])), 0L)
})

test_that("dosya türü sıralaması uzantıya göre iki yönde çalışır", {
  env <- new.env(parent = globalenv())
  sys.source(file.path(resolve_repo_root_for_tests(), "R", "helpers_file_manager_table_runtime.R"), envir = env)
  veri <- data.frame(Dosya_Adi = c("a.txt", "z.PDF", "b.xlsx"), Yuklenme_Tarihi = 1:3)
  expect_identical(env$fm_sirali_dosyalar(veri, "tur_az")$Dosya_Adi, veri$Dosya_Adi[c(2, 1, 3)])
  expect_identical(env$fm_sirali_dosyalar(veri, "tur_za")$Dosya_Adi, veri$Dosya_Adi[c(3, 1, 2)])
})

test_that("tarama sırasında kaybolan görsel ay grubunu bozmaz", {
  env <- new.env(parent = globalenv())
  sys.source(file.path(resolve_repo_root_for_tests(), "R", "helpers_image_gallery.R"), envir = env)
  env$dir.exists <- function(...) TRUE
  env$list.files <- function(...) c("yok.png", "var.png")
  env$load_image_descriptions_for_user <- env$load_image_chat_titles_for_user <- function(...) list()
  env$file.info <- function(fp) data.frame(mtime = as.POSIXct(if (fp == "yok.png") NA_character_ else "2026-12-21"),
                                          isdir = FALSE, size = 1)
  expect_identical(env$scan_user_images(7L)$filename, "var.png")
  env$list.files <- function(...) "yok.png"
  expect_equal(nrow(env$scan_user_images(7L)), 0L)
})
