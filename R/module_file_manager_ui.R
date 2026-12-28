# ==============================================================================
# Dosya Yolu: R/module_file_manager_ui.R
# Açıklama: Dosya Yönetimi modülünün UI tanımı.
# ==============================================================================

#' File Manager UI Module
#'
#' @param id A character string, the namespace ID for the module.
#'
#' @return A UI definition for the file manager tab.
fileManagerUI <- function(id) {
  ns <- NS(id)

  # Dosya yükleme boyut sınırı UI tarafında da kullanılacak.
  upload_limit_mb <- fm_upload_limit_mb()
  upload_limit_bytes <- fm_upload_limit_bytes(upload_limit_mb)

  tagList(
    # Büyük dosyaları Shiny upload başlamadan önce tarayıcı tarafında reddet.
    tags$script(HTML(sprintf("
      (function() {
        var inputId = %s;
        var maxBytes = %d;
        var maxMb = %d;
        var messageInputId = %s;

        function formatMb(bytes) {
          return (bytes / 1024 / 1024).toFixed(1);
        }

        function clearFileInput(input) {
          try {
            input.value = '';
          } catch (e) {}

          try {
            var $wrap = $(input).closest('.form-group');
            var $progress = $wrap.find('.shiny-file-input-progress');
            $progress.removeClass('active').hide();
            $progress.find('.progress-bar')
              .removeClass('progress-bar-danger upload-complete upload-complete-success')
              .css('width', '0%%').empty();
          } catch (e) {}
        }

        // Dosyayı Shiny’nin input dinleyicisinden önce denetle.
        document.addEventListener('change', function(evt) {
          var input = evt.target;
          if (input.id !== inputId) return;
          var files = input.files || [];
          var rejected = [];

          for (var i = 0; i < files.length; i++) {
            if (files[i].size > maxBytes) {
              rejected.push({
                name: files[i].name,
                size: files[i].size
              });
            }
          }

          if (rejected.length > 0) {
            clearFileInput(input);

            if (window.Shiny && Shiny.setInputValue) {
              Shiny.setInputValue(messageInputId, {
                nonce: Math.random(),
                max_mb: maxMb,
                files: rejected.map(function(f) {
                  return {
                    name: f.name,
                    size_mb: formatMb(f.size)
                  };
                })
              }, {priority: 'event'});
            }

            alert('Dosya yüklenmedi. Dosya başına en fazla ' + maxMb + ' MB yükleyebilirsiniz.');
          }
        }, true);
      })();
    ",
    jsonlite::toJSON(ns("bulk_upload"), auto_unbox = TRUE),
    upload_limit_bytes,
    upload_limit_mb,
    jsonlite::toJSON(ns("bulk_upload_client_error"), auto_unbox = TRUE)
    ))),

    mb_liste_sayfasi(
      "Dosya Yönetimi",
      div(
        id = ns("main_drop_zone"),
        class = "main-drop-zone",
        span(class = "dosya-serit-ikon", icon("arrow-up-from-bracket")),
        div(
          class = "dosya-serit-metin",
          tags$strong("Dosyaları buraya sürükleyin"),
          tags$p(
            class = "upload-hint",
            title = "TXT, PDF, DOCX, XLSX, XLS, CSV, JSON, R, PY, MD, LOG, XML, HTML, JPG, JPEG, PNG, GIF, WEBP, BMP, SVG",
            sprintf("Birden fazla dosya seçebilirsiniz. Dosya başına en fazla %d MB; PDF, Word, Excel, CSV, metin, kod ve görsel.",
                    upload_limit_mb)
          )
        ),
        div(
          id = "bulk_upload_div",
          fileInput(
            ns("bulk_upload"),
            label = NULL,
            multiple = TRUE,
            buttonLabel = "Göz at",
            placeholder = "Henüz dosya seçilmedi",
            accept = c(".txt", ".pdf", ".docx", ".xlsx", ".xls", ".csv", ".json", ".R", ".r", ".py", ".md", ".log", ".xml", ".html", ".jpg", ".jpeg", ".png", ".gif", ".webp", ".bmp", ".svg")
          )
        ),
        div(id = ns("execute_bulk_upload_container"), style = "display: none;")
      ),
      div(
        class = "mb-liste-araclar dosya-liste-ust",
        div(
          tags$h3("Yüklenen dosyalar"),
          tags$p(
            "Model Bağlamı'na eklemek istediğiniz dosyayı işaretleyin.",
            tags$span(
              id = ns("attach_rule_hint"),
              class = "files-secim-kurali",
              "Seçim kuralı: MCP açıkken yalnızca 1 dosya eklenebilir; kapalıyken birden fazla seçim yapabilirsiniz."
            )
          )
        ),
        div(
          class = "mb-liste-araclar-son",
          tags$select(
            id = ns("dosya_sirasi"), class = "form-control mb-liste-sira", `aria-label` = "Dosya sırası",
            tags$option(value = "yeni", "En yeni önce"),
            tags$option(value = "eski", "En eski önce"),
            tags$option(value = "buyuk", "En büyük önce"),
            tags$option(value = "kucuk", "En küçük önce"),
            tags$option(value = "az", "Dosya adı A–Z"),
            tags$option(value = "za", "Dosya adı Z–A"),
            tags$option(value = "tur_az", "Tür A–Z"),
            tags$option(value = "tur_za", "Tür Z–A")
          ),
          mb_ikon_dugmesi(ns("refresh_files"), "arrows-rotate", "Yenile"),
          actionButton(ns("clear_files"), "Tümünü temizle",
                       class = "mb-sessiz-btn mb-sessiz-btn-tehlike")
        )
      ),
      div(class = "mb-liste-tablo dosya-tablo", DT::DTOutput(ns("files_table")))
    ),
    shinyjs::useShinyjs()
  )
}
