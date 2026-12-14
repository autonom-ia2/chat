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
                             'Não pergunte de novo nada que está aqui')
  end

  it 'quem ligou por outro assunto tem o assunto respondido: a frase não atropela' do
    cotar!

    expect(bloco).to include('Se ele ligou por outro assunto, responda ao assunto dele e cite a cotação só se couber')
  end

  # Cache de prompt (#3582): a retomada muda a cada cotação e fica depois da base, o prefixo que o cache reaproveita.
  it 'na instrução da ligação, a retomada vem depois da memória e a base fica igual, com ou sem ela', :aggregate_failures do
    cotar!
    partes = { base: ['# A base do agente'], conversa: conversa, agente: bia, mensagens: ['Cliente: oi'], memoria: ['# Ligações'],
               retomada: bloco }

    com = Autonomia::Agents::Voz::Instrucao.juntar(partes)
    sem = Autonomia::Agents::Voz::Instrucao.juntar(partes.merge(retomada: nil))

    expect(com).to start_with('# A base do agente')
    expect(sem).to start_with('# A base do agente')
    expect(com.index('# Ligações')).to be < com.index('Eu te mandei pelo WhatsApp a cotação')
    expect(sem).not_to include('Eu te mandei')
  end

  it 'sem cotação, retoma pelo combinado da última ligação em que conversaram; sem combinado, não inventa', :aggregate_failures do
    create(:call, conversation: conversa, status: 'no_answer')
    expect(bloco).to be_nil

    # Caiu aos 8 s, sem nada combinado: não se retoma o que não houve.
    caiu = create(:call, conversation: conversa, status: 'failed', started_at: 5.minutes.ago, duration_seconds: 8)
    expect(bloco).to be_nil

    caiu.update!(meta: { Autonomia::Agents::Voz::Ferramentas::COMBINADO => 'mandar o link do plano Plus amanhã.' })
    expect(bloco).to include('vocês já se falaram por telefone nesta conversa, e ficou combinado: ' \
                             '"mandar o link do plano Plus amanhã". Se o cliente já disse o que quer')

    caiu.update!(meta: { 'resumo' => { 'estado' => 'pronto', 'combinado' => 'Ligar de novo na sexta' } })
    expect(bloco).to include('ficou combinado: "Ligar de novo na sexta"')
  end

  it 'o backend recebe só os dados da cotação, sem a ordem da primeira resposta (ela é da voz)', :aggregate_failures do
    cotar!
    partes = Autonomia::Agents::Voz::Instrucao.partes(agent: bia, conversation: conversa)
    apoio = Autonomia::Agents::Voz::Instrucao.do_apoio(partes)

    expect(apoio).to include('Cotação de seguro viagem já feita nesta conversa')
    expect(apoio).not_to include('Primeira resposta desta ligação')
  end

  it 'conversa nova, sem cotação nem ligação: nada' do
    expect(bloco).to be_nil
  end
end
