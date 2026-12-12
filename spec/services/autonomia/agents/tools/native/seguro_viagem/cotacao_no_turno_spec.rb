require 'rails_helper'

# #3759: a cotação de viagem em andamento volta em todo turno (texto e voz), e a ligação retoma por ela.
RSpec.describe Autonomia::Agents::Tools::Native::SeguroViagem::CotacaoNoTurno do
  # A viagem cotada (janeiro de 2027) ainda não passou.
  around { |exemplo| travel_to(Time.zone.parse('2026-12-12 15:00:00')) { exemplo.run } }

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

  def pdf!(privada: false, status: :sent)
    chave = Autonomia::Agents::Tools::Native::SeguroViagem::EntregaDoComparativo::CHAVE
    create(:message, conversation: conversa, account: account, inbox: conversa.inbox, message_type: :outgoing, content: nil,
                     private: privada, status: status, content_attributes: { chave => cotacao.id })
  end

  def escrever!(texto, status: :sent)
    create(:message, conversation: conversa, account: account, inbox: conversa.inbox, message_type: :outgoing, content: texto,
                     status: status)
  end

  def dados
    JSON.parse(described_class.texto(conversation: conversa, agent: bia).split('vale o da ferramenta: ', 2).last)
  end

  it 'leva destino, datas, idades e planos com preço, sem dado pessoal nem link', :aggregate_failures do
    texto = described_class.texto(conversation: conversa, agent: bia)

    expect(texto).to start_with('Cotação de seguro viagem já feita nesta conversa')
    expect(texto).to include('Não pergunte de novo nada que está aqui', 'pergunte só o que mudou', 'Outra viagem, além desta')
    expect(dados).to include('destinos' => ['Portugal'], 'ida' => '10/01', 'volta' => '20/01', 'idades' => [50, 48],
                             'pdf_enviado_ao_cliente' => false)
    expect(dados['planos'].first).to include('codigo' => 'P1', 'nome' => 'Plus')
    expect(dados).not_to have_key('proposta')
  end

  it 'diz quando o PDF saiu para o cliente; a nota privada e o que falhou não contam', :aggregate_failures do
    pdf!(privada: true)
    pdf!(status: :failed)
    expect(dados['pdf_enviado_ao_cliente']).to be(false)

    enviado = pdf!
    fuso = Crm::Timezone::Resolver.new(account: account).zone_or_default
    expect(dados['pdf_enviado_ao_cliente']).to eq(enviado.created_at.in_time_zone(fuso).strftime('%d/%m %H:%M'))
  end

  it 'a proposta vai sem o link: o plano, se o link chegou ao cliente, se foi pago e se o voucher saiu', :aggregate_failures do
    cotacao.update!(proposta: { 'codigo_do_plano' => 'P1', 'link' => 'https://pagamento.exemplo/x', 'gerada_em' => Time.current.iso8601 })
    # Gerado e não mandado (a ligação caiu antes), ou o envio falhou: não chegou.
    escrever!('O link: https://pagamento.exemplo/x', status: :failed)
    expect(dados['proposta']).to eq('plano' => 'Plus', 'link_de_pagamento_enviado' => false, 'pago' => false, 'voucher_enviado' => false)

    escrever!('Pronto! O link para pagar: https://pagamento.exemplo/x')
    expect(dados['proposta']).to include('link_de_pagamento_enviado' => true)
    expect(described_class.texto(conversation: conversa, agent: bia)).not_to include('pagamento.exemplo')
  end

  describe '.abertura' do
    def abertura = described_class.abertura(conversation: conversa, agent: bia)

    it 'com o PDF enviado, retoma pela cotação mandada; sem ele, pela cotação feita', :aggregate_failures do
      expect(abertura).to eq('A gente já tinha cotado a sua viagem para Portugal, de 10 a 20 de janeiro. Quer que eu te passe os ' \
                             'planos, ou é outra viagem?')
      pdf!
      expect(abertura).to eq('Eu te mandei pelo WhatsApp a cotação da viagem para Portugal, de 10 a 20 de janeiro. Quer fechar ' \
                             'um dos planos, ou é outra viagem?')
    end

    it 'em meses diferentes, os dois meses por extenso' do
      cotacao.update!(pedido: cotacao.pedido.merge('data_saida' => '2027-01-25', 'data_retorno' => '2027-02-05'))
      expect(abertura).to include('de 25 de janeiro a 5 de fevereiro')
    end

    it 'com o link que chegou ao cliente, retoma pelo pagamento; pago, pergunta se é essa viagem ou outra', :aggregate_failures do
      cotacao.update!(proposta: { 'codigo_do_plano' => 'P1', 'link' => 'https://pagamento.exemplo/x' })
      expect(abertura).to start_with('A gente já tinha cotado')
      escrever!('O link para pagar: https://pagamento.exemplo/x')
      expect(abertura).to eq('Eu te mandei pelo WhatsApp o link para pagar o plano Plus, da viagem para Portugal. Conseguiu ' \
                             'pagar, ou ficou alguma dúvida?')

      cotacao.update!(proposta: cotacao.proposta.merge('pago_em' => Time.current.iso8601))
      expect(abertura).to eq('O seguro da sua viagem para Portugal já está pago e certinho. É sobre essa viagem ou uma nova?')
      cotacao.update!(proposta: cotacao.proposta.merge('voucher_enviado_em' => Time.current.iso8601))
      expect(abertura).to eq('O seguro da sua viagem para Portugal já está pago e certinho, e o documento do seguro já foi para ' \
                             'o seu WhatsApp. É sobre essa viagem ou uma nova?')
    end

    it 'a viagem que já passou não é oferecida de novo' do
      cotacao.update!(pedido: cotacao.pedido.merge('data_saida' => 20.days.ago.to_date.iso8601, 'data_retorno' => 10.days.ago.to_date.iso8601))
      expect(abertura).to eq('Da última vez a gente cotou a viagem para Portugal. Agora é uma viagem nova?')
    end

    it 'sem cotação deste agente na conversa, nada', :aggregate_failures do
      outra = create(:conversation, account: account)
      expect(described_class.abertura(conversation: outra, agent: bia)).to be_nil
      expect(described_class.texto(conversation: outra, agent: bia)).to be_nil
    end
  end
end
