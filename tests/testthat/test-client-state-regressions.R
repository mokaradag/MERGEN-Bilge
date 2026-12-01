# İstemci tercih sürümü ve yeniden bağlanma davranışı.

test_that("istemci durum regresyonları Node ile çalışır", {
  node <- Sys.which("node")
  skip_if(!nzchar(node), "Node kullanılamıyor")
  script <- file.path(resolve_repo_root_for_tests(), "tests", "scripts", "client_state_regressions.js")
  sonuc <- system2(node, shQuote(script), stdout = TRUE, stderr = TRUE)
  expect_null(attr(sonuc, "status"), info = paste(sonuc, collapse = "\n"))
  expect_match(paste(sonuc, collapse = "\n"), "regressions passed")
})

test_that("dosya aktarımı tamamlanmadan kaydetme düğmesi etkinleşmez", {
  node <- Sys.which("node")
  skip_if(!nzchar(node), "Node kullanılamıyor")
  script <- file.path(resolve_repo_root_for_tests(), "tests", "scripts", "file_upload_readiness_regressions.js")
  sonuc <- system2(node, shQuote(script), stdout = TRUE, stderr = TRUE, timeout = 30)
  expect_null(attr(sonuc, "status"), info = paste(sonuc, collapse = "\n"))
  expect_match(paste(sonuc, collapse = "\n"), "file_upload_readiness_regressions: OK", fixed = TRUE)
})

test_that("sık metin parçaları ilk akış çizimini ertelemez", {
  node <- Sys.which("node")
  skip_if(!nzchar(node), "Node kullanılamıyor")
  script <- file.path(resolve_repo_root_for_tests(), "tests", "scripts", "stream_paint_cadence_regressions.js")
  sonuc <- system2(node, shQuote(script), stdout = TRUE, stderr = TRUE, timeout = 30)
  expect_null(attr(sonuc, "status"), info = paste(sonuc, collapse = "\n"))
  expect_match(paste(sonuc, collapse = "\n"), "stream_paint_cadence_regressions: OK", fixed = TRUE)
})

test_that("hızlı araç geçişlerinde model kilidi son panel durumunu izler", {
  node <- Sys.which("node")
  skip_if(!nzchar(node), "Node kullanılamıyor")
  script <- file.path(resolve_repo_root_for_tests(), "tests", "scripts", "tool_model_lock_regressions.js")
  sonuc <- system2(node, shQuote(script), stdout = TRUE, stderr = TRUE, timeout = 30)
  expect_null(attr(sonuc, "status"), info = paste(sonuc, collapse = "\n"))
  expect_match(paste(sonuc, collapse = "\n"), "tool_model_lock_regressions: OK", fixed = TRUE)
})
