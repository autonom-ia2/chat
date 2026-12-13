require 'csv'

# #3719 PR 5b (decisão 7): a cobrança do mês, para o super admin conferir e cobrar. Uma linha por plano com aceite que
# vale no mês escolhido, lida do registro de aceites (`Autonomia::AceiteDeAgente`): a última linha de cada conta e
# agente gravada até o fim do mês.
#
# - ACEITOU e cobra a partir de um dia até o fim do mês: PAGANDO (mês cheio a partir desse dia, decisão 13);
# - ACEITOU e cobra só depois do fim do mês: NOS DIAS GRÁTIS COM ACEITE (o que entra no mês seguinte);
# - PAROU vindo de "pagando" e atende até um dia deste mês ou depois: PARADA (o mês já pago, depois pausa).
#
# A cobrar no mês: o dia do ciclo (o dia de `cobra_desde`, mês a mês, decisão 13) que cai dentro do mês. A parada só
# conta quando esse dia vem antes do fim do que ela atende; os dias grátis com aceite nunca contam.
#
# A Cotação com o OK dado e a senha do Aggilizador recusada (#3807, decisão 13): a cobrança começa no dia em que o
# agente voltou a cotar (`Insurance::SenhaRecusada.cobra_desde`), e o aceite gravado fica como está. Enquanto a senha
# segue recusada, ou no mês que a espera cobriu inteiro, a linha aparece AGUARDANDO, sem valor.
#
# A Cotação bloqueada (#3719 PR 3a) aparece como BLOQUEADA, sem valor: nada se cobra do dia do bloqueio em diante.
# O ciclo que venceu antes do bloqueio continua a cobrar (não se estorna).
#
# Fica de fora quem não paga no mês: a conta liberada, o preço 0, quem parou nos dias grátis e quem já estava em
# pausa o mês inteiro. Os dias e o mês são do calendário de São Paulo (o fuso padrão das contas).
class Autonomia::PlanosDeAgente::CobrancaDoMes
  PAGANDO = 'pagando'.freeze
  PARADA = 'parada'.freeze
  GRATIS_COM_ACEITE = 'gratis_com_aceite'.freeze
  BLOQUEADA = 'bloqueada'.freeze
  AGUARDANDO = 'aguardando_conexao'.freeze
  SITUACOES = [PAGANDO, PARADA, GRATIS_COM_ACEITE, AGUARDANDO, BLOQUEADA].freeze
  FUSO = 'America/Sao_Paulo'.freeze
  I18N = 'super_admin.cobranca_do_mes'.freeze

  Linha = Data.define(:account_id, :account, :agente, :preco_mensal_centavos, :moeda, :situacao, :cobra_desde,
                      :aceito_por, :aceito_em, :atende_ate, :dia_da_cobranca) do
    def cobrar_no_mes? = !dia_da_cobranca.nil?

    def a_cobrar_centavos = cobrar_no_mes? ? preco_mensal_centavos : 0
  end
  # Por agente: o que se cobra no mês (centavos e contas) e quantas contas ficam sem cobrança nele, por situação.
  Total = Data.define(:a_cobrar_centavos, :a_cobrar_contas, :sem_cobranca)

  # -> o primeiro dia do mês pedido (`2026-12`); fora desse formato, o mês de hoje.
  def self.mes(texto)
    Date.strptime(texto.to_s, '%Y-%m')
  rescue Date::Error
    hoje.beginning_of_month
  end

  def self.hoje
    Time.current.in_time_zone(FUSO).to_date
  end

  attr_reader :inicio, :fim

  def initialize(mes)
    @inicio = mes.beginning_of_month
    @fim = mes.end_of_month
  end

  def linhas
    @linhas ||= ultimos_registros.filter_map { |registros| linha(registros) }
                                 .sort_by { |linha| [linha.agente, linha.account&.name.to_s.downcase, linha.account_id] }
  end

  # -> { agente => Total }. `sem_cobranca`: { situacao => contas } das linhas que não cobram no mês.
  def totais
    linhas.group_by(&:agente).transform_values do |do_agente|
      cobradas, sem = do_agente.partition(&:cobrar_no_mes?)
      Total.new(a_cobrar_centavos: cobradas.sum(&:preco_mensal_centavos), a_cobrar_contas: cobradas.size,
                sem_cobranca: sem.group_by(&:situacao).transform_values(&:size))
    end
  end

  # As mesmas colunas da página, no jeito do Brasil: ";" entre colunas, vírgula nos centavos e o BOM para o Excel
  # abrir os acentos. Nome de conta e de pessoa vêm do cliente: começando por = + - @, ganham um ' na frente para o
  # Excel não rodar como fórmula.
  def csv
    planilha = CSV.generate(col_sep: ';') do |csv|
      csv << %w[conta id_da_conta agente preco_por_mes a_cobrar_no_mes cobra_desde aceito_por aceito_em situacao atende_ate]
             .map { |c| t("csv.#{c}") }
      linhas.each { |linha| csv << colunas(linha) }
    end
    "\uFEFF#{planilha}"
  end

  # O nome que a página Preços dos agentes mostra.
  def self.nome_do_agente(agente)
    I18n.t("super_admin.precos_dos_agentes.agentes.#{agente}", default: agente.to_s.humanize)
  end

  def self.centavos_em_reais(centavos)
    format('%<reais>d,%<centavos>02d', reais: centavos / 100, centavos: centavos % 100)
  end

  private

  def colunas(linha)
    [texto_seguro(linha.account&.name || t('conta_apagada')), linha.account_id, self.class.nome_do_agente(linha.agente),
     self.class.centavos_em_reais(linha.preco_mensal_centavos), self.class.centavos_em_reais(linha.a_cobrar_centavos),
     data(linha.cobra_desde), texto_seguro(linha.aceito_por),
     linha.aceito_em&.in_time_zone(FUSO)&.strftime('%d/%m/%Y %H:%M'),
     t("situacoes.#{linha.situacao}"), data(linha.atende_ate)]
  end

  def data(dia)
    dia&.strftime('%d/%m/%Y')
  end

  def texto_seguro(texto)
    texto.to_s.start_with?('=', '+', '-', '@') ? "'#{texto}" : texto
  end

  def t(chave, **opcoes)
    I18n.t("#{I18N}.#{chave}", **opcoes)
  end

  # O registro de cada conta e agente até o fim do mês, em ordem de gravação.
  def ultimos_registros
    corte = Time.find_zone(FUSO).local(fim.year, fim.month, fim.day).end_of_day
    registros = Autonomia::AceiteDeAgente.where(created_at: ..corte).ordem_de_gravacao.includes(:account, :plano).to_a
    registros.group_by { |registro| [registro.account_id, registro.agente] }.values
  end

  def linha(registros)
    ultima = registros.last
    aceite = registros.reverse.find(&:aceitou?)
    return if aceite.nil? || sem_cobranca?(ultima)

    dia, bloqueada = com_o_bloqueio(ultima, dia_da_cobranca(registros))
    situacao = situacao_de(ultima, dia, aguardando?(ultima))
    return if situacao.nil?

    situacao = BLOQUEADA if bloqueada

    Linha.new(account_id: ultima.account_id, account: ultima.account, agente: ultima.agente,
              preco_mensal_centavos: aceite.preco_mensal_centavos, moeda: aceite.moeda, situacao: situacao,
              cobra_desde: cobra_desde_efetivo(Autonomia::AceiteDeAgente.origem_do_ciclo(registros)),
              aceito_por: aceite.quem, aceito_em: aceite.created_at,
              atende_ate: (ultima.atende_ate if ultima.parou?), dia_da_cobranca: dia)
  end

  # O dia cobrado neste mês, olhando cada aceite até a parada que o seguiu: desfazer uma parada grava um aceite novo
  # que só cobra no ciclo seguinte, e o ciclo que já corria (do aceite anterior) continua devido.
  def dia_da_cobranca(registros)
    registros.each_with_index.filter_map do |registro, indice|
      next unless registro.aceitou?

      parada = registros[indice + 1]&.then { |seguinte| seguinte if seguinte.parou? }
      dia_do_ciclo(cobra_desde_efetivo(registro, parada&.created_at), parada&.atende_ate)
    end.min
  end

  # O dia do ciclo que cai neste mês (`cobra_desde` mês a mês; `>>` leva o dia 31 ao último dia do mês curto), se ele
  # já é cobrado: não antes de `cobra_desde` e, havendo parada, até o último dia que ela atende.
  def dia_do_ciclo(cobra_desde, atende_ate)
    return if cobra_desde.nil?

    meses = ((inicio.year * 12) + inicio.month) - ((cobra_desde.year * 12) + cobra_desde.month)
    return if meses.negative?

    dia = cobra_desde >> meses
    dia unless atende_ate && dia > atende_ate
  end

  # Aceite que cobra no mês (inclusive pelo ciclo de antes de desfazer uma parada): PAGANDO.
  def situacao_de(ultima, dia, aguardando)
    if ultima.aceitou?
      return PAGANDO if dia

      aguardando ? AGUARDANDO : GRATIS_COM_ACEITE
    elsif ultima.de_onde == 'pagando' && ultima.atende_ate >= inicio
      PARADA
    end
  end

  # #3807: o aceite que cobraria até o fim do mês, mas espera a senha do Aggilizador voltar (ainda, ou até depois do
  # fim do mês).
  def aguardando?(ultima)
    return false unless ultima.aceitou? && ultima.cobra_desde <= fim

    efetivo = cobra_desde_efetivo(ultima)
    efetivo.nil? || efetivo > fim
  end

  # O primeiro dia cobrado de fato por um aceite: na Cotação, depois que a senha recusada voltou (#3807).
  # `parado_em`: a hora da parada que seguiu o aceite. Parado enquanto esperava, a volta depois dela não cobra.
  def cobra_desde_efetivo(aceite, parado_em = nil)
    return aceite.cobra_desde unless aceite.agente == Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO && aceite.account

    @efetivos ||= {}
    @efetivos.fetch([aceite.id, parado_em]) do
      @efetivos[[aceite.id, parado_em]] = Autonomia::Insurance::SenhaRecusada.cobra_desde(
        aceite.account, aceite.cobra_desde, conexao: conexoes_da_cotacao[aceite.account_id], ate: parado_em
      )
    end
  end

  # As conexões do Aggilizador das contas da Cotação numa consulta só, não uma por aceite.
  def conexoes_da_cotacao
    @conexoes_da_cotacao ||= begin
      contas = Autonomia::AceiteDeAgente.where(agente: Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO).select(:account_id)
      Autonomia::Insurance::Connection.where(account_id: contas).index_by(&:account_id)
    end
  end

  # A conta liberada (no plano, ou pela marca do super admin: a dos contratados e a da Cotação) e o preço 0 não pagam.
  def sem_cobranca?(ultima)
    return true if ultima.preco_mensal_centavos.zero?
    return true if ultima.plano&.liberado?

    ultima.account.present? && Autonomia::Agents::Contratados::Gratis.liberado?(ultima.account, ultima.agente, nil)
  end

  # -> [o dia da cobrança no mês, se a linha aparece bloqueada]. O ciclo que venceu antes do bloqueio fica a cobrar; o
  # resto do mês e os seguintes aparecem bloqueados, sem valor.
  def com_o_bloqueio(ultima, dia)
    bloqueios = bloqueios_da_cotacao(ultima)
    return [dia, false] if bloqueios.empty? || (dia && bloqueios.none? { |dias| dias.cover?(dia) })

    [nil, true]
  end

  # #3719 PR 3a: a Cotação bloqueada pelo super admin não cobra o ciclo que cai do dia de um bloqueio até a véspera do
  # desbloqueio (frase do Rodrigo: "(a). sim para as duas..."). O ciclo devido antes fica como está (não se estorna).
  # -> os dias de cada bloqueio que toca o mês (calendário de São Paulo).
  def bloqueios_da_cotacao(ultima)
    return [] unless ultima.agente == Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO && ultima.account

    Autonomia::Insurance::Config.periodos_bloqueados(ultima.account)
                                .map { |comeco, ate| dia_em_sao_paulo(comeco)...(ate && dia_em_sao_paulo(ate)) }
                                .select { |dias| dias.overlaps?(inicio..fim) }
  end

  def dia_em_sao_paulo(momento)
    momento.in_time_zone(FUSO).to_date
  end
end
