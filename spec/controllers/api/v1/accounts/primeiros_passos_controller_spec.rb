require 'rails_helper'

# #4087: as etapas do primeiro acesso, feitas na fila. A descoberta e a IA são dubladas.
RSpec.describe 'Primeiros passos com o Guia', type: :request do
  let(:account) { create(:account, name: 'Pneus Sul') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:base) { "/api/v1/accounts/#{account.id}/primeiros_passos" }
  let(:achada) { Onboarding::Empresa::Achada.new(nome: 'Pneus Sul', cidade: 'Curitiba', uf: 'PR', site: 'pneussul.com.br', trecho: 'Texto do site') }

  before { account.enable_features!('primeiros_passos_conversados') }

  def descoberta(situacao, *achadas)
    resultado = Onboarding::Empresa::Descoberta::Resultado.new(situacao: situacao, achadas: achadas, fontes: [], tempo_ms: 1)
    allow(Onboarding::Empresa::Descoberta).to receive(:new).and_return(instance_double(Onboarding::Empresa::Descoberta, perform: resultado))
  end

  # O job roda depois da resposta, como na fila: dentro da requisição, o `Current.reset` dele apagaria a conta dela.
  def etapa(nome, **outros)
    post base, params: { etapa: nome, **outros }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:accepted)
    pedido = response.parsed_body
    Crm::Ai::InteractiveJob.perform_now(pedido['id'])
    get pedido['poll_url'], headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['status']).to eq('done')
    response.parsed_body['result']
  end

  it 'não existe sem a flag nem para quem não é administrador' do
    get base, headers: create(:user, account: account, role: :agent).create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)

    account.disable_features!('primeiros_passos_conversados')
    get base, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
  end

  it 'descobre, monta, e quem volta encontra o que já está pronto' do
    descoberta(:clara, achada)

    expect(etapa('empresa')).to eq('situacao' => 'clara', 'achadas' => [{ 'nome' => 'Pneus Sul', 'cidade' => 'Curitiba', 'uf' => 'PR',
                                                                          'site' => 'pneussul.com.br' }])
    montada = etapa('montar')
    expect(montada['montado']['funil']['etapas'].size).to eq(4)

    get base, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body).to eq(montada)
  end

  it 'na dúvida não guarda a empresa, e o que a pessoa conta vale' do
    descoberta(:duvida, achada.candidata, achada.candidata)

    expect(etapa('empresa')['achadas'].size).to eq(2)
    get base, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body).to eq('empresa' => nil, 'montado' => nil)

    escolha = instance_double(Onboarding::Montagem::Escolha, perform: :nenhuma)
    allow(Onboarding::Montagem::Escolha).to receive(:new).and_return(escolha)
    expect(etapa('empresa', conta: 'Nenhuma. Vendo pneu usado')).to eq('situacao' => 'clara', 'achadas' => [
                                                                         { 'nome' => 'Pneus Sul', 'conta' => 'Nenhuma. Vendo pneu usado' }
                                                                       ])
  end

  it 'escolhe a candidata que a pessoa disse, mesmo sem achar mais nada dela' do
    descoberta(:duvida, achada.candidata, achada.candidata)
    etapa('empresa')
    allow(Onboarding::Montagem::Escolha).to receive(:new) do |candidatas:, **|
      instance_double(Onboarding::Montagem::Escolha, perform: candidatas.last)
    end
    descoberta(:nada)

    expect(etapa('empresa', conta: 'É a de Curitiba')).to include('situacao' => 'clara')
  end

  it 'escolhe a candidata tocada na lista' do
    descoberta(:duvida, achada.candidata, Onboarding::Empresa::Achada.new(nome: 'Pneus Sul', cidade: 'Londrina', uf: 'PR'))
    etapa('empresa')
    descoberta(:nada)

    expect(etapa('empresa', candidata: 1)['achadas'].sole).to include('cidade' => 'Londrina')
  end

  it 'não monta a empresa anterior quando a pessoa já disse que é outra' do
    descoberta(:clara, achada)
    etapa('empresa')
    proposta = instance_double(Onboarding::Montagem::Proposta)
    allow(Onboarding::Montagem::Proposta).to receive(:new).and_return(proposta)
    allow(proposta).to receive(:perform) do
      Onboarding::Montagem::Ficha.new(Account.find(account.id)).guardar_empresa('nome' => 'Outra')
      Onboarding::Montagem::Proposta.padrao({})
    end

    expect(etapa('montar')['montado']).to be_nil
    expect(account.crm_pipelines).to be_empty
  end

  it 'quem volta, ou perde a rede, não monta de novo por cima' do
    descoberta(:clara, achada)
    etapa('empresa')
    montada = etapa('montar')
    descoberta(:nada)

    expect(etapa('empresa')).to include('situacao' => 'clara')
    allow(Onboarding::Montagem::Proposta).to receive(:new).and_raise('não era para propor de novo')
    expect(etapa('montar')).to eq(montada)
  end

  it '"não é a minha empresa" vale mesmo se a pessoa sair em seguida' do
    descoberta(:clara, achada)
    etapa('empresa')
    etapa('montar')

    delete base, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)

    get base, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body).to eq('empresa' => nil, 'montado' => nil)
    expect(etapa('empresa')).to eq('situacao' => 'nada', 'achadas' => [])
  end

  it 'a busca que termina depois do "não é a minha empresa" não traz a empresa de volta' do
    resultado = Onboarding::Empresa::Descoberta::Resultado.new(situacao: :clara, achadas: [achada], fontes: [], tempo_ms: 1)
    busca = instance_double(Onboarding::Empresa::Descoberta)
    allow(Onboarding::Empresa::Descoberta).to receive(:new).and_return(busca)
    allow(busca).to receive(:perform) do
      Onboarding::Montagem::Ficha.new(Account.find(account.id)).recusar_empresa
      resultado
    end
    etapa('empresa')

    get base, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body).to eq('empresa' => nil, 'montado' => nil)
  end

  it 'depois de "nenhuma destas", o que ela conta não é comparado com as recusadas' do
    descoberta(:duvida, achada.candidata, achada.candidata)
    etapa('empresa')
    delete base, headers: admin.create_new_auth_token, as: :json
    allow(Onboarding::Montagem::Escolha).to receive(:new).and_raise('não era para comparar')

    expect(etapa('empresa', conta: 'Loja de pneus em Curitiba')).to include('situacao' => 'clara')
  end

  it 'empresa sem nome para mostrar usa o da conta' do
    descoberta(:clara, Onboarding::Empresa::Achada.new(cidade: 'Curitiba', uf: 'PR'))

    expect(etapa('empresa')['achadas'].sole).to include('nome' => 'Pneus Sul')
  end

  it 'o mesmo pedido mandado de novo, porque a rede caiu, é um trabalho só' do
    respostas = Array.new(2) do
      post base, params: { etapa: 'empresa', vez: 'a1' }, headers: admin.create_new_auth_token, as: :json
      response.parsed_body
    end

    expect(respostas.first).to include('status' => 'pending')
    expect(respostas.last).to eq(respostas.first)
    expect(Crm::Ai::InteractiveJob).to have_been_enqueued.once
  end

  it 'recusa etapa que não existe' do
    post base, params: { etapa: 'apagar' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
  end
end
