require 'rails_helper'

# #3759: a cotação de viagem em andamento volta em todo turno (texto e voz), e a ligação retoma por ela.
RSpec.describe Autonomia::Agents::Tools::Native::SeguroViagem::CotacaoNoTurno do
  let(:account) { create(:account) }
  let(:conversa) { create(:conversation, account: account, assignee: nil) }
  let(:marca) { { 'modelo' => 'seguro_viagem_universal', 'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Exemplo' } }
  let(:bia) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'sdr', instruction: 'retrato',
                                     config: { 'contratado' => marca })
  end
  let(:planos) do
    [{ 'codigo' => 'P1', 'nome' => 'Plus', 'preco_total' => '524.8', 'max_parcelas' => 12, 'idade_minima' => 0,
       'idade_maxima' => 75, 'principais' => [{ 'nome' => 'Despesas Médicas', 'valor' => 'USD 60.000' }],
       'faixas' => [{ 'de' => 0, 'ate' => 75, 'valor' => '262.4', 'valor_moeda' => '262.4' }], 'coberturas' => [] }]
  end
  let!(:cotacao) do
    Autonomia::Agents::CotacaoDeViagem.create!(
      account: account, conversation: conversa, agent: bia, id_cotacao: 'c-1', planos: planos,
      pedido: { 'destinos' => ['PT'], 'destinos_nomes' => ['Portugal'], 'data_saida' => '2027-01-10',
                'data_retorno' => '2027-01-20', 'idades' => [50, 48], 'motivo' => nil, 'universal' => {} }
    )
  end

  def pdf!(privada: false)
    chave = Autonomia::Agents::Tools::Native::SeguroViagem::EntregaDoComparativo::CHAVE
    create(:message, conversation: conversa, account: account, inbox: conversa.inbox, message_type: :outgoing, content: nil,
                     private: privada, content_attributes: { chave => cotacao.id })
  end

  def dados
    JSON.parse(described_class.texto(conversation: conversa, agent: bia).split(': ', 2).last)
  end

  it 'leva destino, datas, idades e planos com preço, sem dado pessoal nem link', :aggregate_failures do
    texto = described_class.texto(conversation: conversa, agent: bia)

    expect(texto).to start_with('Cotação de seguro viagem desta conversa')
    expect(texto).to include('Não pergunte de novo ao cliente o que já está aqui')
    expect(dados).to include('destinos' => ['Portugal'], 'ida' => '10/01', 'volta' => '20/01', 'idades' => [50, 48],
                             'pdf_enviado_ao_cliente' => false)
    expect(dados['planos'].first).to include('codigo' => 'P1', 'nome' => 'Plus')
    expect(dados).not_to have_key('proposta')
  end

  it 'diz quando o PDF saiu para o cliente; a nota privada não conta', :aggregate_failures do
    pdf!(privada: true)
    expect(dados['pdf_enviado_ao_cliente']).to be(false)

    pdf!
    expect(dados['pdf_enviado_ao_cliente']).to match(%r{\A\d{2}/\d{2} \d{2}:\d{2}\z})
  end

  it 'a proposta vai sem o link: o plano, se o link saiu, se foi pago e se o voucher saiu' do
    cotacao.update!(proposta: { 'codigo_do_plano' => 'P1', 'link' => 'https://pagamento.exemplo/x', 'gerada_em' => Time.current.iso8601 })

    expect(dados['proposta']).to eq('plano' => 'Plus', 'link_de_pagamento_enviado' => true, 'pago' => false, 'voucher_enviado' => false)
    expect(described_class.texto(conversation: conversa, agent: bia)).not_to include('pagamento.exemplo')
  end

  describe '.abertura' do
    def abertura = described_class.abertura(conversation: conversa, agent: bia)

    it 'com o PDF enviado, retoma pela cotação mandada; sem ele, pela cotação feita', :aggregate_failures do
      expect(abertura).to eq('Vi que a gente já cotou a viagem para Portugal, de 10/01 a 20/01. Quer seguir com ela?')
      pdf!
      expect(abertura).to eq('Vi que já te mandei a cotação para Portugal, de 10/01 a 20/01. Quer seguir com ela?')
    end

    it 'com o link gerado, retoma pelo pagamento; pago, não oferece de novo', :aggregate_failures do
      cotacao.update!(proposta: { 'codigo_do_plano' => 'P1', 'link' => 'https://pagamento.exemplo/x' })
      expect(abertura).to eq('Vi que já te mandei o link de pagamento do Plus, da viagem para Portugal. Conseguiu pagar?')

      cotacao.update!(proposta: cotacao.proposta.merge('pago_em' => Time.current.iso8601))
      expect(abertura).to eq('Vi que o seguro da viagem para Portugal já está pago. Em que posso te ajudar?')
    end

    it 'sem cotação deste agente na conversa, nada', :aggregate_failures do
      outra = create(:conversation, account: account)
      expect(described_class.abertura(conversation: outra, agent: bia)).to be_nil
      expect(described_class.texto(conversation: outra, agent: bia)).to be_nil
    end
  end
end
