# Monta de verdade o que a `Proposta` traz (#4087, termos 5.1 e 5.4): o funil com as etapas, as etiquetas, o horário e o
# agente, que nasce em rascunho e só atende depois de ligado no WhatsApp.
#
# Montar de novo muda o que ele montou, sem repetir nada: é assim que a correção da pessoa entra na hora. O que ele fez
# leva a marca `primeiros_passos`; funil e agente que a conta já tinha ficam como estão, e são eles que aparecem.
class Onboarding::Montagem::Montador
  MARCA = 'primeiros_passos'.freeze

  Montado = Struct.new(:funil, :etiquetas, :agente, keyword_init: true)

  # O funil, as etiquetas e o agente que a conta tem hoje, para quem volta.
  def self.montado(account)
    funis = account.crm_pipelines.active.order(:position, :id)
    # O próprio Guia é um agente da conta, com `system_key`: ele não atende cliente.
    agentes = Autonomia::Agents::Agent.kept.where(account: account).where("config->>'system_key' IS NULL").order(:id)
    Montado.new(funil: funis.where("metadata ? '#{MARCA}'").first || funis.first,
                etiquetas: account.labels.to_a,
                agente: agentes.where("config ? '#{MARCA}'").first || agentes.first)
  end

  # O título de etiqueta não tem espaço nem sinal: "Pneu novo" vira "pneu-novo". nil quando não sobra nome.
  def self.titulo(nome)
    limpo = nome.to_s.downcase.squish.tr(' ', '-').each_char.select { |sinal| letra?(sinal) || sinal == '-' }.join
    limpo.length > 1 && !limpo.start_with?('-') ? limpo : nil
  end

  def self.letra?(sinal)
    sinal.upcase != sinal.downcase || ('0'..'9').cover?(sinal)
  end
  private_class_method :letra?

  def initialize(account:, user:, empresa:, proposta:)
    @account = account
    @user = user
    @empresa = empresa.to_h.stringify_keys
    @proposta = proposta
    @ficha = Onboarding::Montagem::Ficha.new(account)
  end

  def perform
    ActiveRecord::Base.transaction do
      # Duas abas, ou a correção no meio da montagem: uma de cada vez.
      @account.lock!
      atual = self.class.montado(@account)
      Montado.new(funil: funil(atual.funil), etiquetas: etiquetas, agente: agente(atual.agente))
    end
  end

  private

  def funil(atual)
    return atual if atual && !atual.metadata.key?(MARCA)

    dados = @proposta['funil']
    atual ||= @account.crm_pipelines.new(created_by: @user, is_default: true, metadata: { MARCA => true })
    atual.update!(name: dados['nome'], counts_as_sale: dados['venda'])
    etapas(atual, dados['etapas'])
    atual
  end

  # Pela ordem: a etapa que muda de nome continua sendo a mesma, com os clientes dela. A que sobra só sai vazia.
  def etapas(funil, novas)
    antigas = funil.stages.order(:position, :id).to_a
    novas.each_with_index do |nova, ordem|
      etapa = antigas[ordem] || funil.stages.new(account: @account)
      etapa.update!(name: nova['nome'], position: ordem, win_probability: 100 * ordem / (novas.size - 1),
                    metadata: etapa.metadata.to_h.merge('ai_criteria' => nova['quando']))
    end
    antigas.drop(novas.size).reject { |etapa| etapa.cards.exists? }.each(&:destroy!)
    funil.stages.reset
  end

  # Etiqueta que a pessoa já tinha não muda nem sai.
  def etiquetas
    criadas = @ficha.etiquetas_criadas
    novas = @proposta['etiquetas'].each_with_index.filter_map { |dados, ordem| etiqueta(dados, ordem, criadas) }.uniq
    @account.labels.where(id: criadas - novas.map(&:id)).find_each { |sobra| sobra.destroy! unless sobra.conversations.exists? }
    @ficha.guardar_etiquetas(criadas & @account.labels.pluck(:id))
    novas
  end

  def etiqueta(dados, ordem, criadas)
    titulo = self.class.titulo(dados['nome'])
    return if titulo.nil?

    @account.labels.find_by(title: titulo) ||
      @account.labels.create!(title: titulo, description: dados['quando'], show_on_sidebar: true,
                              color: Onboarding::Montagem::Proposta::CORES[ordem]).tap { |nova| criadas << nova.id }
  end

  def agente(atual)
    return atual if atual && !atual.config.key?(MARCA)

    atual ||= Autonomia::Agents::Agent.new(
      account: @account, created_by: @user, agent_type: 'custom', mode: :manual, actuation: :external, status: :draft, enabled: false,
      config: { MARCA => true, 'with_knowledge' => false }, scaffold: Api::V1::Accounts::Autonomia::AgentsController::MANUAL_SCAFFOLD
    )
    atual.update!(name: @proposta['agente']['nome'], instruction: instrucao)
    atual
  end

  def instrucao
    fatos = [@proposta['ramo'], @proposta['agente']['sobre'], [@empresa['cidade'], @empresa['uf']].compact_blank.join(', '),
             @empresa['site']].compact_blank
    I18n.t('onboarding.montagem.instrucao', agente: @proposta['agente']['nome'], empresa: @empresa['nome'].presence || @account.name,
                                            fatos: fatos.map { |fato| "- #{fato}" }.join("\n"),
                                            horario: Onboarding::Montagem::Horario.new(@proposta['horario']).por_extenso)
  end
end
