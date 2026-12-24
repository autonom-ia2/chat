# Por que a IA do Guia não respondeu, quando a pessoa consegue resolver (#4082, termo 1.6): acabou o crédito na OpenAI, a
# OpenAI não aceita mais a chave da conta, ou a conta está sem chave. Outra falha não tem motivo aqui: segue o caminho de
# sempre.
module Autonomia::Guide::MotivoDaIa
  SEM_CREDITO = 'ia_sem_credito'.freeze
  CHAVE_INVALIDA = 'ia_chave_invalida'.freeze
  SEM_CHAVE = 'ia_sem_chave'.freeze
  TODOS = [SEM_CREDITO, CHAVE_INVALIDA, SEM_CHAVE].freeze

  LINK_DO_CREDITO = 'https://platform.openai.com/settings/organization/billing/overview'.freeze
  # A chave que coloca ou troca a IA da conta (a mesma da tela).
  QUEM_RESOLVE = 'integration_manage'.freeze
  TELA_DA_IA = { route_name: 'settings_applications_integration', params: { 'integration_id' => 'crm_kanban_ai' },
                 highlight: nil }.freeze

  module_function

  # O erro da resposta (`ResponsesClient::Error`) ou o do preparo do manual (`EmbeddingError`).
  def do_erro(erro)
    case erro
    when ::Crm::Ai::ResponsesClient::Error then da_resposta(erro)
    when ::Autonomia::Agents::EmbeddingService::EmbeddingError then do_embedding(erro)
    end
  end

  # A IA respondeu, e o texto não serviu: fora do formato, cortado ou vazio. Só para o diagnóstico; nil nas outras falhas.
  def do_texto(erro)
    return 'resposta_fora_do_formato' if erro.is_a?(JSON::ParserError)
    return unless erro.message == 'empty_response'

    erro.incomplete_reason ? 'resposta_cortada' : 'resposta_vazia'
  end

  # O preparo do manual falhou por algo que a conta resolve? Com a chave da instalação, não: quem resolve somos nós.
  def do_preparo(erro, account)
    motivo = do_erro(erro)
    motivo if da_conta?(motivo, account)
  end

  # A conta tem os agentes de IA, mas nenhuma chave.
  def sem_chave(account)
    SEM_CHAVE if ::Autonomia::Agents::Config.enabled?(account) && credencial(account).blank?
  end

  # O que o Guia diz e a tela aonde leva: { text:, navigation: }. Nil quando a chave é a da instalação: a pessoa não tem
  # o que fazer.
  def resposta(motivo, account:, account_user:)
    return unless da_conta?(motivo, account)

    resolve = account_user.present? && account_user.permission_granted?(QUEM_RESOLVE)
    { text: I18n.t("autonomia.guide.#{motivo}.#{resolve ? 'resolve' : 'avisar'}", link: LINK_DO_CREDITO),
      navigation: (tela_da_ia if resolve && motivo != SEM_CREDITO) }
  end

  def da_conta?(motivo, account)
    return true if motivo == SEM_CHAVE

    TODOS.include?(motivo) && credencial(account)&.dig(:source) == :hook
  end

  def da_resposta(erro)
    return SEM_CREDITO if erro.sem_credito?

    CHAVE_INVALIDA if erro.status.to_i == 401
  end

  def do_embedding(erro)
    return SEM_CREDITO if erro.message == ::Autonomia::Agents::EmbeddingService::SEM_CREDITO

    CHAVE_INVALIDA if erro.cause.is_a?(RubyLLM::UnauthorizedError)
  end

  def tela_da_ia
    TELA_DA_IA.merge(rotulo: I18n.t('autonomia.guide.conectar_ia'))
  end

  def credencial(account)
    ::Crm::Ai::CredentialResolver.new(account: account).resolve
  end
end
