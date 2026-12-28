# ==============================================================================
# Dosya Yolu: tests/testthat/test-model-listesi-gorunumu-davranisi.R
# Açıklama: Model listelerindeki tür simgesinin yapılandırmadan çözüldüğünü ve
#           söyleşi, ortak oturum ve Ayarlar listelerinin aynı öğeyi çizdiğini
#           sınar. Gerçek model adı, DB, LLM veya tarayıcı gerekmez.
# ==============================================================================

testthat::local_edition(3)

.model_listesi_env <- function() {
  testthat::skip_if_not_installed("shiny")
  env <- new.env(parent = asNamespace("shiny"))
  env$`%||%` <- function(a, b) if (is.null(a)) b else a
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_model_gorunumu.R"),
         encoding = "UTF-8", local = env)
  env
}

.model_listesi_ayari <- function() {
  list(
    local_models = c("Muhakeme" = "a", "Günlük" = "b", "Görsel" = "c", "Kod" = "d"),
    local_model_types = list(d = "kod"),
    local_model_descriptions = list(a = "Önce düşünür. Sonra yanıtlar.", b = "Günlük"),
    local_model_context_sizes = list(a = "256K"),
    local_model_capabilities = list(
      a = list(thinking = TRUE, vision = TRUE),
      b = list(thinking = FALSE, vision = FALSE),
      c = list(thinking = FALSE, vision = TRUE),
      d = list(thinking = TRUE)
    )
  )
}

test_that("model türü yazılı ayardan, yoksa tanımlı yeteneklerden çözülür", {
  env <- .model_listesi_env()
  ayar <- .model_listesi_ayari()
  turler <- vapply(c("a", "b", "c", "d"), env$mb_model_turu, character(1), config = ayar)
  expect_identical(unname(turler), c("dusunen", "hizli", "gorsel", "kod"))

  # Tanınmayan yazılı tür yok sayılır; bilinmeyen model de hatasız çözülür.
  ayar$local_model_types <- list(a = "olmayan-tur")
  expect_identical(env$mb_model_turu("a", ayar), "dusunen")
  expect_identical(env$mb_model_turu("yok", ayar), "hizli")
  expect_identical(env$mb_model_turu("yok", list()), "hizli")
})

test_that("öğe; tür simgesini, özellikleri ve açıklamayı kaçışlı çizer", {
  env <- .model_listesi_env()
  ayar <- .model_listesi_ayari()
  gorunum <- env$mb_model_gorunumu("a", ayar)
  expect_identical(gorunum$ozellikler, c("Düşünme", "Görsel anlama", "256K bağlam"))

  html <- as.character(env$mb_model_oge_icerigi("Ad <b>", gorunum, onay = TRUE))
  expect_match(html, "fa-brain", fixed = TRUE)
  expect_match(html, "<span class=\"sr-only\">Düşünen model</span>", fixed = TRUE)
  expect_match(html, "Düşünme · Görsel anlama · 256K bağlam", fixed = TRUE)
  expect_match(html, "<span class=\"model-desc\">Önce düşünür. Sonra yanıtlar.</span>", fixed = TRUE)
  expect_match(html, "Ad &lt;b&gt;", fixed = TRUE)
  expect_match(html, "selected-icon", fixed = TRUE)

  # Adla aynı açıklama yinelenmez; özelliği olmayan modelde boş satır kalmaz.
  sade <- as.character(env$mb_model_oge_icerigi("Günlük", env$mb_model_gorunumu("b", ayar)))
  expect_match(sade, "fa-bolt", fixed = TRUE)
  for (parca in c("model-desc", "model-item-meta", "selected-icon")) {
    expect_false(grepl(parca, sade, fixed = TRUE), info = parca)
  }
})

test_that("Ayarlar listesi yerel select'i değerin sahibi olarak korur", {
  env <- .model_listesi_env()
  ayar <- .model_listesi_ayari()
  html <- as.character(env$mb_model_secim_ui("cfg-model_selection", ayar$local_models, ayar))
  expect_match(html, "<select class=\"shiny-input-select form-control\" id=\"cfg-model_selection\">", fixed = TRUE)
  expect_match(html, "aria-controls=\"cfg-model_selection_listesi\"", fixed = TRUE)
  expect_match(html, "id=\"cfg-model_selection_listesi\"", fixed = TRUE)
  for (kimlik in unname(ayar$local_models)) {
    expect_match(html, sprintf("data-deger=\"%s\"", kimlik), fixed = TRUE)
    expect_match(html, sprintf("<option value=\"%s\"", kimlik), fixed = TRUE)
  }
})

test_that("yapılandırmadaki yazılı türler tanımlı türlerdendir", {
  env <- .model_listesi_env()
  metin <- readLines(file.path(resolve_repo_root_for_tests(), "R", "config_api.R"),
                     warn = FALSE, encoding = "UTF-8")
  ifadeler <- as.list(parse(text = metin, encoding = "UTF-8"))
  ayar <- Filter(function(x) is.call(x) && identical(x[[2]], quote(api_config)) &&
                   identical(x[[3]][[1]], quote(list)), ifadeler)[[1]][[3]]
  turler <- eval(ayar$local_model_types)
  expect_true(length(turler) > 0L)
  expect_true(all(unlist(turler) %in% names(env$MB_MODEL_TURLERI)))
  expect_true(all(names(turler) %in% eval(ayar$local_models)))
  expect_null(ayar$local_model_icons)
})

test_that("Ayarlar listesinin istemci davranışı gerçek JavaScript ile korunur", {
  node <- Sys.which("node")
  skip_if(!nzchar(node), "Node kullanılamıyor")
  skip_if_not_installed("withr")
  betik <- file.path(resolve_repo_root_for_tests(), "tests", "scripts", "model_listesi_davranisi.js")
  cikti <- withr::with_envvar(c(NODE_OPTIONS = NA), suppressWarnings(
    system2(node, shQuote(betik), stdout = TRUE, stderr = TRUE, timeout = 60)
  ))
  expect_null(attr(cikti, "status"), info = paste(cikti, collapse = "\n"))
  expect_true(any(grepl("model_listesi_davranisi: OK", cikti, fixed = TRUE)))
})
