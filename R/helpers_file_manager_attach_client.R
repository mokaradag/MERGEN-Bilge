# ==============================================================================
# Dosya Yolu: R/helpers_file_manager_attach_client.R
# Açıklama: Dosya Yönetimi model bağlamı checkbox durumunu istemci tarafında
#           sessizce güncelleyen küçük JS kayıt yardımcısını içerir.
# ==============================================================================

fm_register_attach_state_client_handler <- function(session, ns) {
  session$onFlushed(function() {
    shinyjs::runjs(sprintf("
      (function(){
        window.__attachHandlerInit = window.__attachHandlerInit || {};
        var nsPrefix = '%s';
        if (!window.__attachHandlerInit.__initAttachHandlerOnce) {
          window.__attachHandlerInit.__initAttachHandlerOnce = true;
          Shiny.addCustomMessageHandler('initAttachHandlerOnce', function(x){ /* no-op; gate */ });
        }
        if (window.__attachHandlerInit[nsPrefix]) return;
        window.__attachHandlerInit[nsPrefix] = true;
        Shiny.addCustomMessageHandler(nsPrefix + 'setAttachState', function(msg){
          if (Array.isArray(msg.secim)) {
            var host = document.getElementById(nsPrefix + 'files_table');
            if (!host) return;
            var secim = new Set(msg.secim);
            host.fmBaglamiUygula = function() {
              host.querySelectorAll('input.attach-checkbox').forEach(function(el) {
                el.checked = secim.has(el.dataset.fileId);
              });
            };
            host.fmBaglamiUygula();
            return;
          }
          var ids = Array.isArray(msg.ids) ? msg.ids : [msg.ids];
          ids.forEach(function(fid){
            var el = document.getElementById(nsPrefix + 'attach_' + fid);
            if(el){ el.checked = !!msg.checked; }
          });
        });
      })();
    ", ns("")))
  }, once = TRUE)

  invisible(TRUE)
}