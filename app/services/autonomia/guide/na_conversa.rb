# O ponto em que a mão da pessoa é necessária, trazido para dentro da conversa do Guia (#4253): o Guia faz o resto, e o cartão
# mostra só o que ela tem que fazer. O primeiro é ler o QR Code do WhatsApp.
#
# Cada tipo tem uma classe aqui e um cartão no painel (`GuideNaConversa.vue`), e responde a:
# - `pedir(contexto, id)`: o que o modelo deve saber, com o cartão já no turno;
# - `para_tela(ids)`: o cartão, com a permissão de agora. O turno guarda só os ids, no `diagnostico`.
module Autonomia::Guide::NaConversa
  CHAVE = 'na_conversa'.freeze
  TIPOS = { 'whatsapp' => 'Autonomia::Guide::NaConversa::Whatsapp' }.freeze
  # A ação da plataforma -> o tipo de cartão que toma o lugar dela.
  ACOES = %w[waha_inboxes autonomia/invite_connection waha_member_connections].product(%w[reconnect request_code]).to_h do |base, fim|
    ["POST #{base}/:inbox_id/#{fim}", 'whatsapp']
  end.freeze

  module_function

  # -> o texto para o modelo, ou nil quando a ação não é daqui e segue o caminho dela.
  def no_lugar_de(acao, caminho, contexto)
    tipo = ACOES[acao.to_s]
    tipo && do_tipo(tipo, contexto.account, contexto.user, contexto.account_user).pedir(contexto, caminho.to_h[:inbox_id])
  end

  # O que fica no turno: sem nome, telefone nem código.
  def para_guardar(cartao)
    cartao = cartao.to_h.deep_stringify_keys
    { CHAVE => cartao.slice('tipo').merge('ids' => Array(cartao['caixas']).pluck('id')) } if cartao.present?
  end

  # O diagnóstico do turno que terminou, com o cartão que ele abriu.
  def no_diagnostico(diagnostico, dados)
    cartao = para_guardar(dados[:na_conversa])
    cartao ? diagnostico.to_h.merge(cartao) : diagnostico
  end

  def para_tela(diagnostico, conversa)
    guardado = diagnostico[CHAVE] if diagnostico.is_a?(Hash)
    return unless guardado.is_a?(Hash) && TIPOS.key?(guardado['tipo'])

    account_user = conversa.account.account_users.find_by(user_id: conversa.user_id)
    do_tipo(guardado['tipo'], conversa.account, conversa.user, account_user).para_tela(guardado['ids'])
  end

  def do_tipo(tipo, account, user, account_user)
    TIPOS.fetch(tipo).constantize.new(account: account, user: user, account_user: account_user)
  end
end
