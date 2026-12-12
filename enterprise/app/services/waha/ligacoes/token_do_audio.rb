# A senha curta do áudio da ligação (#3502), no formato que o motor confere (c2y-calls-1):
#   base64url(payload) + "." + base64url(HMAC-SHA256(C2Y_CALLS_WS_SECRET, base64url(payload)))
#   payload = {"v":1,"s":"<sessão>","c":"<id da ligação>","exp":<unix segundos>}
#   lado extra (#3512): {"v":2,...,"r":"side"}
# Vale para uma ligação, abre o áudio uma vez só e vence antes dos 120 s que o motor aceita. O segredo é o mesmo do
# motor e nunca sai do servidor; sem ele, as ligações pelo painel ficam desligadas.
module Waha::Ligacoes::TokenDoAudio
  ENV_KEY = 'C2Y_CALLS_WS_SECRET'.freeze
  # Abaixo do teto do motor (120 s), com folga para a diferença de relógio.
  VALIDADE = 100

  SemSegredo = Class.new(StandardError)

  module_function

  # O motor recusa segredo com menos de 32 caracteres: com um curto, o áudio fecharia e o cliente ficaria mudo.
  MINIMO = 32
  LADO_EXTRA = 'side'.freeze

  def configurado?
    segredo.to_s.length >= MINIMO
  end

  # lado 'side' (#3512, motor com "hold"): o colega que recebe a passagem entra como lado extra, só com a ligação em espera.
  # O principal segue no formato v1, que o motor de antes também aceita.
  # `segredo`: o da porta oficial (#3759), que assina o áudio no mesmo formato com o segredo dela.
  def emitir(sessao:, call_id:, agora: Time.current, lado: nil, segredo: self.segredo)
    raise SemSegredo, ENV_KEY if segredo.to_s.length < MINIMO

    dados = { v: 1, s: sessao, c: call_id, exp: agora.to_i + VALIDADE }
    dados = dados.merge(v: 2, r: lado) if lado == LADO_EXTRA
    payload = Base64.urlsafe_encode64(dados.to_json, padding: false)
    assinatura = Base64.urlsafe_encode64(OpenSSL::HMAC.digest('SHA256', segredo, payload), padding: false)
    "#{payload}.#{assinatura}"
  end

  def segredo
    ENV.fetch(ENV_KEY, '').presence
  end
end
