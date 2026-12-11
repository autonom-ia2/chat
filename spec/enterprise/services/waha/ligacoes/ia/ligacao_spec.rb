require 'rails_helper'

# #3530 — o que foi dito na ligação é conteúdo da conversa: só quem vê a conversa recebe, como uma mensagem.
describe Waha::Ligacoes::Ia::Ligacao do
  let(:account) { create(:account) }
  let(:inbox) do
    create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true }).inbox
  end
  let(:conversation) { create(:conversation, inbox: inbox, account: account) }
  let(:call) do
    create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C1', status: 'in_progress')
  end
  let(:membro) { create(:user, account: account, role: :agent) }
  let(:de_fora) { create(:user, account: account, role: :agent) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:streams_da_fala) { [] }

  before do
    create(:inbox_member, user: membro, inbox: inbox)
    de_fora
    admin
    allow(ActionCable.server).to receive(:broadcast) do |stream, payload|
      streams_da_fala << stream if payload[:event] == 'voice_call.fala'
    end
  end

  it 'a fala vai para quem vê a conversa, nunca para o canal da conta inteira' do
    described_class.new(call, criar_principal(account, nome: 'Bia'), 'chave-de-teste').fala('cliente', 'Quero cotar', 3)

    expect(streams_da_fala).to contain_exactly(membro.pubsub_token, admin.pubsub_token)
    expect(call.reload.meta['falas_ao_vivo']).to eq([{ 'lado' => 'cliente', 'texto' => 'Quero cotar', 't' => 3 }])
  end

  # #3606 C4: a instrução lê a conversa até a abertura da sessão; o que o cliente manda depois vai para a voz, uma vez.
  it 'as mensagens novas do cliente, desde a abertura da sessão, chegam à voz uma vez só' do
    bia = criar_principal(account, nome: 'Bia')
    ligacao = described_class.new(call, bia, 'chave-de-teste')
    antes = create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming, content: 'antes')
    allow(Autonomia::Agents::Voz::Instrucao).to receive(:para).and_return('instrução')
    ligacao.sessao
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, content: 'nossa')
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming, content: 'durante')

    primeira = ligacao.mensagens_novas

    expect(call.reload.meta[described_class::DESDE]).to be >= antes.id
    expect(primeira.size).to eq(1)
    expect(primeira.first[:content].first[:text]).to include('"durante"')
    expect(ligacao.mensagens_novas).to be_empty
  end

  # #3659 — o motor de voz é escolhido por ligação, pela flag da conta. Sem a flag, nada muda.
  it 'sem a flag do GPT-Live a ligação sai pela Realtime, com a sessão de sempre' do
    allow(Autonomia::Agents::Voz::Instrucao).to receive(:para).and_return('instrução')
    ligacao = described_class.new(call, criar_principal(account, nome: 'Bia'), 'chave-de-teste')

    expect(ligacao.motor_de_voz).to eq(Waha::Ligacoes::Ia::MotorDeVoz::Realtime)
    expect(ligacao.sessao.keys).to eq(%i[agent instrucoes ferramentas])
    expect(ligacao.sessao[:instrucoes]).to eq('instrução')
  end

  it 'com a flag do GPT-Live a ligação sai pelo Live, com as ferramentas e a instrução do backend' do
    account.enable_features!('agente_voz_live')
    allow(Autonomia::Agents::Voz::Instrucao).to receive(:para).and_return('instrução')
    ligacao = described_class.new(call, criar_principal(account, nome: 'Bia'), 'chave-de-teste')

    sessao = ligacao.sessao

    expect(ligacao.motor_de_voz).to eq(Waha::Ligacoes::Ia::MotorDeVoz::Live)
    # A voz fica sabendo que quem faz as ferramentas é o backend; o backend, que as executa, não recebe esse aviso.
    expect(sessao[:instrucoes]).to start_with('instrução').and include('Você não executa ferramentas')
    expect(sessao[:apoio]).to end_with("# Instruções da atendente\ninstrução")
    expect(sessao[:apoio]).not_to include('Você não executa ferramentas')
    expect(sessao[:ferramentas].pluck(:name)).to include(Autonomia::Agents::Voz::Ferramentas::ENCERRAR)
  end

  # #3662 — o sotaque é decidido uma vez por ligação, e vale para a instrução da conversa e para o clipe da saudação.
  describe 'o sotaque da ligação no GPT-Live' do
    let(:bia) { criar_principal(account, nome: 'Bia') }

    before do
      account.enable_features!('agente_voz_live')
      allow(Autonomia::Agents::Voz::Instrucao).to receive(:para).and_return('instrução')
    end

    def com_sotaque(regra)
      bia.update!(config: bia.config.merge('calls' => { 'inbound' => true, 'sotaque' => regra }))
    end

    it 'sem escolha, é o paulistano' do
      expect(described_class.new(call, bia, 'chave-de-teste').sessao[:instrucoes]).to include('sotaque paulistano da capital')
    end

    it 'pelo DDD de quem liga: a instrução e o clipe da saudação saem no sotaque da região do contato' do
      com_sotaque('modo' => 'ddd')
      conversation.contact.update!(phone_number: '+5551987654321')
      gravada = instance_double(Waha::Ligacoes::Ia::SaudacaoGravada, audio: 'clipe', segundos: nil)
      allow(Waha::Ligacoes::Ia::SaudacaoGravada).to receive(:new).and_return(gravada)
      ligacao = described_class.new(call, bia, 'chave-de-teste')

      instrucoes = ligacao.sessao[:instrucoes]

      expect(instrucoes).to include('os clientes de Porto Alegre e região: quem está ligando agora é de lá',
                                    'sotaque gaúcho urbano de Porto Alegre')
      expect(instrucoes).not_to include('sotaque paulistano')
      expect(ligacao.saudacao_gravada('Oi!')).to eq('clipe')
      expect(Waha::Ligacoes::Ia::SaudacaoGravada).to have_received(:new)
        .with(agent: bia, chave: 'chave-de-teste', texto: 'Oi!', sotaque: include('sotaque gaúcho urbano de Porto Alegre'))
    end

    it 'pelo DDD, com o contato sem telefone visível: o paulistano' do
      com_sotaque('modo' => 'ddd')
      conversation.contact.update!(phone_number: nil)

      expect(described_class.new(call, bia, 'chave-de-teste').sessao[:instrucoes]).to include('sotaque paulistano da capital')
    end

    it 'o sotaque escolhido pela conta vale para todas as ligações; na voz masculina, fica o paulistano' do
      com_sotaque('modo' => 'escolher', 'escolhido' => 'belo_horizonte')
      expect(described_class.new(call, bia, 'chave-de-teste').sessao[:instrucoes]).to include('sotaque mineiro urbano de Belo Horizonte')

      bia.update!(config: bia.config.merge('voice' => 'masculina'))
      expect(described_class.new(call, bia, 'chave-de-teste').sessao[:instrucoes]).to include('sotaque paulistano da capital')
    end
  end

  it 'sem a flag do GPT-Live o sotaque não entra na instrução, nem com o modo gravado' do
    bia = criar_principal(account, nome: 'Bia')
    bia.update!(config: bia.config.merge('calls' => { 'inbound' => true, 'sotaque' => { 'modo' => 'ddd' } }))
    allow(Autonomia::Agents::Voz::Instrucao).to receive(:para).and_return('instrução')

    expect(described_class.new(call, bia, 'chave-de-teste').sessao[:instrucoes]).to eq('instrução')
  end
end
