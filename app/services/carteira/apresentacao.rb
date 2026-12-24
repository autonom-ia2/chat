# Um seguro no formato que as telas da carteira leem (E4, #2897): a lista da aba Seguros, o bloco da ficha, o painel da
# conversa e a gaveta do seguro recebem o mesmo objeto. As chaves são as da demonstração da tela (carteiraFonte.js).
#
# O selo e os dias vêm prontos, no dia de hoje da conta: a tela não calcula com a hora do navegador. Começo e fim da
# vigência vão como AAAA-MM-DD (data sem hora; em segundos o dia mudaria com o fuso de quem lê). O que é instante (quando
# chegou, quando foi cancelado) vai em segundos, como no resto de Relacionamentos. O valor vai em reais.
#
# A renovação (E5, #2898): `renovadoEm`, o motivo de não ter renovado (`motivo` da lista, `motivoEscrito` quando é
# "outro"), `apoliceNova` (a apólice que renovou este seguro já está guardada) e `renovacao`, o card de renovação que o
# seguro mostra: o nome do funil e da etapa, como terminou (`renovou`, `nao_renovou` ou nulo) e quem cuida (o nome e o
# id do dono do card, enquanto ele for da conta: quem saiu da conta não aparece). `renovacao` é nulo sem card e quando
# ele foi tirado do quadro. Quem não enxerga aquele card no quadro (Carteira::CardsVisiveis) recebe `renovacao` só com
# `desfecho`: nem o id, nem o funil, nem a etapa, nem o dono, para a carteira não contar que existe um card num funil
# que a pessoa não abre.
#
# O seguro de outra corretora (E6.5, #2899): `deFora`, a corretora em que ele está (`corretora`, texto vazio quando não se
# sabe) e quando a pessoa quis o lembrete da renovação (`lembreteAceitoEm`, em segundos; nulo sem lembrete). O seguro em
# palavras simples (E6.6) não vem aqui: a gaveta o pede à parte (GET seguros/:id/palavras), e a lista não carrega texto.
#
# A cotação da renovação (E8, #2901): com a chave da cotação na conta (Carteira::Cotacao::Liberada), cada seguro ganha
# `cotacao` (Carteira::Cotacao::Situacao: a etapa, o que faltou, a proposta, a variação contra o ano passado e se dá para
# enviar). Sem a chave, a chave nem vem: o formato é o da E5.
#
# Os dados do segurado da cotação (E8.1, #3043): `nascimento` (AAAA-MM-DD, data sem hora), `sexo` (F ou M), `cep` (só os
# dígitos), `placa` e `bonus` (a classe, inteiro). Nulos quando o seguro não tem: a tela não mostra o que falta.
#
# O PDF diferente do cadastro (#4066): `pdfParaConferir` traz o caso, o segurado que está no PDF e o que muda, campo a campo
# (Carteira::Coberturas::Diferenca), e a `versao`, que a tela devolve no toque (Carteira::Pdf::Conferencia). Nulo
# quando não há o que conferir e para quem não pode editar.
#
# As parcelas e o corretor que a apólice traz (#4146): `pagamento`, `corretorNaApolice` e `lendoPagamento`
# (Carteira::Apresentacao::Pagamento), só no seguro aberto na gaveta (`de`). A lista não os mostra, e não os carrega.
#
# O documento do segurado fica nulo até a decisão de onde o CPF e o CNPJ moram. O que é das próximas entregas (parcela,
# endosso) vem vazio, com a chave presente: as peças da tela leem essas chaves e somem por dado ausente.
class Carteira::Apresentacao
  DAS_PROXIMAS_ENTREGAS = { parcelaAbertaEm: nil, endosso: nil }.freeze
  RENOVOU = 'renovou'.freeze
  NAO_RENOVOU = 'nao_renovou'.freeze

  # quem: o contexto de quem pede, como o Pundit o recebe ({ user:, account:, account_user: }). É por ele que se sabe
  # quais cards a pessoa enxerga no quadro. Sem ele, de nenhum card sai mais que o desfecho.
  def initialize(account, quem: nil)
    @account = account
    @hoje = Carteira::Selo.hoje(account)
    @quem = quem
  end

  def de(apolice)
    de_cada([apolice]).first.merge(Carteira::Apresentacao::Pagamento.de(apolice, @hoje))
  end

  # Na ordem em que chegaram: quem pede a lista já ordenou. Os cards visíveis da página saem numa consulta só, e os
  # donos deles que ainda são da conta, em outra.
  def de_cada(apolices)
    visiveis = cards_visiveis(apolices)
    cotacoes = Carteira::Cotacao::Liberada.para?(@account) ? Carteira::Cotacao::Situacao.new(apolices).call : nil
    apolices.map do |apolice|
      linha = do_seguro(apolice).merge(do_segurado(apolice), da_situacao(apolice), da_renovacao(apolice, visiveis), de_fora(apolice), do_pdf(apolice),
                                       DAS_PROXIMAS_ENTREGAS)
      cotacoes ? linha.merge(cotacao: cotacoes[apolice.id]) : linha
    end
  end

  # O bloco Seguros da ficha: o que pede atenção primeiro.
  def por_urgencia(apolices)
    de_cada(Carteira::Selo.por_urgencia(apolices, hoje: @hoje))
  end

  private

  def do_seguro(apolice)
    { id: apolice.id, pessoaId: apolice.contact_id, pessoa: pessoa(apolice.contact), segurado: segurado(apolice),
      tipo: apolice.tipo, ramoOriginal: apolice.ramo_original, seguradora: apolice.seguradora, numero: apolice.numero,
      valor: Carteira::Campos.em_reais(apolice.valor_centavos), bem: apolice.bem,
      comeca: apolice.inicio_vigencia&.iso8601, termina: apolice.fim_vigencia.iso8601 }
  end

  def do_segurado(apolice)
    { nascimento: apolice.segurado_nascimento, sexo: apolice.segurado_sexo, cep: apolice.cep, placa: apolice.placa,
      bonus: apolice.bonus_classe }
  end

  def da_situacao(apolice)
    { selo: Carteira::Selo.de(apolice, hoje: @hoje), dias: Carteira::Selo.dias(apolice, hoje: @hoje), origem: origem(apolice),
      temPdf: apolice.pdf.attached?, canceladoEm: apolice.cancelado_em&.to_i, corrigidoAMao: apolice.corrigido_a_mao }
  end

  def do_pdf(apolice)
    aviso = Carteira::Pdf::Conferencia.aviso(apolice) if pode_conferir?
    return { pdfParaConferir: nil } if aviso.nil?

    { pdfParaConferir: { versao: Carteira::Pdf::Conferencia.versao(apolice, aviso), **Carteira::Coberturas::Diferenca.na_tela(apolice, aviso) } }
  end

  def pode_conferir?
    return @pode_conferir if defined?(@pode_conferir)

    @pode_conferir = Carteira::Pdf::Conferencia.pode?(@quem)
  end

  def de_fora(apolice)
    { deFora: apolice.de_fora, corretora: apolice.corretora_de_fora.to_s, lembreteAceitoEm: apolice.lembrete_aceito_em&.to_i }
  end

  # { id do card que a pessoa enxerga => o dono dele ainda é da conta? }
  def cards_visiveis(apolices)
    ids = apolices.filter_map(&:crm_card_id)
    return {} if ids.empty?

    donos = Carteira::CardsVisiveis.new(@quem).call.where(id: ids).pluck(:id, :owner_id).to_h
    da_conta = ainda_da_conta(donos.values.compact.uniq)
    donos.transform_values { |dono| da_conta.include?(dono) }
  end

  def ainda_da_conta(pessoas)
    return [] if pessoas.empty?

    AccountUser.where(account_id: @account.id, user_id: pessoas).pluck(:user_id)
  end

  def da_renovacao(apolice, cards_visiveis)
    { renovadoEm: apolice.renovado_em&.to_i, motivo: apolice.motivo_nao_renovou, motivoEscrito: apolice.motivo_escrito,
      apoliceNova: apolice.apolice_nova.present?, renovacao: renovacao(apolice, cards_visiveis) }
  end

  def renovacao(apolice, cards_visiveis)
    card = apolice.crm_card
    return if card.nil? || apolice.renovacao_card_removido_em
    return { desfecho: desfecho(apolice) } unless cards_visiveis.key?(card.id)

    dono = card.owner if cards_visiveis[card.id]
    { cardId: card.id, funil: card.pipeline.name, etapa: card.stage.name, desfecho: desfecho(apolice), cuida: dono&.name, cuidaId: dono&.id }
  end

  def desfecho(apolice)
    return RENOVOU if apolice.renovado_em

    NAO_RENOVOU if apolice.nao_renovou_em
  end

  def pessoa(contato)
    { id: contato.id, name: contato.name, phone_number: contato.phone_number, opted_out_at: contato.opted_out_at&.to_i,
      blocked: contato.blocked, contact_type: contato.contact_type, thumbnail: contato.avatar_url }
  end

  def segurado(apolice)
    empresa = apolice.company
    return { tipo: 'empresa', id: empresa.id, nome: empresa.name, documento: nil } if empresa

    { tipo: 'pessoa', id: apolice.contact_id, nome: apolice.contact.name, documento: nil }
  end

  def origem(apolice)
    { tipo: apolice.origem, arquivo: apolice.campaign_import&.source_filename, em: apolice.created_at.to_i }
  end
end
