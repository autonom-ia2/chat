# O lembrete da renovação ao cliente (#4143): 30, 15 e 7 dias antes do fim do seguro, pelo WhatsApp. A conta liga em um
# toque em "Ajustar renovações" (Carteira::RenovacaoConfig#aviso_ligado_em), sem depender do funil da equipe. Aqui ficam as
# regras que as peças dividem; quem recebe está em Destinatarios, o envio em Avisar e Envio, a tela em Tela.
#
# Fica fora do limite de mensagens por cliente da conta (#3063): é o aviso de algo que o cliente já tem, no máximo três vezes.
module Carteira::Renovacao::AvisoAoCliente
  # O momento e em quantos dias antes do fim ele ainda pode sair: o que não saiu no dia (caixa fora do ar, modelo em análise
  # na Meta) sai depois, até o próximo momento.
  MARCOS = { 30 => (16..30), 15 => (8..15), 7 => (1..7) }.freeze
  ENVIADO = 'aviso_renovacao_enviado'.freeze
  NAO_SAIU = 'aviso_nao_saiu'.freeze
  # A marca da mensagem (`content_attributes`), com os passos da história que ela cumpre.
  MARCA = 'carteira_aviso_renovacao'.freeze
  # O horário da conta em que se fala com o cliente; aos domingos, nada sai.
  HORAS = (9...19)
  WAHA = 'waha'.freeze
  ACAO_DO_GUIA = 'PUT relacionamentos/seguros/renovacoes'.freeze

  module_function

  def marco(dias)
    MARCOS.find { |_marco, faixa| faixa.cover?(dias) }&.first
  end

  def ligado?(config)
    config.present? && config.aviso_ligado_em.present? && config.account.active? && Carteira::Acesso.liberada?(config.account)
  end

  def hora_de_mandar?(account)
    agora = Time.current.in_time_zone(fuso(account))
    HORAS.cover?(agora.hour) && !agora.sunday?
  end

  def fuso(account)
    Crm::Timezone::Resolver.new(account: account).name_or_default
  end

  # Os WhatsApps da conta que mandam o lembrete: o oficial que cria modelo na Meta e o conectado pelo celular.
  def caixas(account)
    account.inboxes.where(channel_type: %w[Channel::Whatsapp Channel::Api]).includes(:channel).order(:id)
           .select { |inbox| oficial?(inbox) || Crm::AgentBookingProfile.notice_channel_kind(inbox) == WAHA }
  end

  def oficial?(inbox)
    Whatsapp::Templates::MetaClient.supported?(inbox)
  end

  # A caixa escolhida; se ela saiu da conta, a que mais conversa com os clientes da carteira.
  def caixa(config, opcoes = caixas(config.account))
    opcoes.find { |inbox| inbox.id == config.aviso_inbox_id } || padrao(config.account, opcoes)
  end

  def padrao(account, opcoes)
    return opcoes.first unless opcoes.many?

    clientes = Carteira::Apolice.where(account_id: account.id).select(:contact_id)
    quantos = ContactInbox.where(inbox_id: opcoes.map(&:id), contact_id: clientes).group(:inbox_id).count
    opcoes.max_by { |inbox| [caiu?(inbox) ? 0 : 1, quantos.fetch(inbox.id, 0), -inbox.id] }
  end

  # Desconectada: nada sai por ela até alguém conectar de novo.
  def caiu?(inbox)
    return inbox.channel.reauthorization_required? if inbox.channel.is_a?(Channel::Whatsapp)

    inbox.waha_conexao_aberta&.queda? || false
  end

  # Quem pode aceitar o custo que a Meta cobra: a chave do financeiro, como na tela de Modelos.
  def pode_autorizar?(account_user)
    account_user.present? && account_user.permission_granted?('financial_manage') &&
      account_user.account.feature_enabled?('whatsapp_templates_journey')
  end

  # O Guia ligando o lembrete pede o toque da pessoa antes: ele passa a falar com os clientes sozinho.
  def liga_pelo_guia?(acao, dados)
    return false unless acao == ACAO_DO_GUIA && dados

    ActiveModel::Type::Boolean.new.cast(dados[:corpo].to_h.stringify_keys['avisarCliente']) == true
  end
end
