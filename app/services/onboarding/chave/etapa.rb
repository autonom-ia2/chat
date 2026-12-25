# A última etapa dos Primeiros passos (#4087, termo 5.9): o agente já respondeu ao teste com a nossa chave, e para atender
# todos os clientes falta a da pessoa. Ela cola, a plataforma confere, guarda e liga o agente, sem outro toque.
#
# Sem crédito, a chave fica guardada e o agente liga quando o crédito entrar, com a tela aberta ou não
# (`Onboarding::ConferirChaveJob`). O que falta mora em `accounts.internal_attributes`, que nenhuma API da conta grava:
#   caixa_id, agente_id: quem ela pediu para ligar, e onde (sem eles, a chave é para o teste continuar)
#   falta:    por que a chave guardada ainda não serve; desde: quando
#   espera:   a chave guardada (o resumo dela) que ainda não assumiu. Até ela servir, a conta segue com a nossa.
class Onboarding::Chave::Etapa
  MARCA = 'agente_espera_chave'.freeze
  APP = 'crm_kanban_ai'.freeze
  # A chave é da OpenAI: não vai para o endereço que uma integração antiga da conta tenha deixado.
  OPENAI = 'https://api.openai.com'.freeze
  Conferencia = Onboarding::Chave::Conferencia

  # A chave que esta etapa guardou e ainda não serve? Trocada por outra em Configurações, vale a de lá.
  def self.em_espera?(account, chave)
    guardada = account.internal_attributes.to_h.dig(MARCA, 'espera')
    guardada.present? && guardada == resumo(chave)
  end

  def self.resumo(chave)
    OpenSSL::Digest::SHA256.hexdigest(chave)
  end

  def initialize(account)
    @account = account
  end

  def espera
    return unless @account.feature_enabled?(Onboarding::Montagem::NaFila::FLAG)

    marca
  end

  # Desde quando a chave guardada espera, mesmo com a flag desligada.
  def desde
    marca&.dig('desde')
  end

  # Com a flag desligada ainda há o que o job resolver? A chave que não assumiu segura a conta na nossa, e a que a conta
  # desligou encerra o pedido.
  def pendente?
    dela = da_conta
    dela.nil? || self.class.em_espera?(@account, dela[:api_key])
  end

  # Ela tocou em "Ligar para todos" e a conta ainda não tem a chave dela.
  def esperar!(inbox, agente)
    gravar { |atual| atual.to_h.merge('caixa_id' => inbox.id, 'agente_id' => agente.id) }
  end

  # A tela desta caixa é a da chave? -> nil, ou o que falta. A chave que ela guardou por outra tela também vale: a tela confere.
  def na_caixa(inbox)
    atual = espera
    return if atual.nil? || [nil, inbox.id].exclude?(atual['caixa_id'])

    { situacao: 'chave', falta: atual['falta'] || (Conferencia::SEM_RESPOSTA if da_conta), limite: atual['caixa_id'].nil? }
  end

  # -> `Conferencia`: certa, errada, sem_credito ou sem_resposta.
  def receber(colada)
    chave = colada.to_s.strip
    return Conferencia::ERRADA unless chave.ascii_only? && chave.split.one?

    credencial = { api_key: chave, api_base: OPENAI, source: :hook }
    resultado = Conferencia.de(credencial)
    return resultado if resultado == Conferencia::ERRADA

    guardar!(chave)
    seguir_se_e_ela(resultado, credencial)
  rescue ActiveRecord::RecordInvalid
    Conferencia::ERRADA
  end

  # A chave que já está guardada: o crédito entrou? `sozinho`: não há ninguém na tela para tocar em ligar de novo.
  def conferir(sozinho: false)
    credencial = da_conta
    if credencial.nil?
      # A conta desligou a integração na espera: o pedido acaba junto, e outra chave no futuro não liga o agente sozinha.
      gravar { |atual| atual if da_conta } if sozinho
      return Conferencia::ERRADA
    end

    seguir_se_e_ela(Conferencia.de(credencial), credencial, sozinho: sozinho)
  end

  private

  def marca
    @account.internal_attributes.to_h[MARCA]
  end

  def credenciais
    Crm::Ai::CredentialResolver.new(account: @account)
  end

  # A que está guardada, sirva ou não.
  def da_conta
    credenciais.da_conta
  end

  # Quem usava a nossa segue com ela até a conferência dizer que esta serve (`seguir`).
  def guardar!(chave)
    nossa = credenciais.resolve&.dig(:source) == :system
    antes = da_conta
    guardada = @account.hooks.account_hooks.find_or_initialize_by(app_id: APP)
    @account.transaction do
      guardada.update!(status: :enabled, settings: { 'api_key' => chave, 'enabled' => true })
      gravar do |atual|
        # Relida com a conta travada: outra aba pode ter acabado de guardar a que esta substitui.
        nossa ||= antes.present? && self.class.em_espera?(@account, antes[:api_key])
        atual.to_h.merge('espera' => (self.class.resumo(chave) if nossa)).compact.presence
      end
    end
  end

  # Ela colou outra enquanto esta era conferida, na mesma aba ou em outra: vale a conferência da nova.
  def seguir_se_e_ela(resultado, credencial, sozinho: false)
    return Conferencia::SEM_RESPOSTA if da_conta != credencial

    seguir(resultado, credencial, sozinho: sozinho)
  end

  def seguir(resultado, credencial, sozinho: false)
    case resultado
    when Conferencia::CERTA then return Conferencia::SEM_RESPOSTA unless assumir(credencial, sozinho)
    when Conferencia::ERRADA then pedir_outra(credencial)
    else esperar_a_chave(resultado, credencial)
    end
    resultado
  end

  # A dela passa a valer, e só então o agente liga. Trocada por outra, ele não liga: atenderia com a nossa. -> assumiu?
  def assumir(credencial, sozinho)
    return false unless gravar(credencial) { |atual| atual&.except('espera') }

    # Não ligou e ela está na tela: o botão volta para ela. Sozinho, ou com a flag desligada, o pedido fica e o job tenta de
    # novo.
    gravar(credencial) { nil } if espera && (ligou? || !sozinho)
    true
  end

  # A chave guardada não serve, e a tela pede outra (a marca vazia também vale). Com a nossa em uso, o job segue conferindo: a
  # recusa pode ser passageira.
  def pedir_outra(credencial)
    gravar(credencial) { |atual| atual&.slice('caixa_id', 'agente_id', *(%w[espera desde] if atual['espera'])) }
  end

  def ligou?
    caixa_id, agente_id = espera.to_h.values_at('caixa_id', 'agente_id')
    return true if caixa_id.nil?

    inbox = @account.inboxes.find_by(id: caixa_id)
    agente = Autonomia::Agents::Agent.kept.find_by(id: agente_id, account_id: @account.id)
    # A caixa ou o agente que ela pediu não existe mais.
    return true if inbox.nil? || agente.nil?

    motivo = Autonomia::Agents::Teste.new(@account).ligar!(inbox, agent: agente)
    Rails.logger.warn("[onboarding][chave] não ligou account=#{@account.id} motivo=#{motivo}") if motivo
    motivo.nil?
  end

  # Já esperava? O job de antes segue conferindo.
  def esperar_a_chave(falta, credencial)
    job = Onboarding::ConferirChaveJob
    ja_esperava = desde
    comeco = ja_esperava || Time.current.to_f
    gravar(credencial) { |atual| atual.to_h.merge('falta' => falta, 'desde' => comeco) }
    job.set(wait: job::PERTO).perform_later(@account.id, comeco) unless ja_esperava
  end

  # `credencial`: a que foi conferida. Trocada nesse meio-tempo, o resultado é da antiga e não mexe na espera da nova.
  # -> valeu?
  def gravar(credencial = nil)
    @account.with_lock('FOR NO KEY UPDATE') do
      next false if credencial && da_conta != credencial

      internos = @account.internal_attributes.to_h
      nova = yield(internos[MARCA])
      @account.update!(internal_attributes: nova ? internos.merge(MARCA => nova) : internos.except(MARCA)) if nova != internos[MARCA]
      true
    end
  end
end
