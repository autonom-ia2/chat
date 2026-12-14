# frozen_string_literal: true

# Porta de entrada do webhook global de estado do motor WAHA (POST /webhooks/waha_status, #3419).
#
# O Rails interpreta o corpo de um POST `application/json` antes do controller e grava os parâmetros no log da requisição (e no
# lograge). O corpo traz a sessão e o `me` do motor, que são o número e o nome do WhatsApp de cada sessão, inclusive das que não são
# do painel. Aqui o content-type passa a `text/plain`: o Rails não interpreta o corpo, e o controller lê o texto cru e faz o parse
# depois de conferir a assinatura, como o Middleware::TrackedLinkSignalGuard faz com o aviso de clique.
#
# Aninhado de propósito, como Middleware::TrackedLinkSignalGuard: o initializer faz `require` deste arquivo antes do autoload.
module Middleware # rubocop:disable Style/ClassAndModuleChildren
  class WahaStatusBodyGuard
    PATH = '/webhooks/waha_status'
    RAW_CONTENT_TYPE = 'text/plain'

    def initialize(app)
      @app = app
    end

    def call(env)
      env['CONTENT_TYPE'] = RAW_CONTENT_TYPE if env['REQUEST_METHOD'] == 'POST' && env['PATH_INFO'].to_s.squeeze('/').start_with?(PATH)
      @app.call(env)
    end
  end
end
