# Quem recebe o lembrete da renovação agora (#4143), do seguro que acaba antes para o que acaba depois. Uma Vez por
# cliente, com os seguros dele que acabam no mesmo dia: vão numa mensagem só.
#
# Entra o seguro que:
# - acaba nos próximos 30 dias e ainda espera renovação: não foi cancelado, ninguém disse que renovou ou que não renovou, e
#   ninguém tirou a renovação do quadro. O de outra corretora, só com o lembrete aceito;
# - é de quem se pode avisar: tem telefone, não pediu para não receber e não está bloqueado. O que chegou a esta ficha só
#   pelo e-mail fica de fora: pode ser de outra pessoa (Carteira::SoPeloEmail);
# - chegou a 30, 15 ou 7 dias do fim com o lembrete já ligado e o seguro já na carteira. O que passou antes disso não sai
#   atrasado: a conta que liga hoje, ou que acaba de trazer a planilha, não dispara tudo de uma vez;
# - ainda não teve este lembrete, e o último foi há ESPACO ou mais;
# - não teve resposta: qualquer mensagem do cliente depois do último lembrete deste seguro que chegou a ele para os próximos;
# - não tem uma apólice nova já guardada que ninguém ligou a ele (o mesmo cliente, tipo e item, com a vigência emendada).
# Quem já recebeu um lembrete hoje fica para amanhã.
#
# `nesta_semana`: quantos seguros ainda chegam a um desses momentos de hoje até daqui a SEMANA dias, com a mesma régua.
class Carteira::Renovacao::AvisoAoCliente::Destinatarios
  Aviso = Carteira::Renovacao::AvisoAoCliente
  Ligar = Carteira::Renovacao::Ligar
  Vez = Data.define(:contact_id, :marco, :apolices)
  ESPACO = 5.days
  SEMANA = 7
  SEM_DESFECHO = { cancelado_em: nil, renovado_em: nil, nao_renovou_em: nil, renovacao_card_removido_em: nil }.freeze

  # contact_id: só este cliente, para conferir de novo na hora de mandar.
  def initialize(config, contact_id: nil)
    @config = config
    @account = config.account
    @contact_id = contact_id
    @fuso = Aviso.fuso(@account)
    @hoje = Carteira::Selo.hoje(@account)
  end

  def call
    devidos = abertas.select { |apolice| marco(apolice.fim_vigencia) && devido?(apolice) }.group_by(&:contact_id).except(*avisados_hoje)
    devidos.map { |contact_id, apolices| vez(contact_id, apolices) }.sort_by { |vez| [vez.apolices.first.fim_vigencia, vez.contact_id] }
  end

  def nesta_semana
    abertas.count do |apolice|
      momento = momento_da_semana(apolice)
      momento && !teve?(apolice, momento) && !respondeu?(apolice) && !tem_apolice_nova?(apolice)
    end
  end

  private

  def momento_da_semana(apolice)
    dias = (apolice.fim_vigencia - @hoje).to_i
    Aviso::MARCOS.keys.find { |momento| (momento...(momento + SEMANA)).cover?(dias) }
  end

  def vez(contact_id, apolices)
    fim = apolices.map(&:fim_vigencia).min
    Vez.new(contact_id: contact_id, marco: marco(fim), apolices: apolices.select { |apolice| apolice.fim_vigencia == fim })
  end

  def abertas
    @abertas ||= begin
      ultimo = @hoje + Aviso::MARCOS.keys.max + SEMANA - 1
      proximos = Carteira::Apolice.where(account_id: @account.id, fim_vigencia: (@hoje + 1)..ultimo)
                                  .where(SEM_DESFECHO).where(Carteira::Renovacao::EntramHoje::COM_LEMBRETE_SE_DE_FORA)
                                  .where(contact_id: alcancaveis.select(:id))
      Carteira::SoPeloEmail.fora_dos(proximos).order(:fim_vigencia, :id).to_a
    end
  end

  def alcancaveis
    clientes = @account.contacts.campaign_reachable.where.not(phone_number: [nil, ''])
    @contact_id ? clientes.where(id: @contact_id) : clientes
  end

  def devido?(apolice)
    chegou_a_hora?(apolice) && !ja_teve?(apolice) && !respondeu?(apolice) && !tem_apolice_nova?(apolice)
  end

  def marco(fim)
    Aviso.marco((fim - @hoje).to_i)
  end

  def chegou_a_hora?(apolice)
    desde = [@config.aviso_ligado_em, apolice.created_at, (apolice.lembrete_aceito_em if apolice.de_fora)].compact.max
    apolice.fim_vigencia - marco(apolice.fim_vigencia) >= desde.in_time_zone(@fuso).to_date
  end

  def ja_teve?(apolice)
    teve?(apolice, marco(apolice.fim_vigencia)) || passos(apolice).any? { |passo| passo.quando > ESPACO.ago }
  end

  def teve?(apolice, momento)
    passos(apolice).any? { |passo| passo.valores['marco'] == momento }
  end

  def respondeu?(apolice)
    ultimo = passos(apolice).select { |passo| passo.tipo == Aviso::ENVIADO }.map(&:quando).max
    resposta = respostas[apolice.contact_id]
    ultimo.present? && resposta.present? && resposta > ultimo
  end

  # Os lembretes deste seguro nesta vigência. A data corrigida em poucos dias continua a mesma vigência.
  def passos(apolice)
    todos_os_passos.fetch(apolice.id, []).select do |passo|
      (Date.iso8601(passo.valores['vigencia']) - apolice.fim_vigencia).abs <= Ligar::TOLERANCIA
    end
  end

  def todos_os_passos
    @todos_os_passos ||= Carteira::ApoliceEvento.where(apolice_id: abertas.map(&:id), tipo: [Aviso::ENVIADO, Aviso::NAO_SAIU]).group_by(&:apolice_id)
  end

  # A última mensagem de cada cliente que já teve lembrete, em qualquer conversa dele. O `reorder` tira a ordem padrão da
  # Message, que o banco não aceita junto do agrupamento.
  def respostas
    @respostas ||= begin
      com_lembrete = abertas.select { |apolice| todos_os_passos.key?(apolice.id) }.map(&:contact_id).uniq
      Message.incoming.where(account_id: @account.id, created_at: primeiro_passo..).joins(:conversation)
             .where(conversations: { contact_id: com_lembrete }).reorder(nil).group('conversations.contact_id').maximum(:created_at)
    end
  end

  def primeiro_passo
    todos_os_passos.values.flatten.map(&:quando).min || Time.current
  end

  # Por qualquer seguro dele, também o que renovou ou foi cancelado depois do lembrete.
  def avisados_hoje
    Carteira::ApoliceEvento.joins(:apolice).where(carteira_apolices: { account_id: @account.id }, tipo: [Aviso::ENVIADO, Aviso::NAO_SAIU])
                           .where(quando: @hoje.in_time_zone(@fuso).beginning_of_day..).distinct.pluck('carteira_apolices.contact_id')
  end

  def tem_apolice_nova?(apolice)
    outras.fetch(apolice.contact_id, []).any? do |outra|
      outra.fim_vigencia > apolice.fim_vigencia && outra.slice(:tipo, :company_id) == apolice.slice(:tipo, :company_id) &&
        (comeco(outra) - apolice.fim_vigencia).abs <= Ligar::TOLERANCIA && Ligar.mesmo_item?(apolice, outra)
    end
  end

  # Sem o começo guardado, um ano antes do fim.
  def comeco(apolice)
    apolice.inicio_vigencia || (apolice.fim_vigencia - 1.year)
  end

  def outras
    @outras ||= Carteira::Apolice.where(account_id: @account.id, contact_id: abertas.map(&:contact_id).uniq, cancelado_em: nil)
                                 .group_by(&:contact_id)
  end
end
