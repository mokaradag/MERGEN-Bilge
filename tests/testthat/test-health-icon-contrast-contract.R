# ==============================================================================
# Dosya Yolu: tests/testthat/test-health-icon-contrast-contract.R
# Açıklama: Sistem Durumu ve yönetici sayfalarının renk sözleşmesi. Gösterge
#           hücreleri simge çipi taşımaz; durum, tema belirteçlerinden renk alan
#           küçük bir noktayla anlatılır. Çevrimiçi sekmesi, araç satırı ve skor
#           halkası için WCAG kontrast eşikleri de burada denetlenir.
# ==============================================================================

.hic_css <- function() {
  yol <- file.path(resolve_repo_root_for_tests(), "www", "css", "health_dashboard.css")
  metin <- rawToChar(readBin(yol, what = "raw", n = file.info(yol)$size))
  Encoding(metin) <- "UTF-8"
  gsub("/\\*[\\s\\S]*?\\*/", "", gsub("\r\n?", "\n", metin), perl = TRUE)
}

.hic_rule <- function(css, selector) {
  kacis <- gsub("([.\\[\\]\"=()])", "\\\\\\1", selector, perl = TRUE)
  m <- regmatches(css, regexpr(paste0("(?m)^\\s*", kacis, "\\s*\\{([^}]*)\\}"), css, perl = TRUE))
  if (!length(m)) return(NA_character_)
  sub("^[^{]*\\{", "", sub("\\}$", "", m))
}

.hic_hex <- function(govde, ozellik = "color") {
  m <- regmatches(govde, regexpr(paste0("(^|[;\\s])", ozellik, ":\\s*#[0-9a-fA-F]{6}"), govde, perl = TRUE))
  if (!length(m)) return(NULL)
  hex <- sub(".*#", "", m)
  strtoi(substring(hex, c(1, 3, 5), c(2, 4, 6)), 16L)
}

.hic_contrast <- function(a, b) {
  lum <- function(c) {
    v <- c / 255
    v <- ifelse(v <= 0.03928, v / 12.92, ((v + 0.055) / 1.055)^2.4)
    sum(c(0.2126, 0.7152, 0.0722) * v)
  }
  l <- sort(c(lum(a), lum(b)), decreasing = TRUE)
  (l[1] + 0.05) / (l[2] + 0.05)
}

test_that("gösterge hücreleri simge çipi taşımaz, her durum kendi belirteç rengini alır", {
  css <- .hic_css()
  expect_false(grepl("health-metric-icon", css, fixed = TRUE))
  expect_false(grepl("--hm-tint", css, fixed = TRUE))
  renkler <- c(ok = "--color-success", warning = "--color-warning",
               critical = "--color-danger", not_configured = "--color-info")
  for (durum in names(renkler)) {
    kural <- .hic_rule(css, paste0(".health-metric-tile.health-status-", durum, " .health-metric-durum"))
    expect_true(grepl(paste0("background: var(", renkler[[durum]], ")"), kural, fixed = TRUE), info = durum)
  }
  # Bilinmeyen durum varsayılan sessiz noktayı kullanır.
  expect_true(grepl("background: var(--color-muted)", .hic_rule(css, ".health-metric-durum"), fixed = TRUE))
  # Durum renkleri yalnız .health-pill ile sınırlıdır: hücre ve özet bandı
  # kapsamsız .health-status-* kuralından renkli zemin devralmaz.
  kok <- resolve_repo_root_for_tests()
  isik <- paste(readLines(file.path(kok, "www", "css", "theme_light_pages.css"), encoding = "UTF-8", warn = FALSE), collapse = "\n")
  kapsamsiz <- "(?m)^\\s*(html\\[data-theme=\"light\"\\]\\s+)?\\.health-status-[a-z_]+\\s*[{,]"
  expect_false(grepl(kapsamsiz, css, perl = TRUE))
  expect_false(grepl(kapsamsiz, isik, perl = TRUE))
  for (durum in c("ok", "warning", "critical", "not_configured")) {
    expect_true(grepl(paste0(".health-pill.health-status-", durum, " > i"), css, fixed = TRUE), info = durum)
  }
})

test_that("Çevrimiçi sekmesi baş harfleri ve ayrılan oturum metni okunur kalır", {
  css <- .hic_css()
  avatar <- .hic_rule(css, ".health-presence-avatar")
  expect_false(is.na(avatar))
  degrade <- sub("(?s).*linear-gradient\\(", "", avatar, perl = TRUE)
  duraklar <- regmatches(degrade, gregexpr("#[0-9a-fA-F]{6}", degrade))[[1]]
  expect_length(duraklar, 2L)
  beyaz <- c(255, 255, 255)
  for (d in duraklar) {
    rgb <- strtoi(substring(sub("#", "", d), c(1, 3, 5), c(2, 4, 6)), 16L)
    expect_gte(.hic_contrast(rgb, beyaz), 4.5)
  }
  # Açık temada ayrılan satır saydamlaştırılmaz ve ikincil metin koyulaşır.
  satir <- .hic_rule(css, 'html[data-theme="light"] .health-presence-left td')
  expect_true(grepl("opacity: 1", satir, fixed = TRUE))
  alt <- .hic_rule(css, 'html[data-theme="light"] .health-presence-left .health-presence-sub')
  expect_gte(.hic_contrast(.hic_hex(alt), beyaz), 4.5)
})

test_that("yönetici araç satırı rozet taşımaz, metin ve düğme renkleri tema belirteçlerinden gelir", {
  kok <- resolve_repo_root_for_tests()
  oku <- function(...) {
    yol <- file.path(kok, ...)
    rawToChar(readBin(yol, what = "raw", n = file.info(yol)$size))
  }
  css <- oku("www", "css", "admin_analytics.css")
  # Sade pano: ADMIN rozeti ve ikinci başlık satırı hiçbir stil dosyasında kalmaz.
  for (dosya in c("admin_analytics.css", "chat_header.css", "theme_light_pages.css")) {
    icerik <- oku("www", "css", dosya)
    expect_false(grepl("admin-badge", icerik, fixed = TRUE), info = dosya)
    expect_false(grepl("admin-header-fixed", icerik, fixed = TRUE), info = dosya)
  }
  # Güncelleme metni, sekmeler ve yenile düğmesi sabit renk değil belirteç kullanır.
  for (secici in c(".admin-guncel", ".admin-tabs-container .nav-pills > li > a",
                   ".admin-yenile-btn.btn")) {
    kural <- .hic_rule(css, secici)
    expect_true(grepl("color: var(--color-text-soft)", kural, fixed = TRUE), info = secici)
    expect_false(grepl("#[0-9a-fA-F]{3,6}\\b", kural, perl = TRUE), info = secici)
  }
})

test_that("açık temada skor halkası dolguları iz rengine karşı 3:1 sağlar", {
  css <- .hic_css()
  iz <- .hic_hex(.hic_rule(css, 'html[data-theme="light"] .health-score-ring'), "--health-ring-track")
  expect_false(is.null(iz))
  kurallar <- regmatches(css, gregexpr('html\\[data-theme="light"\\][^{]*health-score-ring\\s*\\{[^}]*--health-ring-color:\\s*#[0-9a-fA-F]{6}',
                                       css, perl = TRUE))[[1]]
  renkler <- unique(sub(".*#", "", kurallar))
  # Normal, uyarı, kritik ve bilinmiyor durumları.
  expect_gte(length(renkler), 4L)
  for (r in renkler) {
    rgb <- strtoi(substring(r, c(1, 3, 5), c(2, 4, 6)), 16L)
    expect_gte(.hic_contrast(rgb, iz), 3)
  }
})
