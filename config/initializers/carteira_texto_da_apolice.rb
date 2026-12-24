# frozen_string_literal: true

# #4184: o texto do PDF da apólice (Carteira::TextoDoPdf) é um anexo do próprio PDF, como o `preview_image` do ActiveStorage. Quando o
# último seguro ou conversa que usa o PDF o solta, o arquivo é apagado, e o texto vai junto.
ActiveSupport.on_load(:active_storage_blob) { has_one_attached :texto_da_apolice }
