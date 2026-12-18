# ==============================================================================
# Dosya Yolu: tests/testthat/test-langflow-handler-behavior.R
# Açıklama: R/server_handler_langflow.R handle_langflow_chat_mode() backpressure
#           slot yaşam döngüsü ve erken-dönüş davranışı testleri.
#           send_message slotu values$backpressure_token içine devreder; bu
#           asenkron yol normal cleanup callback'ini çağırmadığından slot, istek
#           bitince (yapılandırma eksik / başarı / hata) AÇIKÇA serbest
#           bırakılmalıdır. Aksi halde MERGEN_BACKPRESSURE_LLM_LIMIT açık
#           ortamlarda diğer kullanıcılar yük altında yanlışlıkla reddedilebilir.
#           Gerçek Langflow uç noktası / future / DB / tarayıcı GEREKMEZ.
# ==============================================================================

.source_langflow_handler_for_test <- function(canned_result = NULL, canned_error = NULL) {
  repo_root <- resolve_repo_root_for_tests()
  env <- new.env(parent = globalenv())

  for (f in c(
    "R/utils_common.R",
    "R/helpers_api_model_config.R",
    "R/helpers_api_model_tool_runtime.R",
    "R/helpers_langflow_runtime.R",
    "R/helpers_langflow_sources.R",
    "R/helpers_langflow_inline_sources.R"
  )) {
    source(file.path(repo_root, f), encoding = "UTF-8", local = env)
  }

  # UI / log stub'ları (yan etkisiz).
  env$.removeUI_calls <- 0L
  env$removeUI <- function(...) {
    env$.removeUI_calls <- env$.removeUI_calls + 1L
    invisible(NULL)
  }
  env$insertUI <- function(...) invisible(NULL)
  env$div <- function(...) NULL
  env$showToast <- function(...) invisible(NULL)
  env$log_debug <- function(...) invisible(NULL)
  env$log_warn <- function(...) invisible(NULL)

  # Backpressure slot serbest bırakma çağrılarını kaydet. Gerçek helper'ın req_id
  # korumasını sadık biçimde taklit eder: yalnızca token bu isteğe aitse (req_id
  # eşleşirse) gerçekten serbest bırakır ve kaydeder; aksi halde no-op'tur.
  env$.release_calls <- list()
  env$mergen_send_message_release_values_token <- function(values, req_id = NULL) {
    if (!is.null(req_id)) {
      owner <- as.character(values$backpressure_request_id)[1]
      if (!identical(owner, as.character(req_id)[1])) {
        return(invisible(FALSE))  # koruma: slot yeni isteğe ait, dokunma
      }
    }
    env$.release_calls[[length(env$.release_calls) + 1L]] <- list(req_id = req_id)
    values$backpressure_token <- NULL
    values$backpressure_request_id <- NULL
    invisible(TRUE)
  }

  # future + promise zinciri: success callback'i SENKRON çalıştır.
  env$.future_calls <- 0L
  env$tracked_future_promise <- function(task_fn, ...) {
    env$.future_calls <- env$.future_calls + 1L
    structure(list(), class = "fake_langflow_promise")
  }
  env$.canned_result <- canned_result
  env$`%...>%` <- function(lhs, fn) {
    if (!is.null(env$.canned_result)) fn(env$.canned_result)
    lhs
  }
  env$`%...!%` <- function(lhs, fn) {
    if (!is.null(canned_error)) fn(canned_error)
    lhs
  }

  source(file.path(repo_root, "R", "server_handler_langflow.R"),
         encoding = "UTF-8", local = env)
  env
}

.make_langflow_ctx <- function(base_url = "https://lf.example.com",
                               flow_id = "pf-1",
                               req_id = "req-1") {
  rec <- new.env()
  rec$messages <- list()
  rec$reset_calls <- 0L

  values <- new.env()
  values$typing <- TRUE
  values$current_chat_id <- "chat-1"
  values$backpressure_token <- "tok-langflow"
  values$backpressure_request_id <- req_id

  config <- list(
    langflow = list(
      base_url = base_url,
      api_key = "fake-key",
      timeout_seconds = 300,
      process_flows = list(
        list(key = "flow_1", id = flow_id, name = "Süreç Akışı 1")
      ),
      flow_ids = list()
    ),
    tool_mode_config = list(
      process = list(
        family = "process",
        runtime = "langflow"
      )
    )
  )

  list(
    ctx = list(
      session = list(token = "tok-1"),
      values = values,
      tool_family = "process",
      user_message_text = "merhaba",
      current_user_id = 7L,
      chat_id_val = "chat-1",
      stop_generation = function() FALSE,
      active_request_id = function() req_id,
      add_message_fn = function(content, type, html = NULL) {
        rec$messages[[length(rec$messages) + 1L]] <- list(content = content, type = type)
        list(id = "m1")
      },
      reset_chat_state_fn = function() {
        rec$reset_calls <- rec$reset_calls + 1L
        invisible(NULL)
      },
      api_config = config
    ),
    rec = rec,
    values = values
  )
}

test_that("yapılandırma eksikse slot serbest bırakılır, future başlatılmaz ve net hata eklenir", {
  env <- .source_langflow_handler_for_test()
  fix <- .make_langflow_ctx(base_url = "")  # taban URL yok -> eksik yapılandırma

  out <- env$handle_langflow_chat_mode(fix$ctx)

  expect_true(out)
  # Slot serbest bırakıldı (req_id korumalı)
  expect_equal(length(env$.release_calls), 1L)
  expect_equal(env$.release_calls[[1]]$req_id, "req-1")
  expect_null(fix$values$backpressure_token)
  # Asenkron Langflow çağrısı HİÇ başlatılmadı
  expect_equal(env$.future_calls, 0L)
  # Türkçe yapılandırma-eksik mesajı eklendi ve durum sıfırlandı
  expect_equal(length(fix$rec$messages), 1L)
  expect_match(fix$rec$messages[[1]]$content, "Langflow yapılandırması eksik")
  expect_equal(fix$rec$messages[[1]]$type, "ai_diagnostic")
  expect_equal(fix$rec$reset_calls, 1L)
  expect_false(fix$values$typing)
})

test_that("başarılı Langflow yanıtında slot serbest bırakılır ve cevap AI mesajı olarak eklenir", {
  testthat::local_mocked_bindings(runjs = function(...) invisible(NULL), .package = "shinyjs")

  env <- .source_langflow_handler_for_test(
    canned_result = list(success = TRUE, text = "Langflow cevabı", error = NULL, status = 200L)
  )
  fix <- .make_langflow_ctx()

  out <- env$handle_langflow_chat_mode(fix$ctx)

  expect_true(out)
  expect_equal(env$.future_calls, 1L)
  # Slot, asenkron başarı callback'inde serbest bırakıldı
  expect_equal(length(env$.release_calls), 1L)
  expect_equal(env$.release_calls[[1]]$req_id, "req-1")
  expect_null(fix$values$backpressure_token)
  # Cevap AI mesajı olarak eklendi
  expect_equal(length(fix$rec$messages), 1L)
  expect_equal(fix$rec$messages[[1]]$content, "Langflow cevabı")
  expect_equal(fix$rec$messages[[1]]$type, "ai")
  expect_equal(fix$rec$reset_calls, 1L)
})

test_that("başarısız Langflow alternatifi görünür kalır ve bağlamdaki son başarılı yanıtı değiştirmez", {
  basarisiz <- .source_langflow_handler_for_test(
    canned_result = list(success = FALSE, error = "Akış yanıt vermedi.")
  )
  kesilen <- .source_langflow_handler_for_test(canned_error = simpleError("Bağlantı sonlandı."))
  gecmis_ortami <- new.env(parent = globalenv())
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_chat_message_formatting.R"),
         encoding = "UTF-8", local = gecmis_ortami)
  gecmis_ortami$render_safe_markdown_html <- function(metin, ...) htmltools::htmlEscape(metin)
  satir <- function(id, tur, metin) list(
    MessageID = id, MessageType = tur, MessageContent = metin,
    MessageTimestamp = as.POSIXct("2026-01-01", tz = "UTC")
  )

  for (env in list(basarisiz, kesilen)) {
    fix <- .make_langflow_ctx()
    expect_true(env$handle_langflow_chat_mode(fix$ctx))
    expect_equal(fix$rec$reset_calls, 1L)
    expect_null(fix$values$backpressure_token)
    expect_length(fix$rec$messages, 1L)
    uyari <- fix$rec$messages[[1L]]
    expect_identical(uyari$type, "ai_diagnostic")
    expect_true(nzchar(uyari$content))

    gecmis <- lapply(list(satir(1L, "user", "Süreç nasıl işler?"),
                          satir(2L, "ai", "Onay adımıyla başlar."),
                          satir(3L, uyari$type, uyari$content)), gecmis_ortami$db_message_format_row)
    expect_false(gecmis[[3L]]$include_in_context)
    baglam <- mergen_prepare_context_messages(gecmis)
    expect_identical(vapply(baglam, `[[`, character(1L), "content"),
                     c("Süreç nasıl işler?", "Onay adımıyla başlar."))
  }
})

test_that("başarılı yanıttaki belge kaynakları mesaj içeriğine Kaynakça işaretleyicisi olarak eklenir", {
  testthat::local_mocked_bindings(runjs = function(...) invisible(NULL), .package = "shinyjs")

  env <- .source_langflow_handler_for_test(
    canned_result = list(
      success = TRUE,
      text = "Langflow cevabı",
      error = NULL,
      status = 200L,
      sources = list(
        list(title = "Kalite Prosedürü", path = "surecler/kalite/prosedur.pdf", page = "3", type = "pdf"),
        list(title = "Kullanım Kılavuzu", path = "rehber/kilavuz.docx", page = "", type = "docx")
      )
    )
  )
  fix <- .make_langflow_ctx()

  out <- env$handle_langflow_chat_mode(fix$ctx)

  expect_true(out)
  expect_equal(length(fix$rec$messages), 1L)
  icerik <- fix$rec$messages[[1]]$content
  # Düzyazı korunur; kaynaklar render'da tıklanabilir Kaynakça'ya yükseltilecek
  # düz metin işaretleyici bloğu olarak içeriğe eklenir (DB'ye de bu biçim gider).
  expect_match(icerik, "^Langflow cevabı")
  expect_match(icerik, "Kaynakça:", fixed = TRUE)
  # Not: yol= ile sayfa=/tur= arasına openssl varsa bütünlük kodu (| kod=<hash>)
  # eklenir; sabit metin yerine kod alanını da kapsayan regex kullanılır (kaynak
  # yardımcı testleriyle aynı desen). kod alanı openssl yoksa boş kalabilir.
  expect_match(icerik, "\\[KAYNAK 1\\] Kalite Prosedürü \\| yol=surecler/kalite/prosedur\\.pdf( \\| kod=[0-9a-f]+)? \\| sayfa=3 \\| tur=pdf")
  expect_match(icerik, "\\[KAYNAK 2\\] Kullanım Kılavuzu \\| yol=rehber/kilavuz\\.docx( \\| kod=[0-9a-f]+)? \\| tur=docx")

  # Kaynak alanı olmayan başarı sonucu işaretleyicisiz kalır (mevcut test de
  # bunu korur); burada boş kaynak listesi açıkça doğrulanır.
  env2 <- .source_langflow_handler_for_test(
    canned_result = list(success = TRUE, text = "Sade cevap", error = NULL, status = 200L, sources = list())
  )
  fix2 <- .make_langflow_ctx()
  env2$handle_langflow_chat_mode(fix2$ctx)
  expect_equal(fix2$rec$messages[[1]]$content, "Sade cevap")
})

test_that("durdurma/iptal yolunda bayat callback slotu serbest bırakır (sızıntı önlenir)", {
  testthat::local_mocked_bindings(runjs = function(...) invisible(NULL), .package = "shinyjs")

  env <- .source_langflow_handler_for_test(
    canned_result = list(success = TRUE, text = "Langflow cevabı", error = NULL, status = 200L)
  )
  fix <- .make_langflow_ctx()
  # Kullanıcı "Durdur"a bastı: stop_generation TRUE; yeni istek BAŞLAMADI, dolayısıyla
  # slot (backpressure_request_id) hâlâ bu isteğe ("req-1") aittir.
  fix$ctx$stop_generation <- function() TRUE

  out <- env$handle_langflow_chat_mode(fix$ctx)

  expect_true(out)
  # Bayat (durduruldu) callback: req_id korumalı serbest bırakma slotu açar.
  expect_equal(length(env$.release_calls), 1L)
  expect_equal(env$.release_calls[[1]]$req_id, "req-1")
  expect_null(fix$values$backpressure_token)
  # Bayat dalda UI mutasyonu yapılmaz (mesaj eklenmez, durum sıfırlanmaz).
  expect_equal(length(fix$rec$messages), 0L)
  expect_equal(fix$rec$reset_calls, 0L)
})

test_that("yeni istek slotu devraldıysa bayat callback o slotu serbest bırakmaz (no-op)", {
  testthat::local_mocked_bindings(runjs = function(...) invisible(NULL), .package = "shinyjs")

  env <- .source_langflow_handler_for_test(
    canned_result = list(success = TRUE, text = "Langflow cevabı", error = NULL, status = 200L)
  )
  fix <- .make_langflow_ctx()
  # Daha yeni bir istek başladı: slot artık "req-2"ye ait ve active_request_id
  # callback çalışırken "req-2" döndürür. Handler en başta "req-1" yakalar.
  fix$values$backpressure_request_id <- "req-2"
  fix$values$backpressure_token <- "tok-2"
  arid_counter <- 0L
  fix$ctx$active_request_id <- function() {
    arid_counter <<- arid_counter + 1L
    if (arid_counter <= 1L) "req-1" else "req-2"
  }

  out <- env$handle_langflow_chat_mode(fix$ctx)

  expect_true(out)
  # Koruma devrede: yeni isteğin ("req-2") slotuna dokunulmaz.
  expect_equal(length(env$.release_calls), 0L)
  expect_equal(fix$values$backpressure_token, "tok-2")
  expect_equal(length(fix$rec$messages), 0L)
  expect_equal(fix$rec$reset_calls, 0L)
})

test_that("Langflow işleyicisi görsel oluşturma spinner sınıflarını EKLEMEZ (standart düşünme paneli kullanılır)", {
  repo_root <- resolve_repo_root_for_tests()
  handler_path <- file.path(repo_root, "R", "server_handler_langflow.R")

  # Byte-güvenli okuma (Windows VM'de dosyada geçersiz UTF-8 baytları olabilir).
  raw_bytes <- readBin(handler_path, what = "raw", n = file.info(handler_path)$size)
  txt <- iconv(rawToChar(raw_bytes), from = "UTF-8", to = "UTF-8", sub = "byte")

  # Süreç Yönetimi / Uygulama Uzmanı araçları görsel oluşturma spinner'ı yerine
  # standart (simüle) düşünme panelini kullanır.
  expect_false(grepl("image-generating", txt, fixed = TRUE))
  expect_false(grepl("image-generating-spinner", txt, fixed = TRUE))
  expect_false(grepl("image-generating-text", txt, fixed = TRUE))
})

test_that("süreç işçisi oturum yerine yalnız çağrının altı değerini yakalar", {
  env <- .source_langflow_handler_for_test()
  env$call_langflow_chat <- function(...) list(...)
  env$tracked_future_promise <- function(task_fn, ...) {
    env$gorev <- task_fn
    structure(list(), class = "fake_langflow_promise")
  }
  fix <- .make_langflow_ctx()
  fix$ctx$session$yuk <- raw(1024^2)
  env$handle_langflow_chat_mode(fix$ctx)
  yakalanan <- environment(env$gorev)
  expect_identical(parent.env(yakalanan), env)
  expect_setequal(ls(yakalanan, all.names = TRUE),
                  c("input_value", "base_url", "flow_id", "api_key", "session_id", "timeout_seconds"))
  fix$ctx$user_message_text <- "Sonraki istem"
  expect_identical(env$gorev()[[1]], "merhaba")
  expect_identical(env$gorev()[[3]], "pf-1")
})
