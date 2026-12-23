require 'rails_helper'

# #3967 — uma garantia é emitida no máximo uma vez na conta. O cliente da Akad é um dublê: nenhuma rede.
RSpec.describe Autonomia::Agents::Tools::Native::SeguroGarantia::Emissao do
  let(:account) { create(:account) }
  let(:agente) { Autonomia::Agents::Agent.create!(account: account, name: 'Agente', agent_type: 'custom') }
  let(:conversa) { create(:conversation, account: account) }
  let(:cliente) { instance_double(Autonomia::Seguradoras::Akad::Cliente) }
  let(:para_emitir) { { 'identificador' => 'abc', 'segurado' => { 'identity' => '11222333000181' } } }
  let(:opcoes) { [{ 'vezes' => 1, 'valor' => 250.0, 'total' => 250.0 }, { 'vezes' => 2, 'valor' => 125.0, 'total' => 250.0 }] }
  let(:emissoes) { Autonomia::Agents::EmissaoDeGarantia }
  let(:cotacao) { criar }
  let(:contato) { { email: 'cliente@exemplo.test', telefone: '(11) 93701 0000' } }

  before do
    enable_test_encryption!
    stub_const("#{described_class}::ESPERAS", [0, 0, 0])
    allow(cliente).to receive_messages(propor: proposta, emitir: '0001')
  end

  def criar(**atributos)
    Autonomia::Agents::CotacaoDeGarantia.create!(
      { account: account, conversation: conversa, agent: agente, chave_do_pedido: SecureRandom.hex(4), chave_da_garantia: 'g-1',
        dados_pessoais: { 'para_emitir' => para_emitir }, expira_em: 1.day.from_now,
        cotacao: { 'preco' => 250.0, 'pendente' => false, 'numero' => 'P-1', 'identificador' => 'abc', 'operacao' => 'OP',
                   'parcelas' => opcoes } }.merge(atributos)
    )
  end

  def proposta(**mudancas)
    { 'preco' => 250.0, 'parcelas' => opcoes, 'situacao' => 9, 'pendente' => false }.merge(mudancas)
  end

  def registro(estado, tentada_em: Time.current, chave: 'g-1')
    emissoes.create!(account: account, conversation: conversa, chave_da_garantia: chave, estado: estado, tentativa: 'outra',
                     tentada_em: tentada_em, parcelas: 1)
  end

  def emitir(qual = cotacao, parcelas: 2)
    described_class.new(cotacao: qual, cliente: cliente).emitir(parcelas: parcelas, **contato)
  end

  def erro(codigo, **opcoes)
    Autonomia::Seguradoras::Akad::Erro.new(codigo, **opcoes)
  end

  it 'guarda o último dia da garantia, para o lembrete de vencimento (#3991)' do
    cotada = criar(cotacao: { 'preco' => 250.0, 'pendente' => false, 'numero' => 'P-1', 'identificador' => 'abc', 'operacao' => 'OP',
                              'parcelas' => opcoes, 'garantia' => { 'modalidade' => 'executante', 'fim' => '2027-06-20' } })

    emitir(cotada)

    expect(emissoes.sole.vence_em).to eq(Date.new(2027, 6, 20))
  end

  it 'proposta, emissão e o certificado guardado', :aggregate_failures do
    expect(emitir).to have_attributes(estado: :emitida, certificado: '0001')

    expect(cliente).to have_received(:propor).with(para_emitir, **contato).ordered
    expect(cliente).to have_received(:emitir).with(para_emitir, parcelas: 2, **contato).ordered
    expect(emissoes.sole).to have_attributes(estado: 'emitida', certificado: '0001', parcelas: 2, conversation: conversa, cotacao: cotacao,
                                             proposta: { 'numero' => 'P-1', 'identificador' => 'abc', 'operacao' => 'OP' })
  end

  it 'a mesma garantia de novo, nesta cotação vencida ou noutra da conversa: não emite', :aggregate_failures do
    emitir
    cotacao.update!(expira_em: 1.day.ago)

    expect([emitir, emitir(criar)]).to all(have_attributes(estado: :ja_emitida, certificado: '0001', cotacao: cotacao))
    expect(cliente).to have_received(:emitir).once
  end

  # O CNPJ e o número do edital são públicos: um concorrente pode informá-los.
  it 'a mesma garantia noutra conversa: não emite e não entrega o certificado', :aggregate_failures do
    emitir

    de_outra = emitir(criar(conversation: create(:conversation, account: account)))
    expect(de_outra).to have_attributes(estado: :de_outra_conversa, certificado: nil)
    expect(cliente).to have_received(:emitir).once
  end

  it 'a conversa foi apagada: o certificado e o número da proposta ficam, e a garantia não sai de novo', :aggregate_failures do
    emitir
    conversa.delete
    outra = criar(conversation: create(:conversation, account: account))

    expect(Autonomia::Agents::CotacaoDeGarantia.where(id: cotacao.id)).to be_empty
    expect(emitir(outra).estado).to eq(:de_outra_conversa)
    expect(emissoes.sole).to have_attributes(certificado: '0001', proposta: include('numero' => 'P-1'))
    expect(cliente).to have_received(:emitir).once
  end

  it 'a outra conversa não sabe nem que há uma emissão em curso ou em dúvida' do
    estados = %w[emitindo incerta].map do |estado|
      registro(estado, chave: estado)
      emitir(criar(conversation: create(:conversation, account: account), chave_da_garantia: estado)).estado
    end

    expect(estados).to all(eq(:de_outra_conversa))
  end

  it 'o cliente mudou de ideia enquanto a proposta ia: não emite e devolve a vez', :aggregate_failures do
    respostas = [true, false]
    servico = described_class.new(cotacao: cotacao, cliente: cliente)

    expect(servico.emitir(parcelas: 1, **contato, ainda_quer: -> { respostas.shift }).estado).to eq(:cliente_mudou)
    expect(cliente).to have_received(:propor)
    expect(cliente).not_to have_received(:emitir)
    expect(emissoes.count).to eq(0)
  end

  it 'pergunta sem o cache de consultas: o "espere" gravado por outro processo durante a proposta é visto' do
    com_cache = []
    ainda_quer = lambda do
      com_cache << ActiveRecord::Base.connection.query_cache_enabled
      true
    end

    ActiveRecord::Base.cache do
      described_class.new(cotacao: cotacao, cliente: cliente).emitir(parcelas: 1, **contato, ainda_quer: ainda_quer)
    end

    expect(com_cache).to eq([false, false])
  end

  it 'o sim já não valia antes da proposta: nem propõe, mesmo que volte a valer depois', :aggregate_failures do
    respostas = [false, true]
    servico = described_class.new(cotacao: cotacao, cliente: cliente)

    expect(servico.emitir(parcelas: 1, **contato, ainda_quer: -> { respostas.shift }).estado).to eq(:cliente_mudou)
    expect(cliente).not_to have_received(:propor)
    expect(emissoes.count).to eq(0)
  end

  it 'outra garantia, ou a mesma em outra conta, emite' do
    emitir
    conta = create(:account)
    agente_de_la = Autonomia::Agents::Agent.create!(account: conta, name: 'Outro', agent_type: 'custom')
    de_la = criar(account: conta, conversation: create(:conversation, account: conta), agent: agente_de_la)

    expect([emitir(criar(chave_da_garantia: 'g-2')).estado, emitir(de_la).estado]).to eq(%i[emitida emitida])
  end

  # `outra_garantia` é texto do modelo: com a primeira em dúvida, a "outra" pode ser a mesma.
  describe 'duas garantias do mesmo documento' do
    it 'com a primeira em dúvida, a outra espera a equipe conferir, e vice-versa', :aggregate_failures do
      { 'a' => 'a:lote2', 'b:lote2' => 'b', 'c:lote1' => 'c:lote2' }.each do |em_duvida, nova|
        registro('incerta', chave: em_duvida)

        expect(emitir(criar(chave_da_garantia: nova)).estado).to eq(:irma_em_duvida)
        expect(emissoes.where(chave_da_garantia: nova)).to be_empty
      end
      expect(cliente).not_to have_received(:emitir)
    end

    it 'com a primeira saindo agora, a outra aguarda; emitida ou parada antes de emitir, não segura', :aggregate_failures do
      registro('emitindo', chave: 'a')
      registro('emitida', chave: 'b')
      registro('preparando', chave: 'c', tentada_em: 10.minutes.ago)

      estados = %w[a:2 b:2 c:2].map { |chave| emitir(criar(chave_da_garantia: chave)).estado }
      expect(estados).to eq(%i[em_andamento emitida emitida])
    end
  end

  it 'guarda as dívidas na emissão, que fica quando a cotação é apagada (#4061)' do
    emitir(criar(cotacao: cotacao.cotacao.merge('garantia' => { 'modalidade' => 'execucao_fiscal', 'dividas' => ['cda:1:2'] })))

    expect(emissoes.sole.proposta).to eq('numero' => 'P-1', 'identificador' => 'abc', 'operacao' => 'OP', 'dividas' => ['cda:1:2'])
  end

  # #4061: duas garantias do mesmo processo não convivem, nem com outro nome.
  it 'num processo judicial, a outra garantia espera a equipe mesmo com a primeira já emitida', :aggregate_failures do
    registro('emitida', chave: 'p')
    %w[civel trabalhista execucao_fiscal fiscal_antecipatoria].each do |modalidade|
      judicial = criar(chave_da_garantia: "p:#{modalidade}", cotacao: cotacao.cotacao.merge('garantia' => { 'modalidade' => modalidade }))

      expect(emitir(judicial).estado).to eq(:irma_em_duvida)
    end
    expect(cliente).not_to have_received(:propor)
    expect(emissoes.count).to eq(1)
  end

  # A segunda chamada entra no meio da primeira, com a proposta no ar: é o caso em que só a conferência não basta.
  it 'duas chamadas no mesmo instante: a segunda espera, e sai uma emissão só', :aggregate_failures do
    outra = criar
    segunda = nil
    allow(cliente).to receive(:propor) do
      segunda ||= emitir(outra)
      proposta
    end

    expect(emitir.estado).to eq(:emitida)
    expect(segunda.estado).to eq(:em_andamento)
    expect(cliente).to have_received(:emitir).once
  end

  # O índice único do banco, sem a leitura que vem antes dele: a outra chamada entra depois da leitura.
  it 'se a leitura não vê a outra, o banco recusa a segunda', :aggregate_failures do
    allow(cotacao).to receive(:vencida?) do
      registro('emitindo')
      false
    end

    expect(emitir.estado).to eq(:em_andamento)
    expect(cliente).not_to have_received(:propor)
  end

  it 'sem saber se emitiu: em conferência, e nunca mais emite sozinha', :aggregate_failures do
    allow(cliente).to receive(:emitir).and_raise(erro('indisponivel', pode_ter_feito: true))

    expect([emitir.estado, emitir.estado]).to eq(%i[em_conferencia em_conferencia])
    expect(emissoes.sole).to have_attributes(estado: 'incerta', erro: 'indisponivel')
    expect(cliente).to have_received(:emitir).once
  end

  it 'a Akad diz que já emitiu: em conferência, porque o certificado não veio', :aggregate_failures do
    allow(cliente).to receive(:emitir).and_raise(erro('ja_emitida'))

    expect(emitir.estado).to eq(:em_conferencia)
    expect(emissoes.sole.erro).to eq('ja_emitida')
  end

  it 'recusa clara da Akad: nada fica marcado e dá para tentar de novo', :aggregate_failures do
    allow(cliente).to receive(:emitir).and_raise(erro('sem_permissao'))

    expect(emitir).to have_attributes(estado: :recusada, erro: have_attributes(codigo: 'sem_permissao'))
    expect(emissoes.count).to eq(0)
  end

  it 'proposta com outro preço ou outra parcela, pendente ou com erro: não emite e devolve a vez', :aggregate_failures do
    outra_parcela = [opcoes.first, opcoes.last.merge('total' => 260.0)]
    allow(cliente).to receive(:propor).and_return(proposta('preco' => 300.0), proposta('parcelas' => outra_parcela),
                                                  proposta('parcelas' => [opcoes.first]), proposta('pendente' => true))
    estados = Array.new(4) { emitir.estado }
    allow(cliente).to receive(:propor).and_raise(erro('indisponivel', pode_ter_feito: true))

    expect(estados + [emitir.estado]).to eq(%i[preco_mudou preco_mudou preco_mudou pendente recusada])
    expect(emissoes.count).to eq(0)
    expect(cliente).not_to have_received(:emitir)
  end

  it 'a cotação venceu enquanto a proposta ia: não emite e devolve a vez', :aggregate_failures do
    allow(cliente).to receive(:propor) do
      travel_to(2.days.from_now)
      proposta
    end

    expect(emitir.estado).to eq(:vencida)
    expect(emissoes.count).to eq(0)
    expect(cliente).not_to have_received(:emitir)
  end

  it 'vencida, pendente ou parcela que não existe: nem chama a Akad', :aggregate_failures do
    respostas = [emitir(criar(expira_em: nil)), emitir(criar(cotacao: { 'pendente' => true })), emitir(parcelas: 7), emitir(parcelas: 2.0)]

    expect(respostas.map(&:estado)).to eq(%i[vencida pendente parcelas_invalidas parcelas_invalidas])
    expect(cliente).not_to have_received(:propor)
  end

  it 'o processo morreu: antes da emissão, retoma; depois, vira conferência', :aggregate_failures do
    registro('preparando', tentada_em: 5.minutes.ago)
    registro('emitindo', tentada_em: 5.minutes.ago, chave: 'g-2')

    expect(emitir(criar(chave_da_garantia: 'g-2')).estado).to eq(:em_conferencia)
    expect(cliente).not_to have_received(:emitir)
    expect(emitir.estado).to eq(:emitida)
  end

  it 'perdeu a vez enquanto a proposta ia: não emite' do
    allow(cliente).to receive(:propor) do
      emissoes.sole.update!(tentativa: 'de-outra-chamada')
      proposta
    end

    expect(emitir.estado).to eq(:em_andamento)
    expect(cliente).not_to have_received(:emitir)
  end

  describe 'emitiu e o banco falhou' do
    let(:servico) { described_class.new(cotacao: cotacao, cliente: cliente) }

    # A falha só começa depois de a Akad responder à emissão.
    def com_falhas(vezes, falha_da_akad: nil)
      allow(cliente).to receive(:emitir) do
        allow(servico).to receive(:mudar).and_wrap_original do |original, *args, **novo|
          raise ActiveRecord::ConnectionNotEstablished if (vezes -= 1) >= 0

          original.call(*args, **novo)
        end
        falha_da_akad ? raise(falha_da_akad) : '0001'
      end
      servico.emitir(parcelas: 1, **contato)
    end

    it 'volta logo: guarda o certificado', :aggregate_failures do
      expect(com_falhas(2)).to have_attributes(estado: :emitida, certificado: '0001')
      expect(emissoes.sole.certificado).to eq('0001')
    end

    it 'não volta: em conferência, sem o certificado no log, e não emite de novo', :aggregate_failures do
      allow(Rails.logger).to receive(:error)

      expect(com_falhas(3).estado).to eq(:em_conferencia)
      expect(Rails.logger).to have_received(:error).with(a_string_including('emitida_sem_registro', "cotacao=#{cotacao.id}"))
      expect(Rails.logger).not_to have_received(:error).with(a_string_including('certificado'))
      expect(emitir.estado).to eq(:em_andamento)
      expect(cliente).to have_received(:emitir).once
    end

    it 'a Akad recusou e o banco falhou: devolve a vez assim que ele volta', :aggregate_failures do
      falhas = 2
      allow(cliente).to receive(:emitir) do
        allow(servico).to receive(:devolver_a_vez).and_wrap_original do |original, *args|
          raise ActiveRecord::ConnectionNotEstablished if (falhas -= 1) >= 0

          original.call(*args)
        end
        raise erro('segurado_nao_aceito')
      end

      expect(servico.emitir(parcelas: 1, **contato).estado).to eq(:recusada)
      expect(emissoes.count).to eq(0)
    end

    it 'a Akad não confirmou e o banco falhou: em conferência, sem levantar' do
      expect(com_falhas(3, falha_da_akad: erro('indisponivel', pode_ter_feito: true)).estado).to eq(:em_conferencia)
    end
  end
end
