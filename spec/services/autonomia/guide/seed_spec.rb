require 'rails_helper'

# Ferramenta nova do Guia chega aos Guias já semeados (#900).
#
# O `kb_version` faz hash só da base e da instrução. Antes, o estado canônico
# não conferia as ferramentas, e um Guia semeado antes de `formato_da_acao`
# continuava "fresco" sem ela — a ferramenta existia no código e nenhum Guia
# em produção a recebia.
RSpec.describe Autonomia::Guide::Seed do
  let(:conta) { create_account_and_user.first }
  let(:embedder) { instance_double(Autonomia::Agents::EmbeddingService) }
  let(:dimensao) do
    coluna = Autonomia::Agents::Config.embedding_column(Autonomia::Agents::Config.active_embedding_model)
    coluna == Autonomia::Agents::Config::EMBEDDING_LARGE_COLUMN ? 3072 : 1536
  end

  before do
    allow(described_class).to receive(:eligible?).and_return(true)
    allow(embedder).to receive(:embed_batch) { |textos| textos.map { Array.new(dimensao, 0.01) } }
    allow(Autonomia::Agents::EmbeddingService).to receive(:new).and_return(embedder)
  end

  it 'semeia o Guia com todas as ferramentas, inclusive formato_da_acao' do
    expect(described_class.ensure_for(conta).native_tool_slugs).to eq(described_class::FERRAMENTAS)
  end

  # #4082, termo 1.6: o Guia não sai do ar porque a plataforma mudou.
  describe 'o que mudou desde o último preparo' do
    def versao_do(guia)
      guia.reload.config['guide_kb_version']
    end

    it 'mudou só a ferramenta: devolve a ferramenta na hora, sem refazer o manual', :aggregate_failures do
      guia = described_class.ensure_for(conta)
      antigas = described_class::FERRAMENTAS - ['formato_da_acao']
      guia.update!(config: guia.config.merge('native_tool_slugs' => antigas))

      expect { expect(described_class.ready_agent_for(conta)).to eq(guia) }.not_to have_enqueued_job(Autonomia::Guide::EnsureJob)
      expect(guia.reload.native_tool_slugs).to eq(described_class::FERRAMENTAS)
      expect(embedder).to have_received(:embed_batch).once
    end

    it 'mudou só a instrução: ela vale já, e o manual gravado é aproveitado', :aggregate_failures do
      guia = described_class.ensure_for(conta)
      allow(described_class).to receive(:instrucao_para).and_return('Instrução nova.')

      expect { expect(described_class.ready_agent_for(conta).instruction).to eq('Instrução nova.') }
        .to have_enqueued_job(Autonomia::Guide::EnsureJob).with(conta.id)

      described_class.ensure_for(conta)
      expect(versao_do(guia)).to eq(described_class.kb_version(conta))
      expect(embedder).to have_received(:embed_batch).once
    end

    # No deploy, um processo da versão que está saindo pode regravar a instrução dele.
    it 'a instrução de outra versão sobre o manual de agora é corrigida na hora', :aggregate_failures do
      guia = described_class.ensure_for(conta)
      guia.update!(instruction: 'Instrução da versão que está saindo.')

      expect(described_class.ready_agent_for(conta).instruction).to eq(described_class.instrucao_para(conta))
      expect(described_class.new(conta)).to be_em_dia
    end

    it 'mudou o manual: responde com o anterior até o novo ficar pronto', :aggregate_failures do
      guia = described_class.ensure_for(conta)
      allow(Autonomia::Guide::FluxosLigados).to receive(:do_arquivo).and_return("### Fluxo novo\n- intent: novo")

      expect(described_class.ready_agent_for(conta)).to eq(guia)
      expect(guia.knowledge_entries.pluck(:content).join).not_to include('Fluxo novo')

      described_class.ensure_for(conta)
      expect(guia.knowledge_entries.pluck(:content)).to contain_exactly("### Fluxo novo\n- intent: novo", "Fluxo novo\nnovo")
      expect(versao_do(guia)).to eq(described_class.kb_version(conta))
    end

    it 'o preparo do manual novo falhou: o anterior continua respondendo, e o próximo preparo refaz', :aggregate_failures do
      guia = described_class.ensure_for(conta)
      anterior = guia.knowledge_entries.count
      allow(Autonomia::Guide::FluxosLigados).to receive(:do_arquivo).and_return("### Fluxo novo\n- intent: novo")
      allow(embedder).to receive(:embed_batch).and_raise(Autonomia::Agents::EmbeddingService::EmbeddingError, 'rede')

      expect(described_class.ensure_for(conta)).to be_nil
      expect { described_class.preparar!(conta) }.to raise_error(Autonomia::Agents::EmbeddingService::EmbeddingError)
      expect(described_class.ready_agent_for(conta)).to eq(guia)
      expect(guia.knowledge_entries.count).to eq(anterior)
    end

    it 'sem versão gravada por nós, o Guia responde sem ler o que está na base do agente', :aggregate_failures do
      guia = described_class.ensure_for(conta)
      expect(guia).not_to be_knowledge_disabled
      guia.update!(config: guia.config.except('guide_kb_version'))

      expect(described_class.ready_agent_for(conta)).to eq(guia).and be_knowledge_disabled
      expect(described_class.ensure_for(conta)).not_to be_knowledge_disabled
    end
  end

  # #4082: a pessoa não espera o preparo do manual, nem na primeira pergunta da conta.
  describe 'a conta que ainda não tem manual' do
    it 'responde já, sem gastar a IA, e o manual vai para a fila uma vez só', :aggregate_failures do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)

      guia = nil
      expect do
        guia = described_class.ready_agent_for(conta)
        described_class.ensure_async_for(conta)
        expect(described_class.ready_agent_for(conta)).to eq(guia)
      end.to have_enqueued_job(Autonomia::Guide::EnsureJob).with(conta.id).once

      expect(guia).to be_knowledge_disabled
      expect(guia.instruction).to eq(described_class.instrucao_para(conta))
      expect(guia.native_tool_slugs).to eq(described_class::FERRAMENTAS)
      expect(embedder).not_to have_received(:embed_batch)
    end

    it 'pronto o manual, a busca volta no mesmo Guia', :aggregate_failures do
      guia = described_class.ready_agent_for(conta)
      described_class.ensure_for(conta)

      expect(described_class.ready_agent_for(conta)).to eq(guia)
      expect(guia.reload).not_to be_knowledge_disabled
      expect(described_class.new(conta)).to be_em_dia
    end

    it 'criar o Guia não espera a trava do preparo' do
      travas = []
      allow(ActiveRecord::Base.connection).to receive(:execute).and_wrap_original do |original, sql, *resto|
        travas << sql if sql.to_s.include?('pg_advisory_lock')
        original.call(sql, *resto)
      end
      described_class.ready_agent_for(conta)

      expect(travas).to eq(["SELECT pg_advisory_lock(#{described_class::LOCK_DE_CRIAR}, #{conta.id})"])
    end

    it 'quem pergunta durante o preparo é respondido, e não desfaz o preparo', :aggregate_failures do
      durante = nil
      allow(embedder).to receive(:embed_batch) do |textos|
        durante = described_class.ready_agent_for(conta)
        textos.map { Array.new(dimensao, 0.01) }
      end

      expect(described_class.ensure_for(conta)).to eq(durante)
      expect(described_class.new(conta)).to be_em_dia
    end
  end

  # #1802: a base do Guia segue o pacote de tradução da conta.
  describe 'base por pacote' do
    let(:nicho) { Autonomia::Agents::Nicho }
    let(:geral) { conta }
    let(:corretora) do
      conta_corretora = create(:account)
      conta_corretora.update!(internal_attributes: { nicho::NICHO_KEY => 'seguros', nicho::PERFIL_KEY => 'corretora' })
      conta_corretora
    end
    let(:base_da_corretora) { Autonomia::Guide::BaseDoPacote::PASTA.join('seguros/corretora/guia-produto.md') }

    it 'keeps the general account on the same file and version as before, with the switch on' do
      with_modified_env(AUTONOMIA_PACOTES_ENABLED: 'true') do
        expect(described_class.kb_path_for(geral)).to eq(described_class::KB_PATH)
        expect(described_class.kb_version(geral)).to eq(described_class.kb_version)
      end
    end

    it 'gives the brokerage its own base, with the words of the screen' do
      with_modified_env(AUTONOMIA_PACOTES_ENABLED: 'true') do
        expect(described_class.kb_path_for(corretora)).to eq(base_da_corretora)
        expect(described_class.kb_version(corretora)).not_to eq(described_class.kb_version)

        guia = described_class.ensure_for(corretora)
        conteudo = guia.knowledge_entries.pluck(:content).join("\n")
        expect(conteudo).to include('**Fechou o seguro**', '**Nova cotação**')
        expect(conteudo).not_to include('**Marcar como ganho**')
      end
    end

    it 'gives health and benefits its own base, with the plan instead of the insurance' do
      saude = create(:account)
      saude.update!(internal_attributes: { nicho::NICHO_KEY => 'seguros', nicho::PERFIL_KEY => 'saude_beneficios' })

      with_modified_env(AUTONOMIA_PACOTES_ENABLED: 'true') do
        caminho = described_class.kb_path_for(saude)
        expect(caminho).to eq(Autonomia::Guide::BaseDoPacote::PASTA.join('seguros/saude_beneficios/guia-produto.md'))
        expect(File.read(caminho)).to include('**Marcar como implantado**')
        expect(File.read(caminho)).not_to include('**Fechou o seguro**')
      end
    end

    it 'keeps the brokerage on the general base with the switch off' do
      with_modified_env(AUTONOMIA_PACOTES_ENABLED: nil) do
        expect(described_class.kb_path_for(corretora)).to eq(described_class::KB_PATH)
        expect(described_class.versao_da_instalacao).to eq(described_class.kb_version)
      end
    end

    it 'falls back to the general base, without error, when the pack has no file' do
      Dir.mktmpdir do |vazia|
        stub_const('Autonomia::Guide::BaseDoPacote::PASTA', Pathname(vazia))

        with_modified_env(AUTONOMIA_PACOTES_ENABLED: 'true') do
          expect(described_class.kb_path_for(corretora)).to eq(described_class::KB_PATH)
          expect(described_class.kb_version(corretora)).to eq(described_class.kb_version)
        end
        expect(described_class.versao_da_instalacao).to eq(described_class.kb_version)
      end
    end

    it 'reseeds the brokerage once when the switch turns on, and the general account not at all' do
      guia_geral = described_class.ensure_for(geral)
      guia_corretora = described_class.ensure_for(corretora)

      with_modified_env(AUTONOMIA_PACOTES_ENABLED: 'true') do
        expect(described_class.ready_agent_for(geral)).to eq(guia_geral)
        expect(described_class.new(geral)).to be_em_dia
        expect(described_class.new(corretora)).not_to be_em_dia

        described_class.ensure_for(corretora)

        expect(described_class.new(corretora)).to be_em_dia
        expect(described_class.ready_agent_for(corretora)).to eq(guia_corretora)
      end
    end
  end

  # #3960: o Guia não ensina a abrir o que a instalação desligou, e se atualiza sozinho quando a chave muda.
  describe 'fluxos do que está desligado na instalação' do
    let(:cotacao) { 'Entrar na área de Cotação da corretora' }
    let(:agger) { 'Trazer seguros do Agger, com a busca de todo dia' }

    def conteudo_de(guia)
      guia.reload.knowledge_entries.pluck(:content).join("\n")
    end

    it 'keeps the file byte for byte with everything on' do
      with_modified_env(INSURANCE_QUOTING_ENABLED: 'true') do
        expect(Autonomia::Guide::FluxosLigados.do_arquivo(described_class::KB_PATH)).to eq(File.read(described_class::KB_PATH))
      end
    end

    it 'drops only the quoting flows with quoting off, and brings them back on the next seed', :aggregate_failures do
      guia = with_modified_env(INSURANCE_QUOTING_ENABLED: 'true') { described_class.ensure_for(conta) }
      expect(conteudo_de(guia)).to include(cotacao, agger)

      with_modified_env(INSURANCE_QUOTING_ENABLED: 'false') do
        # O manual anterior segue no ar, já sem a Cotação.
        expect(described_class.ready_agent_for(conta)).to eq(guia)
        expect(conteudo_de(guia)).to include(agger, 'Criar caixa de entrada')
        expect(conteudo_de(guia)).not_to include(cotacao)
        expect(described_class.new(conta)).not_to be_em_dia

        described_class.ensure_for(conta)
        expect(conteudo_de(guia)).to include(agger, 'Criar caixa de entrada')
        expect(conteudo_de(guia)).not_to include(cotacao)
        expect(conteudo_de(guia)).not_to include('`autonomia_insurance')
      end

      with_modified_env(INSURANCE_QUOTING_ENABLED: 'true') { described_class.ensure_for(conta) }
      expect(conteudo_de(guia)).to include(cotacao)
    end

    it 'rebuilds the manual when quoting comes back before the new one was ready' do
      guia = with_modified_env(INSURANCE_QUOTING_ENABLED: 'true') { described_class.ensure_for(conta) }
      with_modified_env(INSURANCE_QUOTING_ENABLED: 'false') { described_class.ready_agent_for(conta) }

      with_modified_env(INSURANCE_QUOTING_ENABLED: 'true') { described_class.ensure_for(conta) }
      expect(conteudo_de(guia)).to include(cotacao)
    end

    it 'drops the Agger flow when the connector is off' do
      allow(Carteira::Conector).to receive(:conector_de_verdade?).and_return(false)

      expect(Autonomia::Guide::FluxosLigados.do_arquivo(described_class::KB_PATH)).not_to include(agger)
    end

    it 'only names keys that exist' do
      linhas = described_class::KB_PATH.readlines.select { |linha| linha.start_with?(Autonomia::Guide::FluxosLigados::CAMPO) }
      nomes = linhas.map { |linha| linha.delete_prefix(Autonomia::Guide::FluxosLigados::CAMPO).strip }.uniq

      expect(nomes).to match_array(Autonomia::ChavesDaInstalacao::RECURSOS.keys)
    end
  end

  # #1802, 6.B: a instrução do Guia ganha o vocabulário da camada mais específica que tiver guia-instrucao.md.
  describe 'instrução por pacote' do
    # A versão esperada aqui é a do arquivo inteiro: com a Cotação ligada, nenhum fluxo sai (#3960).
    around { |exemplo| with_modified_env(INSURANCE_QUOTING_ENABLED: 'true') { exemplo.run } }

    let(:nicho) { Autonomia::Agents::Nicho }
    let(:pasta) { Autonomia::Guide::BaseDoPacote::PASTA }
    let(:geral) { File.read(described_class::INSTRUCTION_PATH) }

    def conta_de(perfil)
      create(:account).tap do |conta|
        conta.update!(internal_attributes: { nicho::NICHO_KEY => 'seguros', nicho::PERFIL_KEY => perfil })
      end
    end

    def com_camada(camada)
      "#{geral}\n\n#{File.read(pasta.join(camada, 'guia-instrucao.md'))}"
    end

    def versao(base, instrucao)
      Digest::SHA256.hexdigest(File.read(base) + instrucao + Autonomia::Guide::ManualGravado::FORMATO)[0, 16]
    end

    it 'keeps the general account byte for byte as before, instruction and version', :aggregate_failures do
      with_modified_env(AUTONOMIA_PACOTES_ENABLED: 'true') do
        expect(described_class.instrucao_para(conta)).to eq(geral)
        expect(described_class.kb_version(conta)).to eq(versao(described_class::KB_PATH, geral))
        expect(described_class.ensure_for(conta).instruction).to eq(geral)
      end
    end

    it 'keeps every insurance account on the general instruction with the switch off', :aggregate_failures do
      with_modified_env(AUTONOMIA_PACOTES_ENABLED: nil) do
        nicho::PERFIS.each do |perfil|
          expect(described_class.instrucao_para(conta_de(perfil))).to eq(geral)
          expect(described_class.kb_version(conta_de(perfil))).to eq(described_class.kb_version)
        end
      end
    end

    it 'gives the brokerage and health accounts their own layer, after the general one', :aggregate_failures do
      with_modified_env(AUTONOMIA_PACOTES_ENABLED: 'true') do
        expect(described_class.instrucao_para(conta_de('corretora'))).to eq(com_camada('seguros/corretora'))
        expect(described_class.instrucao_para(conta_de('saude_beneficios'))).to eq(com_camada('seguros/saude_beneficios'))
        expect(described_class.ensure_for(conta_de('corretora')).instruction).to eq(com_camada('seguros/corretora'))
      end
    end

    it 'gives the insurer and the insurtech the shared insurance layer', :aggregate_failures do
      with_modified_env(AUTONOMIA_PACOTES_ENABLED: 'true') do
        %w[seguradora insurtech].each do |perfil|
          expect(described_class.instrucao_para(conta_de(perfil))).to eq(com_camada('seguros'))
        end
      end
    end

    it 'hashes the layer into the version of the account that has it' do
      corretora = conta_de('corretora')
      with_modified_env(AUTONOMIA_PACOTES_ENABLED: 'true') do
        esperada = versao(pasta.join('seguros/corretora/guia-produto.md'), com_camada('seguros/corretora'))
        expect(described_class.kb_version(corretora)).to eq(esperada)
      end
    end

    it 'keeps the version of a pack without the instruction file on the general instruction' do
      Dir.mktmpdir do |outra|
        FileUtils.mkdir_p(File.join(outra, 'seguros/corretora'))
        FileUtils.cp(pasta.join('seguros/corretora/guia-produto.md'), File.join(outra, 'seguros/corretora'))
        stub_const('Autonomia::Guide::BaseDoPacote::PASTA', Pathname(outra))

        with_modified_env(AUTONOMIA_PACOTES_ENABLED: 'true') do
          kb = Pathname(outra).join('seguros/corretora/guia-produto.md')
          expect(described_class.instrucao_para(conta_de('corretora'))).to eq(geral)
          expect(described_class.kb_version(conta_de('corretora'))).to eq(versao(kb, geral))
        end
      end
    end

    it 'moves the installation version when only an instruction file changes', :aggregate_failures do
      Dir.mktmpdir do |outra|
        FileUtils.mkdir_p(File.join(outra, 'seguros'))
        File.write(File.join(outra, 'seguros/guia-produto.md'), 'base')
        stub_const('Autonomia::Guide::BaseDoPacote::PASTA', Pathname(outra))

        with_modified_env(AUTONOMIA_PACOTES_ENABLED: 'true') do
          sem = described_class.versao_da_instalacao
          File.write(File.join(outra, 'seguros/guia-instrucao.md'), 'vocabulário')
          com = described_class.versao_da_instalacao
          File.write(File.join(outra, 'seguros/guia-instrucao.md'), 'vocabulário novo')

          expect([sem, com, described_class.versao_da_instalacao].uniq.size).to eq(3)
        end
        expect(described_class.versao_da_instalacao).to eq(described_class.kb_version)
      end
    end

    it 'cures the brokerage guide seeded before the layer, once the switch turns on' do
      corretora = conta_de('corretora')
      guia = described_class.ensure_for(corretora)
      expect(guia.instruction).to eq(geral)

      with_modified_env(AUTONOMIA_PACOTES_ENABLED: 'true') do
        described_class.ensure_for(corretora)
        expect(guia.reload.instruction).to eq(com_camada('seguros/corretora'))
      end
    end
  end
end
