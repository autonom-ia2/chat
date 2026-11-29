require 'rails_helper'

# #3273 (T14 correção 1): a proposta do Seguro Auto Justos com outra chamada no meio e com as falhas do convert medidas
# na Justos em 29/11. A reserva sob a trava da conversa e do agente vem ANTES do PUT; reserva ou convert recente de
# outra chamada é `proposta_auto_em_andamento`; o convert sem resposta certa vira `incerta`. Só WebMock e fixtures
# anonimizadas (`JustosCotacaoAuto`); dados de contato fictícios. Nenhum exemplo chama a Justos nem IA paga.
RSpec.describe Autonomia::Agents::Tools::Native::GerarPropostaSeguroAuto do
  include JustosCotacaoAuto

  let(:account) { create(:account) }
  let(:conversa) { create(:conversation, account: account, inbox: create(:inbox, account: account), assignee: nil).reload }
  let(:agente) { agente_justos(account) }
  let(:ordem) { [] }
  let(:seguro_auto) { Autonomia::Agents::Tools::Native::SeguroAuto }
  let(:falhas) { seguro_auto::FalhasDoAuto }
  let(:convert_url) { "#{JustosCotacaoAuto::API}/brokers/quote/convert-formal-quote" }
  let(:email) { 'joana@exemplo.test' }

  around { |exemplo| no_ambiente_da_justos { exemplo.run } }

  before do
    enable_test_encryption!
    travel_to Time.utc(2026, 11, 29, 15, 0, 0)
    conversa.contact.update!(phone_number: '+5531988887777')
    stub_justos(ordem: ordem)
    stub_proposta_justos(ordem: ordem)
  end

  def turno
    Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil)
  end

  # A cotação de partida; as requisições do `cotar` (o PUT dele) são zeradas: cada `a_request` conta só a proposta.
  def primeira_cotacao
    Autonomia::Agents::Tools::Native::CotarSeguroAuto.new(agent: agente, params: pedido_completo_auto, delivery: turno).call
    ordem.clear
    WebMock::RequestRegistry.instance.reset!
    Autonomia::Agents::CotacaoDeAuto.order(:id).last
  end

  # Outra cotação deste agente na conversa, do mesmo carro (a mesma placa).
  def segunda_cotacao(primeira)
    Autonomia::Agents::CotacaoDeAuto.create!(
      account: account, conversation: conversa, agent: agente, quote_id: primeira.quote_id, chave_do_pedido: 'outra-chave',
      dados_pessoais: primeira.dados_pessoais, veiculo: primeira.veiculo, condicoes: primeira.condicoes, opcoes: primeira.opcoes,
      planos: primeira.planos, gravado: primeira.gravado, expira_em: primeira.expira_em
    )
  end

  def propor(**troca)
    params = { 'plano' => 'completo', 'parcelas' => 1, 'email' => email, 'telefone' => nil, 'inicio_vigencia' => nil,
               'cliente_confirmou_resumo' => true }.merge(troca.transform_keys(&:to_s))
    described_class.new(agent: agente, params: params, delivery: turno).call
  end

  def notas
    conversa.messages.where(private: true).pluck(:content)
  end

  def nota(chave, **valores)
    I18n.t("autonomia.contratados.justos.notas.#{chave}", **valores)
  end

  def com_proposta(cotacao, estado, tentada_em)
    cotacao.update!(proposta: { 'chave' => 'k', 'estado' => estado, 'tentada_em' => tentada_em.iso8601 })
  end

  it 'e-mail só na chamada e link falhando: a repetição com email null tem a mesma chave, sem convert, e pede o link' do
    cotacao = primeira_cotacao
    stub_proposta_justos(ordem: ordem, link: 500)

    expect(propor).to eq(falhas::TEXTO_INDISPONIVEL)
    expect(cotacao.reload.dados_pessoais['email']).to eq(email)

    stub_proposta_justos(ordem: ordem)
    ordem.clear
    saida = JSON.parse(propor(email: nil))

    expect(ordem).to eq(%i[link])
    expect(saida['link_do_app']).to eq('https://justos.app.link/exemplo')
    expect(a_request(:post, convert_url)).to have_been_made.once
  end

  describe 'outra chamada no meio (a trava da conversa e do agente)' do
    it 'duas cotações do mesmo carro: a segunda vê a reserva da primeira e não converte' do
      primeira = primeira_cotacao
      respostas = []
      allow(seguro_auto::Gravacao).to receive(:gravar!).and_wrap_original do |original, **argumentos|
        if respostas.empty?
          expect(primeira.reload.proposta).to include('estado' => 'reservada')
          segunda_cotacao(primeira)
          respostas << propor
        end
        original.call(**argumentos)
      end

      JSON.parse(propor)

      expect(respostas).to eq([described_class::TEXTO_EM_ANDAMENTO])
      expect(a_request(:post, convert_url)).to have_been_made.once
      expect(primeira.reload.proposta).to include('estado' => 'gerada')
    end

    it 'o PUT que falha retira a reserva' do
      cotacao = primeira_cotacao
      reservas = []
      allow(seguro_auto::Gravacao).to receive(:gravar!) do
        reservas << cotacao.reload.proposta['estado']
        raise Autonomia::Seguradoras::Justos::Cliente::Erro, Autonomia::Seguradoras::Justos::Codigos::INDISPONIVEL
      end

      expect(propor).to eq(falhas::TEXTO_INDISPONIVEL)
      expect(reservas).to eq(['reservada'])
      expect(cotacao.reload.proposta).to be_nil
    end
  end

  describe 'a reserva de gravação de outra chamada (T14 correção 2)' do
    def com_gravando(cotacao, tentada_em)
      cotacao.update!(gravado: cotacao.gravado.merge('gravando' => { 'dono' => 'outra-chamada', 'tentada_em' => tentada_em.iso8601 }))
    end

    it 'recente (um PUT desta cotação na rede): proposta_auto_em_andamento, sem reserva, sem PUT nem convert' do
      cotacao = primeira_cotacao
      com_gravando(cotacao, 10.seconds.ago)

      expect(propor).to eq(described_class::TEXTO_EM_ANDAMENTO)
      expect(ordem).to eq([])
      expect(cotacao.reload.proposta).to be_nil
      expect(notas).to be_empty
    end

    it 'velha (abandonada): substituída; o PUT e o convert saem, e a reserva sai com a escrita' do
      cotacao = primeira_cotacao
      com_gravando(cotacao, 2.minutes.ago)

      saida = JSON.parse(propor)

      expect(ordem).to eq(%i[put propor link])
      expect(saida['link_do_app']).to eq('https://justos.app.link/exemplo')
      expect(cotacao.reload.gravado).not_to have_key('gravando')
    end
  end

  describe 'a proposta deixada por outra chamada (nenhuma converte)' do
    it 'reserva ou enviando recente: proposta_auto_em_andamento, sem nota' do
      cotacao = primeira_cotacao

      com_proposta(cotacao, 'reservada', 10.seconds.ago)
      expect(propor).to eq(described_class::TEXTO_EM_ANDAMENTO)
      com_proposta(cotacao, 'enviando', 50.seconds.ago)
      expect(propor).to eq(described_class::TEXTO_EM_ANDAMENTO)

      expect(ordem).to eq([])
      expect(notas).to be_empty
    end

    it 'incerta: proposta_auto_incerta com a nota' do
      com_proposta(primeira_cotacao, 'incerta', 10.seconds.ago)

      expect(propor).to eq(falhas::TEXTO_PROPOSTA_INCERTA)
      expect(ordem).to eq([])
      expect(notas).to eq([nota('proposta_incerta')])
    end

    it 'enviando antigo (a chamada parou no meio do convert): proposta_auto_incerta' do
      com_proposta(primeira_cotacao, 'enviando', 2.minutes.ago)

      expect(propor).to eq(falhas::TEXTO_PROPOSTA_INCERTA)
      expect(ordem).to eq([])
    end

    # T14 correção 3: o convert só sai depois do `enviando` commitado; a reserva velha garante que nada saiu.
    it 'reserva antiga (abandonada): retirada sob a trava, e a proposta segue até o convert' do
      cotacao = primeira_cotacao
      com_proposta(cotacao, 'reservada', (seguro_auto::PropostaNoMesmoCarro::EM_CURSO + 1.second).ago)

      saida = JSON.parse(propor)

      expect(ordem).to eq(%i[put propor link])
      expect(saida['link_do_app']).to eq('https://justos.app.link/exemplo')
      expect(cotacao.reload.proposta).to include('estado' => 'gerada')
      expect(notas).to be_empty
    end

    it 'reserva antiga noutra cotação do mesmo carro: retirada, e a proposta desta cotação sai' do
      primeira = primeira_cotacao
      com_proposta(primeira, 'reservada', 2.minutes.ago)
      segunda = segunda_cotacao(primeira)

      JSON.parse(propor)

      expect(primeira.reload.proposta).to be_nil
      expect(segunda.reload.proposta).to include('estado' => 'gerada')
      expect(a_request(:post, convert_url)).to have_been_made.once
    end
  end

  describe 'as falhas do convert' do
    it '409: incerto, a marca vira incerta, a nota da proposta incerta e nada de nova tentativa' do
      cotacao = primeira_cotacao
      stub_request(:post, convert_url).to_return(status: 409, body: { 'error' => 'conflict' }.to_json)

      expect(propor).to eq(falhas::TEXTO_PROPOSTA_INCERTA)
      expect(cotacao.reload.proposta).to include('estado' => 'incerta')
      expect(notas).to eq([nota('proposta_incerta')])
    end

    it 'proposta ativa para o chassi na Justos: a marca sai, proposta_ativa_na_justos com a nota, sem "recusada"' do
      cotacao = primeira_cotacao
      stub_request(:post, convert_url).to_return(status: 400, body: file_fixture('justos/convert_proposta_ativa_chassi.json').read)

      expect(propor).to eq(falhas::TEXTO_PROPOSTA_ATIVA)
      expect(cotacao.reload.proposta).to be_nil
      expect(notas).to eq([nota('proposta_ativa_na_justos')])
    end

    it 'veículo que não confere: proposta_recusada com o código, e nada do context vai a nota, retorno ou log' do
      cotacao = primeira_cotacao
      stub_request(:post, convert_url).to_return(status: 404, body: file_fixture('justos/convert_veiculo_nao_confere.json').read)
      logs = []
      %i[info warn error].each { |nivel| allow(Rails.logger).to receive(nivel) { |linha = nil| logs << linha.to_s } }

      saida = propor

      expect(saida).to eq(falhas::TEXTO_PROPOSTA_RECUSADA)
      expect(notas).to eq([nota('proposta_recusada', codigo: '404')])
      expect(cotacao.reload.proposta).to be_nil
      expect([saida, *notas, *logs].join(' ')).not_to include('9BWZZZ377VT004251', 'MODELO EXEMPLO', 'vehiclesForFipeCode', '000000-0')
    end

    it 'banco falha ao gravar a proposta depois do 2xx: a marca fica, a nota da proposta sem registro (T14 correção 3)' do
      cotacao = primeira_cotacao
      allow_any_instance_of(Autonomia::Agents::CotacaoDeAuto).to receive(:update!).and_wrap_original do |original, *argumentos| # rubocop:disable RSpec/AnyInstance
        raise ActiveRecord::StatementInvalid, 'banco fora' if argumentos.first.to_h[:proposta].to_h['estado'] == 'gerada'

        original.call(*argumentos)
      end

      expect(propor).to eq(seguro_auto::FalhasDoConvert::TEXTO_PROPOSTA_SEM_REGISTRO)
      expect(cotacao.reload.proposta).to include('estado' => 'enviando')
      expect(notas).to eq([nota('proposta_sem_registro')])
      expect(a_request(:post, convert_url)).to have_been_made.once
    end
  end

  it 'o envio chamado dentro de uma transação levanta antes de qualquer rede (R-P20)' do
    cotacao = primeira_cotacao
    proposta = seguro_auto::Proposta.new(cotacao: cotacao, params: { 'plano' => 'completo', 'parcelas' => 1, 'email' => email },
                                         telefone_do_contato: '+5531988887777', hoje: Time.zone.today)
    envio = seguro_auto::EnvioDaPropostaAuto.new(cliente: Autonomia::Seguradoras::Justos::Cliente.do_acesso(agente.acesso_da_seguradora))

    expect { ActiveRecord::Base.transaction { envio.enviar(cotacao, proposta) } }.to raise_error(ArgumentError)
    expect(ordem).to eq([])
  end
end
