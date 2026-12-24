require 'rails_helper'

# E4 (#2897) — a carteira de seguros na lista de pessoas de Relacionamentos, pelo caminho que a tela usa: o selo de
# seguro das pessoas da página (seguros/resumo_por_dono), o grupo "Só tem um seguro" e a busca pelo número da apólice e
# pelo bem. A regra de cada um está em spec/services (carteira/resumo_por_pessoa_spec.rb e
# relacionamentos/consulta_de_pessoas_spec.rb). Tudo fictício.
RSpec.describe 'Carteira de seguros na lista de pessoas', type: :request do
  # Meio-dia em São Paulo: para a conta, hoje é 12/11/2026.
  let(:agora) { Time.utc(2026, 11, 12, 15) }
  let(:hoje) { Date.new(2026, 11, 12) }
  let(:account) { conta_com_carteira(reporting_timezone: 'America/Sao_Paulo') }
  let(:agente) { create(:user, account: account, role: :agent) }
  let(:base) { "/api/v1/accounts/#{account.id}/relacionamentos" }
  let(:marina) { pessoa('Marina Exemplo') }
  let(:bruno) { pessoa('Bruno Exemplo') }
  let(:carla) { pessoa('Carla Sem Seguro') }

  before do
    travel_to(agora)
    criar_apolice(marina, numero: 'EX-001234', tipo: 'auto', fim_vigencia: hoje + 18, bem: 'Carro Exemplo 2022')
    criar_apolice(bruno, numero: 'EX-005678', tipo: 'residencial', fim_vigencia: hoje + 200)
    criar_apolice(bruno, numero: 'EX-005679', tipo: 'vida', fim_vigencia: hoje - 2)
    carla
  end

  def pessoa(nome, conta: account)
    create(:contact, account: conta, name: nome, contact_type: :customer)
  end

  def ler(caminho, quem: agente, **params)
    get "#{base}/#{caminho}", params: params, headers: quem.create_new_auth_token
  end

  def nomes(**params)
    ler('pessoas', **params)
    response.parsed_body['itens'].pluck('name')
  end

  describe 'GET seguros/resumo_por_dono' do
    it 'devolve, por pessoa da página, quantos seguros ela tem e o selo do que mais pede atenção' do
      ler('seguros/resumo_por_dono', pessoa_ids: [marina.id, bruno.id, carla.id])

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq(
        marina.id.to_s => { 'quantos' => 1, 'selo' => 'ativo', 'tipo' => 'auto', 'dias' => 18 },
        bruno.id.to_s => { 'quantos' => 2, 'selo' => 'vencido', 'tipo' => 'vida', 'dias' => -2 }
      )
    end

    it 'responde 401 sem login e 404 na conta sem a carteira' do
      get "#{base}/seguros/resumo_por_dono", params: { pessoa_ids: [marina.id] }
      expect(response).to have_http_status(:unauthorized)

      sem_a_carteira!(account)
      ler('seguros/resumo_por_dono', pessoa_ids: [marina.id])
      expect(response).to have_http_status(:not_found)
    end

    it 'não devolve nada de pessoa de outra conta' do
      outra = conta_com_carteira
      de_fora = pessoa('Dona de fora', conta: outra)
      criar_apolice(de_fora, numero: 'EX-777777')

      ler('seguros/resumo_por_dono', pessoa_ids: [de_fora.id])

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq({})
    end

    it 'responde 422, sem repetir o que foi mandado, para o pedido que a leitura não conhece' do
      [{}, { pessoa_ids: 'Marina Exemplo' }, { pessoa_ids: ['Marina Exemplo'] }, { pessoa_ids: [marina.id], busca: 'Marina Exemplo' },
       { pessoa_ids: { a: marina.id } }].each do |pedido|
        ler('seguros/resumo_por_dono', **pedido)

        expect(response).to have_http_status(:unprocessable_entity), pedido.inspect
        expect(response.parsed_body).to eq('error' => 'pedido_invalido')
      end
    end
  end

  describe 'GET pessoas, na conta com a carteira' do
    it 'tem o grupo "Só tem um seguro", na lista, nos números dos grupos e em "Marcar todas"' do
      expect(nomes(grupo: 'so_um_seguro')).to contain_exactly('Marina Exemplo', 'Bruno Exemplo')
      ler('pessoas/contagens')
      expect(response.parsed_body).to include('todos' => 3, 'clientes' => 3, 'so_um_seguro' => 2)
      ler('pessoas/todas', grupo: 'so_um_seguro')
      expect(response.parsed_body['itens'].pluck('name')).to contain_exactly('Marina Exemplo', 'Bruno Exemplo')
    end

    it 'acha a pessoa pelo número da apólice e pelo bem segurado' do
      expect(nomes(busca: 'EX-001234')).to eq(['Marina Exemplo'])
      expect(nomes(busca: '005679')).to eq(['Bruno Exemplo'])
      expect(nomes(busca: 'carro exemplo')).to eq(['Marina Exemplo'])
    end
  end

  # #4144 — cada oportunidade da aba Seguros é um grupo pronto da lista, com o mesmo número nos dois lugares.
  describe 'as oportunidades' do
    before { criar_apolice(carla, numero: 'EX-009999', tipo: 'auto', fim_vigencia: hoje + 90) }

    it 'o resumo dos seguros diz quantas pessoas há em cada uma, e o grupo abre a lista delas' do
      ler('seguros/resumo')
      expect(response.parsed_body['oportunidades']).to eq([{ 'id' => 'auto_sem_residencial', 'pessoas' => 2 },
                                                           { 'id' => 'residencial_sem_auto', 'pessoas' => 1 }])

      expect(nomes(grupo: 'auto_sem_residencial')).to contain_exactly('Marina Exemplo', 'Carla Sem Seguro')
      expect(response.parsed_body['total']).to eq(2)
      expect(nomes(grupo: 'auto_sem_residencial', busca: 'marina')).to eq(['Marina Exemplo'])
      ler('pessoas/todas', grupo: 'residencial_sem_auto')
      expect(response.parsed_body['itens'].pluck('name')).to eq(['Bruno Exemplo'])
    end

    it 'não entram nas contagens dos grupos: a lista só as conhece quando a tela pede' do
      ler('pessoas/contagens')
      expect(response.parsed_body.keys & Carteira::Oportunidades::GRUPOS.keys).to be_empty
    end

    it 'na conta sem a carteira, o grupo não existe' do
      sem_a_carteira!(account)
      ler('pessoas', grupo: 'auto_sem_residencial')
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'quem não está na conta não lê' do
      ler('pessoas', quem: create(:user, account: create(:account), role: :administrator), grupo: 'auto_sem_residencial')
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET pessoas, na conta sem a carteira' do
    before { sem_a_carteira!(account) }

    it 'não tem o grupo nem procura nos seguros: a lista fica como era' do
      ler('pessoas', grupo: 'so_um_seguro')
      expect(response).to have_http_status(:unprocessable_entity)

      ler('pessoas/contagens')
      # Os grupos de compra (#3097) e o quanto cada um comprou entram em toda conta; o da carteira, não.
      expect(response.parsed_body.keys).to match_array(Relacionamentos::ConsultaDePessoas::GRUPOS.keys +
                                                       Relacionamentos::Compras::Grupo::TODOS + ['valores_de_compra'])
      expect(nomes(busca: 'EX-001234')).to be_empty
      expect(nomes).to contain_exactly('Marina Exemplo', 'Bruno Exemplo', 'Carla Sem Seguro')
    end
  end
end
