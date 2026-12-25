require 'rails_helper'

# #4083 — a pessoa toca em "Sim, pode fazer" e o servidor ou a internet caem no meio. A tela repete o mesmo pedido
# sozinha, e o cliente não pode receber a mensagem duas vezes. O que cai aqui é de verdade: a mensagem é gravada pela
# plataforma, e a queda vem antes de alguém anotar o desfecho.
RSpec.describe 'Guia da Plataforma — ação que ficou sem desfecho', type: :request do
  # O corte do rack-timeout não é StandardError: passa por todo `rescue` comum.
  let(:queda) { Class.new(Exception) } # rubocop:disable Lint/InheritException
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:conversa) { create(:conversation, account: account) }
  let(:turno) do
    guardada = Autonomia::Guide::Conversa.create!(account: account, user: admin, titulo: 'manda para a Rita')
    Autonomia::Guide::Turno.abrir(conversa: guardada, pedido_id: SecureRandom.uuid, pergunta: 'manda', tela: 'home')
  end
  let(:mensagem) do
    { acao: 'POST conversations/:conversation_id/messages',
      dados: { descricao: 'Mandar para a Rita', caminho: { conversation_id: conversa.display_id }, corpo: { content: 'Sua proposta chegou.' } } }
  end

  before { allow(Autonomia::Guide::Seed).to receive(:eligible?).and_return(true) }

  def executar(pedido_id: turno.pedido_id, repeticao: false, **pedido)
    post "/api/v1/accounts/#{account.id}/autonomia/guide/acoes/#{repeticao ? 'repetir' : 'executar'}",
         params: mensagem.merge(pedido_id: pedido_id).merge(pedido),
         headers: admin.create_new_auth_token, as: :json
    response.parsed_body
  end

  def com_cartao
    turno.update!(acao: { nome: mensagem[:acao], dados: mensagem[:dados], descricao: { frase: 'Mandar para a Rita' } })
  end

  def recusar
    post "/api/v1/accounts/#{account.id}/autonomia/guide/acoes/recusar",
         params: { pedido_id: turno.pedido_id }, headers: admin.create_new_auth_token, as: :json
    response.parsed_body if response.body.present?
  end

  def enviadas = conversa.messages.outgoing.where(content: 'Sua proposta chegou.').count

  # A primeira execução faz a ação e cai antes de anotar; as seguintes são as de verdade.
  def cair_depois_de_executar
    chamadas = 0
    allow_any_instance_of(Autonomia::Guide::AcaoConfirmada).to receive(:registrar).and_wrap_original do |original, *args| # rubocop:disable RSpec/AnyInstance
      chamadas += 1
      raise queda, 'corte dos 15s' if chamadas == 1

      original.call(*args)
    end
    executar
    expect(response).to have_http_status(:internal_server_error)
  end

  it 'caiu depois de mandar e antes de anotar: a repetição não manda de novo e diz que foi feita', :aggregate_failures do
    cair_depois_de_executar
    expect(turno.reload.acao_estado).to eq('comecou')

    corpo = executar(repeticao: true)

    expect(corpo).to include('mensagem' => I18n.t('autonomia.guide.done'))
    expect(enviadas).to eq(1)
    expect(turno.reload.acao_estado).to eq('feita')
  end

  # Gravada na conversa e sem sinal de que saiu: quem sabe é o WhatsApp, que devolve o número dela.
  describe 'pelo WhatsApp, a mensagem gravada' do
    let(:conversa) do
      caixa = create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false).inbox
      contato = create(:contact, account: account)
      vinculo = create(:contact_inbox, contact: contato, inbox: caixa, source_id: '5511999990000')
      create(:conversation, account: account, inbox: caixa, contact: contato, contact_inbox: vinculo)
    end

    before { cair_depois_de_executar }

    it 'que ainda está saindo faz a tela esperar; a que não saiu aponta a conversa, sem mandar de novo', :aggregate_failures do
      expect(executar(repeticao: true)).to include('acao_estado' => 'executando')
      expect(response).to have_http_status(:conflict)

      travel 30.seconds do
        corpo = executar(repeticao: true)
        expect(corpo).to include('acao_estado' => 'sem_certeza')
        expect(corpo['tela']).to include('route_name' => 'inbox_conversation', 'params' => { 'conversation_id' => conversa.display_id.to_s })
      end
      expect(enviadas).to eq(1)
    end

    it 'que saiu está feita', :aggregate_failures do
      conversa.messages.outgoing.last.update!(source_id: 'wamid.1')

      expect(executar(repeticao: true)).to include('mensagem' => I18n.t('autonomia.guide.done'))
      expect(enviadas).to eq(1)
    end
  end

  it 'um toque novo depois da queda também não manda de novo' do
    cair_depois_de_executar

    executar

    expect(enviadas).to eq(1)
  end

  it 'caiu antes de mandar: diz que não foi feita, e só o toque novo manda', :aggregate_failures do
    acoes = instance_double(Autonomia::Guide::Acoes, desfazivel?: false)
    allow(acoes).to receive(:executar).and_raise(queda, 'corte dos 15s')
    allow(Autonomia::Guide::Acoes).to receive(:new).and_return(acoes)
    executar
    expect(response).to have_http_status(:internal_server_error)
    allow(Autonomia::Guide::Acoes).to receive(:new).and_call_original

    expect(executar(repeticao: true)).to include('acao_estado' => 'nao_feita')
    expect(response).to have_http_status(:conflict)
    expect(enviadas).to eq(0)

    executar
    expect(response).to have_http_status(:ok)
    expect(enviadas).to eq(1)
  end

  # O robô ou um colega escreveu no mesmo instante, ou o texto mudou ao ser gravado: pode ser ela.
  it 'outra mensagem saiu no mesmo intervalo: não afirma nada e aponta a conversa', :aggregate_failures do
    turno.update!(acao_estado: 'comecou', diagnostico: { 'acao_comecou_em' => 1.minute.ago.iso8601(6) })
    create(:message, account: account, conversation: conversa, message_type: :outgoing, content: 'Outra coisa')

    corpo = executar(repeticao: true)

    expect(corpo).to include('acao_estado' => 'sem_certeza')
    expect(corpo['tela']).to include('route_name' => 'inbox_conversation', 'params' => { 'conversation_id' => conversa.display_id.to_s })
    expect(enviadas).to eq(0)
    expect(turno.reload.acao_estado).to eq('comecou')
  end

  it 'a nota interna com o mesmo texto não conta como mensagem enviada', :aggregate_failures do
    turno.update!(acao_estado: 'comecou', diagnostico: { 'acao_comecou_em' => 1.minute.ago.iso8601(6) })
    create(:message, account: account, conversation: conversa, message_type: :outgoing, sender: admin, private: true,
                     content: 'Sua proposta chegou.')

    expect(executar(repeticao: true)).to include('acao_estado' => 'sem_certeza')
    expect(turno.reload.acao_estado).to eq('comecou')
  end

  it 'a ação que não se confere pelo dado não executa de novo e aponta a tela dela', :aggregate_failures do
    turno.update!(acao_estado: 'comecou', diagnostico: { 'acao_comecou_em' => 1.minute.ago.iso8601(6) })
    etiqueta = create(:label, account: account)

    corpo = executar(repeticao: true, acao: 'DELETE labels/:id', dados: { descricao: 'Apagar', caminho: { id: etiqueta.id } })

    expect(corpo).to include('acao_estado' => 'sem_certeza')
    expect(corpo['tela']).to include('route_name' => 'labels_list')
    expect(Label.exists?(etiqueta.id)).to be(true)
  end

  it 'a issue do Linear se confere na conversa em que ela aparece' do
    turno.update!(acao_estado: 'comecou', diagnostico: { 'acao_comecou_em' => 1.minute.ago.iso8601(6) })
    issue = { descricao: 'Vincular', corpo: { conversation_id: conversa.display_id, issue_id: 'ABC-1', title: 'Erro' } }

    corpo = executar(repeticao: true, acao: 'POST integrations/linear/link_issue', dados: issue)

    expect(corpo['tela']).to include('route_name' => 'inbox_conversation',
                                     'params' => { 'conversation_id' => conversa.display_id.to_s })
  end

  # O corte dos 15s cai dentro da chamada interna, que o devolve como 500: não pode virar "não consegui".
  it 'cortada depois de gravar a mensagem, a ação não vira falha: confere pelo dado na mesma hora', :aggregate_failures do
    allow_any_instance_of(Messages::MessageBuilder).to receive(:perform).and_wrap_original do |original| # rubocop:disable RSpec/AnyInstance
      original.call
      raise queda, 'corte dos 15s'
    end

    executar

    expect(response).to have_http_status(:ok)
    expect(turno.reload.acao_estado).to eq('feita')
    expect(enviadas).to eq(1)
  end

  it 'a repetição de uma recusa devolve a mesma recusa, sem tentar de novo; o toque novo tenta', :aggregate_failures do
    turno.update!(acao_estado: 'falhou', acao_resultado: 'O canal está desligado.')

    expect(executar(repeticao: true)).to include('error' => 'O canal está desligado.', 'acao_estado' => 'falhou')
    expect(response).to have_http_status(:unprocessable_entity)
    expect(enviadas).to eq(0)

    executar
    expect(enviadas).to eq(1)
  end

  it 'a repetição de uma ação já feita devolve o resultado guardado', :aggregate_failures do
    executar

    expect(executar(repeticao: true)).to include('acao_estado' => 'feita', 'mensagem' => I18n.t('autonomia.guide.done'))
    expect(response).to have_http_status(:conflict)
    expect(enviadas).to eq(1)
  end

  # O primeiro envio nem chegou ao servidor: a repetição é ele.
  it 'internet que caiu antes de o pedido chegar: a repetição faz a ação uma vez', :aggregate_failures do
    executar(repeticao: true)

    expect(response).to have_http_status(:ok)
    expect(enviadas).to eq(1)
  end

  it 'dois toques juntos: o segundo espera, e a repetição dele recebe o que o primeiro fez', :aggregate_failures do
    segundo = nil
    allow_any_instance_of(Autonomia::Guide::AcaoConfirmada).to receive(:registrar).and_wrap_original do |original, *args| # rubocop:disable RSpec/AnyInstance
      segundo ||= Autonomia::Guide::AcaoConfirmada.new(
        account: account, user: admin, account_user: admin.account_users.first,
        pedido: { acao: mensagem[:acao], dados: mensagem[:dados], pedido_id: turno.pedido_id }
      ).perform
      original.call(*args)
    end

    executar

    expect(segundo.estado).to eq('executando')
    expect(enviadas).to eq(1)
    expect(executar(repeticao: true)).to include('acao_estado' => 'feita')
    expect(enviadas).to eq(1)
  end

  it 'com pedido_id de um turno que não existe, a repetição não executa', :aggregate_failures do
    corpo = executar(pedido_id: SecureRandom.uuid, repeticao: true)

    expect(corpo).to include('acao_estado' => 'sem_certeza')
    expect(corpo['tela']).to include('route_name' => 'inbox_conversation')
    expect(enviadas).to eq(0)
  end

  # #4085 — o "Não" fica guardado, e mudar de ideia continua valendo.
  it 'guarda a recusa, e o "Sim" depois dela ainda manda', :aggregate_failures do
    com_cartao
    recusar

    expect(response).to have_http_status(:no_content)
    expect(turno.reload.acao_estado).to eq('cancelada')

    # O "Sim" de outra aba, que não tinha chegado, volta sozinho: a pessoa já recusou.
    expect(executar(repeticao: true)).to include('acao_estado' => 'cancelada')
    expect(turno.reload.acao_estado).to eq('cancelada')
    expect(enviadas).to eq(0)

    executar

    expect(enviadas).to eq(1)
    expect(turno.reload.acao_estado).to eq('feita')
  end

  describe 'o "Não" numa aba velha, com o "Sim" já dado em outra' do
    before { com_cartao }

    it 'já feita: responde o que foi feito', :aggregate_failures do
      executar

      expect(recusar).to include('acao_estado' => 'feita', 'mensagem' => turno.reload.acao_resultado, 'execucao' => be_present)
      expect(turno.acao_estado).to eq('feita')
      expect(enviadas).to eq(1)
    end

    it 'o servidor caiu depois de mandar: confere e diz que foi feita', :aggregate_failures do
      cair_depois_de_executar

      expect(recusar).to include('acao_estado' => 'feita')
      expect(enviadas).to eq(1)
    end

    it 'o servidor caiu antes de mandar: vale o "Não", e a outra aba que volta sozinha não manda', :aggregate_failures do
      turno.update!(acao_estado: 'comecou', diagnostico: { 'acao_comecou_em' => 1.minute.ago.iso8601(6) })
      recusar

      expect(response).to have_http_status(:no_content)
      expect(turno.reload.acao_estado).to eq('cancelada')
      expect(executar(repeticao: true)).to include('acao_estado' => 'cancelada')
      expect(enviadas).to eq(0)
    end

    it 'nem o dado diz: aponta a tela, sem marcar recusa', :aggregate_failures do
      turno.update!(acao_estado: 'comecou', diagnostico: { 'acao_comecou_em' => 1.minute.ago.iso8601(6) })
      create(:message, account: account, conversation: conversa, message_type: :outgoing, content: 'Outra coisa')

      expect(recusar).to include('acao_estado' => 'sem_certeza', 'tela' => include('route_name' => 'inbox_conversation'))
      expect(turno.reload.acao_estado).to eq('comecou')
    end

    it 'ainda sendo feita: diz que está, sem mexer', :aggregate_failures do
      chave = "autonomia:guide:acao:#{turno.id}"
      Redis::LockManager.new.lock(chave, 30.seconds)

      expect(recusar).to include('acao_estado' => 'executando')
      expect(turno.reload.acao_estado).to be_nil
    ensure
      Redis::LockManager.new.unlock(chave)
    end
  end
end
