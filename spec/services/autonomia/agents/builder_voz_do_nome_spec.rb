require 'rails_helper'

# #3622 — "Mudar conversando" que troca o nome também reavalia a voz, na MESMA escrita do Construtor: a versão do ajuste
# guarda o nome e a voz juntos, e o Desfazer volta os dois. O Construtor e a conferência são dublados
# (spec/support/ajuste_por_lista_contexto); a voz, em `VozDoNome.avaliar`.
RSpec.describe Autonomia::Agents::Builder do
  include_context 'with ajuste por lista'

  let(:fala) { 'Agora ela se chama Clara' }

  before { allow(Autonomia::Agents::VozDoNome).to receive(:avaliar).and_return('feminina') }

  describe 'no ajuste da Fase 2' do
    it 'renomear Hubber para Clara reavalia a voz para feminina, avisa e guarda tudo na versão do ajuste' do
      respostas << saida('name' => 'Clara', 'mudancas' => [mudanca('name', fala, 'Agora se chama Clara.')])

      run_turn

      agent.reload
      expect(agent.name).to eq('Clara')
      expect(agent.config).to include('voice' => 'feminina',
                                      'voz_aviso' => { 'tipo' => 'trocou', 'voz' => 'feminina', 'nome' => 'Clara' })
      expect(Autonomia::Agents::VozDoNome).to have_received(:avaliar)
        .with(hash_including(account: account, nome: 'Clara', voz_atual: 'masculina'))
      expect(versoes_do_construtor.last.metadata.dig('agente', 'config', 'voice')).to eq('feminina')
    end

    it 'renomear sem mudar de gênero mantém a voz e não avisa' do
      allow(Autonomia::Agents::VozDoNome).to receive(:avaliar).and_return('masculina')
      respostas << saida('name' => 'Rui', 'mudancas' => [mudanca('name', 'Agora ele se chama Rui')])

      run_turn

      expect(agent.reload.name).to eq('Rui')
      expect(agent.config['voice']).to eq('masculina')
      expect(Autonomia::Agents::VozDoNome.para_tela(agent)['aviso']).to be_nil
    end

    it 'com a voz escolhida pela pessoa, renomear não troca a voz e pergunta' do
      agent.update!(config: agent.config.merge('voz_origem' => 'pessoa'))
      respostas << saida('name' => 'Clara', 'mudancas' => [mudanca('name', fala)])

      run_turn

      expect(agent.reload.name).to eq('Clara')
      expect(agent.config).to include('voice' => 'masculina', 'voz_origem' => 'pessoa')
      expect(Autonomia::Agents::VozDoNome.para_tela(agent)['aviso']).to eq('tipo' => 'perguntar', 'voz' => 'feminina')
    end

    it 'a voz pedida na conversa é escolha da pessoa, e o modelo da voz não é chamado' do
      respostas << saida('name' => 'Clara', 'voice' => 'feminina',
                         'mudancas' => [mudanca('name', fala), mudanca('voice', 'e com voz feminina')])

      run_turn

      expect(agent.reload.config).to include('voice' => 'feminina', 'voz_origem' => 'pessoa')
      expect(Autonomia::Agents::VozDoNome).not_to have_received(:avaliar)
    end

    it 'a escolha da pessoa feita enquanto o modelo pensava vale: a voz não troca e a página pergunta' do
      allow(Autonomia::Agents::VozDoNome).to receive(:avaliar) do
        escolhido = Autonomia::Agents::Agent.find(agent.id)
        escolhido.update!(config: escolhido.config.merge('voz_origem' => 'pessoa'))
        'feminina'
      end
      respostas << saida('name' => 'Clara', 'mudancas' => [mudanca('name', fala)])

      run_turn

      expect(agent.reload.name).to eq('Clara')
      expect(agent.config).to include('voice' => 'masculina', 'voz_origem' => 'pessoa')
      expect(agent.config).not_to have_key(Autonomia::Agents::VozDoNome::SUGESTAO)
      expect(Autonomia::Agents::VozDoNome.para_tela(agent)['aviso']).to eq('tipo' => 'perguntar', 'voz' => 'feminina')
    end

    it 'o ajuste sem troca de nome não chama o modelo da voz' do
      respostas << saida('tone' => 'direto', 'mudancas' => [mudanca('tone')])

      run_turn

      expect(Autonomia::Agents::VozDoNome).not_to have_received(:avaliar)
    end

    it 'quando a conferência desfaz a troca de nome, a voz volta junto' do
      respostas << saida('name' => 'Clara', 'mudancas' => [mudanca('name', 'explica', 'Agora se chama Clara.')])
      allow(conferente).to receive(:conferir) do |**kwargs|
        conferencia_de(kwargs[:mudancas]).then do |conf|
          conf.merge('itens' => conf['itens'].map { |item| item.merge('pedido_pelo_dono' => false) })
        end
      end

      run_turn

      expect(agent.reload.name).to eq('Hubber')
      expect(agent.config['voice']).to eq('masculina')
      expect(Autonomia::Agents::VozDoNome.para_tela(agent)['aviso']).to be_nil
    end

    it 'quando a conferência desfaz a voz pedida, a origem volta junto' do
      respostas << saida('voice' => 'feminina', 'mudancas' => [mudanca('voice', 'explica', 'Agora fala com voz feminina.')])
      allow(conferente).to receive(:conferir) do |**kwargs|
        conferencia_de(kwargs[:mudancas]).then do |conf|
          conf.merge('itens' => conf['itens'].map { |item| item.merge('pedido_pelo_dono' => false) })
        end
      end

      run_turn

      expect(agent.reload.config['voice']).to eq('masculina')
      expect(agent.config).not_to have_key('voz_origem')
    end
  end

  describe 'fora da Fase 2' do
    let(:account) { conta_da_fase2(ligada: false) }

    it 'renomear reavalia a voz pelo modelo da voz, não pelo valor que o Construtor devolveu' do
      respostas << saida('name' => 'Clara', 'voice' => 'masculina')

      run_turn

      expect(agent.reload.name).to eq('Clara')
      expect(agent.config).to include('voice' => 'feminina')
      expect(Autonomia::Agents::VozDoNome.para_tela(agent)['aviso']).to eq('tipo' => 'trocou', 'voz' => 'feminina')
    end

    it 'sem troca de nome, segue como antes e não chama o modelo da voz' do
      respostas << saida('greeting' => 'Olá!')

      run_turn

      expect(agent.reload.config['voice']).to eq('masculina')
      expect(Autonomia::Agents::VozDoNome).not_to have_received(:avaliar)
    end

    it 'sem troca de nome, a voz escolhida pela pessoa fica, mesmo que o Construtor devolva outra' do
      agent.update!(config: agent.config.merge('voz_origem' => 'pessoa'))
      respostas << saida('greeting' => 'Olá!', 'voice' => 'feminina')

      run_turn

      expect(agent.reload.config).to include('voice' => 'masculina', 'voz_origem' => 'pessoa')
    end

    it 'sem troca de nome, a voz do nome segue a do Construtor e o aviso antigo sai' do
      aviso = { 'tipo' => 'trocou', 'voz' => 'masculina', 'nome' => agent.name }
      agent.update!(config: agent.config.merge('voz_aviso' => aviso))
      respostas << saida('greeting' => 'Olá!', 'voice' => 'feminina')

      run_turn

      expect(agent.reload.config['voice']).to eq('feminina')
      expect(Autonomia::Agents::VozDoNome.para_tela(agent)['aviso']).to be_nil
    end
  end
end
