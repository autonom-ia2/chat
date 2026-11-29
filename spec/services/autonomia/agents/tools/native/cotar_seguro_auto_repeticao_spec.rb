require 'rails_helper'

# #3273 (T12): o mesmo pedido de novo na cotação do Seguro Auto Justos (R6, R-P23; requisitos do T11 aprovado e T12
# correção 1). Só WebMock (`JustosCotacaoAuto`). Cada repetição roda num turno novo (`outro_turno`), como em produção.
RSpec.describe Autonomia::Agents::Tools::Native::CotarSeguroAuto do
  include JustosCotacaoAuto

  let(:account) { create(:account) }
  let(:conversa) { create(:conversation, account: account, inbox: create(:inbox, account: account), assignee: nil) }
  let(:agente) { agente_justos(account) }
  let(:ordem) { [] }
  let(:entrega) { Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao }
  let(:outro_turno) { Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil) }
  let(:put_url) { "#{JustosCotacaoAuto::API}/brokers/quote/#{JustosCotacaoAuto::QUOTE_ID}/coverages" }
  let(:seguro_auto) { Autonomia::Agents::Tools::Native::SeguroAuto }

  around { |exemplo| no_ambiente_da_justos { exemplo.run } }

  before do
    enable_test_encryption!
    travel_to Time.utc(2026, 11, 29, 15, 0, 0)
    stub_justos(ordem: ordem)
  end

  def cotar(argumentos = pedido_completo_auto, turno: Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil))
    described_class.new(agent: agente, params: argumentos, delivery: turno).call
  end

  # A primeira cotação, num turno próprio; a ordem das chamadas recomeça para a repetição.
  def primeira_cotacao(argumentos = pedido_completo_auto)
    cotar(argumentos)
    ordem.clear
    Autonomia::Agents::CotacaoDeAuto.sole
  end

  def postar_pdf(cotacao)
    entrega.new(conversation: conversa, cotacao: cotacao, sender_id: create(:agent_bot, account: account).id, atributos: {}).postar!
  end

  it 'o PDF já saiu: nenhuma chamada nova à Justos, nada gravado nem marcado, ja_enviado' do
    cotacao = primeira_cotacao
    postar_pdf(cotacao)

    saida = JSON.parse(cotar(turno: outro_turno))

    expect(ordem).to eq([])
    expect(saida).to include('ja_enviado' => true, 'pdf_vai_junto' => false)
    expect(outro_turno.cartoes).to be_empty
    expect(cotacao.reload.gravado['gravacao']).to eq(1)
  end

  it 'o PDF guardado não saiu: marca o cartão de novo no turno novo, sem chamada nem PUT' do
    cotacao = primeira_cotacao

    saida = JSON.parse(cotar(turno: outro_turno))

    expect(ordem).to eq([])
    expect(saida['pdf_vai_junto']).to be(true)
    expect(outro_turno.cartoes).to eq([entrega.cartao(cotacao.reload)])
  end

  it 'o PDF saiu como nota privada (conversa com responsável): marca o cartão de novo, sem PUT' do
    cotacao = primeira_cotacao
    conversa.update!(assignee: create(:user, account: account))
    expect(postar_pdf(cotacao).private).to be(true)

    saida = JSON.parse(cotar(turno: outro_turno))

    expect(ordem).to eq([])
    expect(saida).to include('pdf_vai_junto' => true)
    expect(saida).not_to have_key('ja_enviado')
    expect(outro_turno.cartoes).to eq([entrega.cartao(cotacao.reload)])
  end

  it 'o PDF guardado foi varrido: grava de novo com PDF, sem nova cotação (requisito do T11 aprovado)' do
    cotacao = primeira_cotacao
    ActiveStorage::Blob.find(cotacao.pdf['blob_id']).purge

    saida = JSON.parse(cotar(turno: outro_turno))

    expect(ordem).to eq(%i[put pdf])
    expect(saida['pdf_vai_junto']).to be(true)
    expect(cotacao.reload.gravado['gravacao']).to eq(2)
    expect(outro_turno.cartoes).to eq([entrega.cartao(cotacao)])
  end

  it 'PDF 500 na primeira e repetição: grava de novo com PDF e marca o cartão' do
    stub_pdf_da_cotacao(ordem, 500)
    expect(JSON.parse(cotar)['pdf_vai_junto']).to be(false)
    stub_pdf_da_cotacao(ordem, 200)
    ordem.clear

    saida = JSON.parse(cotar(turno: outro_turno))

    cotacao = Autonomia::Agents::CotacaoDeAuto.sole
    expect(ordem).to eq(%i[put pdf])
    expect(saida).to include('pdf_vai_junto' => true, 'plano_do_pdf' => 'completo')
    expect(outro_turno.cartoes).to eq([entrega.cartao(cotacao)])
  end

  it 'repetição depois do PUT que falhou: grava e baixa o PDF sem nova cotação (R-P23)' do
    stub_request(:put, put_url).to_return(status: 500)
    expect(cotar).to eq(Autonomia::Agents::Tools::Native::SeguroAuto::FalhasDoAuto::TEXTO_INDISPONIVEL)
    stub_justos(ordem: ordem)
    ordem.clear

    saida = JSON.parse(cotar(turno: outro_turno))

    expect(ordem).to eq(%i[put pdf])
    expect(saida).to include('plano_do_pdf' => 'completo', 'pdf_vai_junto' => true)
    expect(Autonomia::Agents::CotacaoDeAuto.count).to eq(1)
  end

  describe 'cotação com proposta ou com o marcador do convert (contrato T13 do ledger)' do
    it 'PDF varrido: nenhum PUT nem PDF novo, sem cartão' do
      cotacao = primeira_cotacao
      cotacao.update!(proposta: { 'chave' => 'completo', 'estado' => 'enviando', 'tentada_em' => Time.current.iso8601 })
      ActiveStorage::Blob.find(cotacao.pdf['blob_id']).purge

      saida = JSON.parse(cotar(turno: outro_turno))

      expect(ordem).to eq([])
      expect(saida['pdf_vai_junto']).to be(false)
      expect(outro_turno.cartoes).to be_empty
      expect(cotacao.reload.gravado['gravacao']).to eq(1)
    end

    it 'gravação incerta: nenhum PUT nem PDF novo' do
      cotacao = primeira_cotacao
      cotacao.update!(gravado: { 'gravacao' => 2, 'incerto' => true }, pdf: {}, proposta: { 'estado' => 'gerada', 'plano' => 'completo' })

      saida = JSON.parse(cotar(turno: outro_turno))

      expect(ordem).to eq([])
      expect(saida['pdf_vai_junto']).to be(false)
    end

    it 'PDF guardado que ainda vale e não saiu: o cartão é remarcado, sem PUT' do
      cotacao = primeira_cotacao
      cotacao.update!(proposta: { 'estado' => 'gerada', 'plano' => 'completo' })

      saida = JSON.parse(cotar(turno: outro_turno))

      expect(ordem).to eq([])
      expect(saida['pdf_vai_junto']).to be(true)
      expect(outro_turno.cartoes).to eq([entrega.cartao(cotacao.reload)])
    end
  end

  # T14 correção 2: a conferência sob a trava da gravação vê a proposta noutra cotação do mesmo carro.
  it 'regravação com a proposta deste carro noutra cotação: nenhum PUT nem PDF novo' do
    cotacao = primeira_cotacao
    cotacao.update!(gravado: { 'gravacao' => 2, 'incerto' => true }, pdf: {})
    Autonomia::Agents::CotacaoDeAuto.create!(
      account: account, conversation: conversa, agent: agente, quote_id: 'outra-cotacao', chave_do_pedido: 'outra-chave',
      dados_pessoais: cotacao.dados_pessoais, veiculo: cotacao.veiculo, condicoes: cotacao.condicoes, opcoes: cotacao.opcoes,
      planos: cotacao.planos, expira_em: cotacao.expira_em, proposta: { 'chave' => 'k', 'estado' => 'gerada', 'plano' => 'completo' }
    )

    saida = JSON.parse(cotar(turno: outro_turno))

    expect(ordem).to eq([])
    expect(saida['pdf_vai_junto']).to be(false)
    expect(saida['proposta_do_carro']).to eq('situacao' => 'ja_gerada',
                                             'instrucao' => seguro_auto::RespostaDaCotacaoAuto::INSTRUCOES_DA_PROPOSTA['ja_gerada'])
    expect(cotacao.reload.gravado).to eq('gravacao' => 2, 'incerto' => true)
  end

  # T14 correção 3 (item 7): a cotação NOVA de um carro com proposta noutra cotação: sem PUT nem PDF, com o aviso.
  it 'cotação nova de um carro com a proposta em curso noutra cotação: sem PUT nem PDF, com proposta_do_carro em_curso' do
    Autonomia::Agents::CotacaoDeAuto.create!(
      account: account, conversation: conversa, agent: agente, quote_id: 'outra-cotacao', chave_do_pedido: 'outra-chave',
      dados_pessoais: { 'placa' => JustosCotacaoAuto::PLACA }, planos: [], expira_em: 1.day.from_now,
      proposta: { 'chave' => 'k', 'estado' => 'enviando', 'tentada_em' => Time.current.iso8601 }
    )

    saida = JSON.parse(cotar(turno: outro_turno))

    expect(ordem).not_to include(:put, :pdf)
    expect(saida['pdf_vai_junto']).to be(false)
    expect(saida['proposta_do_carro']).to eq('situacao' => 'em_curso',
                                             'instrucao' => seguro_auto::RespostaDaCotacaoAuto::INSTRUCOES_DA_PROPOSTA['em_curso'])
    expect(outro_turno.cartoes).to be_empty
    expect(conversa.messages.where(private: true)).to be_empty
  end

  describe 'contato numa repetição idêntica (T12 correção 1)' do
    it 'grava só o contato que veio e estava vazio, sem chamar a Justos e sem trocar o que já havia' do
      cotacao = primeira_cotacao(pedido_completo_auto(email: 'cliente@exemplo.test'))

      cotar(pedido_completo_auto(email: 'outro@exemplo.test', telefone: '31999990000'), turno: outro_turno)

      expect(ordem).to eq([])
      expect(cotacao.reload.dados_pessoais).to include('email' => 'cliente@exemplo.test', 'telefone' => '31999990000')
      expect(Autonomia::Agents::CotacaoDeAuto.count).to eq(1)
    end

    it 'início da vigência que veio e faltava vai para as condições; o que já havia não muda' do
      cotacao = primeira_cotacao

      cotar(pedido_completo_auto(inicio_vigencia: '2026-12-10'), turno: outro_turno)
      cotar(pedido_completo_auto(inicio_vigencia: '2026-12-20'), turno: outro_turno)

      expect(ordem).to eq([])
      expect(cotacao.reload.condicoes['inicio_vigencia']).to eq('2026-12-10')
    end

    it 'sem contato novo: a linha não é regravada' do
      cotacao = primeira_cotacao
      travel 1.minute

      expect { cotar(turno: outro_turno) }.not_to(change { cotacao.reload.updated_at })
    end
  end
end
