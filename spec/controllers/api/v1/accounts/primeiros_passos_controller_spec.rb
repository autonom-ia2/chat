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

  it 'anota o que achou onde o Guia lembra da empresa, e "não é a minha" tira', :aggregate_failures do
    anotado = -> { Autonomia::Guide::Memoria.fatos_da_empresa(account).pluck(:chave, :texto).to_h }
    descoberta(:clara, achada)
    etapa('empresa')
    expect(anotado.call).to eq('site' => 'pneussul.com.br', 'nome_fantasia' => 'Pneus Sul')

    delete base, headers: admin.create_new_auth_token, as: :json
    expect(anotado.call).to be_empty
  end

  it 'do que a pessoa contou, anota o ramo que a IA entendeu, e tira se a empresa for outra', :aggregate_failures do
    anotado = -> { Autonomia::Guide::Memoria.fatos_da_empresa(account).pluck(:chave, :texto).to_h }
    descoberta(:nada)
    proposta = Onboarding::Montagem::Proposta.padrao({}).merge('ramo' => 'Loja de pneus usados')
    ia = instance_double(Onboarding::Montagem::Proposta, perform: proposta)
    allow(Onboarding::Montagem::Proposta).to receive(:new).and_return(ia)
    allow(ia).to receive(:corrigir) do
      nova = Onboarding::Montagem::Atual.de(Account.find(account.id)).merge('ramo' => 'Oficina')
      { 'proposta' => nova, 'fala' => 'Pronto.', 'mudou' => true, 'outra_empresa' => false }
    end

    etapa('empresa', conta: 'Nenhuma, eu vendo pneu usado')
    expect(anotado.call).to be_empty
    etapa('montar')
    expect(anotado.call).to eq('o_que_vende' => 'Loja de pneus usados')
    etapa('corrigir', pedido: 'Na verdade é uma oficina')
    expect(anotado.call).to eq('o_que_vende' => 'Oficina')

    delete base, headers: admin.create_new_auth_token, as: :json
    expect(anotado.call).to be_empty
  end

  it 'montada sem IA, anota as palavras dela, e a correção troca', :aggregate_failures do
    anotado = -> { Autonomia::Guide::Memoria.fatos_da_empresa(account).pluck(:chave, :texto).to_h }
    descoberta(:nada)
    etapa('empresa', conta: 'Vendo pneus usados')
    etapa('montar')
    expect(anotado.call).to eq('o_que_vende' => 'Vendo pneus usados')

    ia = instance_double(Onboarding::Montagem::Proposta)
    allow(Onboarding::Montagem::Proposta).to receive(:new).and_return(ia)
    allow(ia).to receive(:corrigir) do
      nova = Onboarding::Montagem::Atual.de(Account.find(account.id)).merge('ramo' => 'Oficina')
      { 'proposta' => nova, 'fala' => 'Pronto.', 'mudou' => true, 'outra_empresa' => false }
    end
    etapa('corrigir', pedido: 'Na verdade é uma oficina')
    expect(anotado.call).to eq('o_que_vende' => 'Oficina')
  end

  it 'montada sem IA, o CNPJ ou o site que não abriu não vira o que ela vende', :aggregate_failures do
    descoberta(:nada)
    ['81.403.412/0001-74', 'https://www.pneussul.com.br/contato'].each do |resposta|
      etapa('empresa', conta: resposta)
      expect(etapa('montar')['montado']).to be_nil
      expect(Autonomia::Guide::Memoria.fatos_da_empresa(account)).to be_empty
    end
  end

  it 'montada sem IA, o que ela contou sai quando a empresa é outra', :aggregate_failures do
    anotado = -> { Autonomia::Guide::Memoria.fatos_da_empresa(account).pluck(:chave, :texto).to_h }
    descoberta(:nada)
    etapa('empresa', conta: 'Vendo pneus usados')
    etapa('montar')

    delete base, headers: admin.create_new_auth_token, as: :json
    expect(anotado.call).to be_empty
  end

  it 'o CNPJ resolve sozinho, mesmo com candidatas na tela e sem IA' do
    descoberta(:duvida, achada.candidata, achada.candidata)
    etapa('empresa')
    allow(Onboarding::Montagem::Escolha).to receive(:new).and_return(instance_double(Onboarding::Montagem::Escolha, perform: nil))
    descoberta(:clara, achada)

    expect(etapa('empresa', conta: '81.403.412/0001-74')).to include('situacao' => 'clara')
  end

  it 'o CNPJ no meio da resposta vale mais que a frase' do
    descoberta(:clara, achada)
    etapa('empresa', conta: 'É a 81.403.412/0001-74.')

    expect(Onboarding::Empresa::Descoberta).to have_received(:new).with(hash_including(resposta: { cnpj: '81403412000174' }))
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

  describe 'o pedido de uma empresa que ela já abandonou' do
    let(:anotado) { Autonomia::Guide::Memoria.fatos_da_empresa(account).pluck(:chave, :texto).to_h }

    def na_fila(nome, **outros)
      post base, params: { etapa: nome, **outros }, headers: admin.create_new_auth_token, as: :json
      response.parsed_body['id']
    end

    # Ela disse que não era a dela, respondeu de novo, e a conta foi montada para a empresa certa.
    def trocar_de_empresa
      delete base, headers: admin.create_new_auth_token, as: :json
      descoberta(:nada)
      etapa('empresa', conta: 'Vendo bolo')
      etapa('montar')
    end

    it 'a busca atrasada não põe a antiga no lugar da nova' do
      descoberta(:clara, achada)
      antigo = na_fila('empresa', conta: '81.403.412/0001-74')
      trocar_de_empresa
      descoberta(:clara, achada)
      Crm::Ai::InteractiveJob.perform_now(antigo)

      expect(anotado).to eq('o_que_vende' => 'Vendo bolo')
    end

    it 'a montagem atrasada não anota nada: a empresa nova ainda é montada pelo pedido dela', :aggregate_failures do
      descoberta(:nada)
      etapa('empresa', conta: 'Vendo pneu usado')
      antigo = na_fila('montar')
      delete base, headers: admin.create_new_auth_token, as: :json
      etapa('empresa', conta: 'Vendo bolo')
      Crm::Ai::InteractiveJob.perform_now(antigo)

      expect(Autonomia::Guide::Memoria.fatos_da_empresa(account)).to be_empty
      expect(etapa('montar')['montado']).to be_present
      expect(anotado).to eq('o_que_vende' => 'Vendo bolo')
    end

    { 'troca o ramo' => { 'mudou' => true, 'outra_empresa' => false },
      'diz que a empresa é outra' => { 'mudou' => false, 'outra_empresa' => true } }.each do |caso, resposta|
      it "a correção atrasada que #{caso} não mexe na nova", :aggregate_failures do
        descoberta(:nada)
        etapa('empresa', conta: 'Vendo pneu usado')
        etapa('montar')
        antigo = na_fila('corrigir', pedido: 'Na verdade é uma oficina')
        trocar_de_empresa
        proposta = Onboarding::Montagem::Atual.de(account.reload).merge('ramo' => 'Oficina')
        ia = instance_double(Onboarding::Montagem::Proposta, corrigir: { 'proposta' => proposta, 'fala' => 'Pronto.', **resposta })
        allow(Onboarding::Montagem::Proposta).to receive(:new).and_return(ia)
        Crm::Ai::InteractiveJob.perform_now(antigo)

        expect(ia).to have_received(:corrigir)
        get "/api/v1/accounts/#{account.id}/ai_requests/#{antigo}", headers: admin.create_new_auth_token, as: :json
        expect(response.parsed_body['result']).to include('fala' => nil, 'mudou' => false, 'outra_empresa' => false)
        expect(anotado).to eq('o_que_vende' => 'Vendo bolo')
        expect(Onboarding::Montagem::Ficha.new(account.reload).identidade).to include('conta' => 'Vendo bolo')
      end
    end
  end

  describe 'quando ela responde com o CNPJ ou o site' do
    let(:cnpj) { '81.403.412/0001-74' }

    def a_frase(diz)
      allow(Onboarding::Montagem::DizOQueFaz).to receive(:new).and_return(instance_double(Onboarding::Montagem::DizOQueFaz, perform: diz))
    end

    it 'o CNPJ que abre resolve sozinho, mesmo com candidatas na tela' do
      descoberta(:duvida, achada.candidata, achada.candidata)
      etapa('empresa')
      allow(Onboarding::Montagem::Escolha).to receive(:new).and_raise('não era para comparar')
      descoberta(:clara, achada)

      expect(etapa('empresa', conta: cnpj)).to include('situacao' => 'clara')
      expect(Onboarding::Empresa::Descoberta).to have_received(:new).with(hash_including(resposta: { cnpj: '81403412000174' }))
    end

    # Como a transcrição do áudio o traz, com letras (o formato novo) e com um dígito errado.
    ['81.403.412/0001-74', '81403412000174', '81 403 412 0001 74', '12.ABC.345/01DE-35', '12.ABC.345/01DE-36',
     '81.403.412/0001-75'].each do |numero|
      it "o CNPJ #{numero} que não abre não monta nada, nem se vier de novo", :aggregate_failures do
        descoberta(:nada)
        2.times { expect(etapa('empresa', conta: numero)).to eq('situacao' => 'nada', 'achadas' => [], 'nao_abriu' => 'cnpj') }
        expect(etapa('montar')).to eq('empresa' => nil, 'montado' => nil)

        expect(etapa('empresa', conta: 'Vendo pneu usado')).to include('situacao' => 'clara')
      end
    end

    it 'o site que não abre não monta nada', :aggregate_failures do
      descoberta(:nada)

      expect(etapa('empresa', conta: 'https://www.pneussul.com.br/contato')).to include('situacao' => 'nada', 'nao_abriu' => 'site')
      expect(etapa('montar')['montado']).to be_nil
    end

    it 'o site sozinho que leva a uma empresa a confirmar vira a pergunta' do
      descoberta(:duvida, achada.candidata)

      expect(etapa('empresa', conta: 'pneussul.com.br')).to include('situacao' => 'duvida', 'achadas' => [include('nome' => 'Pneus Sul')])
    end

    ['Vendo pneu usado, é a 81.403.412/0001-74.', 'Meu CNPJ é 81 403 412 0001 74, da Loja 24',
     'Pneu aro 13. É 81 403 412 barra 0001 traço 74, da Loja 24'].each do |frase|
      it "acha o CNPJ no meio de '#{frase}'" do
        descoberta(:clara, achada)
        etapa('empresa', conta: frase)

        expect(Onboarding::Empresa::Descoberta).to have_received(:new).with(hash_including(resposta: { cnpj: '81403412000174' }))
      end
    end

    ['Meu CNPJ é 81.403.412/0001-74', 'meu cnpj é 81 403 412 0001 7', '81.403.412/0001-74 pneussul.com.br'].each do |frase|
      it "'#{frase}' que não abre não diz o que a empresa faz: a pergunta volta" do
        descoberta(:nada)
        a_frase(false)

        expect(etapa('empresa', conta: frase)).to eq('situacao' => 'nada', 'achadas' => [], 'nao_abriu' => 'cnpj')
      end
    end

    it 'acha o CNPJ com letras ditado no meio da frase' do
      descoberta(:clara, achada)
      etapa('empresa', conta: 'Meu CNPJ é 12 ABC 345 barra 01DE traço 35')

      expect(Onboarding::Empresa::Descoberta).to have_received(:new).with(hash_including(resposta: { cnpj: '12ABC34501DE35' }))
    end

    it 'o que ainda estava na fila quando ela desistiu não troca a resposta nova', :aggregate_failures do
      descoberta(:clara, achada)
      post base, params: { etapa: 'empresa', conta: cnpj }, headers: admin.create_new_auth_token, as: :json
      antigo = response.parsed_body['id']
      delete base, headers: admin.create_new_auth_token, as: :json
      descoberta(:nada)
      etapa('empresa', conta: 'Vendo bolo')
      descoberta(:clara, achada)
      Crm::Ai::InteractiveJob.perform_now(antigo)

      expect(Onboarding::Montagem::Ficha.new(account.reload).identidade).to eq('nome' => 'Pneus Sul', 'conta' => 'Vendo bolo')
    end

    it 'o site apresentado numa frase volta à pergunta, ou à empresa a confirmar', :aggregate_failures do
      a_frase(false)
      descoberta(:nada)
      expect(etapa('empresa', conta: 'O site é pneussul.com.br')).to include('situacao' => 'nada', 'nao_abriu' => 'site')

      descoberta(:duvida, achada.candidata)
      expect(etapa('empresa', conta: 'O site é pneussul.com.br')).to include('situacao' => 'duvida')
    end

    it 'no meio da frase e sem abrir, vale o que ela contou' do
      descoberta(:nada)
      a_frase(true)

      expect(etapa('empresa', conta: "Vendo pneu usado, CNPJ #{cnpj}")).to eq(
        'situacao' => 'clara', 'achadas' => [{ 'nome' => 'Pneus Sul', 'conta' => "Vendo pneu usado, CNPJ #{cnpj}" }]
      )
    end

    it 'um número curto ainda escolhe a candidata' do
      descoberta(:duvida, achada.candidata, achada.candidata)
      etapa('empresa')
      allow(Onboarding::Montagem::Escolha).to receive(:new) do |candidatas:, **|
        instance_double(Onboarding::Montagem::Escolha, perform: candidatas.last)
      end
      descoberta(:nada)

      expect(etapa('empresa', conta: '2')).to include('situacao' => 'clara')
    end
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

  it 'o WhatsApp conectou: o horário da empresa passa a valer nele' do
    descoberta(:clara, achada)
    etapa('empresa')
    etapa('montar')
    caixa = create(:inbox, account: account)

    expect(etapa('conectou', caixa: caixa.id)).to eq({})
    expect(caixa.reload.working_hours_enabled).to be(true)
  end

  describe 'o que ela diz enquanto conecta o WhatsApp' do
    def resposta(dados)
      allow(Onboarding::Conexao::Pedido).to receive(:new).and_return(instance_double(Onboarding::Conexao::Pedido, perform: dados))
    end

    it 'diz para onde a tela vai', :aggregate_failures do
      resposta('ir' => 'codigo', 'numero' => '', 'fala' => 'Sem problema.')

      expect(etapa('conectar', pedido: 'Não consegui ler', tela: 'qr', oficial: true))
        .to eq('ir' => 'codigo', 'numero' => '', 'fala' => 'Sem problema.')
      expect(Onboarding::Conexao::Pedido).to have_received(:new).with(hash_including(tela: 'qr', oficial: true, pedido: 'Não consegui ler'))
    end

    it 'sobre o que já está montado, corrige e fica na mesma tela', :aggregate_failures do
      descoberta(:clara, achada)
      etapa('empresa')
      etapa('montar')
      resposta('ir' => 'montagem', 'numero' => '', 'fala' => '')

      retorno = etapa('conectar', pedido: 'Quero que ela se chame Lu', tela: 'qr')
      expect(retorno['ir']).to eq('fica')
      expect(retorno).to include('montado', 'mudou')
    end
  end
end
