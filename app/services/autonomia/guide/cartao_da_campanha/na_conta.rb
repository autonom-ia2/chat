# A campanha que o "Sim" deixou marcada (#4085): como ela está na conta agora, e o "Cancelar campanha" no próprio cartão.
#
# A situação é lida na conta a cada vez, e não do que o cartão dizia: ela pode já ter saído, ou alguém pode ter cancelado na
# tela de Campanhas. Um botão que cancela o que já saiu enganaria a pessoa.
class Autonomia::Guide::CartaoDaCampanha::NaConta
  include Autonomia::Guide::CartaoDaCampanha::DiaEHora

  # No diagnóstico do turno: { tipo, id, publico, cancelada }; `cancelada` é a frase de quem cancelou aqui.
  NO_TURNO = 'campanha_do_sim'.freeze
  PODE_CANCELAR = 'campaign_manage'.freeze

  # O tipo da campanha -> [a ação que a cancela, o número dela na rota].
  CANCELAR = {
    'Campaign' => ['DELETE campaigns/:id', :display_id],
    'WhatsappApiCampaign' => ['POST whatsapp_api_campaigns/:id/cancel', :id],
    'EmailCampaign' => ['POST email_campaigns/campaigns/:id/cancel', :id]
  }.freeze
  # As que param no meio: cancelar poupa quem ainda não recebeu.
  PARAM_NO_MEIO = %w[WhatsappApiCampaign EmailCampaign].freeze
  # Onde ver a que parou.
  TELAS = { 'Campaign' => 'campaigns_whatsapp_index', 'WhatsappApiCampaign' => 'campaigns_whatsapp_api_index',
            'EmailCampaign' => 'campaigns_email_index' }.freeze
  PARADAS = %w[pausada falhou sem_data].freeze
  # O estado de cada canal -> como o cartão o diz.
  SITUACOES = {
    'active' => 'marcada', 'scheduled' => 'marcada', 'processing' => 'saindo', 'running' => 'saindo', 'sending' => 'saindo',
    'completed' => 'saiu', 'completed_with_failures' => 'saiu', 'sent' => 'saiu', 'paused' => 'pausada',
    'cancelled' => 'cancelada', 'canceled' => 'cancelada', 'failed' => 'falhou'
  }.freeze

  # A campanha que este "Sim" marcou, já anotada no turno (quem chama grava); nil quando ele não marcou nenhuma para depois.
  # `registro`: o número que a plataforma devolveu.
  def self.anotar(turno, registro)
    campanha = criada(turno.conversa.account, turno.acao['nome'], turno.acao['dados'].to_h, registro)
    return unless para_depois?(campanha)

    turno.diagnostico = turno.diagnostico.to_h.merge(NO_TURNO => identidade(campanha))
    new(turno)
  end

  def self.para_depois?(campanha) = campanha&.scheduled_at&.future? == true

  def self.identidade(campanha) = { 'tipo' => campanha.class.name, 'id' => campanha.id, 'publico' => publico_de(campanha) }

  def self.nome_de(campanha) = campanha.try(:title) || campanha.try(:name)

  def self.do_turno(turno) = (new(turno) if turno.diagnostico.to_h[NO_TURNO].present?)

  # O que decide quem recebe e que dá para trocar depois na tela de Campanhas.
  def self.publico_de(campanha) = [campanha.try(:inbox_id), campanha.try(:audience)].as_json

  def self.criada(conta, acao, dados, registro)
    case acao
    when 'POST campaigns' then conta.campaigns.find_by(display_id: registro)
    when 'POST whatsapp_api_campaigns' then conta.whatsapp_api_campaigns.find_by(id: registro)
    when 'POST email_campaigns/campaigns/:id/schedule' then ::EmailCampaign.find_by(account_id: conta.id, id: dados.dig('caminho', 'id'))
    when 'POST campaign_journey/campaigns' then da_jornada(conta, dados.dig('corpo', 'channel'), registro)
    end
  end
  private_class_method :criada

  # O e-mail nasce rascunho: não fica marcado.
  def self.da_jornada(conta, canal, registro)
    return if canal == ::CampaignJourney::EmailCampaignCreator::CHANNEL

    lista = canal == ::CampaignJourney::WhatsappApiCampaignCreator::CHANNEL ? conta.whatsapp_api_campaigns : conta.campaigns
    lista.find_by(id: registro)
  end
  private_class_method :da_jornada

  def initialize(turno)
    @turno = turno
  end

  # No formato do que o "Sim" fez (`PassoDoSim`): o mesmo cartão, com o "Cancelar campanha" no lugar do Desfazer.
  def para_tela
    { 'id' => @turno.pedido_id,
      'passos' => [{ 'acao' => @turno.acao['nome'], 'frase' => frase, 'ok' => true, 'detalhe' => para_quem }.compact],
      'campanha' => { 'situacao' => situacao, 'cancela' => cancela?, 'tela' => tela }.compact }
  end

  def frase
    return texto('marcada', nome: nome, dia: dia(hora), hora: hora_curta(hora)) if marcada?

    texto(cancelada_aqui? ? guardada['cancelada'] : situacao, nome: nome)
  end

  # Só cancela a que ainda dá para cancelar; a que já mudou, o cartão mostra como está.
  def cancelar
    return unless cancela?

    acao, numero = CANCELAR.fetch(guardada['tipo'])
    como = como_cancela
    ::Autonomia::Guide::Acoes.new(account: conta, user: dono)
                             .executar(acao, { descricao: texto('cancelar', nome: nome), caminho: { id: campanha[numero] } })
    remove_instance_variable(:@campanha)
    anotar_o_cancelamento(como) if %w[apagada cancelada].include?(situacao)
  rescue ::Autonomia::Guide::Acoes::Recusada
    nil
  end

  private

  def conta = @turno.conversa.account
  def dono = @turno.conversa.user
  def guardada = @turno.diagnostico[NO_TURNO]

  # nil: não está mais na conta. A do WhatsApp Oficial e a do SMS são apagadas ao cancelar.
  def campanha
    return @campanha if defined?(@campanha)

    @campanha = guardada['tipo'].constantize.find_by(account_id: conta.id, id: guardada['id'])
  end

  def situacao
    return 'apagada' if campanha.nil?

    estado = SITUACOES.fetch(campanha.try(:campaign_status) || campanha.status, 'sem_data')
    return estado unless estado == 'marcada'
    # A que passou para a caixa do site continua ativa e perde a data.
    return 'sem_data' if campanha.scheduled_at.nil?

    # A do WhatsApp Oficial parada pela plataforma também continua ativa.
    ::CampaignPause.open_for(campanha) ? 'pausada' : estado
  end

  def marcada? = situacao == 'marcada'
  def para_no_meio? = PARAM_NO_MEIO.include?(guardada['tipo']) || situacao == 'pausada'
  def cancela? = (marcada? || (para_no_meio? && %w[saindo pausada].include?(situacao))) && pode_cancelar?

  def tela
    return unless PARADAS.include?(situacao) && pode_cancelar?

    campanha.try(:ongoing?) ? 'campaigns_livechat_index' : TELAS[guardada['tipo']]
  end

  # Antes da hora, o envio não tinha como começar. Depois dela, ele pode ter começado junto com o toque.
  def como_cancela
    return 'cancelada_aqui' if marcada? && hora.future?

    para_no_meio? ? 'cancelada_no_meio' : 'cancelada_na_hora'
  end

  def cancelada_aqui? = guardada['cancelada'].present? && %w[apagada cancelada].include?(situacao)
  def pode_cancelar? = conta.account_users.find_by(user_id: dono&.id)&.permission_granted?(PODE_CANCELAR) == true
  def hora = campanha.scheduled_at.in_time_zone(::Crm::Timezone::Resolver.new(account: conta).zone_or_default)

  # Apagada, o nome vem do que a pessoa confirmou.
  def nome = self.class.nome_de(campanha) || nome_guardado

  # Quem recebe, contado agora: a etiqueta ganha e perde gente até a hora do envio. Nada se alguém trocou o público depois.
  def para_quem
    return unless marcada? && guardada['publico'] == self.class.publico_de(campanha)

    pessoas = ::Autonomia::Guide::Acoes.new(account: conta, user: dono)
                                       .descrever(@turno.acao['nome'], @turno.acao['dados'].with_indifferent_access).dig(:marcada, :pessoas)
    I18n.t('autonomia.guide.campanha.alcance', pessoas: pessoas) if pessoas
  rescue ::Autonomia::Guide::Acoes::Recusada
    nil
  end

  def nome_guardado = @turno.acao.dig('descricao', 'marcada', 'nome')

  def anotar_o_cancelamento(como)
    @turno.with_lock do
      @turno.diagnostico = @turno.diagnostico.merge(NO_TURNO => guardada.merge('cancelada' => como))
      @turno.update!(acao_resultado: frase)
    end
  end

  def texto(chave, **valores) = I18n.t("autonomia.guide.campanha.na_conta.#{chave}", **valores)
end
