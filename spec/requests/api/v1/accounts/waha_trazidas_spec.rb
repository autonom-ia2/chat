require 'rails_helper'

# #3326 — o que as telas de conexão pedem: se dá para trazer conversas nesta caixa, qual período, e os pedidos de trazer e de
# continuar.
RSpec.describe 'Trazer as conversas do período desconectado', :aggregate_failures, type: :request do
  include_context 'with caixa que voltou'

  let(:indisponivel) { { 'disponivel' => false, 'recebe_grupos' => false, 'queda' => nil, 'trazida' => nil } }

  def endereco(inbox = caixa)
    "/api/v1/accounts/#{account.id}/waha_inboxes/#{inbox.id}/trazida"
  end

  def ver(pessoa = dono, inbox: caixa)
    get endereco(inbox), headers: pessoa.create_new_auth_token, as: :json
    response.parsed_body
  end

  def pedir(pessoa = dono, inbox: caixa, **escolha)
    post endereco(inbox), params: escolha, headers: pessoa.create_new_auth_token, as: :json
    response.parsed_body
  end

  def continuar(pessoa = dono)
    post "#{endereco}/continuar", headers: pessoa.create_new_auth_token, as: :json
    response.parsed_body
  end

  describe 'quando a tela oferece' do
    it 'com o motor pronto, a caixa conectada e uma queda registrada: oferece o período dela' do
      expect(ver).to eq('disponivel' => true, 'recebe_grupos' => false, 'queda' => { 'de' => caiu.to_i, 'ate' => voltou.to_i },
                        'trazida' => nil)
    end

    it 'sem a trava liberada na caixa, que é o padrão: nada, e o pedido e o continuar são recusados' do
      trazida_em_andamento(situacao: :parou, desfecho: 'parou', terminou_em: agora)
      sem_trava = canal.additional_attributes.except(Waha::Trazidas::LIBERADA)

      [sem_trava, sem_trava.merge(Waha::Trazidas::LIBERADA => false), sem_trava.merge(Waha::Trazidas::LIBERADA => 'true')].each do |atributos|
        canal.update!(additional_attributes: atributos)
        expect(ver).to eq(indisponivel)
        expect(pedir(periodo: 'queda')).to eq('error' => 'indisponivel')
        expect(response).to have_http_status(:unprocessable_entity)
        expect(continuar).to eq('error' => 'indisponivel')
        expect(response).to have_http_status(:unprocessable_entity)
      end
      expect(Waha::Trazida.last.situacao).to eq('parou')

      canal.update!(additional_attributes: sem_trava.merge(Waha::Trazidas::LIBERADA => true))
      expect(ver).to include('disponivel' => true)
    end

    it 'a trava é de cada caixa: liberar uma não oferece na outra do mesmo motor' do
      outra = caixa_do_motor(account, dono, sessao: '5511900000003')
      outra.update!(additional_attributes: outra.additional_attributes.except(Waha::Trazidas::LIBERADA))
      queda(outra.inbox, desde: caiu, ate: voltou)

      expect(ver).to include('disponivel' => true)
      expect(ver(inbox: outra.inbox)).to eq(indisponivel)
    end

    it 'sem a capacidade do motor, e sem notícia dele: nada' do
      motor_declara('device_read' => true)
      expect(ver).to eq(indisponivel)

      motor_declara('history_import' => 'sim')
      expect(ver).to eq(indisponivel)

      memoria.clear
      expect(ver).to eq(indisponivel)
    end

    it 'caixa desconectada, com o conector desligado ou nunca conectada: nada' do
      aberta = Waha::Conexao.abertas.find_by!(inbox_id: caixa.id)
      [{ caiu_em: agora }, { caiu_em: nil, conector_desligado_em: agora }, { conector_desligado_em: nil, conectada_em: nil }].each do |estado|
        aberta.update!(estado)
        expect(ver).to eq(indisponivel)
      end
    end

    it 'caixa sem o dono do conector gravado, ou de outro tipo: nada, e o pedido é recusado' do
      canal.update!(additional_attributes: canal.additional_attributes.except('account_token_owner_user_id'))
      expect(ver).to eq(indisponivel)

      [create(:channel_api, account: account).inbox, create(:inbox, account: account)].each do |outra|
        expect(ver(inbox: outra)).to eq(indisponivel)
        expect(pedir(inbox: outra, periodo: '7')).to eq('error' => 'indisponivel')
        expect(response).to have_http_status(:unprocessable_entity)
      end
    end
  end

  describe 'o resultado da última vez' do
    let(:recente) { -> { ver['trazida']['recente'] } }

    before { trazida_em_andamento(situacao: :pronta, desfecho: 'pronta', terminou_em: agora, trazidas: 9, sem_resposta: 2) }

    it 'é notícia por 3 dias; depois, os números ficam e a tela não os mostra como de agora' do
      expect(recente.call).to be(true)
      mais_tarde(agora + 3.days - 1.minute)
      expect(recente.call).to be(true)
      mais_tarde(agora + 3.days)
      expect(recente.call).to be(false)
    end

    it 'deixa de ser notícia quando a caixa cai e volta depois dele' do
      queda(caixa, desde: agora + 1.hour, ate: agora + 2.hours)
      mais_tarde(agora + 3.hours)
      expect(recente.call).to be(false)
    end

    it 'a que falhou sem trazer nada tem o mesmo prazo' do
      Waha::Trazida.last.update!(situacao: :falhou, desfecho: 'falhou', trazidas: 0)
      expect(ver['trazida']).to include('situacao' => 'falhou', 'recente' => true)
      mais_tarde(agora + 3.days)
      expect(recente.call).to be(false)
    end
  end

  describe 'quem pode' do
    it 'quem não pode reconectar a caixa não vê, não pede e não continua' do
      atendente = create(:user, account: account, role: :agent)
      create(:inbox_member, inbox: caixa, user: atendente)

      [-> { ver(atendente) }, -> { pedir(atendente, periodo: '7') }, -> { continuar(atendente) }].each do |pedido|
        pedido.call
        expect(response).to have_http_status(:unauthorized)
      end
      expect(Waha::Trazida.count).to eq(0)
    end

    it 'quem gerencia, quem recebeu a caixa por convite e o membro autorizado podem' do
      convidado = create(:user, account: account, role: :agent)
      canal.update!(additional_attributes: canal.additional_attributes.merge('autonomia_invite_connection' => { 'user_id' => convidado.id }))
      membro = create(:user, account: account, role: :agent)
      create(:inbox_member, inbox: caixa, user: membro)

      with_modified_env(WAHA_RECONEXAO_DO_MEMBRO_CONTAS: 'all') do
        [dono, convidado, membro].each { |pessoa| expect(ver(pessoa)).to include('disponivel' => true) }
      end
    end

    it 'a caixa de outra conta não é achada' do
      ver(inbox: caixa_do_motor(create(:account), dono, sessao: '5511900000009').inbox)
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'o pedido' do
    it 'a queda inteira entra na fila, sem grupos' do
      corpo = pedir(periodo: 'queda')

      expect(response).to have_http_status(:ok)
      expect(corpo['trazida']).to eq('situacao' => 'fila', 'de' => caiu.to_i, 'ate' => voltou.to_i, 'chegou_em' => nil,
                                     'grupos' => false, 'recente' => false, 'trazidas' => 0, 'ja_existiam' => 0,
                                     'falharam' => 0, 'sem_resposta' => 0, 'sem_arquivo' => 0)
      expect(Waha::Trazida.last).to have_attributes(user_id: dono.id, account_id: account.id, comecar_em: agora)
    end

    it 'logo depois da volta, espera 10 minutos para começar' do
      travel_to(voltou + 3.minutes)
      pedir(periodo: 'queda')
      expect(Waha::Trazida.last.comecar_em).to eq(voltou + 10.minutes)
    end

    it 'grupos só entram em caixa de conta que recebe grupos, e só quando a pessoa pede' do
      pedir(periodo: 'queda', grupos: true)
      expect(Waha::Trazida.last.com_grupos).to be(false)

      Waha::Trazida.delete_all
      Waha::GruposDaConta.ligar!(account)
      expect(ver['recebe_grupos']).to be(true)
      pedir(periodo: 'queda')
      expect(Waha::Trazida.last.com_grupos).to be(false)

      Waha::Trazida.delete_all
      pedir(periodo: 'queda', grupos: true)
      expect(Waha::Trazida.last.com_grupos).to be(true)
    end

    it 'com uma em andamento, pedir de novo devolve a mesma' do
      2.times { pedir(periodo: 'queda') }
      pedir(periodo: '30')

      expect(response).to have_http_status(:ok)
      expect(Waha::Trazida.count).to eq(1)
    end

    it 'período que não existe, dia no futuro, além de 90 dias ou ilegível é recusado' do
      escolhas = [{ periodo: 'tudo' }, {}, { periodo: 'anterior' }, { periodo: 'dia' }, { periodo: 'dia', dia: 'ontem' },
                  { periodo: 'dia', dia: (agora + 2.days).to_date.iso8601 }, { periodo: 'dia', dia: (agora - 92.days).to_date.iso8601 }]

      escolhas.each do |escolha|
        expect(pedir(**escolha)).to eq('error' => 'periodo_invalido')
        expect(response).to have_http_status(:unprocessable_entity)
      end
      expect(Waha::Trazida.count).to eq(0)
    end
  end

  describe 'continuar' do
    it 'volta para a fila com o ponto e os números de antes' do
      trazida = trazida_em_andamento(situacao: :parou, desfecho: 'parou', erro: 'sem_sinal', terminou_em: agora, trazidas: 40, ja_existiam: 2,
                                     chegou_em: agora - 5.days, chegou_id: 'true_x_1')

      expect(continuar['trazida']).to include('situacao' => 'fila', 'trazidas' => 40, 'chegou_em' => (agora - 5.days).to_i)
      expect(trazida.reload).to have_attributes(desfecho: nil, erro: nil, terminou_em: nil, chegou_id: 'true_x_1', ja_existiam: 2)
    end

    it 'sem nada que parou, recusa' do
      expect(continuar).to eq('error' => 'nada_a_continuar')

      trazida_em_andamento(situacao: :pronta)
      expect(continuar).to eq('error' => 'nada_a_continuar')
      expect(response).to have_http_status(:unprocessable_entity)
    end
  end
end
