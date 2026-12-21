# ==============================================================================
# Dosya Yolu: tests/testthat/test-ortak-oturum-odak-oda-behavior.R
# Açıklama: Ortak oturum "Odak oda" düzeninin davranış sözleşmesi:
#           - Mesaj zamanı etiketi Türkiye saatiyle "bugün" ayrımını yapar.
#           - Başlıktaki katılımcı yığını baş harfleri ve canlı durumu escape
#             ederek üretir, fazlasını "+N" ile özetler.
#           - "Odaya Yaz" ve "Yapay Zekâya Sor" ayrı Shiny eylemleri olarak
#             kalır; bölümlü seçici sunucuya bağlanmaz, yalnızca görünen gönder
#             düğmesini seçer.
#           - Çekmece ve üç nokta menüsü visibility ile gizlenir; içlerindeki
#             çıktılar askıya alınmaz.
#           Testler render tabanlı + statiktir: tarayıcı/DB/LLM/ağ GEREKMEZ.
# ==============================================================================

testthat::skip_if_not_installed("shiny")

suppressPackageStartupMessages(library(shiny))

local({
  repo_root <- resolve_repo_root_for_tests()

  if (!exists("%||%", mode = "function", inherits = TRUE)) {
    `%||%` <<- function(a, b) if (is.null(a)) b else a
  }

  source(file.path(repo_root, "R", "helpers_ortak_oturum_permissions.R"),
         encoding = "UTF-8", local = globalenv())
  source(file.path(repo_root, "R", "helpers_ortak_oturum_sunum.R"),
         encoding = "UTF-8", local = globalenv())
  source(file.path(repo_root, "R", "module_ortak_oturum_room_ui.R"),
         encoding = "UTF-8", local = globalenv())
})

.oo_odak_html <- function(tag) {
  paste(format(tag), collapse = "\n")
}

.oo_odak_oku <- function(rel_path) {
  yol <- file.path(resolve_repo_root_for_tests(), rel_path)
  baytlar <- readBin(yol, what = "raw", n = file.info(yol)$size)
  iconv(rawToChar(baytlar), from = "UTF-8", to = "UTF-8", sub = "byte")
}

# CSS içinde tek bir kural bloğunun gövdesi (seçiciden ilk kapanan süslü
# paranteze kadar).
.oo_odak_css_blogu <- function(css, secici) {
  bas <- regexpr(paste0(secici, " {"), css, fixed = TRUE)[1]
  if (bas < 0) {
    return("")
  }
  govde <- substr(css, bas, nchar(css))
  substr(govde, 1L, regexpr("}", govde, fixed = TRUE)[1])
}

test_that("mesaj zamanı bugün için yalnız saat, önceki günler için tarih gösterir", {
  # 2026-12-19 21:30 UTC = Türkiye'de 2026-12-20 00:30 (sabit +3 sözleşmesi).
  simdi <- as.POSIXct("2026-12-19 21:30:00", tz = "UTC")

  expect_identical(oo_mesaj_zaman_etiketi("2026-12-20 00:10:05", simdi = simdi), "00:10")
  expect_identical(oo_mesaj_zaman_etiketi("2026-12-19T23:55:00", simdi = simdi), "19.12.2026 23:55")
  expect_identical(oo_mesaj_zaman_etiketi("2025-01-02 08:04", simdi = simdi), "02.01.2025 08:04")

  # Ayrıştırılamayan değer olduğu gibi kalır; boş/NA değer boş döner.
  expect_identical(oo_mesaj_zaman_etiketi("dün", simdi = simdi), "dün")
  expect_identical(oo_mesaj_zaman_etiketi(NA, simdi = simdi), "")
  expect_identical(oo_mesaj_zaman_etiketi(NULL, simdi = simdi), "")
})

test_that("baş harfler ilk ve son addan üretilir; boş ad güvenli işarete düşer", {
  expect_identical(oo_bas_harfler("Selin Sezgin"), "SS")
  expect_identical(oo_bas_harfler("  Murat   Ali Kaya "), "MK")
  expect_identical(oo_bas_harfler("Ayşe"), "A")
  expect_identical(oo_bas_harfler(""), "?")
  expect_identical(oo_bas_harfler(NULL), "?")
})

test_that("katılımcı yığını adları escape eder ve fazlasını +N ile özetler", {
  kisi <- function(ad, sinif = "oo-canli-odada", etiket = "Bu odada") {
    list(ad = ad, sinif = sinif, etiket = etiket)
  }
  katilimcilar <- list(
    kisi("<img src=x onerror=alert(1)> Saldırgan"),
    kisi("Selin Sezgin", "oo-canli-bosta", "Boşta"),
    kisi("Murat Kaya", "oo-canli-cevrimdisi", "Çevrim dışı"),
    kisi("Ayşe Yılmaz"),
    kisi("Deniz Ak"),
    kisi("Can Er")
  )

  html <- .oo_odak_html(oo_katilimci_yigini_html(katilimcilar))

  expect_false(grepl("<img src=x", html, fixed = TRUE))
  expect_true(grepl("&lt;img", html, fixed = TRUE))
  # Durum yalnızca renge dayanmaz: ad ve durum etiketi title içinde okunur.
  expect_true(grepl('title="Selin Sezgin · Boşta"', html, fixed = TRUE))
  expect_true(grepl("oo-canli-nokta oo-canli-bosta", html, fixed = TRUE))
  # İlk dört kişi gösterilir, kalan iki kişi "+2" olarak özetlenir.
  expect_equal(lengths(regmatches(html, gregexpr('class="oo-yigin-avatar"', html, fixed = TRUE))), 4L)
  expect_true(grepl("oo-yigin-fazla", html, fixed = TRUE))
  expect_true(grepl("+2", html, fixed = TRUE))
  expect_false(grepl("Deniz", html, fixed = TRUE))

  expect_null(oo_katilimci_yigini_html(list()))
})

test_that("Odaya Yaz ve Yapay Zekâya Sor ayrı eylemlerdir; bölümlü seçici sunucuya bağlanmaz", {
  html <- .oo_odak_html(ortakOturumRoomUI("oda"))

  # İki ayrı actionButton korunur.
  expect_true(grepl('id="oda-odaya_yaz"', html, fixed = TRUE))
  expect_true(grepl('id="oda-yapay_zekaya_sor"', html, fixed = TRUE))
  expect_true(grepl("yapay zekâya GİTMEZ", html, fixed = TRUE))

  # Seçici yalnızca istemci tarafıdır: Shiny radyo bağlayıcısının sınıfı yok,
  # varsayılan mod yapay zekâdır ve yer tutucular seçenekte taşınır.
  expect_true(grepl('class="oo-composer" data-oo-mod="yz"', html, fixed = TRUE))
  expect_true(grepl('data-oo-mod-sec="yz"', html, fixed = TRUE))
  expect_true(grepl('data-oo-mod-sec="oda"', html, fixed = TRUE))
  expect_true(grepl('data-oo-yer-tutucu="Odaya yazın…"', html, fixed = TRUE))
  expect_false(grepl("shiny-input-radiogroup", html, fixed = TRUE))

  # Metin alanı genel form-control kuralına bağlı değildir (çerçevesiz cam alan).
  expect_true(grepl('class="oo-composer-girdi"', html, fixed = TRUE))
})

test_that("başlık, menü ve çekmece Odak oda yuvalarını taşır", {
  html <- .oo_odak_html(ortakOturumRoomUI("oda"))

  for (yuva in c("oda-oda_kapat", "oda-oda_baslik_alani", "oda-oda_cekmece_dugmesi_alani",
                 "oda-oda_katilimci_yigini", "oda-oda_katilimci_cagir", "oda-oda_disa_aktar",
                 "oda-oda_yonetim_aksiyonlari", "oda-oda_ayril", "oda-by_alani",
                 "oda-katilimcilar_alani", "oda-belge_yukleme_alani", "oda-belgeler_alani")) {
    expect_true(grepl(yuva, html, fixed = TRUE), info = sprintf("%s yuvası bulunamadı.", yuva))
  }

  # Menü ve çekmece erişilebilir işaretler taşır.
  expect_true(grepl('data-oo-menu-ac="1"', html, fixed = TRUE))
  expect_true(grepl('aria-haspopup="true"', html, fixed = TRUE))
  expect_true(grepl('aria-expanded="false"', html, fixed = TRUE))
  expect_true(grepl("<aside", html, fixed = TRUE))
  expect_true(grepl('data-oo-cekmece-kapat="1"', html, fixed = TRUE))

  # Katılımcılar ve belgeler çekmecededir (yan panel/ayraç yoktur).
  cekmece <- substr(html, regexpr("oo-cekmece", html, fixed = TRUE), nchar(html))
  expect_true(grepl("oda-katilimcilar_alani", cekmece, fixed = TRUE))
  expect_true(grepl("oda-belgeler_alani", cekmece, fixed = TRUE))
  expect_false(grepl("oo-oda-yan-panel", html, fixed = TRUE))
})

test_that("çekmece ve menü visibility ile gizlenir; gönderim türü CSS ile seçilir", {
  css <- .oo_odak_oku(file.path("www", "css", "ortak_oturumlar.css"))

  cekmece <- .oo_odak_css_blogu(css, ".oo-cekmece")
  expect_true(grepl("visibility: hidden", cekmece, fixed = TRUE))
  expect_false(grepl("display: none", cekmece, fixed = TRUE))

  menu <- .oo_odak_css_blogu(css, ".oo-oda-menu-liste")
  expect_true(grepl("visibility: hidden", menu, fixed = TRUE))
  expect_false(grepl("display: none", menu, fixed = TRUE))

  expect_true(grepl(".oo-oda-yerlesim.oo-cekmece-acik .oo-cekmece", css, fixed = TRUE))
  expect_true(grepl(".oo-oda-menu.oo-menu-acik .oo-oda-menu-liste", css, fixed = TRUE))
  expect_true(grepl('.oo-composer[data-oo-mod="yz"] .oo-btn-odaya-yaz', css, fixed = TRUE))
  expect_true(grepl('.oo-composer[data-oo-mod="oda"] .oo-btn-yz-sor', css, fixed = TRUE))
})

test_that("Enter yalnızca dolu metinde ve seçili türün düğmesiyle gönderir", {
  js <- .oo_odak_oku(file.path("www", "js", "ortak_oturumlar.js"))

  expect_true(grepl("ev.key !== 'Enter' || ev.shiftKey || ev.isComposing", js, fixed = TRUE))
  expect_true(grepl("!girdi.value.trim()", js, fixed = TRUE))
  expect_true(grepl("'.oo-btn-odaya-yaz' : '.oo-btn-yz-sor'", js, fixed = TRUE))
  expect_true(grepl("!dugme.disabled", js, fixed = TRUE))
  # Shiny metin alanı gecikmesinden sonra tıklanır (mesaj eksik gitmez).
  expect_true(grepl("dugme.click(); }, 320", js, fixed = TRUE))
})

test_that("mesaj üreticisi metni escape eder; yanıt kopyalama eylemi taşır", {
  oda_mesaji <- data.frame(
    MesajTuru = "OdaMesajı",
    MesajMetni = "<script>alert(1)</script>",
    GonderenAdi = "<b>Saldırgan</b>",
    GonderenKullaniciID = 7L,
    OlusturmaZamani = "2026-01-05 10:15:00",
    stringsAsFactors = FALSE
  )
  html <- .oo_odak_html(oo_mesaj_html(oda_mesaji, aktif_kullanici_id = 7L))
  expect_false(grepl("<script>alert(1)</script>", html, fixed = TRUE))
  expect_false(grepl("<b>Saldırgan</b>", html, fixed = TRUE))
  expect_true(grepl("oo-mesaj-oda oo-mesaj-benim", html, fixed = TRUE))
  expect_true(grepl("05.01.2026 10:15", html, fixed = TRUE))
  expect_false(grepl("data-oo-kopyala", html, fixed = TRUE))

  yanit <- oda_mesaji
  yanit$MesajTuru <- "YapayZekaYanıtı"
  yanit$MesajMetni <- "Özet hazır."
  yanit_html <- .oo_odak_html(oo_mesaj_html(yanit, aktif_kullanici_id = 1L))
  expect_true(grepl("oo-mesaj-yz-yanit", yanit_html, fixed = TRUE))
  expect_true(grepl('data-oo-kopyala="1"', yanit_html, fixed = TRUE))
  # Metadata'sız yanıt genel yapay zekâ etiketiyle kalır.
  expect_true(grepl("Yapay Zekâ", yanit_html, fixed = TRUE))

  sistem <- oda_mesaji
  sistem$MesajTuru <- "SistemMesajı"
  sistem$MesajMetni <- "Murat Kaya odaya katıldı."
  sistem_html <- .oo_odak_html(oo_mesaj_html(sistem))
  expect_true(grepl("oo-mesaj oo-mesaj-sistem", sistem_html, fixed = TRUE))
  expect_false(grepl("oo-mesaj-avatar", sistem_html, fixed = TRUE))
})

test_that("Shiny olayları jQuery kanalından dinlenir; akış render sonrası dibe kayar", {
  js <- .oo_odak_oku(file.path("www", "js", "ortak_oturumlar.js"))
  # Shiny bu olayları jQuery ile yayar; yerel dinleyici hiç tetiklenmez.
  expect_false(grepl("document.addEventListener('shiny:", js, fixed = TRUE))
  expect_true(grepl(".on('shiny:value.ortakOturum', ooCiktiDegeriniIsle)", js, fixed = TRUE))
  expect_true(grepl(".on('shiny:connected.ortakOturum', ooKalpAtisiBaslat)", js, fixed = TRUE))
  expect_true(grepl(".on('shiny:disconnected.ortakOturum', ooKalpAtisiDurdur)", js, fixed = TRUE))
  # Mesaj çıktısı yenilenince kaydırma, gözlemci ve kök sınıfı birlikte çalışır.
  expect_true(grepl("ooAkisiKonumla();\n      ooAkisiGozle();", js, fixed = TRUE))
  expect_true(grepl("new window.ResizeObserver(", js, fixed = TRUE))
})
