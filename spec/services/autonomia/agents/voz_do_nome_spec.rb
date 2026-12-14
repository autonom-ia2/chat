require 'rails_helper'

# #3622 — a voz acompanha o nome. Quem decide a voz é o modelo (`.avaliar`, dublado aqui); o código só aplica a regra da
# origem: voz deduzida do nome troca e avisa; voz escolhida pela pessoa não troca e pergunta.
RSpec.describe Autonomia::Agents::VozDoNome do
  let(:account) { create(:account) }
  let(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Victor', agent_type: 'custom', status: :active, enabled: true,
                                     instruction: 'Atenda o cliente.', tone: 'cordial', human_card: 'Atende os clientes da loja.',
                                     config: { 'voice' => 'feminina' })
  end

  def voz_avaliada(voz)
    allow(described_class).to receive(:avaliar).and_return(voz)
  end

  describe '.depois_da_troca!' do
    it 'renomear Clara para Victor reavalia a voz para masculina e avisa' do
      voz_avaliada('masculina')

      described_class.depois_da_troca!(agent, 'Clara')

      expect(described_class).to have_received(:avaliar)
        .with(account: account, nome: 'Victor', persona: { 'tom' => 'cordial', 'descricao' => 'Atende os clientes da loja.' },
              voz_atual: 'feminina')
      expect(agent.reload.config).to include('voice' => 'masculina',
                                             'voz_aviso' => { 'tipo' => 'trocou', 'voz' => 'masculina', 'nome' => 'Victor' })
      expect(described_class.para_tela(agent)).to eq(
        'genero' => 'masculina', 'origem' => 'nome', 'aviso' => { 'tipo' => 'trocou', 'voz' => 'masculina' }
      )
    end

    it 'renomear sem mudar de gênero mantém a voz e não avisa' do
      voz_avaliada('feminina')

      described_class.depois_da_troca!(agent, 'Clara')

      expect(agent.reload.config['voice']).to eq('feminina')
      expect(described_class.para_tela(agent)['aviso']).to be_nil
    end

    it 'com a voz escolhida pela pessoa, renomear não troca a voz e pergunta' do
      agent.update!(config: { 'voice' => 'feminina', 'voz_origem' => 'pessoa' })
      voz_avaliada('masculina')

      described_class.depois_da_troca!(agent, 'Clara')

      expect(agent.reload.config).to include('voice' => 'feminina', 'voz_origem' => 'pessoa')
      expect(described_class.para_tela(agent)).to eq(
        'genero' => 'feminina', 'origem' => 'pessoa', 'aviso' => { 'tipo' => 'perguntar', 'voz' => 'masculina' }
      )
    end

    it 'não chama o modelo quando o nome não mudou' do
      voz_avaliada('masculina')

      described_class.depois_da_troca!(agent, 'Victor')

      expect(described_class).not_to have_received(:avaliar)
      expect(agent.reload.config['voice']).to eq('feminina')
    end

    it 'sem resposta do modelo, nada muda' do
      voz_avaliada(nil)

      expect { described_class.depois_da_troca!(agent, 'Clara') }.not_to(change { agent.reload.config })
    end

    it 'não grava a voz de um nome que já foi trocado de novo enquanto o modelo pensava' do
      allow(described_class).to receive(:avaliar) do
        Autonomia::Agents::Agent.where(id: agent.id).update_all(name: 'Joana') # rubocop:disable Rails/SkipsModelValidations
        'masculina'
      end

      described_class.depois_da_troca!(agent, 'Clara')

      expect(agent.reload.config['voice']).to eq('feminina')
    end

    it 'a escolha da pessoa feita enquanto o modelo pensava vale: a voz não troca e a página pergunta' do
      allow(described_class).to receive(:avaliar) do
        Autonomia::Agents::Agent.find(agent.id).update!(config: { 'voice' => 'feminina', 'voz_origem' => 'pessoa' })
        'masculina'
      end

      described_class.depois_da_troca!(agent, 'Clara')

      expect(agent.reload.config).to include('voice' => 'feminina', 'voz_origem' => 'pessoa')
      expect(described_class.para_tela(agent)['aviso']).to eq('tipo' => 'perguntar', 'voz' => 'masculina')
    end

    it 'o aviso de outro nome não aparece na tela' do
      agent.update!(config: { 'voice' => 'masculina', 'voz_aviso' => { 'tipo' => 'trocou', 'voz' => 'masculina', 'nome' => 'Rui' } })

      expect(described_class.para_tela(agent)['aviso']).to be_nil
    end
  end

  describe '.config_do_pedido' do
    let(:salvo) { { 'voice' => 'feminina', 'voz_aviso' => { 'tipo' => 'perguntar', 'voz' => 'masculina', 'nome' => 'Victor' } } }

    it 'a voz pedida pela API é escolha da pessoa e encerra o aviso' do
      novo = described_class.config_do_pedido(salvo, 'voice' => 'masculina')

      expect(novo).to eq('voice' => 'masculina', 'voz_origem' => 'pessoa')
    end

    it 'lê a voz como o Config.voice_for: sem espaço nas pontas e sem diferença de maiúscula' do
      expect(described_class.config_do_pedido(salvo, 'voice' => ' Masculina ')).to eq('voice' => 'masculina', 'voz_origem' => 'pessoa')
    end

    it 'manter a mesma voz também vira escolha da pessoa' do
      expect(described_class.config_do_pedido(salvo, 'voice' => 'feminina')).to eq('voice' => 'feminina', 'voz_origem' => 'pessoa')
    end

    it 'dispensa o aviso sem mudar a voz nem a origem' do
      expect(described_class.config_do_pedido(salvo, 'voz_aviso' => nil)).to eq('voice' => 'feminina')
    end

    it 'a API não escreve a origem nem o aviso, e ignora voz que não existe' do
      novo = described_class.config_do_pedido(salvo, 'voz_origem' => 'pessoa', 'voz_aviso' => { 'tipo' => 'trocou' },
                                                     'voice' => 'robotica', 'tone_extra' => 'x',
                                                     described_class::SUGESTAO => { 'voz' => 'masculina', 'nome' => 'Victor' })

      expect(novo).to eq(salvo.merge('tone_extra' => 'x'))
    end
  end

  describe '.sob_a_trava' do
    let(:sugestao) { { described_class::SUGESTAO => { 'voz' => 'masculina', 'nome' => 'Victor' }, 'tone_extra' => 'x' } }

    it 'decide a sugestão do modelo com a origem relida, e a sugestão não fica gravada' do
      expect(described_class.sob_a_trava({ 'voice' => 'feminina', 'voz_origem' => 'pessoa' }, sugestao)).to eq(
        'voice' => 'feminina', 'voz_origem' => 'pessoa', 'tone_extra' => 'x',
        'voz_aviso' => { 'tipo' => 'perguntar', 'voz' => 'masculina', 'nome' => 'Victor' }
      )
      expect(described_class.sob_a_trava({ 'voice' => 'feminina' }, sugestao)).to eq(
        'voice' => 'masculina', 'tone_extra' => 'x', 'voz_aviso' => { 'tipo' => 'trocou', 'voz' => 'masculina', 'nome' => 'Victor' }
      )
    end

    it 'sem sugestão, é a mescla de sempre' do
      expect(described_class.sob_a_trava({ 'voice' => 'feminina', 'a' => 1 }, { 'a' => 2 })).to eq('voice' => 'feminina', 'a' => 2)
      expect(described_class.sob_a_trava({ 'a' => 1 }, nil)).to eq('a' => 1)
      expect(described_class.sob_a_trava({ 'a' => 1, described_class::SUGESTAO => { 'voz' => 'masculina' } }, {})).to eq('a' => 1)
    end
  end

  describe '.na_volta' do
    let(:atual) do
      { 'voice' => 'masculina', 'voz_origem' => 'pessoa', 'voz_aviso' => { 'tipo' => 'trocou' }, 'calls' => { 'x' => 1 } }
    end

    it 'a voz volta com a origem da versão, e o aviso sai' do
      expect(described_class.na_volta(atual, 'voice' => 'feminina')).to eq('voice' => 'feminina', 'calls' => { 'x' => 1 })
      expect(described_class.na_volta(atual, 'voice' => 'feminina', 'voz_origem' => 'pessoa'))
        .to eq('voice' => 'feminina', 'voz_origem' => 'pessoa', 'calls' => { 'x' => 1 })
    end

    it 'sem a voz na volta, a origem e o aviso ficam' do
      expect(described_class.na_volta(atual, 'guardrails' => [])).to eq(atual.merge('guardrails' => []))
    end
  end

  describe 'a origem no retrato da versão' do
    it 'entra só quando o agente a tem, e o retrato com ela é válido' do
      expect(agent.send(:retrato_da_versao)['config']).not_to have_key('voz_origem')

      agent.update!(config: agent.config.merge('voz_origem' => 'pessoa'))
      retrato = agent.send(:retrato_da_versao).as_json

      expect(retrato['config']).to include('voz_origem' => 'pessoa')
      expect(Autonomia::Agents::RetratoDaVersao.valido?(retrato)).to be(true)
    end
  end

  describe '.avaliar', :voz_do_nome do
    let(:cliente) { instance_double(Crm::Ai::ResponsesClient) }

    before do
      allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
      create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account,
                                 settings: { 'api_key' => 'chave-da-conta-teste' })
      allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
    end

    it 'pergunta ao modelo com a chave da conta (a mesma da criação) e devolve a voz' do
      allow(cliente).to receive(:create).and_return(text: { voz: 'masculina' }.to_json, usage: {})

      voz = described_class.avaliar(account: account, nome: 'Victor', persona: { 'tom' => 'cordial' }, voz_atual: 'feminina')

      expect(voz).to eq('masculina')
      expect(Crm::Ai::ResponsesClient).to have_received(:new)
        .with(hash_including(feature: described_class::FEATURE, account: account, max_retries: 0))
      expect(cliente).to have_received(:create) do |model:, input:, schema:, **|
        expect(model).to eq(described_class::MODELO)
        expect(schema[:schema][:properties][:voz][:enum]).to eq(%w[feminina masculina])
        texto = input.first[:content].first[:text]
        expect(texto).to include('Victor', 'cordial', 'feminina')
      end
    end

    it 'devolve nil quando a resposta não é uma voz conhecida' do
      allow(cliente).to receive(:create).and_return(text: { voz: 'neutra' }.to_json, usage: {})

      expect(described_class.avaliar(account: account, nome: 'Alex', persona: {}, voz_atual: 'feminina')).to be_nil
    end

    it 'devolve nil quando o provedor falha' do
      allow(cliente).to receive(:create).and_raise(Crm::Ai::ResponsesClient::Error, 'timeout')

      expect(described_class.avaliar(account: account, nome: 'Victor', persona: {}, voz_atual: 'feminina')).to be_nil
    end

    it 'sem chave de IA, não chama ninguém' do
      Integrations::Hook.where(account: account).destroy_all

      expect(described_class.avaliar(account: account, nome: 'Victor', persona: {}, voz_atual: 'feminina')).to be_nil
      expect(Crm::Ai::ResponsesClient).not_to have_received(:new)
    end
  end
end
