# ==============================================================================
# Dosya Yolu: tests/testthat/test-brand-motif-behavior.R
# Açıklama: R/helpers_brand_motif.R statik marka geometrisi üreticilerinin
#           davranışsal testleri. Yedigen kesitleri ve marka işareti dekoratif,
#           güvenilir sabit tanımlardan üretilmeli; HTML() ile ham metin
#           enjekte edilmemeli ve tanımsız kesit istenememelidir.
# ==============================================================================

testthat::local_edition(3)

.bm_env <- new.env(parent = globalenv())
source(
  file.path(resolve_repo_root_for_tests(), "R", "helpers_brand_motif.R"),
  encoding = "UTF-8",
  local = .bm_env
)

.bm_html <- function(x) paste(as.character(x), collapse = "\n")

test_that("her yedigen kesiti dekoratif ve odaklanamaz olarak işaretlenir", {
  skip_if_not_installed("htmltools")

  for (kesit in c("masthead", "card", "sidebar", "assistant")) {
    html <- .bm_html(.bm_env$mb_hept_contour(kesit))
    expect_true(grepl("aria-hidden=\"true\"", html, fixed = TRUE), info = kesit)
    expect_true(grepl("focusable=\"false\"", html, fixed = TRUE), info = kesit)
    expect_true(grepl(paste0("mb-hept mb-hept-", kesit), html, fixed = TRUE), info = kesit)
  }
})

test_that("kart kesiti yalnız üç dış konturu, diğer kesitler beşini çizer", {
  skip_if_not_installed("htmltools")

  yol_say <- function(kesit) {
    lengths(regmatches(
      .bm_html(.bm_env$mb_hept_contour(kesit)),
      gregexpr("<path ", .bm_html(.bm_env$mb_hept_contour(kesit)), fixed = TRUE)
    ))
  }
  expect_identical(yol_say("card"), 3L)
  expect_identical(yol_say("masthead"), 5L)
  expect_identical(yol_say("sidebar"), 5L)
  expect_identical(yol_say("assistant"), 5L)
})

test_that("ton sınıfları kaynakta sabit metin olarak bulunur (hayalet seçici olmaz)", {
  skip_if_not_installed("htmltools")

  html <- .bm_html(.bm_env$mb_hept_contour("masthead"))
  expect_true(grepl("mb-hept-p mb-hept-teal", html, fixed = TRUE))
  expect_true(grepl("mb-hept-p mb-hept-orange", html, fixed = TRUE))

  kaynak <- paste(readLines(
    file.path(resolve_repo_root_for_tests(), "R", "helpers_brand_motif.R"),
    encoding = "UTF-8", warn = FALSE
  ), collapse = "\n")
  for (sinif in c("mb-hept-teal", "mb-hept-orange", "mb-hept-masthead",
                  "mb-hept-card", "mb-hept-sidebar", "mb-hept-assistant")) {
    expect_true(grepl(paste0("\"", sinif, "\""), kaynak, fixed = TRUE), info = sinif)
  }
  # Ham HTML enjeksiyonu yoktur (yorum satırları hariç kod taranır).
  kod <- grep("^\\s*#", strsplit(kaynak, "\n", fixed = TRUE)[[1]], value = TRUE, invert = TRUE)
  expect_false(any(grepl("HTML(", kod, fixed = TRUE)))
})

test_that("tanımsız yedigen kesiti istenirse hata verir", {
  skip_if_not_installed("htmltools")

  expect_error(.bm_env$mb_hept_contour("tam"))
  expect_error(.bm_env$mb_hept_contour("<script>"))
})

test_that("kesit görünüm kutusu kırpılmış köşe tanımını kullanır", {
  skip_if_not_installed("htmltools")

  html <- .bm_html(.bm_env$mb_hept_contour("sidebar"))
  expect_true(grepl("viewBox=\"-147.15 5.9 266.39 264.03\"", html, fixed = TRUE))
  html <- .bm_html(.bm_env$mb_hept_contour("card"))
  expect_true(grepl("preserveAspectRatio=\"xMaxYMax meet\"", html, fixed = TRUE))
})

test_that("marka işareti dekoratif SVG olarak halka, yıldız ve nokta çizer", {
  skip_if_not_installed("htmltools")

  html <- .bm_html(.bm_env$mb_brand_mark_svg())
  expect_true(grepl("mb-brand-mark-svg", html, fixed = TRUE))
  expect_true(grepl("aria-hidden=\"true\"", html, fixed = TRUE))
  expect_true(grepl("focusable=\"false\"", html, fixed = TRUE))
  for (parca in c("mb-bm-ring", "mb-bm-star", "mb-bm-dot")) {
    expect_true(grepl(parca, html, fixed = TRUE), info = parca)
  }
  expect_false(grepl("<script", html, fixed = TRUE))
  expect_false(grepl("on[a-z]+=", html))
})
