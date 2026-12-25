require 'rails_helper'

# O painel "O que eu sei" do Guia (#933): cada pessoa vê as dela e as da
# corretora; a de outra pessoa é 404, e a da corretora só administrador muda.
RSpec.describe 'Guia da Plataforma — o que eu sei', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:ana) { create(:user, account: account, role: :agent) }
  let(:bruno) { create(:user, account: account, role: :agent) }
  let(:base) { "/api/v1/accounts/#{account.id}/autonomia/guide_memorias" }

  before { allow(Autonomia::Guide::Seed).to receive(:eligible?).and_return(true) }

  def anotar(texto, user: nil, autor: user || admin)
    Autonomia::Guide::Memoria.create!(account: account, user: user, texto: texto, autor_id: autor.id)
  end

  describe 'GET' do
    it 'lista as da pessoa e as da corretora, no formato do contrato', :aggregate_failures do
      conversa = Autonomia::Guide::Conversa.create!(account: account, user: ana, titulo: 't')
      turno = Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'oi', tela: 'home')
      dela = Autonomia::Guide::Memoria.create!(account: account, user: ana, texto: 'Prefere respostas curtas', autor_id: ana.id,
                                               turno: turno)
      da_corretora = anotar('Funil do Zé = funil Comercial (id 12)')
      anotar('Do admin', user: admin)

      get base, headers: ana.create_new_auth_token, as: :json

      corpo = response.parsed_body
      expect(response).to have_http_status(:ok)
      expect(corpo['pessoais']).to eq([{ 'id' => dela.id, 'texto' => 'Prefere respostas curtas',
                                         'atualizada_em' => dela.updated_at.iso8601, 'aprendida_em_conversa' => conversa.id }])
      expect(corpo['corretora']).to eq([{ 'id' => da_corretora.id, 'texto' => 'Funil do Zé = funil Comercial (id 12)',
                                          'atualizada_em' => da_corretora.updated_at.iso8601, 'autor' => admin.name }])
      expect(corpo['pode_editar_corretora']).to be(false)
      expect(corpo['limites']).to eq('pessoais' => 12, 'corretora' => 20)
    end

    it 'mostra os fatos da empresa primeiro, sempre na mesma ordem' do
      anotar('Sábado não abre')
      perfil = Autonomia::Guide::PerfilDaEmpresa.new(account: account, autor: admin)
      perfil.gravar(:cidade, 'Campinas', fonte: :cnpj)
      perfil.gravar(:nome_fantasia, 'Doce Carla', fonte: :site)

      get base, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['corretora'].pluck('texto')).to eq(['Doce Carla', 'Campinas', 'Sábado não abre'])
    end

    it 'diz ao administrador que ele pode editar as da corretora' do
      get base, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['pode_editar_corretora']).to be(true)
    end

    it 'não existe em conta sem o Guia' do
      allow(Autonomia::Guide::Seed).to receive(:eligible?).and_return(false)

      get base, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'PATCH' do
    it 'corrige a própria anotação', :aggregate_failures do
      dela = anotar('Prefere respostas curtas', user: ana)

      patch "#{base}/#{dela.id}", params: { texto: '  Prefere   tópicos ' }, headers: ana.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(dela.reload.texto).to eq('Prefere tópicos')
      expect(response.parsed_body['texto']).to eq('Prefere tópicos')
    end

    it 'o administrador corrige um fato da empresa, e ele deixa de ser de fonte pública', :aggregate_failures do
      fato = Autonomia::Guide::Memoria.create!(account: account, texto: 'Campinas', chave: 'cidade', fonte: 'cnpj',
                                               conferida_em: Time.current, autor_id: admin.id)
      get base, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body['corretora'].first).to include('chave' => 'cidade', 'fonte' => 'cnpj', 'autor' => nil)

      patch "#{base}/#{fato.id}", params: { texto: 'Jundiaí' }, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to include('texto' => 'Jundiaí', 'fonte' => 'pessoa', 'autor' => admin.name)
    end

    it 'trocar o CNPJ tira o que foi lido do antigo; escrever o mesmo de outro jeito não tira nada', :aggregate_failures do
      perfil = Autonomia::Guide::PerfilDaEmpresa.new(account: account, autor: admin)
      cnpj = perfil.gravar(:cnpj, '12.345.678/0001-90', fonte: :cnpj)
      cidade = perfil.gravar(:cidade, 'Campinas', fonte: :cnpj)
      perfil.gravar(:nome_fantasia, 'Doce Carla', fonte: :site)
      perfil.gravar(:atividade, 'Confeitaria', fonte: 'pessoa')
      chaves = -> { Autonomia::Guide::Memoria.fatos_da_empresa(account).pluck(:chave) }

      patch "#{base}/#{cnpj.id}", params: { texto: '12345678000190' }, headers: admin.create_new_auth_token, as: :json
      expect(chaves.call).to include('cidade')
      expect(response.parsed_body['sairam']).to eq([])

      patch "#{base}/#{cnpj.id}", params: { texto: '98.765.432/0001-98' }, headers: admin.create_new_auth_token, as: :json
      expect(chaves.call).to contain_exactly('cnpj', 'nome_fantasia', 'atividade')
      expect(response.parsed_body['sairam']).to eq([cidade.id])
    end

    it 'recusa texto vazio ou acima de 200 caracteres', :aggregate_failures do
      dela = anotar('Prefere respostas curtas', user: ana)

      patch "#{base}/#{dela.id}", params: { texto: 'x' * 201 }, headers: ana.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)

      patch "#{base}/#{dela.id}", params: { texto: ' ' }, headers: ana.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(dela.reload.texto).to eq('Prefere respostas curtas')
    end

    # AC-M3
    it 'na da corretora, só administrador: a Ana recebe 403', :aggregate_failures do
      da_corretora = anotar('Trabalhamos com Porto')

      patch "#{base}/#{da_corretora.id}", params: { texto: 'Mudei' }, headers: ana.create_new_auth_token, as: :json
      expect(response).to have_http_status(:forbidden)
      expect(da_corretora.reload.texto).to eq('Trabalhamos com Porto')

      patch "#{base}/#{da_corretora.id}", params: { texto: 'Trabalhamos com Porto e Allianz' },
                                          headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
    end
  end

  describe 'DELETE' do
    it 'apaga a própria anotação' do
      dela = anotar('Prefere respostas curtas', user: ana)

      delete "#{base}/#{dela.id}", headers: ana.create_new_auth_token, as: :json

      expect(Autonomia::Guide::Memoria.exists?(dela.id)).to be(false)
    end

    it 'na da corretora, a Ana recebe 403' do
      da_corretora = anotar('Trabalhamos com Porto')

      delete "#{base}/#{da_corretora.id}", headers: ana.create_new_auth_token, as: :json

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'POST desfazer' do
    let(:perfil) { Autonomia::Guide::PerfilDaEmpresa.new(account: account, autor: admin) }
    let(:fatos) { Autonomia::Guide::Memoria.fatos_da_empresa(account) }

    def apagar(memoria, quem: admin)
      delete "#{base}/#{memoria.id}", headers: quem.create_new_auth_token, as: :json
      response.parsed_body['token']
    end

    def desfazer(token, quem: admin, onde: base)
      post "#{onde}/desfazer", params: { token: token }, headers: quem.create_new_auth_token, as: :json
      response.parsed_body['memoria'] if response.successful?
    end

    it 'o dado sai do banco na hora, e volta igual: número, texto, origem, autor e datas', :aggregate_failures do
      cidade = travel_to(2.days.ago) { perfil.gravar(:cidade, 'Campinas', fonte: :cnpj) }
      antes = cidade.reload.attributes
      token = apagar(cidade)
      expect(fatos).to be_empty
      expect(token).not_to include('Campinas')

      expect(desfazer(token)).to include('id' => cidade.id, 'texto' => 'Campinas', 'fonte' => 'cnpj')
      expect(cidade.class.find(cidade.id).attributes).to eq(antes)
      expect(desfazer(token)).to include('id' => cidade.id)
      expect(fatos.count).to eq(1)
    end

    it 'a anotação de outra pessoa volta com o nome de quem ensinou' do
      outro = create(:user, account: account, role: :administrator)
      token = apagar(anotar('Sábado não abre', autor: outro))

      expect(desfazer(token)).to include('texto' => 'Sábado não abre', 'autor' => outro.name)
    end

    it 'quem não apagou, outra conta ou comprovante mexido não trazem nada', :aggregate_failures do
      outro = create(:user, account: account, role: :administrator)
      outra_conta = create(:account)
      create(:account_user, account: outra_conta, user: admin, role: :administrator)
      token = apagar(anotar('Sábado não abre'))

      desfazer(token, quem: outro)
      expect(response).to have_http_status(:not_found)
      desfazer(token, onde: "/api/v1/accounts/#{outra_conta.id}/autonomia/guide_memorias")
      expect(response).to have_http_status(:not_found)
      ["#{token}x", '', nil].each do |errado|
        desfazer(errado)
        expect(response).to have_http_status(:not_found)
      end
      expect(Autonomia::Guide::Memoria.count).to eq(0)
    end

    it 'deixou de ser administrador: não traz de volta o da empresa', :aggregate_failures do
      token = apagar(anotar('Sábado não abre'))
      account.account_users.find_by(user: admin).update!(role: :agent)
      desfazer(token)

      expect(response).to have_http_status(:forbidden)
      expect(Autonomia::Guide::Memoria.count).to eq(0)
    end

    it 'alguém gravou o mesmo dado depois: vale o mais novo', :aggregate_failures do
      token = apagar(perfil.gravar(:cidade, 'Campinas', fonte: :cnpj))
      perfil.gravar(:cidade, 'Santos', fonte: 'pessoa')

      expect(desfazer(token)).to include('texto' => 'Santos', 'fonte' => 'pessoa')
      expect(fatos.pluck(:texto)).to eq(['Santos'])
    end

    it 'trocou de empresa depois: a cidade da antiga não volta', :aggregate_failures do
      cnpj = perfil.gravar(:cnpj, '12.345.678/0001-95', fonte: :cnpj)
      token = apagar(perfil.gravar(:cidade, 'Campinas', fonte: :cnpj))
      cnpj.corrigir('98.765.432/0001-98', autor: admin)

      expect(desfazer(token)).to be_nil
      expect(response).to have_http_status(:ok)
      expect(fatos.pluck(:chave)).to eq(['cnpj'])
    end

    it 'o que foi lido do site da empresa antiga também não volta, mesmo sem site agora', :aggregate_failures do
      cnpj = perfil.gravar(:cnpj, '12.345.678/0001-95', fonte: :cnpj)
      perfil.gravar(:site, 'docecarla.com.br', fonte: :cnpj)
      token = apagar(perfil.gravar(:o_que_vende, 'Bolos', fonte: :site))
      cnpj.corrigir('98.765.432/0001-98', autor: admin)

      expect(desfazer(token)).to be_nil
      expect(fatos.pluck(:chave)).to eq(['cnpj'])
    end

    it 'apagou o site, depois o que veio dele, e trocou de empresa: não volta' do
      cnpj = perfil.gravar(:cnpj, '12.345.678/0001-95', fonte: :cnpj)
      site = perfil.gravar(:site, 'docecarla.com.br', fonte: :cnpj)
      vende = perfil.gravar(:o_que_vende, 'Bolos', fonte: :site)
      apagar(site)
      token = apagar(vende)
      cnpj.corrigir('98.765.432/0001-98', autor: admin)

      expect(desfazer(token)).to be_nil
    end

    it 'apagou o CNPJ, depois a cidade, desfez o CNPJ e trocou de empresa: a cidade não volta' do
      cnpj = perfil.gravar(:cnpj, '12.345.678/0001-95', fonte: :cnpj)
      cidade = perfil.gravar(:cidade, 'Campinas', fonte: :cnpj)
      desfaz_o_cnpj = apagar(cnpj)
      token = apagar(cidade)
      desfazer(desfaz_o_cnpj)
      fatos.find_by(chave: 'cnpj').corrigir('98.765.432/0001-98', autor: admin)

      expect(desfazer(token)).to be_nil
    end

    it 'apagou o CNPJ, depois a cidade, e desfez os dois: os dois voltam' do
      cnpj = perfil.gravar(:cnpj, '12.345.678/0001-95', fonte: :cnpj)
      cidade = perfil.gravar(:cidade, 'Campinas', fonte: :cnpj)
      [apagar(cnpj), apagar(cidade)].each { |token| desfazer(token) }

      expect(fatos.pluck(:chave)).to contain_exactly('cnpj', 'cidade')
    end

    it 'apagou o CNPJ e a cidade: os dois voltam, em qualquer ordem' do
      cnpj = perfil.gravar(:cnpj, '12.345.678/0001-95', fonte: :cnpj)
      cidade = apagar(perfil.gravar(:cidade, 'Campinas', fonte: :cnpj))
      cnpj = apagar(cnpj)
      desfazer(cidade)
      desfazer(cnpj)

      expect(fatos.pluck(:chave)).to contain_exactly('cnpj', 'cidade')
    end
  end

  # AC-M4 — a pessoal de outra pessoa se comporta como uma que não existe.
  it 'responde 404 ao Bruno em qualquer pedido sobre a anotação da Ana', :aggregate_failures do
    dela = anotar('Prefere respostas curtas', user: ana)

    get base, headers: bruno.create_new_auth_token, as: :json
    expect(response.parsed_body['pessoais']).to eq([])

    patch "#{base}/#{dela.id}", params: { texto: 'Invadi' }, headers: bruno.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)

    delete "#{base}/#{dela.id}", headers: bruno.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
    expect(dela.reload.texto).to eq('Prefere respostas curtas')
  end

  it 'não alcança a anotação de outra conta' do
    outra = create(:account)
    create(:account_user, account: outra, user: admin, role: :administrator)
    de_fora = Autonomia::Guide::Memoria.create!(account: outra, texto: 'De outra corretora', autor_id: admin.id)

    delete "#{base}/#{de_fora.id}", headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:not_found)
  end
end
