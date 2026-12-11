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
    allow(Autonomia::Agents::Voz::Instrucao).to receive(:juntar).and_return('instrução')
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
    allow(Autonomia::Agents::Voz::Instrucao).to receive(:juntar).and_return('instrução')
    ligacao = described_class.new(call, criar_principal(account, nome: 'Bia'), 'chave-de-teste')

    expect(ligacao.motor_de_voz).to eq(Waha::Ligacoes::Ia::MotorDeVoz::Realtime)
    expect(ligacao.sessao.keys).to eq(%i[agent instrucoes ferramentas])
    expect(ligacao.sessao[:instrucoes]).to eq('instrução')
  end

  # #3673 — o GPT-Live não deu: o resto da ligação sai pela Realtime, e a ligação guarda o motivo para o medidor contar.
  it 'o GPT-Live que cai para a Realtime troca o motor e a sessão, e guarda o motivo na ligação' do
    allow(Autonomia::Agents::Voz::Instrucao).to receive(:juntar).and_return('instrução')
    account.enable_features!(described_class::FLAG_DO_LIVE)
    ligacao = described_class.new(call, criar_principal(account, nome: 'Bia'), 'chave-de-teste')

    ligacao.cair_para_a_realtime('nao_abriu_404')

    expect(ligacao.motor_de_voz).to eq(Waha::Ligacoes::Ia::MotorDeVoz::Realtime)
    expect(ligacao.sessao.keys).to eq(%i[agent instrucoes ferramentas])
    expect(call.reload.meta[described_class::QUEDA_DO_LIVE]).to eq('nao_abriu_404')
  end

  it 'com a flag do GPT-Live a ligação sai pelo Live, com as ferramentas e a instrução do backend' do
    account.enable_features!('agente_voz_live')
    allow(Autonomia::Agents::Voz::Instrucao).to receive(:juntar).and_return('instrução')
    ligacao = described_class.new(call, criar_principal(account, nome: 'Bia'), 'chave-de-teste')

    sessao = ligacao.sessao

    expect(ligacao.motor_de_voz).to eq(Waha::Ligacoes::Ia::MotorDeVoz::Live)
    # A voz fica sabendo que quem faz as ferramentas é o backend; o backend, que as executa, não recebe esse aviso.
    expect(sessao[:instrucoes]).to start_with('instrução').and include('Você não executa ferramentas')
    expect(sessao[:apoio]).to end_with("# Instruções da atendente\ninstrução")
    expect(sessao[:apoio]).not_to include('Você não executa ferramentas')
    expect(sessao[:ferramentas].pluck(:name)).to include(Autonomia::Agents::Voz::Ferramentas::ENCERRAR)
  end

  # #3673 — acima de 16.384 tokens o Live recusaria a sessão e a ligação tocaria para a equipe.
  it 'com a flag do GPT-Live, a instrução grande demais é cortada para a voz e vai inteira para o backend' do
    account.enable_features!('agente_voz_live')
    bia = criar_principal(account, nome: 'Bia', instruction: "Regra da empresa. #{'Detalhe do produto. ' * 4_500}")

    sessao = described_class.new(call, bia, 'chave-de-teste').sessao

    expect(sessao[:instrucoes].bytesize).to be <= Autonomia::Agents::Voz::CabeNoLive::TETO
    expect(sessao[:instrucoes]).to include(Autonomia::Agents::Voz::CabeNoLive::AVISO, 'Você não executa ferramentas', 'Regra da empresa.')
    expect(sessao[:apoio].scan('Detalhe do produto.').size).to eq(4_500)
  end
end
