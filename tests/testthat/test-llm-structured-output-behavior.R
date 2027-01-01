# ==============================================================================
# Dosya Yolu: tests/testthat/test-llm-structured-output-behavior.R
# Açıklama: Yalnızca JSON bekleyen LLM çağrılarında düşünen modellerin cevap
#           bütçesini tüketmesini ve düşünme metninin cevap sayılmasını önleyen
#           ilkeleri ve uyumluluk tanısını doğrular.
# ==============================================================================

testthat::local_edition(3)

.yapisal_ortam <- function() {
  env <- new.env(parent = globalenv())
  env$`%||%` <- function(a, b) if (is.null(a)) b else a
  env$api_config <- list(local_model_capabilities = list(
    `dusunen-model` = list("thinking"), `sade-model` = list("text")
  ))
  env$is_thinking_model <- function(model_id, config) {
    "thinking" %in% unlist(config$local_model_capabilities[[model_id]])
  }
  for (dosya in c("helpers_llm_response_postprocess.R", "helpers_llm_structured_output.R")) {
    suppressMessages(source(
      file.path(resolve_repo_root_for_tests(), "R", dosya), encoding = "UTF-8", local = env
    ))
  }
  env
}

.yapisal_yanit <- function(icerik = NULL, dusunme = NULL, bitis = "stop") {
  list(choices = list(list(
    finish_reason = bitis,
    message = list(role = "assistant", content = icerik, reasoning_content = dusunme)
  )))
}

test_that("düşünen modelde düşünme kapatılır ve cevap bütçesine pay eklenir", {
  env <- .yapisal_ortam()
  govde <- env$llm_structured_request_body(
    list(model = "dusunen-model", max_tokens = 400L,
         chat_template_kwargs = list(custom = "x")),
    thinking = TRUE
  )
  expect_false(govde$chat_template_kwargs$enable_thinking)
  expect_identical(govde$chat_template_kwargs$custom, "x")
  expect_gt(govde$max_tokens, 400L)
  expect_lte(govde$max_tokens, 4096L)
  expect_identical(env$llm_structured_request_body(list(max_tokens = 8192L), TRUE)$max_tokens, 8192L)
})

test_that("düşünmeyen modelin istek gövdesi değişmez", {
  env <- .yapisal_ortam()
  govde <- list(model = "sade-model", max_tokens = 400L)
  expect_identical(env$llm_structured_request_body(govde, thinking = FALSE), govde)
  expect_false(env$llm_structured_may_think("sade-model", env$api_config))
})

test_that("yetenek tablosunda olmayan model düşünebilir sayılır", {
  env <- .yapisal_ortam()
  expect_true(env$llm_structured_may_think("tabloda-olmayan", env$api_config))
  expect_true(env$llm_structured_may_think("dusunen-model", env$api_config))
  expect_false(env$llm_structured_may_think("", env$api_config))
})

test_that("anahtar reddedilince yalnızca düşünme anahtarı çıkarılır", {
  env <- .yapisal_ortam()
  govde <- list(max_tokens = 4496L, chat_template_kwargs = list(enable_thinking = FALSE))
  sade <- env$llm_structured_body_without_switch(govde)
  expect_null(sade$chat_template_kwargs)
  expect_identical(sade$max_tokens, 4496L)

  govde$chat_template_kwargs$custom <- "x"
  expect_identical(
    env$llm_structured_body_without_switch(govde)$chat_template_kwargs, list(custom = "x")
  )
  # Anahtar hiç yoksa yineleme de yoktur.
  expect_null(env$llm_structured_body_without_switch(list(max_tokens = 10L)))
})

test_that("düşünme bloğu cevaptan ayrılır", {
  env <- .yapisal_ortam()
  json <- '{"candidates":["q001"]}'
  cevap <- function(...) env$llm_structured_answer_text(.yapisal_yanit(...))

  expect_identical(cevap(json), json)
  expect_identical(cevap(paste0("<think>uzun düşünme</think>\n", json)), json)
  # Şablon açılış etiketini isteme koyduğunda yalnızca kapanış gelir.
  expect_identical(cevap(paste0("uzun düşünme</think>", json)), json)
  # Etiket JSON alanının DEĞERİ ise cevap kesilmez.
  expect_identical(cevap(paste0("<thinking>a</think> b</thinking>", json)), json)
  gomulu <- '{"reason":"a</think>b"}'
  expect_identical(cevap(gomulu), gomulu)
})

test_that("yarım kalan düşünme cevap sayılmaz", {
  env <- .yapisal_ortam()
  cevap <- function(...) env$llm_structured_answer_text(.yapisal_yanit(...))
  expect_identical(cevap("<think>Kullanıcı şunu soruyor", bitis = "length"), "")
  expect_identical(cevap(NULL, "Önce adaylara bakayım {\"id\"", bitis = "length"), "")
  # Uç nokta cevabın TAMAMINI yanlış alana yazdıysa tek parça JSON kabul edilir.
  expect_identical(cevap(NULL, '{"id":"q001"}'), '{"id":"q001"}')
})

test_that("tanılama satırı içerik sızdırmaz", {
  env <- .yapisal_ortam()
  satir <- env$llm_structured_log_line(
    .yapisal_yanit("GIZLI CEVAP", "GIZLI DUSUNME", bitis = "length\nsahte satir"), "GIZLI CEVAP"
  )
  expect_false(grepl("GIZLI", satir, fixed = TRUE))
  expect_false(grepl("\n", satir, fixed = TRUE))
  # Tanınmayan bitiş nedeni günlüğe olduğu gibi yazılmaz.
  expect_match(satir, "finish=other", fixed = TRUE)
  expect_match(satir, "answer_chars=11", fixed = TRUE)
  kesik <- env$llm_structured_log_line(.yapisal_yanit("", "x", bitis = "length"), "")
  expect_match(kesik, "finish=length", fixed = TRUE)
})

test_that("yapısal cevapta etiket metni korunur ve yarım düşünme reddedilir", {
  e <- .yapisal_ortam()
  j <- '{"not":"</think>"}'
  for (x in c(j, paste0("```json\n", j, "\n```"))) {
    expect_identical(e$llm_structured_answer_text(list(text = x)), x)
    expect_identical(e$llm_structured_strip_thinking(paste0("<think>a</think>", x)), x)
  }
  expect_identical(e$llm_structured_answer_text(.yapisal_yanit(NULL, j, "length")), j)
  expect_identical(e$llm_structured_answer_text(.yapisal_yanit(NULL, j, "length"), FALSE), "")
  expect_true(e$llm_structured_switch_rejected("unknown field chat_template_kwargs"))
  expect_false(e$llm_structured_switch_rejected("invalid max_tokens"))
})

test_that("uyumluluk isteği yalnız anahtar reddinde kalan süreyle ve iptal edilmediyse gider", {
  skip_if_not_installed("httr")
  env <- .yapisal_ortam()
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_llm_api.R"), local = env, encoding = "UTF-8")
  env$resolve_local_llm_credentials <- function(...) list(endpoint = "http://127.0.0.1")
  env$should_omit_temperature <- function(...) FALSE
  env$log_info <- function(...) NULL
  env$mergen_perf_time <- function(name, expr, ...) force(expr)
  env$apply_model_request_overrides <- function(body, ...) {
    body$max_tokens <- 512L
    body
  }
  kayit <- list()
  tani <- "unsupported enable_thinking"
  local_mocked_bindings(
    POST = function(url, body, encode, ...) {
      kayit[[length(kayit) + 1L]] <<- list(govde = body, sure = list(...)[[2]]$options$timeout_ms)
      if (length(kayit) == 1L) Sys.sleep(0.02)
      list(status_code = if (length(kayit) == 1L) 422L else 200L)
    },
    status_code = function(x) x$status_code,
    content = function(x, as, ...) if (as == "text") tani else list(text = '{"ad":"</think>"}'),
    .package = "httr"
  )
  ayar <- list(structured_output = TRUE, model_selection = "dusunen-model", request_timeout_sec = 2)
  calistir <- function() env$call_local_llm(list(list(type = "user", content = "Deneme")), ayar)
  withr::local_options(list(mergen.llm.stop_check = function() FALSE))
  expect_identical(calistir()$content, '{"ad":"</think>"}')
  expect_length(kayit, 2L)
  expect_lt(kayit[[2]]$sure, kayit[[1]]$sure)
  expect_equal(kayit[[1]]$govde$max_tokens, 512L)
  expect_null(kayit[[2]]$govde$chat_template_kwargs)
  kayit <- list()
  tani <- "invalid model"
  expect_error(calistir(), "invalid model")
  expect_length(kayit, 1L)
  kayit <- list()
  tani <- "unknown chat_template_kwargs"
  withr::local_options(list(mergen.llm.stop_check = function() TRUE))
  expect_error(calistir(), "unknown chat_template_kwargs")
  expect_length(kayit, 1L)
  kayit <- list()
  withr::local_options(list(mergen.llm.stop_check = function() stop("kapı hatası")))
  expect_error(calistir(), "unknown chat_template_kwargs")
  expect_length(kayit, 1L)
})

test_that("anahtarı anmayan hata yineleme başlatmaz", {
  e <- .yapisal_ortam()
  j <- '{"not":"</think>"}'
  expect_identical(e$llm_structured_answer_text(j), j)
  expect_identical(e$llm_structured_answer_text(paste0('"gerekçe"</think>', j)), j)
  expect_identical(e$llm_structured_strip_thinking('"</think>"'), '"</think>"')
  tani <- '{"detail":[\n{"loc":["body","chat_template_kwargs","enable_thinking"],\n"msg":"Extra inputs are not permitted"}]}'
  expect_true(e$llm_structured_switch_rejected(tani))
  dosya <- tempfile()
  on.exit(unlink(dosya), add = TRUE)
  writeLines(tani, dosya)
  expect_false(e$llm_structured_switch_rejected(dosya))
  # Uç noktanın cümlesi yorumlanmaz. Anahtar anılmıyorsa sebep başkadır.
  for (hata in list("unknown field top_k", '{"error":{"param":"top_k","message":"bilinmeyen alan"}}', "", NA_character_, NULL)) {
    expect_false(e$llm_structured_switch_rejected(hata))
  }
})

test_that("gerçek JSON yanıtı taslaktan ve boş seçenekten önce gelir", {
  e <- .yapisal_ortam()
  j <- '{"sonuc":1}'
  expect_identical(e$llm_structured_answer_text(.yapisal_yanit(j, '{"a":', "length")), j)
  yanit <- .yapisal_yanit("   ")
  yanit$text <- list(list(text = '{"son'), list(text = 'uc":1}'))
  expect_identical(e$llm_structured_answer_text(yanit), j)
  expect_true(e$llm_structured_switch_rejected("Unknown field enable_thinking."))
})

test_that("düşünme örneği ve boş içerik son JSON yanıtını gölgelemez", {
  e <- .yapisal_ortam()
  j <- '{"sonuc":1}'
  ornek <- '~~~json\n{"taslak":1}\n~~~'
  expect_identical(e$llm_structured_answer_text(.yapisal_yanit(paste0(ornek, "</think>", j))), j)
  expect_identical(e$llm_structured_answer_text(.yapisal_yanit(ornek, NULL, "length")), '{"taslak":1}')
  r <- .yapisal_yanit(" ")
  r$choices[[1]]$text <- j
  expect_identical(e$llm_structured_answer_text(r), j)
  r <- .yapisal_yanit(list(list(type = "reasoning", reasoning_content = '{"taslak":1}'), list(type = "text", text = j)))
  expect_identical(e$llm_structured_answer_text(r, FALSE), j)
  expect_true(e$llm_structured_switch_rejected("UNKNOWN FIELD ENABLE_THINKING"))
})

test_that("anahtarsız yinelemede uzun cevaba düşünme payı eklenir", {
  # Çalışma ortamındaki sınır beklenen değeri değiştirmesin.
  withr::local_envvar(MERGEN_MAX_OUTPUT_TOKENS = NA)
  e <- .yapisal_ortam()
  govde <- function(n) e$llm_structured_request_body(list(max_tokens = n), TRUE)
  expect_identical(e$llm_structured_body_without_switch(govde(4000L), 4000L)$max_tokens, 8096L)
  # Kısa cevapta ilk isteğin payı zaten yeterlidir.
  expect_identical(e$llm_structured_body_without_switch(govde(500L), 500L)$max_tokens, 4096L)
  # Ek pay işletmenin genel çıktı sınırını aşmaz.
  withr::with_envvar(c(MERGEN_MAX_OUTPUT_TOKENS = "6000"),
    expect_identical(e$llm_structured_body_without_switch(govde(4000L), 4000L)$max_tokens, 6000L))
})

test_that("düşünme payı ilk istekte de genel çıktı sınırını aşmaz", {
  e <- .yapisal_ortam()
  govde <- function(n) e$llm_structured_request_body(list(max_tokens = n), TRUE)
  for (sinir in c(1024L, 3000L)) withr::with_envvar(c(MERGEN_MAX_OUTPUT_TOKENS = sinir), {
    expect_identical(govde(500L)$max_tokens, sinir)
    expect_identical(e$llm_structured_body_without_switch(govde(500L), 500L)$max_tokens, sinir)
    # Çağıranın açıkça istediği daha büyük bütçe kısılmaz, üstüne pay da eklenmez.
    expect_identical(govde(4000L)$max_tokens, 4000L)
    expect_identical(e$llm_structured_body_without_switch(govde(4000L), 4000L)$max_tokens, 4000L)
  })
  # Geçersiz sınır yok sayılır.
  for (sinir in c("", "100", "abc")) withr::with_envvar(c(MERGEN_MAX_OUTPUT_TOKENS = sinir),
    expect_identical(govde(500L)$max_tokens, 4096L))
})

test_that("uç noktaya özgü bitiş nedeni tam JSON'u düşürmez", {
  e <- .yapisal_ortam()
  j <- '{"candidates":["q001"]}'
  for (neden in c("eos", "end_turn", "STOP", "length"))
    expect_identical(e$llm_structured_answer_text(.yapisal_yanit(j, NULL, neden)), j, info = neden)
  for (neden in c("eos", "length"))
    expect_identical(e$llm_structured_answer_text(.yapisal_yanit('{"candidates":["q0', NULL, neden)), "", info = neden)
  for (neden in c("content_filter", "tool_calls", "function_call", "CONTENT_FILTER"))
    expect_identical(e$llm_structured_answer_text(.yapisal_yanit(j, NULL, neden)), "", info = neden)
})

test_that("düşünme alanındaki çitli tam nesne kabul edilir, dizi ve yarım nesne edilmez", {
  e <- .yapisal_ortam()
  j <- '{"candidates":["q001"]}'
  expect_identical(e$llm_structured_answer_text(.yapisal_yanit(NULL, paste0("```json\n", j, "\n```"))), j)
  expect_identical(e$llm_structured_answer_text(.yapisal_yanit(NULL, "```json\n[1]\n```")), "")
  expect_identical(e$llm_structured_answer_text(.yapisal_yanit(NULL, paste0("```json\n", j))), "")
})

test_that("tildeli JSON çiti ayrıştırıcıya kadar taşınmaz", {
  e <- .yapisal_ortam()
  j <- '{"candidates":["q001","q002"]}'
  expect_identical(e$llm_structured_answer_text(.yapisal_yanit(paste0("~~~json\n", j, "\n~~~"))), j)
  # Eksik çit doğrulanmadığı için olduğu gibi kalır.
  eksik <- paste0("~~~json\n", j)
  expect_identical(e$llm_structured_answer_text(.yapisal_yanit(eksik)), eksik)
})

test_that("yalnız düşünme taşıyan alan ve iç içe düğüm cevabı gizlemez", {
  e <- .yapisal_ortam()
  j <- '{"candidates":["q001","q002"]}'
  yanit <- .yapisal_yanit("<think>taslak</think>")
  yanit$choices[[1]]$text <- j
  expect_identical(e$llm_structured_answer_text(yanit, FALSE), j)
  expect_identical(e$llm_structured_answer_text(.yapisal_yanit("<think>taslak")), "")

  ic <- list(list(type = "reasoning", text = '{"id":"taslak"}'))
  dugum <- function(x) .yapisal_yanit(list(list(type = "message", content = x)))
  expect_identical(e$llm_structured_answer_text(dugum(ic), FALSE), "")
  expect_identical(e$llm_structured_answer_text(dugum(c(ic, list(list(type = "text", text = j)))), FALSE), j)
})

test_that("düşünmedeki örnek kapanış etiketi geçerli JSON yanıtını bozmaz", {
  e <- .yapisal_ortam()
  j <- '{"id":"q1"}'
  metin <- paste0('Örnek: {"etiket":"</think>"} değil.</think>', j)
  for (x in c(metin, paste0("<think>", metin)))
    expect_identical(e$llm_structured_answer_text(.yapisal_yanit(x)), j)
  # Nihai yanıtın içindeki gerçek etiket korunur.
  gercek <- '{"not":"</think>{}"}'
  expect_identical(e$llm_structured_strip_thinking(paste0("<think>a</think>", gercek)), gercek)
})

test_that("reddedilen alan açıkça anılırsa yineleme yapılır", {
  e <- .yapisal_ortam()
  hata <- function(alan) sprintf('{"error":{"message":"Unrecognized request argument supplied: %s"}}', alan)
  expect_true(e$llm_structured_switch_rejected(hata("chat_template_kwargs")))
  expect_false(e$llm_structured_switch_rejected(hata("top_k")))
})
