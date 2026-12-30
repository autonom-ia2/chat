require 'rails_helper'

# #4259 com #4265 — a trava por id, a mensagem de lista de transmissão, a que chega atrasada e o histórico, juntos.
RSpec.describe Waha::Trazidas::Gravar do
  include_context 'with caixa que voltou'

  let(:robo) { create(:agent_bot, account: account, outgoing_url: 'https://robo.example/hook') }
  let(:trazida) { trazida_em_andamento }
  let!(:conversa) { conversa_da_caixa }

  # Como o conector entrega ao vivo: com o token do dono, o id do WhatsApp e as marcas dele.
  def ao_vivo_com_id(codigo, tipo: 'incoming', **marcas)
    Current.user = dono
    dados = ActionController::Parameters.new(content: 'Oi', message_type: tipo, source_id: codigo, content_attributes: marcas)
    Messages::MessageBuilder.new(dono, conversa.reload, dados).perform
  ensure
    Current.reset
  end

  def no_robo
    create(:agent_bot_inbox, inbox: caixa, agent_bot: robo)
    conversa.update!(ai_assignee: robo)
  end

  def situacao = conversa.reload.slice('status', 'assignee_id', 'assignee_agent_bot_id', 'ai_assignee_type', 'waiting_since')

  it 'a do histórico não chama robô nem vai à equipe como nova, mesmo com as marcas de lista e de hora', :aggregate_failures do
    no_robo
    trazida
    antes = situacao
    allow(Rails.configuration.dispatcher).to receive(:dispatch)
    marcas = { Waha::ListaDeTransmissao::CHAVE => true, Waha::ListaDeTransmissao::COM_A_EQUIPE => true,
               Waha::MensagemAtrasada::CHAVE => (agora - 1.day).to_i }

    resultado = gravar(trazida, do_historico('A1', hora: agora - 1.day, content_attributes: marcas))

    expect(resultado.nome).to eq('criada')
    expect(resultado.mensagem.reload.content_attributes.keys).not_to include(*marcas.keys)
    expect(Rails.configuration.dispatcher).not_to have_received(:dispatch).with('message.created', any_args)
    expect(situacao).to eq(antes)
  end

  it 'a de lista repetida pelo conector entra uma vez, marcada, e fica com a equipe', :aggregate_failures do
    no_robo
    primeira = ao_vivo_com_id('L1', waha_broadcast_list: true)

    expect(ao_vivo_com_id('L1', waha_broadcast_list: true)).to eq(primeira)
    expect(Waha::ListaDeTransmissao.com_a_equipe?(primeira)).to be(true)
    expect(caixa.messages.incoming.count).to eq(1)
    expect(conversa.reload).to have_attributes(status: 'open', ai_assignee: nil)
  end

  it 'a atrasada repetida entra uma vez, com a hora em que foi escrita', :aggregate_failures do
    primeira = ao_vivo_com_id('T1', waha_sent_at: (agora - 3.hours).to_i)

    expect(ao_vivo_com_id('T1', waha_sent_at: (agora - 3.hours).to_i)).to eq(primeira)
    expect(Waha::MensagemAtrasada.atrasada?(primeira)).to be(true)
    expect(caixa.messages.incoming.count).to eq(1)
  end

  it 'a pergunta que veio no histórico não prende a de lista no nome do robô' do
    no_robo
    gravar(trazida, do_historico('A1', hora: agora - 2.hours, texto: 'Qual o preço?'))

    ao_vivo_com_id('L1', waha_broadcast_list: true)

    expect(conversa.reload.ai_assignee).to be_nil
  end

  describe 'a resposta que a equipe deu pelo celular e veio no histórico' do
    def trazer_resposta(hora)
      gravar(trazida, do_historico('R1', hora: hora, nossa: true, texto: 'Já resolvi')).mensagem
    end

    it 'cala o robô na mensagem atrasada, e continua uma só quando chega também ao vivo', :aggregate_failures do
      resposta = trazer_resposta(agora - 2.hours)
      ao_vivo = ao_vivo_com_id('R1', tipo: 'outgoing', external_echo: true, waha_sent_at: (agora - 2.hours).to_i)
      pergunta = ao_vivo_com_id('T1', waha_sent_at: (agora - 3.hours).to_i)

      expect(ao_vivo).to eq(resposta)
      expect(Waha::MensagemAtrasada.respondida?(pergunta)).to be(true)
    end

    it 'não cala quando a entrega ao vivo dela diz que foi um robô de fora, pela API do motor', :aggregate_failures do
      resposta = trazer_resposta(agora - 2.hours)
      ao_vivo_com_id('R1', tipo: 'outgoing', external_echo: true, waha_from_api: true)
      pergunta = ao_vivo_com_id('T1', waha_sent_at: (agora - 3.hours).to_i)

      expect(resposta.reload.content_attributes).to include('waha_from_api' => true, 'history_import' => true)
      expect(Waha::MensagemAtrasada.respondida?(pergunta)).to be(false)
    end

    it 'não cala a pergunta que o cliente escreveu depois dela' do
      trazer_resposta(agora - 4.hours)
      pergunta = ao_vivo_com_id('T1', waha_sent_at: (agora - 3.hours).to_i)

      expect(Waha::MensagemAtrasada.respondida?(pergunta)).to be(false)
    end
  end
end
