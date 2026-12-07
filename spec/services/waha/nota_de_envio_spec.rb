require 'rails_helper'

# #3464: a nota técnica do conector WAHA ("Não foi possível enviar uma mensagem") sai da conversa, e a resposta que não
# saiu fica como não enviada, com o motivo e o "Enviar de novo".
describe Waha::NotaDeEnvio do
  let(:channel) do
    create(:channel_api, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1' })
  end
  let(:inbox) { channel.inbox }
  let(:account) { channel.account }
  let(:connector) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:conversation) { create(:conversation, inbox: inbox, account: account) }
  let(:resposta) do
    create(:message, message_type: :outgoing, inbox: inbox, account: account, conversation: conversation, sender: agent,
                     content: 'Seu boleto vence amanhã.')
  end
  let(:erro_da_sessao) do
    <<~ERRO.chomp
      API Error: Request failed with status code 422
      Data: {
        "error": "Session status is not as expected. Try again later or restart the session",
        "session": "s1",
        "status": "FAILED",
        "expected": [
          "WORKING"
        ]
      }
    ERRO
  end
  let(:link_do_job) { 'https://wa-hub.example/jobs/queue/chatwoot.waha%20%7C%20inbox/6149' }
  let(:desconectada) do
    'O WhatsApp desta caixa está desconectado. Quem cuida da caixa precisa reconectar. Se não for você, avise essa pessoa. ' \
      'Depois, toque em Enviar de novo.'
  end
  let(:geral) { 'Toque em Enviar de novo. Se não sair outra vez, responda pelo celular deste WhatsApp.' }

  def nota(erro = erro_da_sessao)
    <<~NOTA
      ⚠️ **Não foi possível enviar uma mensagem no WhatsApp.**
      ❌ Não há mais tentativas restantes. Por favor, tente novamente mais tarde.
      Tentativa: 3 / 3
      Detalhes: [inbox | message_created => 6149](#{link_do_job})
      ```

      #{erro}
      ```
    NOTA
  end

  before do
    account.update!(locale: 'pt_BR')
    channel.update!(additional_attributes: channel.additional_attributes.merge('account_token_owner_user_id' => connector.id))
    resposta
  end

  after { Current.reset }

  def criar(content: nota, user: connector, alvo: resposta, target: conversation, private: true)
    Current.user = user
    attributes = alvo ? { in_reply_to: alvo.id } : {}
    create(:message, message_type: :outgoing, private: private, inbox: inbox, account: account, conversation: target,
                     sender: user, content: content, content_attributes: attributes).reload
  ensure
    Current.user = nil
  end

  def intacta?(message, content = nota)
    message.outgoing? && message.private && message.content == content && !Waha::RichNative::Inbound.hidden?(message)
  end

  it 'com a caixa desconectada, a resposta fica como não enviada, com o motivo e a marca' do
    criar

    expect(resposta.reload).to be_failed
    expect(resposta.external_error).to eq(desconectada)
    expect(resposta.content_attributes[described_class::MARCA]).to be(true)
  end

  it 'a nota vira registro escondido, fora da conversa, da IA e do webhook' do
    message = criar

    expect(Waha::RichNative::Inbound.hidden?(message)).to be(true)
    expect(message.private).to be(false)
    expect(message.content).to eq('Uma resposta não saiu pelo WhatsApp')
    expect(message.processed_message_content).to eq('Uma resposta não saiu pelo WhatsApp')
    expect(message.content_attributes['in_reply_to']).to eq(resposta.id)
    expect(message.webhook_sendable?).to be(false)
  end

  it 'guarda no log a mensagem e o job do motor, sem o link' do
    allow(Rails.logger).to receive(:warn)

    criar

    expect(Rails.logger).to have_received(:warn)
      .with(include("message=#{resposta.id}", 'desconectada=true', 'job=message_created => 6149'))
    expect(Rails.logger).not_to have_received(:warn).with(include('wa-hub'))
  end

  it 'com outro erro, o texto geral, que leva ao mesmo caminho' do
    criar(content: nota('API Error: Request failed with status code 500Data: <unparsable>'))

    expect(resposta.reload).to be_failed
    expect(resposta.external_error).to eq(geral)
  end

  it 'a sessão ativa no erro não é caixa desconectada' do
    criar(content: nota(erro_da_sessao.sub('"FAILED"', '"WORKING"')))

    expect(resposta.reload.external_error).to eq(geral)
  end

  it 'a sessão reiniciando (STARTING) é passageira: vai com o texto geral' do
    criar(content: nota(erro_da_sessao.sub('"FAILED"', '"STARTING"')))

    expect(resposta.reload.external_error).to eq(geral)
  end

  %w[STOPPED SCAN_QR_CODE].each do |estado|
    it "a sessão #{estado} também é caixa desconectada" do
      criar(content: nota(erro_da_sessao.sub('"FAILED"', %("#{estado}"))))

      expect(resposta.reload.external_error).to eq(desconectada)
    end
  end

  it 'o erro que impede a troca vai ao log com o motivo, sem o texto da nota' do
    allow(Rails.logger).to receive(:error)
    allow(described_class).to receive(:marcar_nao_enviada).and_raise(ActiveRecord::StatementInvalid, 'lock timeout')

    criar

    expect(Rails.logger).to have_received(:error).with(include('ActiveRecord::StatementInvalid: lock timeout'))
    expect(Rails.logger).not_to have_received(:error).with(include('Session status'))
  end

  it 'a resposta que já estava como não enviada guarda o motivo dela e só perde a nota' do
    resposta.update!(status: :failed, external_error: 'Mensagem não enviada: o WhatsApp desta caixa está sendo reconectado.')

    message = criar

    expect(resposta.reload.external_error).to eq('Mensagem não enviada: o WhatsApp desta caixa está sendo reconectado.')
    expect(resposta.content_attributes).not_to have_key(described_class::MARCA)
    expect(Waha::RichNative::Inbound.hidden?(message)).to be(true)
  end

  it 'deixa tudo como veio quando o motivo não pode ser montado' do
    allow(I18n).to receive(:t).and_call_original
    allow(I18n).to receive(:t).with(described_class::TEXTOS[:desconectada], any_args).and_raise(I18n::ArgumentError)

    expect(intacta?(criar)).to be(true)
    expect(resposta.reload).to be_sent
  end

  it 'quando a resposta não pode ser gravada, a nota também volta como veio' do
    allow(described_class).to receive(:marcar_nao_enviada).and_raise(ActiveRecord::StatementInvalid)

    expect(intacta?(criar)).to be(true)
    expect(resposta.reload).to be_sent
  end

  it 'não mexe na nota de quem não é o conector' do
    expect(intacta?(criar(user: agent))).to be(true)
    expect(resposta.reload).to be_sent
  end

  it 'não mexe em outra nota do conector' do
    texto = "⚠️ **chatwoot.scheduled | message.cleanup: Falha ao executar tarefa agendada**\nTentativa: 3 / 3"

    expect(intacta?(criar(content: texto), texto)).to be(true)
    expect(resposta.reload).to be_sent
  end

  it 'não mexe em mensagem que não é nota' do
    message = criar(private: false)

    expect(message).to be_outgoing
    expect(message.content).to eq(nota)
    expect(resposta.reload).to be_sent
  end

  it 'sem in_reply_to, não mexe em nada' do
    expect(intacta?(criar(alvo: nil))).to be(true)
  end

  it 'com in_reply_to de outra conversa, não mexe em nada' do
    outra = create(:conversation, inbox: inbox, account: account)

    expect(intacta?(criar(target: outra))).to be(true)
    expect(resposta.reload).to be_sent
  end

  it 'a resposta que já foi entregue fica como está, e a nota também' do
    resposta.update!(status: :delivered)

    expect(intacta?(criar)).to be(true)
    expect(resposta.reload).to be_delivered
  end

  it 'a resposta editada (saiu com o texto anterior) fica como está' do
    resposta.update!(content_attributes: { Waha::RichNative::Edits::HISTORY_KEY => [{ 'content' => 'Antes' }] })

    expect(intacta?(criar)).to be(true)
    expect(resposta.reload).to be_sent
  end

  it 'não mexe em caixa que não é WAHA comum' do
    outra = create(:channel_api, account: account).inbox
    alvo = create(:conversation, inbox: outra, account: account)
    deles = create(:message, message_type: :outgoing, inbox: outra, account: account, conversation: alvo, sender: agent)

    Current.user = connector
    message = create(:message, message_type: :outgoing, private: true, inbox: outra, account: account, conversation: alvo,
                               sender: connector, content: nota, content_attributes: { in_reply_to: deles.id }).reload
    Current.user = nil

    expect(intacta?(message)).to be(true)
    expect(deles.reload).to be_sent
  end
end
