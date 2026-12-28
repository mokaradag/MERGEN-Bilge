# ==============================================================================
# Dosya Yolu: tests/testthat/test-llm-structured-output-behavior.R
# Açıklama: Yalnızca JSON bekleyen LLM çağrılarında düşünen modellerin cevap
#           bütçesini tüketmesini ve düşünme metninin cevap sayılmasını önleyen
#           ilkeleri doğrular. HTTP katmanı sahte bir `httr::POST` ile izlenir;
#           gerçek uç nokta gerekmez.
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
