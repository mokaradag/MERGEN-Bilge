# ==============================================================================
# Dosya Yolu: tests/testthat/test-image-gallery-helpers-behavior.R
# Açıklama: R/helpers_image_gallery.R görsel galerisi yardımcılarının davranışsal
#           testleri. get_image_thumbnail_base64 (veri-URI), get_chat_title_for_image
#           (koruma + sorgu) ve update_message_after_image_deletion (GÖRSEL etiketi
#           değiştirme) mock DB ile doğrulanır. Gerçek DB yok.
# ==============================================================================

testthat::local_edition(3)

.ig_make_env <- function() {
  env <- new.env(parent = globalenv())
  source(
    file.path(resolve_repo_root_for_tests(), "R", "helpers_image_gallery.R"),
    encoding = "UTF-8", local = env
  )
  env$get_connection <- function(...) list(conn = "FAKE")
  env$release_connection <- function(...) invisible(NULL)
  env
}

# -----------------------------------------------------------------------------
# get_image_thumbnail_base64
# -----------------------------------------------------------------------------

test_that("get_image_thumbnail_base64 var olan dosyayı PNG veri-URI'sine çevirir", {
  env <- .ig_make_env()
  tf <- tempfile(fileext = ".png")
  writeBin(as.raw(c(137, 80, 78, 71, 13, 10)), tf)
  out <- env$get_image_thumbnail_base64(tf)
  expect_true(startsWith(out, "data:image/png;base64,"))
  expect_true(nchar(out) > nchar("data:image/png;base64,"))
})

test_that("get_image_thumbnail_base64 NULL veya olmayan dosyada NULL döner", {
  env <- .ig_make_env()
  expect_null(env$get_image_thumbnail_base64(NULL))
  expect_null(env$get_image_thumbnail_base64(file.path(tempdir(), "yok_olan.png")))
})

# -----------------------------------------------------------------------------
# get_chat_title_for_image
# -----------------------------------------------------------------------------

test_that("get_chat_title_for_image NA/NULL/integer olmayan chat_id'de NULL döner", {
  env <- .ig_make_env()
  expect_null(env$get_chat_title_for_image(NA, 1))
  expect_null(env$get_chat_title_for_image(NULL, 1))
  expect_null(env$get_chat_title_for_image("abc", 1))
})

test_that("get_chat_title_for_image geçerli chat_id'de başlık döner, boşta NULL", {
  env <- .ig_make_env()
  yakalanan <- new.env()
  testthat::local_mocked_bindings(
    dbGetQuery = function(conn, statement, ...) {
      yakalanan$q <- statement
      data.frame(ChatTitle = "Söyleşi Başlığı", stringsAsFactors = FALSE)
    },
    .package = "DBI"
  )
  expect_identical(env$get_chat_title_for_image(5, 7), "Söyleşi Başlığı")
  # MB_Chats'e IsDeleted=0 koşuluyla sorgu yapılır.
  expect_true(grepl("MB_Chats", yakalanan$q, fixed = TRUE))
  expect_true(grepl("IsDeleted = 0", yakalanan$q, fixed = TRUE))

  testthat::local_mocked_bindings(
    dbGetQuery = function(conn, statement, ...) data.frame(),
    .package = "DBI"
  )
  expect_null(env$get_chat_title_for_image(5, 7))
})


test_that("load_image_chat_titles_for_user başlıkları tek sorguda haritalar", {
  env <- .ig_make_env()
  yakalanan <- new.env()
  testthat::local_mocked_bindings(
    dbGetQuery = function(conn, statement, params = NULL, ...) {
      yakalanan$q <- statement
      yakalanan$p <- params
      data.frame(
        ChatID = c(5L, 8L),
        ChatTitle = c("Görsel Söyleşi", "İkinci Söyleşi"),
        stringsAsFactors = FALSE
      )
    },
    .package = "DBI"
  )

  titles <- env$load_image_chat_titles_for_user(7L)

  expect_identical(titles[["5"]], "Görsel Söyleşi")
  expect_identical(titles[["8"]], "İkinci Söyleşi")
  expect_true(grepl("MB_Chats", yakalanan$q, fixed = TRUE))
  expect_true(grepl("IsDeleted = 0", yakalanan$q, fixed = TRUE))
  expect_identical(yakalanan$p, list(7L))
})

# -----------------------------------------------------------------------------
# update_message_after_image_deletion
# -----------------------------------------------------------------------------

test_that("update_message_after_image_deletion geçersiz chat_id'de DB'ye gitmeden çıkar", {
  env <- .ig_make_env()
  # NA/integer olmayan chat_id koruması: dbGetQuery çağrılırsa testi düşürür.
  cagrildi <- FALSE
  testthat::local_mocked_bindings(
    dbGetQuery = function(conn, statement, ...) {
      cagrildi <<- TRUE
      data.frame()
    },
    .package = "DBI"
  )
  expect_null(env$update_message_after_image_deletion("x.png", NA))
  expect_null(env$update_message_after_image_deletion("x.png", "abc"))
  expect_false(cagrildi)
})

test_that("update_message_after_image_deletion GÖRSEL etiketini silinme mesajıyla değiştirip UPDATE eder", {
  env <- .ig_make_env()
  yakalanan <- new.env()
  testthat::local_mocked_bindings(
    dbGetQuery = function(conn, statement, ...) {
      data.frame(MessageID = 99, MessageContent = "[GÖRSEL:foo.png] Açıklama metni",
                 stringsAsFactors = FALSE)
    },
    dbExecute = function(conn, statement, params = NULL, ...) {
      yakalanan$q <- statement
      yakalanan$p <- params
      1L
    },
    .package = "DBI"
  )
  invisible(utils::capture.output(env$update_message_after_image_deletion("/path/foo.png", 5)))
  expect_true(grepl("UPDATE MB_Messages", yakalanan$q, fixed = TRUE))
  # Yeni içerik silinme mesajını taşımalı, GÖRSEL etiketini değil.
  expect_true(grepl("silinmi", yakalanan$p[[1]], fixed = TRUE))
  expect_false(grepl("[GÖRSEL:foo.png]", yakalanan$p[[1]], fixed = TRUE))
})

# -----------------------------------------------------------------------------
# delete_single_image: boş klasör temizliğinin yol sınırı
# -----------------------------------------------------------------------------

test_that("delete_single_image kök dışındaki klasörü chat_id ile silemez", {
  # Ortam repo kökünden kurulur; çalışma dizini SONRA değiştirilir
  # (delete_single_image kullanıcı kökünü getwd() üzerinden çözer).
  env <- .ig_make_env()
  env$update_message_after_image_deletion <- function(...) invisible(NULL)

  kok <- withr::local_tempdir()
  withr::local_dir(kok)

  dir.create(file.path(kok, "user_images", "7", "42"), recursive = TRUE)
  gorsel <- file.path(kok, "user_images", "7", "42", "a.png")
  writeLines("x", gorsel)
  disarida <- file.path(kok, "disarida_bos")
  dir.create(disarida)

  # Yol geçişi: istemciden gelen chat_id yol bileşeni olarak kullanılamaz.
  expect_true(env$delete_single_image(gorsel, 7, "../../disarida_bos"))
  expect_true(dir.exists(disarida))
  expect_false(file.exists(gorsel))
})

test_that("delete_single_image geçerli chat_id ile boş klasörü temizler", {
  env <- .ig_make_env()
  env$update_message_after_image_deletion <- function(...) invisible(NULL)

  kok <- withr::local_tempdir()
  withr::local_dir(kok)

  dir.create(file.path(kok, "user_images", "7", "43"), recursive = TRUE)
  gorsel <- file.path(kok, "user_images", "7", "43", "b.png")
  writeLines("x", gorsel)

  expect_true(env$delete_single_image(gorsel, 7, "43"))
  expect_false(dir.exists(file.path(kok, "user_images", "7", "43")))
})

test_that("delete_single_image gizli dosya içeren klasörü silmez", {
  env <- .ig_make_env()
  env$update_message_after_image_deletion <- function(...) invisible(NULL)

  kok <- withr::local_tempdir()
  withr::local_dir(kok)

  sohbet <- file.path(kok, "user_images", "7", "44")
  dir.create(sohbet, recursive = TRUE)
  gorsel <- file.path(sohbet, "c.png")
  writeLines("x", gorsel)
  writeLines("gizli", file.path(sohbet, ".gizli"))

  expect_true(env$delete_single_image(gorsel, 7, "44"))
  expect_true(dir.exists(sohbet))
})

test_that("galeri silme düğmesi submit davranışına düşmez", {
  full_path <- file.path(resolve_repo_root_for_tests(), "R", "module_image_gallery.R")
  size <- file.info(full_path)$size[1]
  con <- file(full_path, open = "rb")
  on.exit(close(con), add = TRUE)
  raw_txt <- readBin(con, what = "raw", n = size)
  module_txt <- iconv(list(raw_txt), from = "UTF-8", to = "UTF-8", sub = "byte")[[1]]
  module_txt <- enc2utf8(module_txt %||% "")

  expect_true(grepl('class = "mb-ikon-btn gallery-delete-btn"', module_txt, fixed = TRUE))
  expect_true(grepl('type = "button"', module_txt, fixed = TRUE))
  expect_false(grepl("decodeURIComponent", module_txt, fixed = TRUE))
})

test_that("galeri temizliği kullanıcının düz metnini değiştirmez", {
  skip_if_not_installed("RSQLite")
  env <- .ig_make_env()
  conn <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  on.exit(DBI::dbDisconnect(conn), add = TRUE)
  env$get_connection <- function(...) list(conn = conn)
  env$normalize_db_params <- identity

  DBI::dbExecute(conn, paste(
    "CREATE TABLE MB_Messages (MessageID INTEGER PRIMARY KEY,",
    "ChatID INTEGER, MessageType TEXT, MessageContent TEXT)"
  ))
  DBI::dbExecute(conn, "CREATE TABLE MB_Chats (ChatID INTEGER, UserID INTEGER, IsDeleted INTEGER)")
  DBI::dbExecute(conn, "INSERT INTO MB_Chats VALUES (5, 7, 0)")
  for (tekil in c(FALSE, TRUE)) {
    DBI::dbExecute(conn, "DELETE FROM MB_Messages")
    image_path <- tempfile(fileext = ".png")
    kullanici <- paste0("[GÖRSEL:", image_path, "] Bu, istemin kendi metni.")
    asistan <- paste0("[GÖRSEL:", image_path, "] Oluşturulan görsel.")
    DBI::dbExecute(conn, "INSERT INTO MB_Messages VALUES (1, 5, 'user', ?)", params = list(kullanici))
    DBI::dbExecute(conn, "INSERT INTO MB_Messages VALUES (2, 5, 'ai', ?)", params = list(asistan))

    invisible(utils::capture.output(if (tekil) {
      env$update_message_after_image_deletion(image_path, 5L)
    } else {
      expect_true(env$update_messages_after_bulk_deletion(5L, 7L))
    }))

    rows <- DBI::dbGetQuery(conn, "SELECT MessageContent FROM MB_Messages ORDER BY MessageID")
    expect_identical(rows$MessageContent[1], kullanici)
    expect_match(rows$MessageContent[2], "[İlgili görsel kullanıcı tarafından silinmiştir]", fixed = TRUE)
  }
})

testthat::test_that("onaysız yeni görsel onarımda ve eski dosyanın onayında korunur", {
  env <- new.env(parent = globalenv())
  sys.source(file.path(resolve_repo_root_for_tests(), "R", "helpers_image_gallery.R"), env)
  withr::local_dir(withr::local_tempdir())
  eski <- file.path(getwd(), "eski.png")
  yeni <- file.path(getwd(), "yeni.png")
  writeBin(raw(1L), eski)
  writeBin(raw(1L), yeni)
  env$scan_user_images <- function(uid) data.frame(file_path = c(eski, yeni), chat_id = c("10", "20"))
  env$update_messages_after_bulk_deletion <- function(cid, uid) identical(cid, "10") && identical(uid, 7L)
  onarilan <- env$delete_all_user_images(7L, "10", character())
  testthat::expect_identical(as.integer(onarilan), 0L)
  testthat::expect_identical(attr(onarilan, "chat_ids"), "10")
  testthat::expect_true(all(file.exists(eski, yeni)))
  silinen <- env$delete_all_user_images(7L, onayli_yollar = eski)
  testthat::expect_identical(as.integer(silinen), 1L)
  testthat::expect_false(file.exists(eski))
  testthat::expect_true(file.exists(yeni))
})
