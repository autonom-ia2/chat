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

  # #3988: a emissão sabe se a fala da agente começou depois da recusa (SeguroGarantia::SimDoCliente).
  it 'a fala da agente guarda quando começou, se era espera e, cortada depois de gravada, a marca', :aggregate_failures do
    ligacao = described_class.new(call, criar_principal(account, nome: 'Bia'), 'chave-de-teste')
    ligacao.fala('agente', 'Está certo?', 5, { fala: 'item_1', comecou: 1_000.5, espera: true })
    ligacao.fala('agente', 'Usei o dia 20.', 6, { fala: 'item_2', comecou: 1_001.5 })

    expect(call.reload.meta['falas_ao_vivo'].first)
      .to eq({ 'lado' => 'agente', 'texto' => 'Está certo?', 't' => 5, 'fala' => 'item_1', 'comecou' => 1_000.5, 'espera' => true })
    ligacao.fala_cortada('item_2')
    expect(call.reload.meta['falas_ao_vivo'].pluck('cortada')).to eq([nil, true])
  end

  # #4147: a resposta da cobertura vai por escrito quando o cliente não a ouviu, e quem desligou depois de ouvir não a recebe de novo.
  it 'a queda do áudio no meio marca até quando o cliente não ouviu; o áudio que fechou porque ele desligou, não', :aggregate_failures do
    ligacao = described_class.new(call, criar_principal(account, nome: 'Bia'), 'chave-de-teste')
    ligacao.audio_caiu
    ligacao.audio_perdido_ate(1_000.5)
    ligacao.audio_caiu
    ligacao.audio_perdido_ate(2_000.5, desligou: true)

    expect(call.reload.meta).to include('audio_perdido_ate' => 2_000.5, 'sem_ouvir_ate' => 1_000.5)
    expect(call.meta).not_to have_key('audio_caido')
  end

  # #3606 C4: a instrução lê a conversa até a abertura da sessão; o que o cliente manda depois vai para a voz, uma vez.
  # #3642 A1: o que as ferramentas devolveram depois que a agente deixou de esperar fica no registro, sem apagar o resto.
  it 'marca até quando a Ponte espera as ferramentas no fim, para a varredura não pedir o turno antes' do
    call = create(:call, account: account, inbox: inbox, provider: :waha, provider_call_id: 'C3642b', meta: {})

    freeze_time do
      described_class.new(call, criar_principal(account, nome: 'Bia'), 'chave-de-teste').esperar_tardios(20)

      expect(call.reload.meta[described_class::TARDIOS_ATE]).to eq(Time.zone.now.to_i + 20 + described_class::MARGEM_DOS_TARDIOS)
    end
  end

  it 'guarda os resultados tardios no registro da ligação, ao lado do que já estava lá' do
    call.merge_meta!('custo_ia' => 0.1)
    tardios = [{ 'ferramenta' => 'consultar_pedido', 'estado' => 'saiu', 'saida' => '{"status":"enviado"}' }]

    described_class.new(call, criar_principal(account, nome: 'Bia'), 'chave-de-teste').guardar_tardios(tardios)

    expect(call.reload.meta).to include('custo_ia' => 0.1, Waha::Ligacoes::Ia::EsperaDaFerramenta::TARDIOS => tardios)
  end

  # #3759, deploy sem perda: a escrita roda na memória da ponte; o registro diz qual estava no meio.
  describe 'a escrita em andamento na ligação' do
    let(:ferramentas) { instance_double(Autonomia::Agents::Voz::Ferramentas) }
    let(:ligacao) { described_class.new(call, criar_principal(account, nome: 'Bia'), 'chave-de-teste') }
    let(:em_andamento) { -> { call.reload.meta[described_class::EM_ANDAMENTO] } }
    let(:tardios) { -> { call.reload.meta[Waha::Ligacoes::Ia::EsperaDaFerramenta::TARDIOS] } }

    before do
      allow(Autonomia::Agents::Voz::Ferramentas).to receive(:new).and_return(ferramentas)
      allow(ferramentas).to receive(:espera) { |nome| { escreve: nome.start_with?('gerar_') } }
    end

    it 'a escrita fica no registro enquanto roda, ao lado do resto, e sai quando volta; a consulta não entra' do
      call.merge_meta!('custo_ia' => 0.1)
      durante = {}
      allow(ferramentas).to receive(:executar) do |nome, _argumentos, call_id:|
        durante[call_id] = em_andamento.call
        ligacao.executar('cotar_seguro_viagem', '{}', 'c1') if nome == 'gerar_proposta_seguro_viagem'
        ['ok', nil]
      end

      ligacao.executar('gerar_proposta_seguro_viagem', '{}', 'g1')

      expect(durante).to eq('g1' => { 'g1' => 'gerar_proposta_seguro_viagem' }, 'c1' => { 'g1' => 'gerar_proposta_seguro_viagem' })
      expect(em_andamento.call).to eq({})
      expect(call.meta['custo_ia']).to eq(0.1)
    end

    it 'a escrita que levanta no meio fica no registro: pode ter feito o pedido' do
      allow(ferramentas).to receive(:executar).and_raise('falhou')

      expect { ligacao.executar('gerar_proposta_seguro_viagem', '{}', 'g1') }.to raise_error('falhou')

      expect(em_andamento.call).to eq('g1' => 'gerar_proposta_seguro_viagem')
    end

    it 'o banco que falha ao tirar a escrita do registro não muda o resultado dela (a emissão que entrou não vira falha)' do
      allow(ferramentas).to receive(:executar).and_return(['emitida', nil])
      ligacao
      relacao = instance_double(ActiveRecord::Relation)
      updates = 0
      allow(Call).to receive(:where).and_return(relacao)
      allow(relacao).to receive(:update_all) { (updates += 1) == 2 ? raise(ActiveRecord::LockWaitTimeout) : 1 }

      expect(ligacao.executar('gerar_proposta_seguro_viagem', '{}', 'g1')).to eq(['emitida', nil])
      expect(updates).to eq(2)
    end

    it 'a ponte morreu no meio de uma escrita: ela fica incerta, para a equipe conferir sem repetir' do
      call.merge_meta!(described_class::EM_ANDAMENTO => { 'g1' => 'gerar_proposta_seguro_viagem' })

      ligacao.o_que_ficou_no_meio

      expect(tardios.call).to eq([{ 'ferramenta' => 'gerar_proposta_seguro_viagem', 'estado' => 'incerta' }])
    end

    it 'nenhuma escrita no meio, ou a ponte já guardou os tardios dela: não mexe' do
      ligacao.o_que_ficou_no_meio
      expect(call.reload.meta).not_to have_key(Waha::Ligacoes::Ia::EsperaDaFerramenta::TARDIOS)

      guardados = [{ 'ferramenta' => 'gerar_proposta_seguro_viagem', 'estado' => 'saiu', 'saida' => 'emitida' }]
      call.merge_meta!(Waha::Ligacoes::Ia::EsperaDaFerramenta::TARDIOS => guardados,
                       described_class::EM_ANDAMENTO => { 'g1' => 'gerar_proposta_seguro_viagem' })
      ligacao.o_que_ficou_no_meio
      expect(tardios.call).to eq(guardados)
    end
  end

  it 'as mensagens novas do cliente, desde a abertura da sessão, chegam à voz uma vez só' do
    bia = criar_principal(account, nome: 'Bia')
    ligacao = described_class.new(call, bia, 'chave-de-teste')
    antes = create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming, content: 'antes')
    allow(Autonomia::Agents::Voz::Instrucao).to receive(:juntar).and_return('instrução')
    ligacao.sessao
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, content: 'nossa')
    durante = create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming, content: 'durante')

    novas = ligacao.mensagens_novas
    primeira = ligacao.ler(novas)

    expect(call.reload.meta[described_class::DESDE]).to be >= antes.id
    # #3711: só texto, nada a abrir (a ponte não avisa que está vendo).
    expect(novas.a_abrir).to be_nil
    expect(primeira.itens.size).to eq(1)
    expect(primeira.itens.first[:content].first[:text]).to include('"durante"')
    # #3642 M2: quantas e quando, para a ponte juntar a sequência de fotos.
    expect(primeira.quantas).to eq(1)
    expect(primeira.ultima_em).to eq(durante.reload.created_at)
    expect(ligacao.ler(ligacao.mensagens_novas).itens).to be_empty
  end

  it 'a mensagem com anexo que não deu para ler vira o aviso de que não abriu (#3711: a voz já disse que ia ver)' do
    ligacao = described_class.new(call, criar_principal(account, nome: 'Bia'), 'chave-de-teste')
    allow(Autonomia::Agents::Voz::Instrucao).to receive(:juntar).and_return('instrução')
    ligacao.sessao
    foto = create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming)
    foto.attachments.create!(account: account, file_type: :image, external_url: 'https://exemplo.invalid/foto')
    allow(Autonomia::Agents::Voz::ChegouNaLigacao).to receive(:itens).and_raise(ActiveStorage::FileNotFoundError)

    itens = ligacao.ler(ligacao.mensagens_novas).itens

    expect(itens.map { |item| item[:content].first[:text] }).to eq([Autonomia::Agents::Voz::DocumentoNaLigacao::REGRAS[:sem_leitura]])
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

  # #4147 — o CPF que já estava na instrução não prova que o cliente o falou (Voz::OuvidoNaLigacao).
  it 'guarda o que a agente leu ao começar, no GPT-Live e na Realtime', :aggregate_failures do
    allow(Autonomia::Agents::Voz::Instrucao).to receive(:juntar).and_return('Pedido de antes: CPF 100.200.300-88')
    [false, true].each do |live|
      account.enable_features!(described_class::FLAG_DO_LIVE) if live
      ouvido = Autonomia::Agents::Voz::OuvidoNaLigacao.new(call)
      allow(Autonomia::Agents::Voz::OuvidoNaLigacao).to receive(:new).and_return(ouvido)
      described_class.new(call, criar_principal(account, nome: 'Bia'), 'chave-de-teste').sessao

      expect(ouvido.falou?('10020030088')).to be(false)
      expect(ouvido.falou?('40050060007')).to be(true)
    end
  end

  # #3673 — acima de 16.384 tokens o Live recusaria a sessão e a ligação tocaria para a equipe.
  it 'com a flag do GPT-Live, a instrução grande demais é cortada para a voz e vai inteira para o backend', :aggregate_failures do
    account.enable_features!('agente_voz_live')
    bia = criar_principal(account, nome: 'Bia', instruction: "Regra da empresa.\n#{"Detalhe do produto.\n" * 4_500}")

    sessao = described_class.new(call, bia, 'chave-de-teste').sessao

    orcamento = Autonomia::Agents::Voz::Orcamento
    expect(orcamento.tokens(sessao[:instrucoes])).to be <= orcamento::TETO
    expect(sessao[:instrucoes]).to include(orcamento::AVISO, 'Você não executa ferramentas', 'Regra da empresa.', orcamento::OMISSAO)
    expect(sessao[:apoio].scan('Detalhe do produto.').size).to eq(4_500)
    # #3727 — o registro fica na ligação, sem conteúdo, para medir em produção.
    registro = call.reload.meta[described_class::INSTRUCAO_DA_VOZ]
    expect(registro).to include('origem' => 'crua', 'cabe' => true)
    expect(registro['tokens']['total']).to be <= orcamento::TETO
    expect(registro['cortes']['instrucao']).to be > 0
    expect(registro.to_json).not_to include('Detalhe', 'Regra')
    expect(call.meta[described_class::MEDIDA_DO_LIVE]['tokens']).to eq(registro['tokens']['total'])
  end

  it 'com a flag do GPT-Live, a instrução que cabe fica inteira, e o registro diz isso' do
    account.enable_features!('agente_voz_live')

    sessao = described_class.new(call, criar_principal(account, nome: 'Bia'), 'chave-de-teste').sessao

    registro = call.reload.meta[described_class::INSTRUCAO_DA_VOZ]
    expect(registro).to include('origem' => 'crua', 'cabe' => true, 'cortes' => { 'instrucao' => 0, 'memoria' => 0, 'mensagens' => 0 })
    expect(registro['tokens'].keys).to contain_exactly('instrucao', 'memoria', 'mensagens', 'fixo', 'reserva', 'total')
    expect(call.meta[described_class::MEDIDA_DO_LIVE]).to eq(
      'tokens' => Autonomia::Agents::OrcamentoDeContexto.tokens(sessao[:instrucoes]), 'conferencia' => 10
    )
  end

  # #3729 — em sombra: o registro diz se havia versão de voz preparada da instrução de agora; sem ela, a ligação a
  # enfileira e segue com a composição de hoje.
  it 'com a flag do GPT-Live, o registro diz se a versão de voz da instrução estava preparada' do
    account.enable_features!('agente_voz_live')
    bia = criar_principal(account, nome: 'Bia', config: { 'with_knowledge' => false, 'calls' => { 'inbound' => true } })

    described_class.new(call, bia, 'chave-de-teste').sessao

    expect(call.reload.meta[described_class::INSTRUCAO_DA_VOZ]['preparada']).to include('status' => 'pendente')
  end

  # #3642 — o contratado com voz.md: a voz fala pelo voz.md, e o backend decide pela instrução do WhatsApp com o adendo.
  it 'com a flag do GPT-Live, o contratado com voz.md: a voz recebe o voz.md e o backend, a instrução inteira e o adendo', :aggregate_failures do
    account.enable_features!('agente_voz_live')
    allow(Autonomia::Agents::Tools::Bound).to receive(:for_agent).and_return([])
    marca = { 'modelo' => 'seguro_viagem_universal', 'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Exemplo' }
    bia = Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'sdr', instruction: 'retrato',
                                           config: { 'contratado' => marca })

    sessao = described_class.new(call, bia, 'chave-de-teste').sessao

    expect(sessao[:instrucoes]).to include(Autonomia::Agents::Contratados::Instrucao.da_voz(bia), 'Você não executa ferramentas')
    expect(sessao[:instrucoes]).not_to include(Autonomia::Agents::Voz::Instrucao::MANTIDA)
    expect(sessao[:instrucoes]).not_to include(Autonomia::Agents::Contratados::Instrucao.renderizar(bia))
    expect(sessao[:apoio]).to include(Autonomia::Agents::Contratados::Instrucao.renderizar(bia))
    expect(sessao[:apoio]).to end_with(Autonomia::Agents::Voz::Instrucao::ADENDO)
    expect(call.reload.meta[described_class::INSTRUCAO_DA_VOZ]).to include('origem' => 'curada', 'cabe' => true)
  end

  # #3759: o contratado fala em nome da corretora que o contratou, não da conta da plataforma.
  it 'a saudação padrão atende como telefone: o contratado com a corretora, o agente comum com a conta', :aggregate_failures do
    marca = { 'modelo' => 'seguro_viagem_universal', 'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Exemplo' }
    bia = Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'sdr', instruction: 'retrato',
                                           config: { 'contratado' => marca })

    expect(described_class.new(call, bia, 'chave-de-teste').saudacao).to eq('Corretora Exemplo, Bia falando. Em que posso ajudar?')
    expect(described_class.new(call, criar_principal(account, nome: 'Ana'), 'chave-de-teste').saudacao)
      .to eq("#{account.name}, Ana falando. Em que posso ajudar?")
  end

  # #3759: até o #3797 a página sugeria ao contratado a saudação com o nome da conta, e quem salvou sem mexer gravou esse
  # texto ("Bia, de Hub2you"). A sugestão antiga vira o padrão com a corretora; o texto que a pessoa escreveu, não.
  it 'a sugestão antiga do contratado, com o nome da conta, dá lugar ao padrão com a corretora', :aggregate_failures do
    marca = { 'modelo' => 'seguro_viagem_universal', 'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Exemplo' }
    bia = Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'sdr', instruction: 'retrato',
                                           config: { 'contratado' => marca })
    saudacao = lambda do |agente, texto|
      agente.update!(config: agente.config.merge('calls' => { 'greeting' => texto }))
      described_class.new(call, agente.reload, 'chave-de-teste').saudacao
    end

    expect(saudacao.call(bia, "Oi! Aqui é Bia, de #{account.name}. Em que posso ajudar?"))
      .to eq('Corretora Exemplo, Bia falando. Em que posso ajudar?')
    expect(saudacao.call(bia, "Hi! This is Bia, from #{account.name}. How can I help?")).to include('Corretora Exemplo, Bia falando')
    # O texto escrito à mão, com o começo e o fim da sugestão, continua valendo.
    personalizada = "Oi! Aqui é Bia, sua consultora de seguros, de #{account.name}. Em que posso ajudar?"
    expect(saudacao.call(bia, personalizada)).to eq(personalizada)
    expect(saudacao.call(bia, "Oi, sou a Bia da #{account.name}!")).to eq("Oi, sou a Bia da #{account.name}!")
    # Sem o nome da corretora, sem empresa: nunca a conta, nunca "de ." (#3759).
    bia.update!(config: bia.config.merge('contratado' => marca.merge('nome_corretora' => '  ')))
    expect(saudacao.call(bia.reload, '')).to eq('Oi, Bia falando. Em que posso ajudar?')
    expect(saudacao.call(bia, "Oi! Aqui é Bia, de #{account.name}. Em que posso ajudar?")).to eq('Oi, Bia falando. Em que posso ajudar?')
    # #3845: quem ativou antes de escrever o nome gravou a sugestão sem empresa. Com o nome escrito, vale o padrão com ele.
    expect(saudacao.call(bia, 'Oi, Bia falando. Em que posso ajudar?')).to eq('Oi, Bia falando. Em que posso ajudar?')
    bia.update!(config: bia.config.merge('contratado' => marca))
    expect(saudacao.call(bia.reload, 'Oi, Bia falando. Em que posso ajudar?')).to eq('Corretora Exemplo, Bia falando. Em que posso ajudar?')
    expect(saudacao.call(bia, 'Hi, Bia speaking. How can I help?')).to eq('Corretora Exemplo, Bia falando. Em que posso ajudar?')
    expect(saudacao.call(bia, 'Oi, Bia falando. Tudo bem?')).to eq('Oi, Bia falando. Tudo bem?')
    bia.update!(config: bia.config.merge('contratado' => marca.merge('nome_corretora' => '  ')))
    # A sugestão antiga do agente comum também não é saudação própria: vale o padrão (#3759). O texto dele, não.
    ana = criar_principal(account, nome: 'Ana')
    expect(saudacao.call(ana, "Oi! Aqui é Ana, de #{account.name}. Em que posso ajudar?"))
      .to eq("#{account.name}, Ana falando. Em que posso ajudar?")
    expect(saudacao.call(ana, "Oi! Aqui é a Ana, da #{account.name}.")).to eq("Oi! Aqui é a Ana, da #{account.name}.")
    expect(saudacao.call(ana, "Hi! This is Ana, from #{account.name}. How can I help?"))
      .to eq("#{account.name}, Ana falando. Em que posso ajudar?")
    # A corretora com o mesmo nome da conta: a sugestão antiga também vira o padrão, com esse nome.
    bia.update!(config: bia.config.merge('contratado' => marca.merge('nome_corretora' => account.name)))
    expect(saudacao.call(bia.reload, "Oi! Aqui é Bia, de #{account.name}. Em que posso ajudar?"))
      .to eq("#{account.name}, Bia falando. Em que posso ajudar?")
  end

  # #3642 — o contratado com voz.md atende só no GPT-Live: sem ele, a ligação segue tocando para a equipe, com o motivo.
  describe 'o contratado com voz.md, só no GPT-Live' do
    let(:bia) do
      marca = { 'modelo' => 'seguro_viagem_universal', 'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Exemplo' }
      Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'sdr', instruction: 'retrato',
                                       config: { 'contratado' => marca })
    end

    def preparar(agente)
      call.update!(status: 'ringing')
      allow(Autonomia::Agents::Voz::Sessao).to receive(:chave).and_return('chave-de-teste')
      allow(Waha::Ligacoes::Ia::Decisao).to receive(:new).with(call).and_return(instance_double(Waha::Ligacoes::Ia::Decisao, quem_atende: agente))
      described_class.preparar(call.id, agente.id)
    end

    it 'o GPT-Live não deu: não cai para a Realtime, e o motivo fica na ligação', :aggregate_failures do
      account.enable_features!(described_class::FLAG_DO_LIVE)
      ligacao = preparar(bia)

      ligacao.cair_para_a_realtime('nao_abriu_404')

      expect(ligacao).to be_live
      expect(ligacao.motor_de_voz).to eq(Waha::Ligacoes::Ia::MotorDeVoz::Live)
      expect(call.reload.meta[described_class::SO_NO_LIVE]).to eq('nao_abriu_404')
      expect(call.meta).not_to have_key(described_class::QUEDA_DO_LIVE)
    end
  end

  # #3662 — o sotaque é decidido uma vez por ligação, e vale para a instrução da conversa e para o clipe da saudação.
  describe 'o sotaque da ligação no GPT-Live' do
    let(:bia) { criar_principal(account, nome: 'Bia') }

    before do
      account.enable_features!('agente_voz_live')
      allow(Autonomia::Agents::Voz::Instrucao).to receive(:juntar).and_return('instrução')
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
    allow(Autonomia::Agents::Voz::Instrucao).to receive(:juntar).and_return('instrução')

    expect(described_class.new(call, bia, 'chave-de-teste').sessao[:instrucoes]).to eq('instrução')
  end
end
