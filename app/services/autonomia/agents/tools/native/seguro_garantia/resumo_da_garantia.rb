# O QUE O MODELO VÊ de uma cotação de garantia (#3967): no retorno da ferramenta e no contexto dos turnos seguintes. Dinheiro e
# datas já escritos como vão ao cliente. Nunca CPF, endereço, limite da empresa nem comissão.
module Autonomia::Agents::Tools::Native::SeguroGarantia::ResumoDaGarantia
  Dinheiro = Autonomia::Agents::Tools::Native::SeguroViagem::Dinheiro
  # O que, na cotação, já diz que a emissão não sai por aqui.
  COM_A_EQUIPE = %w[contragarantia pessoa exigencia numero_trocado].freeze

  module_function

  def da_cotacao(cotacao, fuso)
    dados = cotacao.cotacao
    garantia = dados['garantia']
    { modalidade: garantia['modalidade'], empresa: dados['empresa'], quem_pede: cotacao.dados_pessoais['quem_pede'],
      numero_do_documento: garantia['numero_do_documento'], outra_garantia: garantia['outra_garantia'].presence,
      valor_garantido: Dinheiro.brl(dados['valor_garantido']),
      comeca_em: dia(garantia['inicio']), termina_em: dia(garantia['fim']), preco_a_vista: Dinheiro.brl(dados['preco']),
      parcelas: dados['parcelas'].map { |parcela| { vezes: parcela['vezes'], valor_de_cada: Dinheiro.brl(parcela['valor']) } },
      pagamento: 'boleto', cotacao_vale_ate: validade(cotacao, fuso), numero_da_minuta: dados['numero'], **pendencias(garantia) }
  end

  def com_a_equipe?(garantia)
    garantia.values_at(*COM_A_EQUIPE).any? || sem_a_vara?(garantia)
  end

  # No cível, a Akad recebe a vara e não a escreve na apólice; no lugar dela sai o nome do segurado (visto na homologação em 23/12/2026,
  # #4061). A equipe acerta com a Akad antes de emitir. Pela modalidade, e não por uma marca: vale para a cotação feita antes disto.
  def sem_a_vara?(garantia)
    garantia['modalidade'] == 'civel'
  end

  # O que a emissão vai pedir além do "sim": a equipe, ou a confirmação do que o cliente não soube (#3984).
  def pendencias(garantia)
    { emissao_com_a_equipe: (true if com_a_equipe?(garantia)),
      supostos: garantia['supostos'].presence }.compact
  end

  # A hora do vencimento fica de fora: o último dia inteiro é o que dá para prometer.
  def validade(cotacao, fuso)
    (cotacao.expira_em.in_time_zone(fuso).to_date - 1).strftime('%d/%m/%Y') if cotacao.expira_em
  end

  def dia(iso)
    Date.iso8601(iso).strftime('%d/%m/%Y')
  end
end
