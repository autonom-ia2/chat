require 'rails_helper'

# #3273: a base oficial é por modelo do catálogo. Um 2º modelo de teste (cópia da entrada da Universal com outra pasta e
# outra referência) prova que a Universal não muda e que cada agente usa a base, a versão e a contagem do próprio modelo.
RSpec.describe Autonomia::Agents::Contratados::Base do
  let(:account) { create(:account) }
  # Os 16 caracteres do SHA256 dos arquivos de `base/` da Universal e da versão do corte (#3570). Mudou? Então um arquivo
  # da base da Bia ou o corte mudou, e todo contratado dela vai ser re-semeado (embedding pago, com a chave de cada conta).
  let(:versao_dourada_da_universal) { '1fde760161d5c2fe' }
  let(:universal) { 'seguro_viagem_universal' }
  let(:tmp) { Pathname.new(Dir.mktmpdir) }
  let(:pasta_de_teste) { tmp.join('base') }
  let(:embedder) { instance_double(Autonomia::Agents::EmbeddingService) }
  let(:semear) { Autonomia::Agents::Contratados::SemearBaseJob }

  before do
    enable_test_encryption!
    pasta_de_teste.mkpath
    pasta_de_teste.join('clausulas.md').write("### Bloco de teste 1\nTexto um.\n### Bloco de teste 2\nTexto dois.\n")
    modelos = Autonomia::Agents::Contratados::MODELOS
    teste = modelos.fetch(universal).merge(pasta: tmp, referencia_da_base: 'Base de teste')
    stub_const('Autonomia::Agents::Contratados::MODELOS', modelos.merge('modelo_teste' => teste))
    allow(described_class).to receive(:versao).and_call_original
    allow(described_class).to receive(:versao).with('modelo_teste').and_return(described_class.versao_de(pasta_de_teste))
    ligar(account)
  end

  after { FileUtils.remove_entry(tmp) }

  # O modelo de teste copia a flag e o segmento da Universal: a conta ligada para um está ligada para os dois.
  def ligar(conta)
    marcar_corretora!(conta)
    conta.enable_features!('agente_seguro_viagem_universal', 'agente_ferramentas_prontas',
                           'agente_ferramentas_prontas_consultas')
    # A chave da conta é de mentira: a validação do gancho não chama o provedor.
    allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
    create(:integrations_hook, account: conta, app_id: 'crm_kanban_ai', hook_type: :account,
                               settings: { 'api_key' => 'chave-da-conta-teste' })
  end

  def contratado(modelo, versao)
    marca = { 'modelo' => modelo, 'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Exemplo',
              'sobre_corretora' => 'Desde 2010.' }
    config = { 'contratado' => marca }
    config['contratado_base_versao'] = versao if versao
    Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'sdr', instruction: 'retrato', config: config)
  end

  def rodar_o_cron
    Autonomia::Agents::Contratados::BaseEmDiaJob.perform_now
  end

  # O embedding é dublado: um vetor na dimensão da coluna do modelo ativo para cada trecho.
  def dublar_o_embedding
    coluna = Autonomia::Agents::Config.embedding_column(Autonomia::Agents::Config.active_embedding_model)
    dimensao = coluna == Autonomia::Agents::Config::EMBEDDING_LARGE_COLUMN ? 3072 : 1536
    allow(embedder).to receive(:embed_batch) { |textos| textos.map { Array.new(dimensao, 0.01) } }
    allow(Autonomia::Agents::EmbeddingService).to receive(:new).and_return(embedder)
  end

  def conteudos(fonte)
    Autonomia::Agents::KnowledgeEntry.where(source_id: fonte.id).order(:chunk_index).pluck(:content)
  end

  it 'versão da Universal é a do arquivo e do corte, e não mudou sem querer' do
    expect(described_class.versao(universal)).to eq(versao_dourada_da_universal)
    expect(described_class.versao_de(described_class.pasta(universal))).to eq(versao_dourada_da_universal)
  end

  it 'BaseEmDiaJob não enfileira o contratado da Universal em dia quando existe outro modelo' do
    em_dia = contratado(universal, described_class.versao(universal))
    velho = contratado('modelo_teste', '0000000000000000')

    expect { rodar_o_cron }.to have_enqueued_job(semear).exactly(:once)
    expect(semear).to have_been_enqueued.with(velho.id)
    expect(semear).not_to have_been_enqueued.with(em_dia.id)
  end

  it 'agente de outro modelo em dia não volta para a fila' do
    em_dia = contratado('modelo_teste', described_class.versao('modelo_teste'))
    # A versão de um modelo não deixa em dia o agente do outro: cada um é comparado com a do próprio modelo.
    com_a_versao_do_outro = contratado(universal, described_class.versao('modelo_teste'))

    expect { rodar_o_cron }.to have_enqueued_job(semear).exactly(:once)
    expect(semear).to have_been_enqueued.with(com_a_versao_do_outro.id)
    expect(semear).not_to have_been_enqueued.with(em_dia.id)
  end

  it 'semear! do agente de outro modelo usa a pasta e a referência dele' do
    dublar_o_embedding
    agente = contratado('modelo_teste', nil)

    expect(described_class.semear!(agente)).to be(true)

    fonte = described_class.fontes(agente).sole
    expect(fonte.reference).to eq('Base de teste')
    expect(conteudos(fonte)).to eq(["### Bloco de teste 2\n\nBloco de teste 1\nTexto um.\n\nTexto dois."])
    expect(agente.reload.config['contratado_base_versao']).to eq(described_class.versao('modelo_teste'))
    expect(described_class.em_dia?(agente)).to be(true)
  end

  # #3273 (achado do T1): a referência da fonte é lida antes da chamada paga; sem ela, nada é pago nem gravado.
  it 'semear! de modelo sem referencia_da_base levanta antes do embedding pago', :aggregate_failures do
    dublar_o_embedding
    modelos = Autonomia::Agents::Contratados::MODELOS
    sem_referencia = modelos.fetch('modelo_teste').except(:referencia_da_base)
    stub_const('Autonomia::Agents::Contratados::MODELOS', modelos.merge('modelo_teste' => sem_referencia))
    agente = contratado('modelo_teste', nil)

    expect { described_class.semear!(agente) }.to raise_error(KeyError)
    expect(embedder).not_to have_received(:embed_batch)
    expect(described_class.fontes(agente)).to be_empty
    expect(agente.reload.config).not_to have_key('contratado_base_versao')
  end

  it 'referencia em branco levanta com o nome do modelo, e a do catálogo vem como está', :aggregate_failures do
    modelos = Autonomia::Agents::Contratados::MODELOS
    em_branco = modelos.fetch('modelo_teste').merge(referencia_da_base: '  ')
    stub_const('Autonomia::Agents::Contratados::MODELOS', modelos.merge('modelo_teste' => em_branco))

    expect { described_class.referencia('modelo_teste') }.to raise_error(KeyError, 'referencia_da_base em branco no modelo modelo_teste')
    expect(described_class.referencia('seguro_viagem_universal')).to eq('Base oficial Universal')
  end

  # O caminho de produção (Contratar ou cron, depois `SemearBaseJob`, depois `semear_se_preciso!`). Semeado com a pasta
  # de outro modelo, a versão gravada nunca bateria com a do modelo do agente, e o cron pagaria o embedding toda hora.
  it 'semear_se_preciso! do agente de outro modelo semeia a base dele uma vez só' do
    dublar_o_embedding
    agente = contratado('modelo_teste', nil)

    expect(described_class.semear_se_preciso!(agente)).to be(true)

    fonte = described_class.fontes(agente).sole
    expect(fonte.reference).to eq('Base de teste')
    expect(conteudos(fonte)).to eq(["### Bloco de teste 2\n\nBloco de teste 1\nTexto um.\n\nTexto dois."])
    expect(agente.reload.config['contratado_base_versao']).to eq(described_class.versao('modelo_teste'))
    expect(described_class.semear_se_preciso!(agente.reload)).to be(false)
    expect(embedder).to have_received(:embed_batch).once
  end

  it 'parcial contada por versão do modelo do agente' do
    da_universal = contratado(universal, nil)
    de_teste = contratado('modelo_teste', nil)
    described_class::TETO_DE_PARCIAIS.times { described_class.anotar_parcial!(de_teste) }

    expect(described_class.chave_das_parciais(de_teste)).to end_with(":#{described_class.versao('modelo_teste')}")
    expect(described_class.chave_das_parciais(da_universal)).to end_with(":#{versao_dourada_da_universal}")
    expect(described_class.parciais_esgotadas?(de_teste)).to be(true)
    expect(described_class.parciais_esgotadas?(da_universal)).to be(false)
    expect { rodar_o_cron }.to have_enqueued_job(semear).with(da_universal.id).exactly(:once)
    expect(semear).not_to have_been_enqueued.with(de_teste.id)
  ensure
    Redis::Alfred.delete(described_class.chave_das_parciais(de_teste)) if de_teste
  end
end
