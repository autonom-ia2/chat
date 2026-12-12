require 'rails_helper'

# #3759: a ligação retoma o que já aconteceu em qualquer canal. A cena da call 7 (12/12/2026): o cliente tinha a cotação
# por escrito, ligou dizendo "quero uma cotação", e a agente cotou de novo do zero.
RSpec.describe Autonomia::Agents::Voz::Retomada do
  # A viagem cotada (janeiro de 2027) ainda não passou.
  around { |exemplo| travel_to(Time.zone.parse('2026-12-12 15:00:00')) { exemplo.run } }

  let(:account) { create(:account) }
  let(:conversa) { create(:conversation, account: account, assignee: nil) }
  let(:marca) { { 'modelo' => 'seguro_viagem_universal', 'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Exemplo' } }
  let(:bia) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'sdr', instruction: 'retrato',
                                     config: { 'contratado' => marca })
  end

  def cotar!
    cotacao = Autonomia::Agents::CotacaoDeViagem.create!(
      account: account, conversation: conversa, agent: bia, id_cotacao: 'c-1',
      planos: [{ 'codigo' => 'P1', 'nome' => 'Plus', 'preco_total' => '524.8', 'max_parcelas' => 12 }],
      pedido: { 'destinos' => ['PT'], 'destinos_nomes' => ['Portugal'], 'data_saida' => '2027-01-10',
                'data_retorno' => '2027-01-20', 'idades' => [50], 'universal' => {} }
    )
    create(:message, conversation: conversa, account: account, inbox: conversa.inbox, message_type: :outgoing, content: nil,
                     content_attributes: { Autonomia::Agents::Tools::Native::SeguroViagem::EntregaDoComparativo::CHAVE => cotacao.id })
  end

  def bloco = described_class.bloco(agent: bia, conversation: conversa)

  it 'a cena da call 7: com a cotação por escrito, a ligação traz os dados e começa retomando por ela', :aggregate_failures do
    cotar!

    expect(bloco).to include('Cotação de seguro viagem já feita nesta conversa', '"Portugal"', '"10/01"', '"20/01"')
    expect(bloco).to include('Se o cliente já disse o que quer', 'responda isso primeiro',
                             'Se ele só cumprimentou ou pediu "uma cotação", comece por esta frase',
                             '"Eu te mandei pelo WhatsApp a cotação da viagem para Portugal, de 10 a 20 de janeiro.',
                             'Não pergunte de novo o que está na cotação')
  end

  it 'na instrução da ligação, a retomada é a última peça da memória (a que o orçamento tira por último)' do
    cotar!
    crm = Struct.new(:antes, :fatos, :sistema).new('o que ele contou antes', nil, nil)
    allow(Autonomia::Agents::Operate::MemoriaDoTurno).to receive(:blocos).and_return(crm)

    memoria = Autonomia::Agents::Voz::Instrucao.memoria(bia, conversa)

    expect(memoria.first).to eq('o que ele contou antes')
    expect(memoria.last).to include('Eu te mandei pelo WhatsApp a cotação da viagem para Portugal')
  end

  it 'sem cotação, com ligação anterior em que conversaram, retoma pelo combinado; a que ninguém atendeu não conta', :aggregate_failures do
    create(:call, conversation: conversa, status: 'no_answer')
    expect(bloco).to be_nil

    create(:call, conversation: conversa, status: 'completed', started_at: 5.minutes.ago, duration_seconds: 120)
    expect(bloco).to include('vocês já se falaram por telefone nesta conversa', 'Retome pelo que ficou combinado')
  end

  it 'conversa nova, sem cotação nem ligação: nada' do
    expect(bloco).to be_nil
  end
end
