require 'rails_helper'

# A ferramenta `revisar_conversas` (#3158, B8b): começa a revisão de conversas em lote e para quando a pessoa pede.
RSpec.describe Autonomia::Agents::Tools::Native::GuiaRevisarConversas do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:contexto) { Autonomia::Guide::Contexto.new(account: account, user: admin) }
  let(:semana) { { 'de' => '2026-11-17', 'ate' => '2026-11-23' } }

  let(:ia) { instance_double(Crm::Ai::CredentialResolver, configured?: true) }

  before { allow(Crm::Ai::CredentialResolver).to receive(:new).with(account: account).and_return(ia) }

  def chamar(params, quem: contexto)
    described_class.new(agent: nil, operador: quem, params: params).call
  end

  def conversa(quando = '2026-11-20 10:00')
    create(:conversation, account: account, created_at: Time.zone.parse(quando))
  end

  it 'está entre as ferramentas do Guia, só lê e tem descrição curta', :aggregate_failures do
    expect(Autonomia::Guide::Seed::FERRAMENTAS).to include('revisar_conversas')
    expect(Autonomia::Agents::Tools::Registry::DO_GUIA).to include(described_class)
    expect(Autonomia::Agents::Tools::Registry::DE_ATENDIMENTO).not_to include(described_class)
    expect(described_class.escreve?).to be(false)
    expect(described_class.description.length).to be <= 400
  end

  it 'começa: cria a revisão, solta o job e põe o cartão no turno', :aggregate_failures do
    escolhidas = [conversa, conversa]

    expect { chamar(semana.merge('titulo' => 'Revisão da semana')) }.to have_enqueued_job(Autonomia::Guide::RevisaoJob)

    revisao = Autonomia::Guide::Revisao.last
    expect(revisao).to have_attributes(status: 'na_fila', titulo: 'Revisão da semana', limite: 5_000, user: admin)
    expect(revisao.ids).to eq(escolhidas.map(&:id).reverse)
    expect(contexto.revisao).to eq({ 'id' => revisao.id, 'status' => 'na_fila' })
  end

  it 'pede as notas ao modelo como lista de números' do
    notas = described_class.openai_schema.dig(:parameters, :properties, 'notas')

    expect(notas['items']).to eq({ 'type' => 'integer' })
  end

  it 'não começa sem a IA da conta, e diz onde ligar', :aggregate_failures do
    conversa
    allow(ia).to receive(:configured?).and_return(false)

    expect(chamar(semana)).to include('IA da conta está desligada')
    expect(Autonomia::Guide::Revisao.count).to eq(0)
  end

  it 'avisa quando nenhuma conversa atende ao filtro, sem criar nada', :aggregate_failures do
    expect(chamar(semana)).to include('Nenhuma conversa')
    expect(Autonomia::Guide::Revisao.count).to eq(0)
  end

  it 'não começa outra enquanto uma anda' do
    conversa
    chamar(semana)

    expect { chamar(semana) }.not_to change(Autonomia::Guide::Revisao, :count)
  end

  it 'para a revisão em andamento de quem pede', :aggregate_failures do
    conversa
    chamar(semana)

    expect(chamar({ 'acao' => 'parar' })).to include('Parei')
    expect(Autonomia::Guide::Revisao.last.status).to eq('parada')
    expect(chamar({ 'acao' => 'parar' })).to include('Não há revisão')
  end

  describe 'apagar (#4085)' do
    def guardada(titulo, quem: admin, status: 'concluida')
      Autonomia::Guide::Revisao.create!(account: account, user: quem, status: status, titulo: titulo, pedido: 'Por quê',
                                        selecao: {}, ids: [1], limite: 300, batimento_em: Time.current)
    end

    it 'apaga a única que houver, e diz qual', :aggregate_failures do
      guardada('Notas baixas')

      expect(chamar({ 'acao' => 'apagar' })).to include('Apaguei', 'Notas baixas')
      expect(Autonomia::Guide::Revisao.count).to eq(0)
      expect(chamar({ 'acao' => 'apagar' })).to include('Não há revisão guardada')
    end

    it 'com mais de uma, devolve a lista sem apagar, e apaga a escolhida', :aggregate_failures do
      primeira = guardada('Primeira')
      segunda = guardada('Segunda')

      expect(chamar({ 'acao' => 'apagar' })).to include("id #{primeira.id}", "id #{segunda.id}")
      expect(Autonomia::Guide::Revisao.count).to eq(2)

      chamar({ 'acao' => 'apagar', 'revisao' => primeira.id.to_s })
      expect(Autonomia::Guide::Revisao.pluck(:id)).to eq([segunda.id])
    end

    it 'a lista traz todas, até a mais antiga' do
      antiga = guardada('A mais antiga')
      22.times { |numero| guardada("Revisão #{numero}") }

      expect(chamar({ 'acao' => 'apagar' })).to include("id #{antiga.id}: \"A mais antiga\"")
    end

    it 'todas: só as da própria pessoa', :aggregate_failures do
      de_outra = guardada('De outra pessoa', quem: create(:user, account: account, role: :administrator))
      guardada('Uma')
      guardada('Duas')

      expect(chamar({ 'acao' => 'apagar', 'revisao' => de_outra.id.to_s })).to include('Não achei')
      chamar({ 'acao' => 'apagar', 'revisao' => 'todas' })
      expect(Autonomia::Guide::Revisao.pluck(:id)).to eq([de_outra.id])
    end

    it 'apaga também a que está lendo e devolve a vaga dela', :aggregate_failures do
      andando = guardada('Lendo', status: 'rodando')
      allow(Autonomia::Guide::Revisoes::Semaforo).to receive(:sair)

      chamar({ 'acao' => 'apagar' })
      expect(Autonomia::Guide::Revisoes::Semaforo).to have_received(:sair).with(andando)
      expect(Autonomia::Guide::Revisao.count).to eq(0)
    end
  end

  it 'devolve a recusa do filtro ao modelo' do
    expect(chamar({ 'de' => 'semana passada', 'ate' => '2026-11-23' })).to include('AAAA-MM-DD')
  end

  it 'avisa na pergunta a revisão em andamento e, por um dia, a que terminou', :aggregate_failures do
    conversa
    chamar(semana)
    expect(Autonomia::Guide::Revisoes::Aviso.bloco(account, admin)).to include('REVISÃO DE CONVERSAS EM ANDAMENTO', 'acao parar')

    chamar({ 'acao' => 'parar' })
    expect(Autonomia::Guide::Revisoes::Aviso.bloco(account, admin)).to include('REVISÃO DE CONVERSAS PRONTA', 'acao ler')
    travel_to(2.days.from_now) { expect(Autonomia::Guide::Revisoes::Aviso.bloco(account, admin)).to eq('') }
  end
end
