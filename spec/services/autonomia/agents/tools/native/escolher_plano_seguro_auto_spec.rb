require 'rails_helper'

# #3273 (T13): a escolha de outro plano da última cotação do Seguro Auto Justos: PUT anual com a seleção dele e o PDF
# dele, sem cotação nova. Só WebMock e as fixtures anonimizadas (`JustosCotacaoAuto`): a cotação de partida sai do
# próprio `cotar_seguro_auto`, num turno anterior. Nenhum exemplo chama a Justos nem IA paga.
RSpec.describe Autonomia::Agents::Tools::Native::EscolherPlanoSeguroAuto do
  include JustosCotacaoAuto

  let(:account) { create(:account) }
  let(:conversa) { create(:conversation, account: account, inbox: create(:inbox, account: account), assignee: nil) }
  let(:agente) { agente_justos(account) }
  let(:turno) { Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil) }
  let(:ordem) { [] }
  let(:entrega) { Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao }
  let(:leitura) { Autonomia::Agents::Tools::Native::SeguroAuto::LeituraDaCotacaoAuto }
  let(:put_url) { "#{JustosCotacaoAuto::API}/brokers/quote/#{JustosCotacaoAuto::QUOTE_ID}/coverages" }
  let(:nota_da_proposta) { I18n.t('autonomia.contratados.justos.notas.proposta_ja_gerada') }

  around { |exemplo| no_ambiente_da_justos { exemplo.run } }

  before do
    enable_test_encryption!
    travel_to Time.utc(2026, 11, 29, 15, 0, 0)
    stub_justos(ordem: ordem)
  end

  def novo_turno
    Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil)
  end

  # A cotação de partida (o Completo gravado, com o PDF marcado), num turno próprio; a ordem das chamadas recomeça.
  def primeira_cotacao
    Autonomia::Agents::Tools::Native::CotarSeguroAuto.new(agent: agente, params: pedido_completo_auto, delivery: novo_turno).call
    ordem.clear
    Autonomia::Agents::CotacaoDeAuto.sole
  end

  def escolher(plano, no_turno: turno)
    described_class.new(agent: agente, params: { 'plano' => plano }, delivery: no_turno).call
  end

  def corpos_do_put
    corpos = []
    expect(a_request(:put, put_url).with { |requisicao| corpos << JSON.parse(requisicao.body) }).to have_been_made.at_least_once
    corpos
  end

  def postar_pdf(cotacao)
    entrega.new(conversation: conversa, cotacao: cotacao, sender_id: create(:agent_bot, account: account).id, atributos: {}).postar!
  end

  def notas
    conversa.messages.where(private: true).pluck(:content)
  end

  # Outra cotação deste agente na conversa, de um carro com `placa` (a dada e a da consulta), sem o chassi da primeira.
  def segunda_cotacao(primeira, placa:)
    Autonomia::Agents::CotacaoDeAuto.create!(
      account: account, conversation: conversa, agent: agente, quote_id: primeira.quote_id, chave_do_pedido: 'outra-chave',
      dados_pessoais: primeira.dados_pessoais.except('chassi_da_justos').merge('placa' => placa, 'placa_da_justos' => placa),
      veiculo: primeira.veiculo, condicoes: primeira.condicoes, opcoes: primeira.opcoes, planos: primeira.planos,
      expira_em: primeira.expira_em
    )
  end

  # Uma cotação nova, de verdade, do mesmo carro achado pelo chassi (a placa não achada), num turno próprio.
  # -> [a cotação, a resposta do `cotar_seguro_auto`].
  def segunda_pelo_chassi
    chassi = '9BWZZZ377VT004251'
    stub_request(:get, "#{JustosCotacaoAuto::API}/brokers/vehicle/plate/#{JustosCotacaoAuto::PLACA}").to_return(status: 404)
    stub_request(:get, "#{JustosCotacaoAuto::API}/brokers/vehicle/chassis/#{chassi}")
      .to_return(status: 200, body: justos_fixture('veiculo_placa').to_json)
    ferramenta = Autonomia::Agents::Tools::Native::CotarSeguroAuto
    resposta = JSON.parse(ferramenta.new(agent: agente, params: pedido_completo_auto(chassi: chassi), delivery: novo_turno).call)
    ordem.clear
    [Autonomia::Agents::CotacaoDeAuto.order(:id).last, resposta]
  end

  it 'troca para roubo_e_furto: PUT anual com a seleção dele e o PDF dele, sem cotação nova (exemplo 11, aceite 9, R7)' do
    cotacao = primeira_cotacao

    saida = JSON.parse(escolher('roubo_e_furto'))

    expect(ordem).to eq(%i[put pdf])
    expect(corpos_do_put.last).to eq('coverages_selected' => cotacao.plano('roubo_e_furto')['selecao'], 'policy_type' => 'annual')
    expect(cotacao.reload.gravado).to include('chave' => 'roubo_e_furto', 'gravacao' => 2)
    expect(turno.cartoes).to eq([entrega.cartao(cotacao)])
    expect(saida).to include('plano' => 'roubo_e_furto', 'nome' => 'Roubo e Furto', 'pdf_vai_junto' => true)
    expect(saida.keys).to include('preco_anual', 'a_vista', 'parcelado', 'coberturas')
    expect(saida).not_to have_key('ja_enviado')
  end

  it 'escolhe a simulação ajuste_1: o PUT leva a seleção da simulação' do
    primeira_cotacao
    Autonomia::Agents::Tools::Native::SimularSeguroAuto
      .new(agent: agente, params: { 'plano_base' => 'completo', 'coberturas' => { 'carro_reserva' => '30' } }, delivery: novo_turno).call
    ordem.clear

    saida = JSON.parse(escolher('ajuste_1'))

    expect(ordem).to eq(%i[put pdf])
    expect(corpos_do_put.last['coverages_selected']).to include('backup-car' => 'backup-car-30days')
    expect(saida).to include('plano' => 'ajuste_1', 'pdf_vai_junto' => true)
  end

  it 'PDF falhou: o plano fica gravado, pdf_vai_junto falso e nenhum cartão' do
    cotacao = primeira_cotacao
    stub_pdf_da_cotacao(ordem, 500)

    saida = JSON.parse(escolher('terceiros'))

    expect(ordem).to eq(%i[put pdf])
    expect(saida).to include('plano' => 'terceiros', 'pdf_vai_junto' => false)
    expect(cotacao.reload.gravado).to include('chave' => 'terceiros')
    expect(cotacao.pdf).to eq({})
    expect(turno.cartoes).to be_empty
  end

  it 'erro da Justos no PUT: indisponível pelas falhas do auto (4xx fora da cotação também)' do
    primeira_cotacao
    stub_request(:put, put_url).to_return(status: 422, body: { 'message' => 'x' }.to_json)

    expect(escolher('terceiros')).to eq(Autonomia::Agents::Tools::Native::SeguroAuto::FalhasDoAuto::TEXTO_INDISPONIVEL)
    expect(turno.cartoes).to be_empty
  end

  describe 'o mesmo plano de novo (R-P23, T11 correção 3)' do
    it 'o PDF dele já chegou ao cliente: nada vai à Justos, sem cartão, ja_enviado' do
      cotacao = primeira_cotacao
      postar_pdf(cotacao)

      saida = JSON.parse(escolher('completo'))

      expect(ordem).to eq([])
      expect(saida).to include('plano' => 'completo', 'pdf_vai_junto' => false, 'ja_enviado' => true)
      expect(turno.cartoes).to be_empty
    end

    it 'marcado neste turno e ainda não saiu: só remarca o cartão, sem PUT de novo' do
      cotacao = primeira_cotacao
      escolher('terceiros')

      saida = JSON.parse(escolher('terceiros'))

      expect(ordem).to eq(%i[put pdf])
      expect(saida['pdf_vai_junto']).to be(true)
      expect(turno.cartoes).to eq([entrega.cartao(cotacao.reload)])
    end

    it 'o PDF guardado foi varrido: grava de novo com PDF (requisito do T11 aprovado)' do
      cotacao = primeira_cotacao
      ActiveStorage::Blob.find(cotacao.pdf['blob_id']).purge

      saida = JSON.parse(escolher('completo'))

      expect(ordem).to eq(%i[put pdf])
      expect(saida['pdf_vai_junto']).to be(true)
      expect(cotacao.reload.gravado['gravacao']).to eq(2)
    end
  end

  describe 'proposta já feita para este carro (contrato T13 do ledger)' do
    it 'nesta cotação: proposta_ja_gerada com a nota à equipe, nenhum PUT nem PDF' do
      cotacao = primeira_cotacao
      cotacao.update!(proposta: { 'chave' => 'k', 'estado' => 'gerada', 'plano' => 'completo' })

      expect(escolher('terceiros')).to eq(described_class::TEXTO_PROPOSTA)
      expect(ordem).to eq([])
      expect(turno.cartoes).to be_empty
      expect(notas).to eq([nota_da_proposta])
    end

    # T14 correção 3: o marcador do convert parado no meio (enviando velho) é proposta incerta: texto e nota da incerta,
    # a mesma nota do `gerar_proposta_seguro_auto` (uma só).
    it 'o marcador do convert (enviando velho) também barra, como incerta; a nota da incerta sai uma vez só' do
      cotacao = primeira_cotacao
      cotacao.update!(proposta: { 'chave' => 'k', 'estado' => 'enviando', 'tentada_em' => 2.minutes.ago.iso8601 })

      2.times { expect(escolher('terceiros', no_turno: novo_turno)).to eq(described_class::TEXTO_INCERTA) }
      expect(ordem).to eq([])
      expect(notas).to eq([I18n.t('autonomia.contratados.justos.notas.proposta_incerta')])
    end

    it 'reserva recente da proposta noutra cotação do mesmo carro: proposta_auto_em_andamento, nenhum PUT nem nota (T14 correção 1)' do
      primeira = primeira_cotacao
      primeira.update!(proposta: { 'chave' => 'k', 'estado' => 'reservada', 'tentada_em' => Time.current.iso8601 })
      segunda_cotacao(primeira, placa: JustosCotacaoAuto::PLACA)

      expect(escolher('terceiros')).to eq(described_class::TEXTO_EM_CURSO)
      expect(ordem).to eq([])
      expect(notas).to be_empty
    end

    it 'proposta reservada depois da conferência do escolher: a trava da gravação recusa antes do PUT (T14 correção 2)' do
      primeira = primeira_cotacao
      allow(Autonomia::Agents::Tools::Native::SeguroAuto::ReservaDaGravacao).to receive(:reservar!).and_wrap_original do |original, *argumentos|
        Autonomia::Agents::CotacaoDeAuto.find(primeira.id)
                                        .update!(proposta: { 'chave' => 'k', 'estado' => 'reservada', 'tentada_em' => Time.current.iso8601 })
        original.call(*argumentos)
      end

      expect(escolher('terceiros')).to eq(described_class::TEXTO_EM_CURSO)
      expect(ordem).to eq([])
      expect(primeira.reload.gravado).not_to have_key('gravando')
      expect(primeira.proposta).to include('estado' => 'reservada')
    end

    it 'noutra cotação deste agente do mesmo carro: proposta_ja_gerada, nenhum PUT nem PDF' do
      primeira = primeira_cotacao
      primeira.update!(proposta: { 'chave' => 'k', 'estado' => 'gerada', 'plano' => 'completo' })
      segunda_cotacao(primeira, placa: JustosCotacaoAuto::PLACA)

      expect(escolher('terceiros')).to eq(described_class::TEXTO_PROPOSTA)
      expect(ordem).to eq([])
    end

    it 'a 1ª achada pela placa e a 2ª pelo chassi (o mesmo carro): proposta_ja_gerada, nenhum PUT nem PDF (T13 correção 1)' do
      primeira = primeira_cotacao
      primeira.update!(proposta: { 'chave' => 'k', 'estado' => 'gerada', 'plano' => 'completo' })
      segunda, resposta = segunda_pelo_chassi

      expect(segunda.dados_pessoais).not_to have_key('placa')
      # Desde a T14 correção 2, a cotação de um carro com proposta noutra cotação não faz PUT: sem gravação, com o aviso.
      expect(segunda.gravado).not_to have_key('gravacao')
      expect(resposta).to include('pdf_vai_junto' => false, 'proposta_do_carro' => include('situacao' => 'ja_gerada'))
      expect(escolher('terceiros')).to eq(described_class::TEXTO_PROPOSTA)
      expect(ordem).to eq([])
      expect(segunda.reload.gravado).not_to have_key('gravacao')
    end

    it 'a 1ª antiga, só com a placa dada, e a 2ª pelo chassi: a placa da consulta reconhece o carro (T13 correção 1)' do
      primeira = primeira_cotacao
      primeira.update!(proposta: { 'chave' => 'k', 'estado' => 'gerada', 'plano' => 'completo' },
                       dados_pessoais: primeira.dados_pessoais.except('placa_da_justos', 'chassi_da_justos'))
      segunda_pelo_chassi

      expect(escolher('terceiros')).to eq(described_class::TEXTO_PROPOSTA)
      expect(ordem).to eq([])
    end

    it 'noutra cotação de outro carro: a escolha segue normal' do
      primeira = primeira_cotacao
      primeira.update!(proposta: { 'chave' => 'k', 'estado' => 'gerada', 'plano' => 'completo' })
      segunda = segunda_cotacao(primeira, placa: 'XYZ9A87')

      saida = JSON.parse(escolher('terceiros'))

      expect(ordem).to eq(%i[put pdf])
      expect(saida['plano']).to eq('terceiros')
      expect(segunda.reload.gravado['chave']).to eq('terceiros')
      expect(notas).to be_empty
    end
  end

  describe 'recusas (nada vai à Justos)' do
    it 'sem cotação deste agente na conversa: sem_cotacao_auto' do
      expect(escolher('completo')).to eq(leitura::TEXTO_SEM_COTACAO)
      expect(ordem).to eq([])
    end

    it 'cotação vencida: cotacao_auto_vencida' do
      primeira_cotacao
      travel_to Time.utc(2026, 12, 30, 12, 0, 0)

      expect(escolher('terceiros')).to eq(leitura::TEXTO_VENCIDA)
      expect(ordem).to eq([])
    end

    it 'plano que a cotação não tem: plano_auto_inexistente com as chaves' do
      primeira_cotacao

      saida = JSON.parse(escolher('ajuste_3'))

      expect(saida).to include('faltando' => ['plano'], 'planos' => %w[roubo_e_furto terceiros completo])
      expect(ordem).to eq([])
    end
  end

  it 'retorno sem dado pessoal nem comissão (R4, R5)' do
    primeira_cotacao

    saida = escolher('terceiros')

    expect(saida).not_to include(JustosCotacaoAuto::CPF, JustosCotacaoAuto::PLACA, 'Joana', 'commission')
  end
end
