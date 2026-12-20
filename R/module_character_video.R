# R/module_character_video.R
# Dosya Yolu: R/module_character_video.R
# Açıklama: Persona video ve statik görsel yollarını çözen veri yardımcısı.
#           Zengin Deneyim Keşfet akışının persona adımı bu listeleri kullanır
#           (R/module_startup_screen.R, www/js/explore_character_step.js).

#' Persona Video Verilerini Getir
#'
#' @param char_id Persona kimliği (emre, selin, deniz, can, ipek). Eski
#'        kimlikler de normalize_character_id() ile güvenle çözülür.
#' @return Personanın görsel yollarını ve video listelerini (intro, loop, select) içeren liste
.character_video_debug <- function(msg, ...) {
  if (exists("log_debug", mode = "function", inherits = TRUE)) {
    log_debug(msg, ...)
  }
  invisible(NULL)
}

# Persona video listeleri süreç ömrü boyunca değişmez; UNC/ağ paylaşımında
# list.files() saniyeler sürebildiği için sonuç süreç kapsamında önbelleğe
# alınır (her istekte 3 dizin taraması yerine tek seferlik tarama).
.character_video_data_cache <- new.env(parent = emptyenv())

get_character_video_data <- function(char_id) {
  # Persona kimliğini yeni biçime normalleştir (eski kimlikler de çözülür)
  char_key <- normalize_character_id(char_id)

  cached <- get0(char_key, envir = .character_video_data_cache, ifnotfound = NULL)
  if (!is.null(cached)) return(cached)

  .character_video_debug(
    "[VIDEO R] get_character_video_data çağrıldı: '{char_id}' -> '{char_key}'",
    char_id = char_id,
    char_key = char_key
  )

  # Statik görsel yolu config_characters.R'den gelir; modül kendi dosya adı
  # switch'ini yazmaz (tek kaynak: get_character_record).
  char_record <- get_character_record(char_key)
  image_path <- char_record$image %||% ""

  # Belirli bir tipteki (intro, loop, select) video dosyalarını dizinden tarayan iç fonksiyon
	scan_videos <- function(type) {
	  # Fiziksel dosya yolunu belirle
	  sys_dir <- file.path("www", "characters", "video", char_key, type)
	  
	  if (!dir.exists(sys_dir)) {
		return(list())  # Dizin yoksa boş liste döndür (JSON'da [])
	  }
	  
	  # Desteklenen video formatlarını tara
	  files <- list.files(sys_dir, pattern = "\\.(mp4|webm|MP4|WEBM)$", 
						  full.names = FALSE, ignore.case = TRUE)
	  
	  .character_video_debug(
	    "[VIDEO R] {char_key} - {type}: {count} dosya bulundu",
	    char_key = char_key,
	    type = type,
	    count = length(files)
	  )
	  
	  if (length(files) == 0) {
		return(list())  # Dosya yoksa boş liste
	  }
	  
	  # İstemci (browser) tarafında kullanılacak yolları oluştur
	  paths <- file.path("characters", "video", char_key, type, files)
	  
	  as.list(paths)
	}
  
  # JS tarafına gönderilecek veri yapısını hazırla
  result <- list(
    character = char_key,
    image = image_path,
    videos = list(
      intro = scan_videos("intro"),
      loop = scan_videos("loop"),
      select = scan_videos("select")
    )
  )

  assign(char_key, result, envir = .character_video_data_cache)
  return(result)
}
