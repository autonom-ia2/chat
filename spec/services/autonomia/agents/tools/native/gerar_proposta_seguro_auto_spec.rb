require 'rails_helper'

# #3273 (T14): a proposta do Seguro Auto Justos, o caminho do dinheiro. PUT anual do plano antes do convert, o convert
# uma vez só (a Justos não cancela proposta pela API) e o link do app. Só WebMock e as fixtures anonimizadas
# (`JustosCotacaoAuto`): a cotação de partida sai do próprio `cotar_seguro_auto`, num turno anterior. Nenhum exemplo
# chama a Justos nem IA paga. Os dados de contato são fictícios.
RSpec.describe Autonomia::Agents::Tools::Native::GerarPropostaSeguroAuto do
  include JustosCotacaoAuto

  let(:account) { create(:account) }
  let(:conversa) { create(:conversation, account: account, inbox: create(:inbox, account: account), assignee: nil).reload }
  let(:agente) { agente_justos(account) }
  let(:turno) { Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil) }
  let(:ordem) { [] }
  let(:falhas) { Autonomia::Agents::Tools::Native::SeguroAuto::FalhasDoAuto }
  let(:put_url) { "#{JustosCotacaoAuto::API}/brokers/quote/#{JustosCotacaoAuto::QUOTE_ID}/coverages" }
  let(:convert_url) { "#{JustosCotacaoAuto::API}/brokers/quote/convert-formal-quote" }
  let(:link) { 'https://justos.app.link/exemplo' }
  let(:email) { 'joana@exemplo.test' }

  around { |exemplo| no_ambiente_da_justos { exemplo.run } }

  before do
    enable_test_encryption!
    travel_to Time.utc(2026, 11, 29, 15, 0, 0)
    conversa.contact.update!(phone_number: '+5531988887777')
    stub_justos(ordem: ordem)
    stub_proposta_justos(ordem: ordem)
  end

  def novo_turno
    Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil)
  end

  # A cotação de partida (o Completo gravado, com o PDF marcado), num turno próprio; a ordem das chamadas recomeça.
  def primeira_cotacao(**troca)
    Autonomia::Agents::Tools::Native::CotarSeguroAuto.new(agent: agente, params: pedido_completo_auto(**troca), delivery: novo_turno).call
    ordem.clear
    Autonomia::Agents::CotacaoDeAuto.order(:id).last
  end

  def pedido(**troca)
    { 'plano' => 'completo', 'parcelas' => 1, 'email' => email, 'telefone' => nil, 'inicio_vigencia' => nil,
      'cliente_confirmou_resumo' => true }.merge(troca.transform_keys(&:to_s))
  end

  def propor(no_turno: turno, **troca)
    described_class.new(agent: agente, params: pedido(**troca), delivery: no_turno).call
  end

  def corpos_do_convert
    corpos = []
    expect(a_request(:post, convert_url).with { |requisicao| corpos << JSON.parse(requisicao.body) }).to have_been_made.at_least_once
    corpos
  end

  def notas
    conversa.messages.where(private: true).pluck(:content)
  end

  def nota(chave, **valores)
    I18n.t("autonomia.contratados.justos.notas.#{chave}", **valores)
  end

  it 'à vista: PUT annual, convert annual com installments 1 e o link do app (R1, aceite 7)' do
    cotacao = primeira_cotacao

    saida = JSON.parse(propor)

    expect(ordem).to eq(%i[put propor link])
    expect(a_request(:put, put_url).with(body: hash_including('policy_type' => 'annual'))).to have_been_made
    expect(corpos_do_convert.sole).to eq('quote_uuid' => JustosCotacaoAuto::QUOTE_ID, 'email' => email,
                                         'given_phone_number' => '31988887777', 'policy_type' => 'annual',
                                         'installments' => 1, 'scheduling_date' => nil)
    expect(saida).to include('link_do_app' => link, 'plano' => 'completo', 'parcelas' => 1, 'total' => 'R$ 3.118,92',
                             'avisos' => described_class::AVISOS)
    expect(cotacao.reload.proposta).to include('estado' => 'gerada', 'plano' => 'completo', 'parcelas' => 1, 'link' => link)
    expect(turno.cartoes).to eq([Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao.cartao(cotacao)])
  end

  it '10x: installments 10 e o total da faixa 5–10 (R2)' do
    primeira_cotacao

    saida = JSON.parse(propor(parcelas: 10))

    expect(corpos_do_convert.sole).to include('installments' => 10)
    expect(saida['total']).to eq('R$ 3.454,08')
  end

  it 'retorno sem e-mail, telefone, nome nem comissão, com o link separado por espaço (R4, R5, #3246)' do
    primeira_cotacao

    saida = propor

    expect(saida).not_to include(email, '31988887777', JustosCotacaoAuto::CPF, JustosCotacaoAuto::PLACA, 'Joana', 'commission')
    expect(saida).to include("\"link_do_app\": \"#{link}\", ")
  end

  it 'telefone +55 31 99999-0000 vira 31999990000; inicio_vigencia vazio vale assim que pagar' do
    primeira_cotacao

    propor(telefone: '+55 31 99999-0000', inicio_vigencia: '')

    expect(corpos_do_convert.sole).to include('given_phone_number' => '31999990000', 'scheduling_date' => nil)
  end

  it 'início numa data: scheduling_date AAAA-MM-DD' do
    primeira_cotacao

    propor(inicio_vigencia: '2026-12-10')

    expect(corpos_do_convert.sole).to include('scheduling_date' => '2026-12-10')
  end

  it 'o PDF guardado do mesmo plano já entregue não volta como cartão' do
    cotacao = primeira_cotacao
    Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao
      .new(conversation: conversa, cotacao: cotacao, sender_id: create(:agent_bot, account: account).id, atributos: {}).postar!

    propor

    expect(turno.cartoes).to be_empty
  end

  describe 'uma proposta só (R6: a Justos não cancela proposta pela API)' do
    it 'chamada idêntica: devolve a guardada, nenhum segundo convert' do
      primeira_cotacao
      primeira = propor

      expect(propor(no_turno: novo_turno)).to eq(primeira)
      expect(ordem).to eq(%i[put propor link])
    end

    it 'repetição sem e-mail e telefone, com os guardados na cotação: devolve a guardada' do
      primeira_cotacao(email: email, telefone: '31977776666')
      primeira = propor(email: nil, telefone: '(31) 97777-6666')

      expect(propor(email: nil, telefone: nil, no_turno: novo_turno)).to eq(primeira)
      expect(corpos_do_convert.sole).to include('email' => email, 'given_phone_number' => '31977776666')
    end

    it 'e-mail diferente depois da proposta: proposta_ja_gerada com nota, sem convert' do
      primeira_cotacao
      propor
      ordem.clear

      expect(propor(email: 'outro@exemplo.test', no_turno: novo_turno)).to eq(described_class::TEXTO_JA_GERADA)
      expect(ordem).to eq([])
      expect(notas).to eq([nota('proposta_ja_gerada')])
    end

    it 'com a proposta guardada e cliente_confirmou_resumo false: proposta_ja_gerada com nota (R-C5)' do
      primeira_cotacao
      propor
      ordem.clear

      expect(propor(email: 'outro@exemplo.test', cliente_confirmou_resumo: false)).to eq(described_class::TEXTO_JA_GERADA)
      expect(ordem).to eq([])
    end

    it 'e-mail inválido depois da proposta: proposta_ja_gerada, sem faltando' do
      primeira_cotacao
      propor

      expect(propor(email: 'sem-arroba', no_turno: novo_turno)).to eq(described_class::TEXTO_JA_GERADA)
    end

    it 'cotação vencida com proposta: a mesma chamada devolve a guardada; outra, proposta_ja_gerada (sem vencida)' do
      primeira_cotacao
      primeira = propor
      travel_to Time.utc(2026, 12, 30, 12, 0, 0)

      expect(propor(no_turno: novo_turno)).to eq(primeira)
      expect(propor(parcelas: 10, no_turno: novo_turno)).to eq(described_class::TEXTO_JA_GERADA)
    end

    it 'convert ok e link falhou: a proposta fica guardada e a repetição só pede o link' do
      cotacao = primeira_cotacao
      stub_proposta_justos(ordem: ordem, link: 500)

      expect(propor).to eq(falhas::TEXTO_INDISPONIVEL)
      expect(cotacao.reload.proposta).to include('estado' => 'gerada', 'link' => nil)

      stub_proposta_justos(ordem: ordem)
      ordem.clear
      saida = JSON.parse(propor(no_turno: novo_turno))

      expect(ordem).to eq(%i[link])
      expect(saida['link_do_app']).to eq(link)
    end
  end

  describe 'proposta noutra cotação deste agente na conversa (defesa do R-J14)' do
    def segunda_cotacao(primeira, placa:)
      Autonomia::Agents::CotacaoDeAuto.create!(
        account: account, conversation: conversa, agent: agente, quote_id: primeira.quote_id, chave_do_pedido: 'outra-chave',
        dados_pessoais: primeira.dados_pessoais.except('chassi_da_justos').merge('placa' => placa, 'placa_da_justos' => placa),
        veiculo: primeira.veiculo, condicoes: primeira.condicoes, opcoes: primeira.opcoes, planos: primeira.planos,
        gravado: primeira.gravado, expira_em: primeira.expira_em
      )
    end

    it 'cotação B do mesmo carro: proposta_ja_gerada com nota, sem PUT nem convert' do
      primeira = primeira_cotacao
      propor
      segunda_cotacao(primeira, placa: JustosCotacaoAuto::PLACA)
      ordem.clear

      expect(propor(no_turno: novo_turno)).to eq(described_class::TEXTO_JA_GERADA)
      expect(ordem).to eq([])
      expect(notas).to eq([nota('proposta_ja_gerada')])
    end

    it 'cotação B de outro carro: convert normal' do
      primeira = primeira_cotacao
      propor
      segunda = segunda_cotacao(primeira, placa: 'XYZ9A87')
      ordem.clear

      JSON.parse(propor(no_turno: novo_turno))

      expect(ordem).to eq(%i[put propor link])
      expect(segunda.reload.proposta).to include('estado' => 'gerada')
    end
  end

  describe 'a falha do convert (T10 correção 3)' do
    it 'convert 422: proposta_recusada com nota, sem pedir para corrigir dado, e o marcador sai' do
      cotacao = primeira_cotacao
      stub_request(:post, convert_url).to_return(status: 422, body: { 'message' => 'recusada' }.to_json)

      expect(propor).to eq(falhas::TEXTO_PROPOSTA_RECUSADA)
      expect(notas).to eq([nota('proposta_recusada', codigo: '422')])
      expect(cotacao.reload.proposta).to be_nil
    end

    it 'convert com timeout: proposta_auto_incerta, o marcador fica e a repetição não chama o convert' do
      cotacao = primeira_cotacao
      stub_request(:post, convert_url).to_timeout

      expect(propor).to eq(falhas::TEXTO_PROPOSTA_INCERTA)
      expect(cotacao.reload.proposta).to include('estado' => 'enviando')

      expect(propor(no_turno: novo_turno)).to eq(falhas::TEXTO_PROPOSTA_INCERTA)
      expect(propor(email: 'outro@exemplo.test', cliente_confirmou_resumo: false)).to eq(falhas::TEXTO_PROPOSTA_INCERTA)
      expect(a_request(:post, convert_url)).to have_been_made.once
      expect(notas).to eq([nota('proposta_incerta')])
    end

    it 'PUT falha antes do convert: indisponível pelas falhas, sem marcador nem convert' do
      cotacao = primeira_cotacao
      stub_request(:put, put_url).to_return(status: 500)

      expect(propor).to eq(falhas::TEXTO_INDISPONIVEL)
      expect(cotacao.reload.proposta).to be_nil
      expect(a_request(:post, convert_url)).not_to have_been_made
    end

    it 'outra gravação entrou entre o PUT e o lock: indisponível, sem convert (R-P20)' do
      cotacao = primeira_cotacao
      allow(Autonomia::Agents::Tools::Native::SeguroAuto::Gravacao).to receive(:gravar!).and_wrap_original do |original, **argumentos|
        original.call(**argumentos).tap { cotacao.reload.update!(gravado: cotacao.gravado.merge('gravacao' => 99)) }
      end

      expect(propor).to eq(falhas::TEXTO_INDISPONIVEL)
      expect(cotacao.reload.proposta).to be_nil
      expect(a_request(:post, convert_url)).not_to have_been_made
    end
  end

  describe 'renovação (aceite 14, R13)' do
    def renovar(cotacao, codigo_ci:)
      cotacao.update!(condicoes: cotacao.condicoes.merge('renovacao' => true, 'codigo_ci' => codigo_ci))
    end

    it 'ci_code no corpo' do
      renovar(primeira_cotacao, codigo_ci: 'CI-0001')

      propor

      expect(corpos_do_convert.sole).to include('ci_code' => 'CI-0001', 'policy_type' => 'annual')
    end

    it 'sem código CI guardado: falta_codigo_ci, nada vai à Justos' do
      renovar(primeira_cotacao, codigo_ci: nil)

      expect(propor).to eq(described_class::TEXTO_CI)
      expect(ordem).to eq([])
    end

    it 'seguro novo: corpo sem ci_code' do
      primeira_cotacao

      propor

      expect(corpos_do_convert.sole).not_to have_key('ci_code')
    end
  end

  describe 'recusas antes da Justos' do
    it 'resumo não confirmado: nada vai à Justos' do
      primeira_cotacao

      expect(propor(cliente_confirmou_resumo: false)).to eq(described_class::TEXTO_RESUMO)
      expect(ordem).to eq([])
    end

    it 'parcelas fora das faixas do plano: parcelas_invalidas com o máximo' do
      primeira_cotacao

      saida = JSON.parse(propor(parcelas: 11))

      expect(saida).to include('faltando' => ['parcelas'], 'max_parcelas' => 10)
      expect(ordem).to eq([])
    end

    it 'e-mail sem arroba, telefone curto e início no passado: dados_da_cotacao_auto com os três em faltando' do
      primeira_cotacao

      saida = JSON.parse(propor(email: 'joana exemplo.test', telefone: '9999-0000', inicio_vigencia: '2026-11-01'))

      expect(saida['faltando']).to eq(%w[email telefone inicio_vigencia])
      expect(ordem).to eq([])
    end

    it 'telefone vazio usa o do contato, sem faltando telefone' do
      primeira_cotacao

      propor(telefone: '')

      expect(corpos_do_convert.sole).to include('given_phone_number' => '31988887777')
    end

    it 'sem e-mail na chamada nem na cotação: faltando email' do
      primeira_cotacao

      expect(JSON.parse(propor(email: nil))['faltando']).to eq(['email'])
    end

    it 'sem cotação: sem_cotacao_auto; plano que a cotação não tem: plano_auto_inexistente' do
      leitura = Autonomia::Agents::Tools::Native::SeguroAuto::LeituraDaCotacaoAuto
      expect(propor).to eq(leitura::TEXTO_SEM_COTACAO)

      primeira_cotacao
      expect(JSON.parse(propor(plano: 'ajuste_3'))).to include('faltando' => ['plano'])
      expect(ordem).to eq([])
    end

    it 'cotação vencida sem proposta: cotacao_auto_vencida' do
      primeira_cotacao
      travel_to Time.utc(2026, 12, 30, 12, 0, 0)

      expect(propor).to eq(Autonomia::Agents::Tools::Native::SeguroAuto::LeituraDaCotacaoAuto::TEXTO_VENCIDA)
      expect(ordem).to eq([])
    end

    it 'espera pelo lock da cotação passou do tempo: proposta_auto_em_andamento, sem convert' do
      cotacao = primeira_cotacao
      allow(Autonomia::Agents::Tools::Native::SeguroAuto::Gravacao).to receive(:gravar!)
        .and_return({ cotacao: cotacao, gravado: true, pdf: false })
      allow_any_instance_of(Autonomia::Agents::CotacaoDeAuto).to receive(:with_lock).and_raise(ActiveRecord::LockWaitTimeout) # rubocop:disable RSpec/AnyInstance

      expect(propor).to eq(described_class::TEXTO_EM_ANDAMENTO)
      expect(a_request(:post, convert_url)).not_to have_been_made
    end
  end
end
