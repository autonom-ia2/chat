require 'rails_helper'

RSpec.describe Autonomia::Agents::Contratados do
  let(:account) { create(:account) }

  before { enable_test_encryption! }

  describe 'segmento do modelo (#3269)' do
    let(:instalacao) { 'AUTONOMIA_NICHO_PADRAO' }

    before do
      account.enable_features!('agente_seguro_viagem_universal', 'agente_ferramentas_prontas',
                               'agente_ferramentas_prontas_consultas')
    end

    it 'liberado para seguros com perfil corretora' do
      marcar_corretora!(account)
      expect(described_class.liberado?(account, 'seguro_viagem_universal')).to be(true)
    end

    it 'recusa a conta geral' do
      Autonomia::Agents::Nicho.atribuir(account, nicho: Autonomia::Agents::Nicho::GERAL, perfil: nil)
      account.save!
      expect(described_class.liberado?(account, 'seguro_viagem_universal')).to be(false)
      expect(described_class.disponiveis(account)).to eq([])
    end

    %w[seguradora insurtech saude_beneficios].each do |perfil|
      it "recusa seguros com perfil #{perfil}" do
        marcar_corretora!(account, perfil: perfil)
        expect(described_class.liberado?(account, 'seguro_viagem_universal')).to be(false)
      end
    end

    it 'conta sem escolha segue o padrão da instalação, como a carteira (Carteira::Acesso)' do
      with_modified_env(instalacao => 'seguros:corretora') do
        expect(described_class.liberado?(account, 'seguro_viagem_universal')).to be(true)
      end
      with_modified_env(instalacao => 'seguros:seguradora') do
        expect(described_class.liberado?(account, 'seguro_viagem_universal')).to be(false)
      end
      with_modified_env(instalacao => 'geral') do
        expect(described_class.liberado?(account, 'seguro_viagem_universal')).to be(false)
      end
    end
  end

  it 'disponível só com a flag do modelo, as duas das prontas e o cofre' do
    marcar_corretora!(account)
    account.enable_features!('agente_seguro_viagem_universal', 'agente_ferramentas_prontas',
                             'agente_ferramentas_prontas_consultas')
    expect(described_class.disponiveis(account)).to eq(['seguro_viagem_universal'])
    account.disable_features!('agente_ferramentas_prontas_consultas')
    expect(described_class.disponiveis(account)).to eq([])
  end

  # #3273: as duas flags das prontas só contam para o modelo que usa prontas. O modelo de teste copia a entrada da
  # Universal (mesma flag e segmento) e muda só as prontas.
  describe 'flags das prontas por modelo (#3273)' do
    let(:universal) { 'seguro_viagem_universal' }

    before do
      marcar_corretora!(account)
      account.enable_features!('agente_seguro_viagem_universal')
    end

    def com_modelo_de_teste(entrada)
      modelos = described_class::MODELOS
      stub_const('Autonomia::Agents::Contratados::MODELOS', modelos.merge('modelo_teste' => entrada))
    end

    it 'modelo sem prontas (prontas: []) não exige as flags das prontas', :aggregate_failures do
      com_modelo_de_teste(described_class::MODELOS.fetch(universal).merge(prontas: []))

      expect(described_class.liberado?(account, 'modelo_teste')).to be(true)
      expect(described_class.liberado?(account, universal)).to be(false)
      expect(described_class.disponiveis(account)).to eq(['modelo_teste'])
    end

    it 'modelo com prontas continua exigindo agente_ferramentas_prontas e as consultas', :aggregate_failures do
      expect(described_class.liberado?(account, universal)).to be(false)

      account.enable_features!('agente_ferramentas_prontas')
      expect(described_class.liberado?(account, universal)).to be(false)

      account.enable_features!('agente_ferramentas_prontas_consultas')
      expect(described_class.liberado?(account, universal)).to be(true)

      account.disable_features!('agente_ferramentas_prontas')
      expect(described_class.liberado?(account, universal)).to be(false)
    end
  end

  it 'disponível exige a chave de IA da própria conta; liberado não (a da instalação não conta)' do
    marcar_corretora!(account)
    account.enable_features!('agente_seguro_viagem_universal', 'agente_ferramentas_prontas',
                             'agente_ferramentas_prontas_consultas')
    create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'chave-da-instalacao-teste')
    expect(described_class.liberado?(account, 'seguro_viagem_universal')).to be(true)
    expect(described_class.disponivel?(account, 'seguro_viagem_universal')).to be(false)

    allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
    create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account,
                               settings: { 'api_key' => 'chave-da-conta-teste' })
    expect(described_class.disponivel?(account, 'seguro_viagem_universal')).to be(true)
  end

  # #3273: o núcleo lê estas chaves com `fetch` só em segundo plano (a semeadura, a liberação); um modelo novo sem uma
  # delas quebraria no Sidekiq, sem CI vermelha.
  it 'toda entrada de MODELOS tem o que o núcleo lê' do
    described_class::MODELOS.each do |chave, modelo|
      aggregate_failures(chave) do
        expect(modelo[:referencia_da_base]).to be_a(String)
        expect(modelo[:referencia_da_base].to_s.strip).not_to be_empty
        expect(modelo[:prontas]).to be_a(Array)
        expect(Autonomia::Seguradoras::Fornecedores.chaves).to include(modelo[:seguradora])
        expect(modelo[:pasta].join('base')).to be_directory
        expect(Autonomia::Agents::Contratados::Base::VERSOES).to have_key(chave)
        expect(modelo[:pasta].join(modelo[:voz][:instrucao])).to be_file if modelo[:voz]
      end
    end
  end

  describe 'Seguro Auto Justos (#3273)' do
    let(:justos) { 'seguro_auto_justos' }

    def chave_de_ia_da_conta!
      allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
      create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account,
                                 settings: { 'api_key' => 'chave-da-conta-teste' })
    end

    it 'seguro_auto_justos liberado só para seguros/corretora com a flag e o cofre, sem exigir as prontas', :aggregate_failures do
      marcar_corretora!(account)
      expect(described_class.liberado?(account, justos)).to be(false)

      account.enable_features!('agente_seguro_auto_justos')
      expect(Autonomia::FerramentasProntas.ligada?(account)).to be(false)
      expect(described_class.liberado?(account, justos)).to be(true)
      expect(described_class.disponiveis(account)).to eq([justos])

      allow(Chatwoot).to receive(:encryption_configured?).and_return(false)
      expect(described_class.liberado?(account, justos)).to be(false)
    end

    it 'seguro_auto_justos recusa a conta fora de seguros/corretora', :aggregate_failures do
      account.enable_features!('agente_seguro_auto_justos')
      marcar_corretora!(account, perfil: 'seguradora')
      expect(described_class.liberado?(account, justos)).to be(false)

      Autonomia::Agents::Nicho.atribuir(account, nicho: Autonomia::Agents::Nicho::GERAL, perfil: nil)
      account.save!
      expect(described_class.liberado?(account, justos)).to be(false)
    end

    it 'disponivel? exige chave de IA da conta', :aggregate_failures do
      marcar_corretora!(account)
      account.enable_features!('agente_seguro_auto_justos')
      create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'chave-da-instalacao-teste')
      expect(described_class.disponivel?(account, justos)).to be(false)

      chave_de_ia_da_conta!
      expect(described_class.disponivel?(account, justos)).to be(true)
    end

    it 'Gratis.para_tela do Justos: 7 dias, 19700 BRL' do
      expect(Autonomia::Agents::Contratados::Gratis.para_tela(account, justos)).to eq(
        'dias_gratis' => 7, 'preco_mensal_centavos' => 19_700, 'moeda' => 'BRL', 'situacao' => 'gratis', 'dias_restantes' => 7,
        'ultimo_dia_gratis' => nil, 'aceite' => nil, 'parada' => nil, 'liberado_por' => nil, 'saiu_do_zero' => false
      )
    end

    it 'o modelo é da Justos, sem prontas, com 3 rodadas, relê anexos e tem as 4 ferramentas', :aggregate_failures do
      modelo = described_class::MODELOS.fetch(justos)

      expect(Autonomia::Seguradoras::Fornecedores.do_modelo(justos)).to eq('justos')
      expect(modelo.slice(:flag, :agent_type, :prontas, :rele_anexos, :rodadas)).to eq(
        flag: 'agente_seguro_auto_justos', agent_type: 'sdr', prontas: [], rele_anexos: true, rodadas: 3
      )
      expect(modelo[:ferramentas_nativas]).to eq(
        %w[cotar_seguro_auto simular_seguro_auto escolher_plano_seguro_auto gerar_proposta_seguro_auto]
      )
      expect(modelo[:pasta].join(modelo[:arquivo])).to be_file
    end

    # #3279: a busca sem limite trazia artigo do Portal do Corretor e matéria de imprensa ao cliente.
    it 'a busca na web do Justos fica nos sites oficiais; a Bia e o agente comum seguem sem limite', :aggregate_failures do
      agente = ->(modelo) { Autonomia::Agents::Agent.new(account: account, config: { 'contratado' => { 'modelo' => modelo } }) }

      expect(described_class.sites_da_busca(agente.call(justos))).to eq(%w[justos.com.br susep.gov.br])
      expect(described_class.sites_da_busca(agente.call('seguro_viagem_universal'))).to be_nil
      expect(described_class.sites_da_busca(Autonomia::Agents::Agent.new(account: account, config: {}))).to be_nil
    end

    # #3281 e #3759: cada modelo põe a cotação em andamento no turno pelo próprio módulo; o agente comum não chama nada.
    it 'a cotação no turno sai do módulo de cada modelo; o agente comum fica sem', :aggregate_failures do
      agente = ->(modelo) { Autonomia::Agents::Agent.new(account: account, config: { 'contratado' => { 'modelo' => modelo } }) }
      conversa = instance_double(Conversation)
      auto = Autonomia::Agents::Tools::Native::SeguroAuto::CotacaoNoTurno
      viagem = Autonomia::Agents::Tools::Native::SeguroViagem::CotacaoNoTurno
      justos_agente = agente.call(justos)
      bia = agente.call('seguro_viagem_universal')
      allow(auto).to receive(:texto).and_return('a cotação do carro')
      allow(viagem).to receive(:texto).and_return('a cotação da viagem')
      allow(viagem).to receive(:abertura).and_return('Vi que já te mandei a cotação.')

      expect(described_class.contexto_da_cotacao(justos_agente, conversa)).to eq('a cotação do carro')
      expect(auto).to have_received(:texto).with(conversation: conversa, agent: justos_agente)
      expect(described_class.contexto_da_cotacao(bia, conversa)).to eq('a cotação da viagem')
      expect(described_class.contexto_da_cotacao(Autonomia::Agents::Agent.new(account: account, config: {}), conversa)).to be_nil
      # A frase que retoma na ligação: só o módulo que a monta (o do auto, por enquanto, não).
      expect(described_class.abertura_da_voz(bia, conversa)).to eq('Vi que já te mandei a cotação.')
      expect(viagem).to have_received(:abertura).with(conversation: conversa, agent: bia)
      expect(described_class.abertura_da_voz(justos_agente, conversa)).to be_nil
      expect(described_class.abertura_da_voz(Autonomia::Agents::Agent.new(account: account, config: {}), conversa)).to be_nil
    end
  end

  describe 'Seguro Garantia Akad (#3967)' do
    let(:garantia) { 'seguro_garantia_akad' }
    let(:das_prontas) { %w[agente_ferramentas_prontas agente_ferramentas_prontas_consultas agente_ferramentas_prontas_lote2] }

    it 'só aparece para a corretora com a flag do agente e as de todas as prontas que ele usa', :aggregate_failures do
      marcar_corretora!(account)
      account.enable_features!('agente_seguro_garantia_akad', *das_prontas)
      expect(described_class.liberado?(account, garantia)).to be(true)

      das_prontas.each do |flag|
        account.disable_features!(flag)
        expect(described_class.liberado?(account, garantia)).to be(false), flag
        account.enable_features!(flag)
      end
      account.disable_features!('agente_seguro_garantia_akad')
      expect(described_class.liberado?(account, garantia)).to be(false)
    end

    it 'o modelo é da Akad, com as quatro ferramentas, 3 rodadas, e relê o edital mandado antes', :aggregate_failures do
      modelo = described_class::MODELOS.fetch(garantia)

      expect(Autonomia::Seguradoras::Fornecedores.do_modelo(garantia)).to eq('akad')
      expect(modelo.slice(:agent_type, :rele_anexos, :rodadas)).to eq(agent_type: 'sdr', rele_anexos: true, rodadas: 3)
      expect(modelo[:ferramentas_nativas]).to eq(%w[ler_edital_garantia conferir_empresa_garantia cotar_seguro_garantia emitir_seguro_garantia
                                                    montar_caso_garantia])
      expect(modelo[:pasta].join(modelo[:arquivo])).to be_file
    end

    it 'cada pronta do modelo existe no catálogo e tem a frase de quando usar' do
      modelo = described_class::MODELOS.fetch(garantia)

      expect(modelo[:prontas].map { |fonte| Autonomia::FerramentasProntas::Catalogo.buscar(fonte) }).to all(be_present)
      expect(modelo[:usar_quando].keys).to match_array(modelo[:prontas])
    end
  end

  it 'os slugs do catálogo existem no Registry' do
    slugs = described_class::MODELOS.values.flat_map { |m| m[:ferramentas_nativas] }
    expect(slugs - Autonomia::Agents::Tools::Registry.slugs).to eq([])
  end

  it 'grava as quatro chaves da conversa do PR 1 em texto' do
    expect(described_class::CONVERSA_DO_PR1.keys).to eq(
      %w[conversa_espera_a_fala conversa_em_fila conversa_entrega_inteira conversa_ritmo_do_canal]
    )
    expect(described_class::CONVERSA_DO_PR1.values.uniq).to eq([true])
  end

  it 'DadosIncompletos é tratada pelas portas da Lia' do
    expect(described_class::DadosIncompletos.ancestors)
      .to include(Autonomia::Insurance::QuoteAgent::Builder::EscolhasIncompletas)
  end

  it 'modelo e ferramentas: nil para quem não é contratado' do
    agente = Autonomia::Agents::Agent.new(account: account, config: {})
    expect(described_class.modelo(agente)).to be_nil
    expect(described_class.ferramentas(agente)).to be_nil
  end
end
