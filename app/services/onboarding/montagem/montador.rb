# Monta de verdade o que a `Proposta` traz (#4087, termos 5.1 e 5.4): o funil com as etapas, as etiquetas, o horário e o
# agente, que nasce em rascunho e só atende depois de ligado no WhatsApp.
#
# Montar respeita o que a conta já tinha: funil, etiquetas e agente dela ficam como estão, e são eles que aparecem. O que o
# Guia fez leva a marca `primeiros_passos`. Com `antes` (a conta antes do pedido, `Atual`), é uma correção: só a parte que
# mudou é gravada, e o que a pessoa ajustou nas outras telas continua.
class Onboarding::Montagem::Montador
  MARCA = 'primeiros_passos'.freeze
  NOME_CURTO = 60
  FATOS = %i[ramo sobre].freeze

  Montado = Struct.new(:funil, :agente, keyword_init: true)

  # O funil e o agente que a conta tem hoje, para quem volta.
  def self.montado(account)
    funis = account.crm_pipelines.active.order(:position, :id)
    # O próprio Guia é um agente da conta, com `system_key`: ele não atende cliente.
    agentes = Autonomia::Agents::Agent.kept.where(account: account).where("config->>'system_key' IS NULL").order(:id)
    Montado.new(funil: funis.where("metadata ? '#{MARCA}'").first || funis.first,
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

  def initialize(account:, user:, empresa:, proposta:, antes: nil)
    @account = account
    @user = user
    @empresa = empresa.to_h.stringify_keys
    @proposta = proposta
    @antes = antes
    @ficha = Onboarding::Montagem::Ficha.new(account)
  end

  def perform
    ActiveRecord::Base.transaction do
      # Duas abas, ou a correção no meio da montagem: uma de cada vez.
      @account.lock!
      atual = self.class.montado(@account)
      funil(atual.funil)
      etiquetas
      agente(atual.agente)
    end
  end

  private

  # O que há fica como está? Na montagem, quando é da conta; na correção, quando o pedido não falou dele.
  def fica?(parte, da_conta)
    @antes ? @antes[parte] == @proposta[parte] : da_conta
  end

  def funil(atual)
    return if fica?('funil', atual && !atual.metadata.key?(MARCA))

    dados = @proposta['funil']
    atual ||= @account.crm_pipelines.new(created_by: @user, is_default: true, metadata: { MARCA => true })
    atual.update!(name: dados['nome'], counts_as_sale: dados['venda'])
    etapas(atual, dados['etapas'])
  end

  # A etapa que muda de nome continua sendo a mesma, com os clientes dela.
  def etapas(funil, novas)
    antigas = funil.stages.order(:position, :id).to_a
    de_antes = antigas.dup
    novas = com_as_em_uso(novas, antigas) if @antes
    novas.each_with_index do |nova, ordem|
      mesma = antigas.delete(mesma_etapa(antigas, nova)) || funil.stages.new(account: @account)
      gravar_etapa(mesma, nova, ordem, novas.size - 1, era_o_fim: mesma == de_antes.last)
    end
    sobras_do_funil(funil, antigas, de_antes)
  end

  def sobras_do_funil(funil, sobras, de_antes)
    ficam, saem = sobras.partition { |etapa| em_uso?(etapa) }
    entrar_pela_primeira(funil, @antes ? saem : de_antes, fora: sobras)
    saem.each(&:destroy!)
    antes_do_fim(funil, ficam) if ficam.any?
  end

  # Etapa só sai vazia. Na correção, a que tem cliente ou automação continua no lugar dela, mesmo que o pedido a tire:
  # depois das que vinham antes, ainda que entre outra no começo.
  def com_as_em_uso(novas, antigas)
    ids = novas.pluck('id')
    antigas.each_with_index.with_object(novas.dup) do |(etapa, ordem), lista|
      next if ids.include?(etapa.id) || !em_uso?(etapa)

      vinham_antes = antigas.first(ordem).map(&:id)
      anterior = lista.rindex { |nova| vinham_antes.include?(nova['id']) }
      lista.insert(anterior ? anterior + 1 : 0, Onboarding::Montagem::Atual.etapa_de(etapa))
    end
  end

  # Quem chega pela caixa entra na primeira: na correção, só se a etapa de entrada saiu; para outra empresa, sempre.
  def entrar_pela_primeira(funil, etapas, fora:)
    primeira = funil.stages.where.not(id: fora).order(:position, :id).first
    [Crm::PipelineInbox, Crm::InboxSetting, Crm::AgentBookingProfile].each do |quem|
      # Só troca o ponteiro, como o `Crm::PipelineStages::Destroyer`.
      quem.where(account: @account, default_stage: etapas).update_all(default_stage_id: primeira.id) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  # Montando para outra empresa, as etapas com cliente ficam logo antes do fim.
  def antes_do_fim(funil, ficam)
    *comeco, fim = funil.stages.where.not(id: ficam).order(:position, :id).to_a
    [*comeco, *ficam, fim].each_with_index { |etapa, ordem| etapa.update!(position: ordem) }
  end

  # A chance de fechar que a pessoa ajustou fica. A do fim é sempre 100, e quem deixou de ser o fim perde a dela.
  def gravar_etapa(etapa, nova, ordem, ultima, era_o_fim:)
    etapa.win_probability = 100 * ordem / ultima if etapa.new_record? || era_o_fim || ordem == ultima
    etapa.update!(name: nova['nome'], position: ordem, metadata: etapa.metadata.to_h.merge('ai_criteria' => nova['quando']))
  end

  # Na correção, pelo id que veio de `Atual`. Montando para outra empresa, aproveita as vazias que o Guia já tinha feito: o
  # cliente que está em "Orçamento" não vira "Fechou".
  def mesma_etapa(antigas, nova)
    @antes ? antigas.find { |etapa| etapa.id == nova['id'] } : antigas.find { |etapa| !em_uso?(etapa) }
  end

  def em_uso?(etapa)
    etapa.cards.exists? || etapa.stage_automations.exists?
  end

  # Etiqueta que a pessoa já tinha não muda nem sai, e quem já usa as próprias não ganha outras na montagem.
  def etiquetas
    criadas = @ficha.etiquetas_criadas
    return if fica?('etiquetas', @account.labels.where.not(id: criadas).exists?)

    novas = @proposta['etiquetas'].each_with_index.filter_map { |dados, ordem| etiqueta(dados, ordem, criadas) }
    sobras(criadas, novas).each(&:destroy!)
    @ficha.guardar_etiquetas(criadas & @account.labels.pluck(:id))
  end

  def etiqueta(dados, ordem, criadas)
    titulo = self.class.titulo(dados['nome'])
    return if titulo.nil?

    atual = @account.labels.find_by(title: titulo)
    if atual.nil?
      cores = Onboarding::Montagem::Proposta::CORES
      atual = @account.labels.create!(title: titulo, description: dados['quando'], show_on_sidebar: true, color: cores[ordem % cores.size])
      criadas << atual.id
    elsif criadas.include?(atual.id)
      atual.update!(description: dados['quando'])
    end
    atual
  end

  # Na correção, só as que estavam na lista dela; as que ela renomeou em outra tela não são sobra.
  def sobras(criadas, novas)
    lista = @account.labels.where(id: criadas - novas.map(&:id))
    lista = lista.where(title: @antes['etiquetas'].map { |dados| self.class.titulo(dados['nome']) }) if @antes
    lista.reject { |sobra| Onboarding::Montagem::EtiquetaEmUso.new(sobra).em_uso? }
  end

  def agente(atual)
    return corrigir_agente(atual) if @antes && atual
    return if atual && !atual.config.key?(MARCA)

    atual ||= Autonomia::Agents::Agent.new(
      account: @account, created_by: @user, agent_type: 'custom', mode: :manual, actuation: :external, status: :draft, enabled: false,
      config: { MARCA => true, 'with_knowledge' => false }, scaffold: Api::V1::Accounts::Autonomia::AgentsController::MANUAL_SCAFFOLD
    )
    atual.update!(name: @proposta['agente']['nome'], instruction: instrucao(@proposta))
  end

  # A instrução pode ter sido ajustada pela pessoa: troca só os trechos que o pedido mudou. O trecho que ela reescreveu fica,
  # e o novo entra no fim, valendo no lugar dele.
  def corrigir_agente(atual)
    novos = trechos(@proposta)
    texto = trechos(@antes).reduce(atual.instruction.to_s) do |instrucao, (qual, antes)|
      antes == novos[qual] ? instrucao : trocar(instrucao, qual, antes, novos[qual])
    end
    atual.update!(name: @proposta['agente']['nome'], instruction: texto)
  end

  def trocar(instrucao, qual, antes, depois)
    return trocar_fato(instrucao, antes, depois) if FATOS.include?(qual)
    return instrucao.sub(antes.to_s) { depois.to_s } if depois.blank? || (antes.present? && instrucao.include?(antes))

    acrescentar(instrucao, 'ajuste', depois)
  end

  # O ramo e o que ele sabe podem ter saído de um site: só entram entre colchetes, onde nada é ordem. Cada um é uma linha
  # inteira: "- Loja" não é o começo de "- Loja de pneus".
  def trocar_fato(instrucao, antes, depois)
    linhas = instrucao.lines
    onde = antes && linhas.index { |linha| linha.strip == antes }
    if onde && (depois.blank? || entre_colchetes?(linhas, onde))
      linhas[onde] = depois && "#{depois}\n"
      return linhas.join
    end

    depois.blank? ? instrucao : acrescentar(instrucao, 'ajuste_dado', depois)
  end

  def acrescentar(instrucao, como, trecho)
    "#{instrucao.chomp}\n#{I18n.t("onboarding.montagem.#{como}", trecho: trecho.chomp)}\n"
  end

  def entre_colchetes?(linhas, onde)
    ate = linhas[0...onde].join
    resto = linhas[(onde + 1)..].join
    abre = ate.rindex('[')
    fecha = resto.index(']')
    return false if abre.nil? || fecha.nil?

    ate.index(']', abre).nil? && resto[0...fecha].exclude?('[')
  end

  # Quem ele é, o que sabe e o horário, como estão escritos na instrução.
  def trechos(proposta)
    fatos = { ramo: proposta['ramo'], sobre: proposta['agente']['sobre'] }.transform_values { |texto| "- #{fato(texto)}" if fato(texto).present? }
    { quem: instrucao(proposta).lines.first, **fatos, horario: Onboarding::Montagem::Horario.new(proposta['horario']).por_extenso }
  end

  def instrucao(proposta)
    fatos = [proposta['ramo'], proposta['agente']['sobre'], [@empresa['cidade'], @empresa['uf']].compact_blank.join(', '),
             @empresa['site']].compact_blank
    I18n.t('onboarding.montagem.instrucao', agente: fato(proposta['agente']['nome']), empresa: nome_na_instrucao,
                                            fatos: fatos.map { |texto| "- #{fato(texto)}" }.join("\n"),
                                            horario: Onboarding::Montagem::Horario.new(proposta['horario']).por_extenso)
  end

  # Uma linha e sem colchetes: o que vem de um site não fecha o bloco de dados da instrução.
  def fato(texto)
    texto.to_s.delete('[]').squish
  end

  # O nome fica fora do bloco de dados, e o título de um site pode ser uma frase inteira.
  def nome_na_instrucao
    nome = fato(@empresa['nome'])
    nome.present? && nome.length <= NOME_CURTO ? nome : fato(@account.name)
  end
end
