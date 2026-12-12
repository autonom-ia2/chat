require 'rails_helper'

# #3729 — a versão de voz preparada da instrução, em sombra: o texto do dono intacto, a camada "na ligação" escrita por
# um modelo e conferida por um juiz e pelo código, e só a tabela grande saindo para o backend. O modelo é dublado.
RSpec.describe Autonomia::Agents::Voz::Preparo do
  let(:account) { create(:account) }
  let(:instrucao) { "# Quem você é\nVocê é a Bia, da loja.\n\n# Regras\n- Mande o link do catálogo por escrito.\n- Use negrito nos valores." }
  let(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'custom', status: :active, enabled: true,
                                     instruction: instrucao, config: { 'calls' => { 'inbound' => true } })
  end
  let(:cliente) { instance_double(Crm::Ai::ResponsesClient) }
  let(:camadas) { [['Onde o texto pede negrito nos valores, fale o valor sem formatação.']] }
  let(:juizes) { [{ aprovada: true, problemas: [] }] }

  # Uma camada por tentativa e um juiz por camada, na ordem.
  def dublar_o_modelo
    camada = camadas.dup
    juiz = juizes.dup
    allow(cliente).to receive(:create) do |schema:, **|
      resposta = schema == described_class::SCHEMA_CAMADA ? { linhas: camada.shift || [] } : juiz.shift || { aprovada: true, problemas: [] }
      { text: resposta.to_json }
    end
  end

  # Ligar o agente exige onde trabalhar (OndeTrabalhar): um vínculo com uma caixa.
  def numa_caixa(agente)
    Autonomia::Agents::AgentInbox.create!(agent: agente, inbox: create(:inbox, account: account), account: account,
                                          agent_bot: create(:agent_bot, account: account))
  end

  def tabela(linhas)
    ['| Plano | Faixa | Preço |', '| --- | :---: | ---: |', *Array.new(linhas) { |n| "| Plano #{n} | faixa #{n} | R$ #{n}00 |" }]
  end

  before do
    account.enable_features!('agente_voz_live')
    allow(Autonomia::Agents::Voz::Sessao).to receive(:chave).and_return({ api_key: 'k', source: :hook })
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
    dublar_o_modelo
  end

  describe 'Tabelas.tirar' do
    it 'tira só a tabela grande, com a linha de delegação no lugar; tabela pequena, lista e prosa ficam iguais' do
      fonte = ['# Preços', *tabela(5), '', '# Rede credenciada', 'Os hospitais da rede:', *tabela(200), '',
               '# Regras', '- Nunca dê desconto.', '- Mande o PDF por escrito.'].join("\n")

      texto, tabelas, retiradas = described_class::Tabelas.tirar(fonte)

      expect(tabelas).to eq([{ 'secao' => 'Rede credenciada', 'bytes' => tabela(200).join("\n").bytesize }])
      expect(retiradas).to eq(tabela(200))
      expect(texto).to include(*tabela(5), 'Os hospitais da rede:', '- Nunca dê desconto.', '- Mande o PDF por escrito.')
      expect(texto).to include('a tabela de "Rede credenciada" fica com o seu backend')
      expect(texto).not_to include('| Plano 150 |')
    end

    it 'linhas com barra sem a separação do GFM não são tabela e ficam' do
      fonte = ['# Atalhos', *Array.new(200) { |n| "| atalho #{n} | sem cabeçalho de tabela |" }].join("\n")

      texto, tabelas, = described_class::Tabelas.tirar(fonte)

      expect(tabelas).to be_empty
      expect(texto).to eq(fonte)
    end
  end

  describe '.faltando' do
    it 'conta a linha do dono que sumiu da versão, fora as da tabela retirada' do
      fonte = "Regra um.\n| a | b |\nRegra dois."

      expect(described_class.faltando(fonte, ['| a | b |'], "Regra um.\nRegra dois.")).to eq(0)
      expect(described_class.faltando(fonte, ['| a | b |'], 'Regra um.')).to eq(1)
    end
  end

  describe '.prepara?' do
    it 'só o agente comum, ativo e ligado, que atende ligação, na conta com o GPT-Live' do
      expect(described_class.prepara?(agent)).to be(true)

      numa_caixa(agent)
      agent.update!(enabled: false)
      expect(described_class.prepara?(agent)).to be(false)

      agent.update!(enabled: true)
      account.disable_features!('agente_voz_live')
      expect(described_class.prepara?(agent.reload)).to be(false)

      account.enable_features!('agente_voz_live')
      agent.reload

      agent.update!(config: { 'calls' => { 'inbound' => false } })
      expect(described_class.prepara?(agent)).to be(false)

      agent.update!(config: { 'calls' => { 'inbound' => true } })
      allow(agent).to receive(:instrucao_mantida?).and_return(true)
      expect(described_class.prepara?(agent)).to be(false)
    end
  end

  describe '#perform' do
    it 'E0: o texto do dono intacto e a camada no fim, válida, pela chave da conta' do
      described_class.new(agent).perform
      versao = agent.voice_versions.last

      expect(versao).to have_attributes(estagio: 'e0', status: 'valida', modelo: 'gpt-6.2-sol',
                                        source_hash: described_class.hash_de(described_class.fonte(agent)))
      expect(versao.texto).to start_with(instrucao)
      expect(versao.texto).to end_with("# Na ligação, isto muda nas instruções acima\n- #{camadas.first.first}")
      expect(versao.relatorio).to include('linhas_do_dono_faltando' => 0, 'tabelas' => [], 'versao_do_preparo' => 1)
      expect(versao.relatorio['tokens']).to include('fonte' => be_positive, 'versao' => be_positive)
      expect(Crm::Ai::ResponsesClient).to have_received(:new).with(hash_including(feature: 'agente_voz_preparo', account: account))
    end

    it 'E1: com a tabela grande, ela sai e a versão diz que o backend responde' do
      agent.update!(instruction: [instrucao, '# Rede', *tabela(200)].join("\n"))

      described_class.new(agent).perform
      versao = agent.voice_versions.last

      expect(versao).to have_attributes(estagio: 'e1', status: 'valida')
      expect(versao.texto).not_to include('| Plano 150 |')
      expect(versao.relatorio['tabelas']).to eq([{ 'secao' => 'Rede', 'bytes' => tabela(200).join("\n").bytesize }])
    end

    context 'when a camada tem algarismo na primeira vez' do
      let(:camadas) { [['Fale no máximo 3 opções.'], ['Fale o valor sem formatação.']] }

      it 'o código reprova sem chamar o juiz, e a segunda tentativa vale' do
        described_class.new(agent).perform
        versao = agent.voice_versions.last

        expect(versao.status).to eq('valida')
        expect(versao.relatorio['tentativas'].pluck('aprovada')).to eq([false, true])
        expect(versao.relatorio['tentativas'].first['problemas']).to eq(['A camada tem algarismo: escreva sem números.'])
        expect(cliente).to have_received(:create).exactly(3).times
      end
    end

    context 'when o juiz reprova todas as tentativas' do
      let(:juizes) { Array.new(3) { { aprovada: false, problemas: ['A camada troca o envio do link por oferecer.'] } } }

      it 'na dúvida, a versão fica inválida, com o motivo no relatório' do
        described_class.new(agent).perform
        versao = agent.voice_versions.last

        expect(versao.status).to eq('invalida')
        expect(versao.relatorio['tentativas'].size).to eq(3)
        expect(versao.relatorio['tentativas'].last['problemas']).to eq(['A camada troca o envio do link por oferecer.'])
      end
    end

    it 'resposta fora do formato nunca vira camada vazia: a versão fica inválida' do
      allow(cliente).to receive(:create).and_return(text: 'não é json')

      described_class.new(agent).perform
      versao = agent.voice_versions.last

      expect(versao.status).to eq('invalida')
      expect(versao.relatorio['tentativas'].pluck('problemas').flatten.uniq).to eq(['A resposta veio fora do formato pedido.'])
    end

    it 'sem a chave de IA da conta, não chama o modelo nem grava' do
      allow(Autonomia::Agents::Voz::Sessao).to receive(:chave).and_return(nil)

      expect { described_class.new(agent).perform }.to raise_error(described_class::SemChave)
      expect(agent.voice_versions).to be_empty
    end
  end

  describe 'quando preparar' do
    it 'salvar a instrução enfileira uma vez por hash, com a espera do dono' do
      agent
      nova = "#{instrucao}\nNova regra."
      expect { agent.update!(instruction: nova) }
        .to have_enqueued_job(Autonomia::Agents::Voz::PrepararJob).with(agent.id, described_class.hash_de(nova))
      expect { described_class.enfileirar(agent) }.not_to have_enqueued_job(Autonomia::Agents::Voz::PrepararJob)
    end

    it 'com o Redis fora, o salvar do agente segue e a falha vai ao rastreador' do
      agent
      allow(Redis::Alfred).to receive(:set).and_raise(Redis::CannotConnectError)
      allow(ChatwootExceptionTracker).to receive(:new).and_return(instance_double(ChatwootExceptionTracker, capture_exception: nil))

      expect { agent.update!(instruction: 'Nova.') }.not_to raise_error
      expect(agent.reload.instruction).to eq('Nova.')
      expect(ChatwootExceptionTracker).to have_received(:new)
    end

    it 'ativar ou ligar o agente enfileira a preparação' do
      numa_caixa(agent)
      agent.update!(status: :paused, enabled: false)
      Redis::Alfred.delete(described_class.trava(agent.id, described_class.hash_de(described_class.fonte(agent))))

      expect { agent.update!(status: :active) }.not_to have_enqueued_job(Autonomia::Agents::Voz::PrepararJob)
      expect { agent.update!(enabled: true) }.to have_enqueued_job(Autonomia::Agents::Voz::PrepararJob)
    end

    it 'salvar outra coisa não enfileira, e agente sem ligação não prepara' do
      agent
      expect { agent.update!(name: 'Bia 2') }.not_to have_enqueued_job(Autonomia::Agents::Voz::PrepararJob)
      expect { agent.update!(config: { 'calls' => { 'inbound' => false } }, instruction: 'Outra.') }
        .not_to have_enqueued_job(Autonomia::Agents::Voz::PrepararJob)
    end

    it 'na ligação: sem versão do hash de agora, pendente e enfileira; com ela, a situação e os tokens' do
      agent
      expect(described_class.na_ligacao(agent)).to include('status' => 'pendente')

      described_class.new(agent).perform

      expect(described_class.na_ligacao(agent)).to include('status' => 'valida', 'estagio' => 'e0', 'tokens' => be_positive)
    end
  end
end
