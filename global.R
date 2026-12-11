# ==============================================================================
# Dosya Adı: global.R
# Açıklama:  Shiny uygulamasının giriş noktası ve küresel yapılandırma dosyası.
#            Kodlama ayarlarını yapar, veritabanı hedeflerini tanımlar ve
#            uygulamanın çalışması için gerekli modül, yardımcı fonksiyon ve
#            yapılandırma dosyalarını açık manifest üzerinden yükler.
# ==============================================================================

# Küresel olarak UTF-8 kodlamasını zorla
options(encoding = "UTF-8")

# Veritabanı istemci kodlamasını tek noktadan yönet (Windows + ODBC için)
# İhtiyaç halinde .Renviron içine DB_CLIENT_ENCODING=... yazılarak değiştirilebilir.
options(
  mergen.db.client_encoding = Sys.getenv("DB_CLIENT_ENCODING", "UTF-8"),
  mergen.db.name_encoding = Sys.getenv("DB_NAME_ENCODING", "UTF-8")
)

# Future paketinin RNG (rastgele sayı üretimi) hatalarını yoksay
options(future.rng.onMisuse = "ignore")

# ------------------------------------------------------------------------------
# ÜRETİM DOSYA YÜKLEME SINIRI
# ------------------------------------------------------------------------------
# Büyük dosyalar Windows VM üzerinde Shiny upload, önizleme, özetleme ve dosya
# indeksleme hattını ağırlaştırabilir. Varsayılan sınır 25 MB'tır.
# .Renviron içinde MERGEN_UPLOAD_MAX_MB=... ile kontrollü şekilde değiştirilebilir.
# shiny.maxRequestSize, Shiny'nin HTTP upload seviyesinde erken reddetmesini sağlar.
# mergen.upload_max_mb ise uygulama içi validate_uploaded_file() kararlarında
# kullanılan merkezi sınırdır.
# ------------------------------------------------------------------------------
mergen_upload_max_mb <- suppressWarnings(
  as.integer(Sys.getenv("MERGEN_UPLOAD_MAX_MB", "25"))
)

if (is.na(mergen_upload_max_mb) || mergen_upload_max_mb <= 0L) {
  mergen_upload_max_mb <- 25L
}

# Üretim politikası: varsayılan ve üst sınır 25 MB.
# Yanlışlıkla .Renviron içinde MERGEN_UPLOAD_MAX_MB=30/50/100 kalsa bile
# bu uygulama profili 25 MB üstüne çıkmaz.
mergen_upload_max_mb <- min(mergen_upload_max_mb, 25L)

options(
  mergen.upload_max_mb = mergen_upload_max_mb,
  shiny.maxRequestSize = mergen_upload_max_mb * 1024^2
)

# UTF-8 yerel ayar geçişi merkezi yardımcıdan yapılır: Windows'ta sistem kod
# sayfası UTF-8 değilse (VM'de CP1254) geçiş atlanır; aksi hâlde Türkçe yollar
# (ör. "Geliştirme") normalizePath()/addResourcePath() içinde bozulur.
if (!exists("mergen_utf8_yerel_ayari_dene", mode = "function")) {
  source("R/bootstrap_log_path.R", encoding = "UTF-8", local = globalenv())
}
mergen_utf8_yerel_ayari_dene("LC_ALL", "en_US.UTF-8")
mergen_utf8_yerel_ayari_dene("LC_CTYPE", "Turkish_Turkey.UTF-8")

# ------------------------------------------------------------------------------
# GÜVENLİ KAYNAK YÜKLEME FONKSİYONU (SAFE SOURCE)
# ------------------------------------------------------------------------------
# Önce mevcut ve çalışan source() yolunu dener.
# Yalnızca kaynak yükleme encoding/parse hatası verirse kontrollü yedek
# çözüm devreye girer ve dosya farklı kodlamalarla okunup parse edilmeye çalışılır.
# ------------------------------------------------------------------------------
if (!exists("safe_source", mode = "function")) {
  source("R/utils_safe_source.R", encoding = "UTF-8", local = globalenv())
}

# VERİTABANI HEDEF TANIMLARI (`DB_TARGETS`) ARTIK BURADA DEĞİLDİR.
#
# Tanım `R/helpers_db_connection.R` içine taşındı. Sebep: `R/library_queries.R`
# (ve `R/module_proje_kaynak_analizi.R`) `DB_TARGETS` kullanır ve bu dosyalar
# Faz 6 PK işçisinin bootstrap yüzeyindedir. `global.R` işçide HİÇ yüklenmediği
# için tanım burada kaldığı sürece TEMİZ bir PSOCK işçisinde
# `R/library_queries.R` "object 'DB_TARGETS' not found" ile düşüyor, bootstrap
# `bootstrap_failed` dönüyor ve `MERGEN_PK_ASYNC=true` HER istekte senkron
# yedeğe düşüyordu. Manifest `database` bölümünü `sql_library`den ÖNCE
# yüklediğinden ana süreçte yükleme sırası DEĞİŞMEZ.

# Yorumlu yanıtlara izin ver (LLM'in ikinci yazım geçişi açık kalsın)
options(mergen.ai.strict_data_only = FALSE)

# ------------------------------------------------------------------------------
# GÜVENLİ / TEKRARLANABİLİR RESOURCE PATH KAYDI
# ------------------------------------------------------------------------------
# global.R Ctrl+Enter, test, smoke boot veya Shiny process yenilemelerinde birden
# fazla source edilebilir. addResourcePath aynı prefix için uyarı üretebildiğinden
# opsiyonel statik klasör kayıtlarını idempotent hale getiriyoruz.
# ------------------------------------------------------------------------------
register_global_resource_path <- function(prefix, directory, create = FALSE) {
  if (isTRUE(create) && !dir.exists(directory)) {
    dir.create(directory, recursive = TRUE, showWarnings = FALSE)
  }

  if (!dir.exists(directory)) {
    return(invisible(FALSE))
  }

  withCallingHandlers(
    {
      shiny::addResourcePath(prefix, directory)
    },
    warning = function(w) {
      if (grepl("already", conditionMessage(w), ignore.case = TRUE)) {
        invokeRestart("muffleWarning")
      }
    }
  )

  invisible(TRUE)
}

# Destek ekleri oturuma bağlı yönetici uç noktasından sunulur.
destek_uploads_dir <- file.path(getwd(), "destek_uploads")
if ("destek_uploads" %in% names(shiny::resourcePaths())) shiny::removeResourcePath("destek_uploads")

# Bilge Yolaç tarafından üretilen dosyaları yerel indirme bağlantısı olarak sun
bilge_yolac_downloads_dir <- file.path(getwd(), "bilge_yolac_downloads")
options(mergen.claude_code_download_root = bilge_yolac_downloads_dir)
register_global_resource_path(
  "bilge_yolac_downloads",
  bilge_yolac_downloads_dir,
  create = TRUE
)

# ------------------------------------------------------------------------------
# KAYNAK MANİFESTİ DOĞRULAMA VE YÜKLEME
# ------------------------------------------------------------------------------
# Manifest doğrulama yardımcıları bootstrap dosyasında, çalışma zamanı kaynak
# listesi ise config_source_manifest.R içinde tutulur. Böylece global.R yüksek
# seviyeli boot akışını korur; kaynak sırası yine açık ve gözden geçirilebilirdir.
# ------------------------------------------------------------------------------
# Muhafız, bootstrap dosyasının SAHİPLENDİĞİ her nesneyi kapsamalıdır. Aksi
# hâlde çalışan bir süreç checkout'u güncelleyip global.R'yi yeniden source
# ettiğinde (dosya bunu açıkça destekler), ESKİ bootstrap fonksiyonları
# muhafızı atlatır ve yeni taşınan manifest verisi hiç tanımlanmaz; opsiyonel
# VM'e özgü yollar zorunlu sayılıp normal bir checkout boot edemez.
if (!exists("source_manifest_validate", mode = "function") ||
    !exists("source_manifest_required_order", inherits = FALSE) ||
    !exists("source_manifest_optional_source_groups", inherits = FALSE) ||
    !exists("source_manifest_optional_source_paths", inherits = FALSE) ||
    !exists("source_manifest_expected_absent_source_groups", inherits = FALSE)) {
  safe_source("R/bootstrap_source_manifest.R", encoding = "UTF-8")
}

source_manifest_validate(
  order_rules = list(),
  paths = "R/config_source_manifest.R"
)

safe_source("R/config_source_manifest.R", encoding = "UTF-8")

source_manifest_validate_config_objects()
source_manifest_current_paths <- source_manifest_get_runtime_paths()

source_manifest_validate(
  order_rules = source_manifest_required_order,
  paths = source_manifest_current_paths
)

source_manifest_load(source_manifest_group_1_paths)

tryCatch({
  # Test/bootstrap ortamında paralel işçi başlatılmaz; sequential plana düşülür.
  # Böylece testthat oturumu gereksiz yere cluster ayağa kaldırmaz.
  if (isTRUE(as.logical(Sys.getenv("MERGEN_DISABLE_FUTURES", "false")))) {
    log_info("MERGEN_DISABLE_FUTURES aktif - future cluster atlandı, sequential plan kullanılıyor.")
    future::plan(future::sequential)
  } else {
    init_future_cluster()
    # İşçileri arka planda bir kez ön-ısıt: ağır paketlerin işçi tarafındaki
    # ilk yükleme maliyeti ilk gerçek LLM/SSE isteğine (ilk token gecikmesi)
    # binmesin. Bloklamaz; tek-sefer bayrağıyla korunur, hatada sessizce geçilir.
    try(prewarm_future_workers_once(), silent = TRUE)
  }
}, error = function(e) {
  log_error("Future cluster başlatılamadı: {conditionMessage(e)}")
  future::plan(future::sequential)
})

# ------------------------------------------------------------------------------
# GRACEFUL SHUTDOWN: Shiny süreci kapanırken future cluster'ı temiz indir.
# shiny::onStop mevcut oturum-dışı teardown sırasında tetiklenir. Üretimde
# shiny-server bazen process'i SIGTERM ile sonlandırır; bu hook kayıtlı olsa
# bile her zaman tetiklenmez, ancak tetiklendiğinde paralel worker'ların
# arkada kalmasını engeller. .cleanup_once bayrağı sayesinde global.R yeniden
# source edildiğinde (Ctrl+Enter) çift kayıt olmaz.
# ------------------------------------------------------------------------------
if (requireNamespace("shiny", quietly = TRUE) &&
    !isTRUE(getOption("mergen.onstop_registered", FALSE)) &&
    !isTRUE(as.logical(Sys.getenv("MERGEN_DISABLE_FUTURES", "false")))) {

  shiny::onStop(function() {
    try({
      log_info("onStop tetiklendi; future cluster kapatılıyor.")
      future::plan(future::sequential)
    }, silent = TRUE)
  })

  options(mergen.onstop_registered = TRUE)
}

source_manifest_load(source_manifest_after_future_paths)

# ------------------------------------------------------------------------------
# VARLIK ÇÖZÜMLEME EŞİK İLİŞKİSİ (§5.4) — AÇILIŞTA DOĞRULANIR
# ------------------------------------------------------------------------------
# `MIN_SCORE=90`, `MULTI_SCORE=70`, `AUTO_SCORE=85` üçlüsü TEK TEK geçerlidir
# (hepsi 0..100), ama BİRLİKTE tutarsızdır. Bu yalnızca ilk kullanıcı isteğinde
# fark edilirse operatör yapılandırma hatasını üretimde öğrenir. Kontrol
# burada, yapılandırma ve çözümleyici yüklendikten SONRA yapılır; uygulama
# BLOKE EDİLMEZ (çözümleyici zaten kapalı başarısız olur), ancak hata açıkça
# loglanır.
if (exists("pk_resolve_thresholds", mode = "function")) {
  tryCatch({
    .pk_resolve_boot <- pk_resolve_thresholds()
    if (!isTRUE(.pk_resolve_boot$valid)) {
      log_error(paste0(
        "[PK_RESOLVE] Varlık çözümleme eşikleri geçersiz; otomatik çözümleme ",
        "devre dışı kalacak: ", paste(.pk_resolve_boot$errors, collapse = " ")
      ))
    }
    rm(.pk_resolve_boot)
  }, error = function(e) {
    log_error("[PK_RESOLVE] Eşik doğrulaması çalıştırılamadı: {conditionMessage(e)}")
  })
}