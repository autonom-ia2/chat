require 'rails_helper'

# Dados fictícios: o CPF tem dígito verificador válido e não é de ninguém conhecido.
RSpec.describe Autonomia::Agents::Tools::Native::GerarPropostaSeguroViagem do
  let(:base) { 'https://api-br.universal-assistance.com' }
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversa) { create(:conversation, account: account, inbox: inbox) }
  let(:contratado) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'sdr', instruction: 'retrato',
                                     config: { 'contratado' => { 'modelo' => 'seguro_viagem_universal' } })
  end
  let(:delivery) { Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil) }
  let(:acesso) do
    Autonomia::Agents::AcessoDaSeguradora.create!(account: account, agent: contratado, login: 'corretor.teste',
                                                  senha: 's3nha-teste', estado: 'ok',
                                                  capacidades: { 'tarifa_acordo' => true })
  end
  let(:resposta) { JSON.parse(file_fixture('../universal/cotacao.json').read) }
  let(:cotacao) do
    Autonomia::Agents::CotacaoDeViagem.create!(
      account: account, conversation: conversa, agent: contratado, id_cotacao: 'COT-TESTE-1',
      planos: Autonomia::Agents::Tools::Native::SeguroViagem::Planos.de(resposta, idades: [45]),
      pedido: { 'destinos' => ['PT'], 'data_saida' => '2027-02-02', 'data_retorno' => '2027-02-06', 'idades' => [45],
                'motivo' => nil, 'universal' => { 'tipoTarifa' => 2 } }
    )
  end
  let(:plano) { cotacao.plano('P1') }
  let(:titular) do
    { 'nome_completo' => 'Fulano de Teste', 'cpf' => '529.982.247-25', 'data_nascimento' => '1981-03-15',
      'email' => 'fulano@exemplo.test', 'telefone' => '(11) 98765-4321', 'cep' => '01310-100', 'numero' => '1000',
      'complemento' => nil }
  end
  let(:params) do
    { 'codigo_do_plano' => 'P1', 'titular' => titular, 'demais_viajantes' => [],
      'contato_de_emergencia' => { 'nome' => 'Beltrana de Teste', 'telefone' => '11912345678' } }
  end
  let(:endereco) do
    { 'logradouro' => 'Avenida Exemplo', 'bairro' => 'Centro', 'cidade' => 'São Paulo', 'uf' => 'SP', 'cep' => '01310100' }
  end

  before do
    enable_test_encryption!
    travel_to Time.utc(2026, 11, 24, 15, 0, 0)
    acesso
    cotacao
    allow(Autonomia::Agents::Tools::Native::SeguroViagem::EnderecoDoCep).to receive(:buscar).and_return(endereco)
    stub_request(:post, "#{base}/v1/Compras").to_return(status: 200, body: file_fixture('../universal/compras_ok.json').read)
    # #3263: a proposta nova numa cotação com carrinho confere e cancela o anterior. Por padrão, o anterior está como a
    # Universal o deixa antes do pagamento (voucher "Ativo", pagamento vazio), e o cancelamento dá certo.
    stub_request(:get, "#{base}/v1/StatusPagamento/987654")
      .to_return(status: 200, body: { 'statusVoucher' => 'Ativo', 'statusPagamento' => '' }.to_json)
    stub_request(:put, "#{base}/v1/Cancelamento/987654")
      .to_return(status: 200, body: { 'msg' => 'Carrinho cancelado com sucesso!', 'sucesso' => true }.to_json)
  end

  def ferramenta(argumentos, entrega: delivery)
    described_class.new(agent: contratado, params: argumentos, delivery: entrega)
  end

  def params_com_titular_nascido_em(data)
    params.merge('titular' => titular.merge('data_nascimento' => data))
  end

  # #3246b: o turno acionado pelo aviso de pagamento não vira compra.
  it 'no turno de evento recusa, sem chamar a Universal nem gravar proposta' do
    evento = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil, evento: 'pagamento_confirmado',
                                                    marca_do_evento: "viagem:#{cotacao.id}:1764000000:pagamento_confirmado")

    texto = ferramenta(params, entrega: evento).call

    expect(texto).to eq(described_class::TEXTO_TURNO_DE_EVENTO)
    expect(a_request(:post, "#{base}/v1/Compras")).not_to have_been_made
    expect(cotacao.reload.proposta).to be_nil
  end

  it 'preço e produto saem da cotação guardada' do
    ferramenta(params).call
    da_cotacao = lambda do |requisicao|
      corpo = JSON.parse(requisicao.body)
      corpo['DadosBasicos']['ValorCompra'].to_d == BigDecimal(plano['preco_total']) &&
        corpo['DadosProdutos']['CodigoProduto'] == plano['id_produto'] && corpo['DadosBasicos']['FormaPagamento'] == 7
    end
    expect(a_request(:post, "#{base}/v1/Compras").with(&da_cotacao)).to have_been_made.once
  end

  it 'preço e produto mandados pelo modelo não entram na compra' do
    ferramenta(params.merge('preco_total' => '1.00', 'ValorCompra' => 1, 'id_produto' => 1, 'CodigoProduto' => 1)).call
    da_cotacao = lambda do |requisicao|
      corpo = JSON.parse(requisicao.body)
      basicos, produtos = corpo.values_at('DadosBasicos', 'DadosProdutos')
      basicos['ValorCompra'].to_d == 360 && produtos['ValorProduto'].to_d == 360 &&
        produtos['CodigoProduto'] == 5_382_451 && produtos['CodigoTarifaAcordo'] == 634_248
    end
    expect(a_request(:post, "#{base}/v1/Compras").with(&da_cotacao)).to have_been_made.once
  end

  it 'devolve o urlVoucher da compra como link (#3244)' do
    expect(JSON.parse(ferramenta(params).call)['link_de_pagamento'])
      .to eq('https://pagamento.universal-assistance.com/?IdCarrinho=c2VtLWRhZG8tcmVhbA==')
  end

  # A regra do P1 na fixture: multa 0 até 2026-11-24T00:00 (meia-noite), ou seja, até o fim de 23/11, que já passou no
  # dia da proposta (24/11): sem prazo para o cliente (#3246).
  it 'devolve ao modelo só o link, o carrinho, o plano, o total e os prazos de cancelamento' do
    expect(JSON.parse(ferramenta(params).call))
      .to eq('link_de_pagamento' => 'https://pagamento.universal-assistance.com/?IdCarrinho=c2VtLWRhZG8tcmVhbA==',
             'numero_do_carrinho' => 987_654, 'plano' => 'Especial UA 100K BRL', 'total' => 'R$ 360,00',
             'devolucao_integral_ate' => nil, 'cancela_antes_da_viagem_ate' => nil)
  end

  # #3246: no JSON compacto o link grudava no campo seguinte (`...==","numero_do_carrinho"`), e o botão de link nunca o
  # reconhecia. O dono do endereço é a instrução REAL da Bia (o host da 4.1, item 6), como o `Answerer` a lê.
  it 'o link de pagamento sai separado por espaço, e o botão de link o reconhece pela instrução da Bia' do
    marca = { 'modelo' => 'seguro_viagem_universal', 'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Exemplo',
              'sobre_corretora' => 'Corretora de seguros desde 2010.' }
    instrucao = Autonomia::Agents::Contratados::Instrucao.renderizar(
      Autonomia::Agents::Agent.new(account: account, config: { 'contratado' => marca }), hoje: Date.new(2026, 11, 24)
    )
    saida = ferramenta(params).call

    expect(Autonomia::Agents::Interacao::Enderecos.do_dono(dono: [instrucao], ferramentas: [saida]))
      .to include('https://pagamento.universal-assistance.com/?IdCarrinho=c2VtLWRhZG8tcmVhbA==')
  end

  # Decisão do Rodrigo (#3246): as duas datas. As faixas abaixo são as MEDIDAS na Universal em 26/11 (viagem em
  # 10/03/2027, e viagem em 03/12, dentro dos 7 dias).
  describe 'prazos de cancelamento' do
    before do
      travel_to Time.utc(2026, 11, 26, 15, 0, 0)
      cotacao.update_column(:created_at, Time.current) # rubocop:disable Rails/SkipsModelValidations
    end

    def com_regra(regra)
      planos = cotacao.planos.map { |guardado| guardado['codigo'] == 'P1' ? guardado.merge('regra_cancelamento' => regra) : guardado }
      cotacao.update!(planos: planos)
      JSON.parse(ferramenta(params).call).slice('devolucao_integral_ate', 'cancela_antes_da_viagem_ate')
    end

    it 'duas faixas: o arrependimento devolve tudo até 02/12; cancela antes da viagem até 08/03/2027' do
      regra = [{ 'de' => '2026-11-26T00:00:00', 'ate' => '2026-12-03T00:00:00', 'multa' => 0, 'geraCredito' => false },
               { 'de' => '2026-12-04T00:00:00', 'ate' => '2027-03-09T00:00:00', 'multa' => 0, 'geraCredito' => false }]
      expect(com_regra(regra)).to eq('devolucao_integral_ate' => '02/12/2026', 'cancela_antes_da_viagem_ate' => '08/03/2027')
    end

    it 'viagem dentro de 7 dias: uma faixa só, só a devolução integral' do
      regra = [{ 'de' => '2026-11-26T00:00:00', 'ate' => '2026-12-02T00:00:00', 'multa' => 0, 'geraCredito' => false }]
      expect(com_regra(regra)).to eq('devolucao_integral_ate' => '01/12/2026', 'cancela_antes_da_viagem_ate' => nil)
    end

    it '"ate" fora da meia-noite vale o próprio dia' do
      expect(com_regra([{ 'de' => '2026-11-26T00:00:00', 'ate' => '2026-12-02T18:00:00-03:00', 'multa' => 0 }]))
        .to eq('devolucao_integral_ate' => '02/12/2026', 'cancela_antes_da_viagem_ate' => nil)
    end

    it 'prazo que já passou não é prazo' do
      expect(com_regra([{ 'de' => '2026-11-20T00:00:00', 'ate' => '2026-11-26T00:00:00', 'multa' => 0 }]))
        .to eq('devolucao_integral_ate' => nil, 'cancela_antes_da_viagem_ate' => nil)
    end

    it 'faixa com multa, multa ilegível ou sem regra: sem prazo' do
      sem_prazo = { 'devolucao_integral_ate' => nil, 'cancela_antes_da_viagem_ate' => nil }
      expect(com_regra([{ 'de' => '2026-11-26T00:00:00', 'ate' => '2026-12-03T00:00:00', 'multa' => 30 }])).to eq(sem_prazo)
      expect(com_regra([{ 'de' => '2026-11-26T00:00:00', 'ate' => '2026-12-03T00:00:00', 'multa' => nil }])).to eq(sem_prazo)
      expect(com_regra([])).to eq(sem_prazo)
    end
  end

  it 'idempotente: a mesma chamada não gera segunda proposta' do
    2.times { ferramenta(params).call }
    expect(a_request(:post, "#{base}/v1/Compras")).to have_been_made.once
  end

  it 'idempotente: a segunda chamada devolve a mesma proposta' do
    primeira = ferramenta(params).call
    expect(ferramenta(params.merge('codigo_do_plano' => ' p1 ')).call).to eq(primeira)
    expect(a_request(:post, "#{base}/v1/Compras")).to have_been_made.once
  end

  it 'dado corrigido é outra proposta: o segundo POST devolve o link novo' do
    link_novo = 'https://pagamento.universal-assistance.com/?IdCarrinho=b3V0cm8tY2FycmluaG8='
    segunda = JSON.parse(file_fixture('../universal/compras_ok.json').read)
                  .merge('codigoCarrinho' => 987_655, 'urlVoucher' => link_novo)
    stub_request(:post, "#{base}/v1/Compras")
      .to_return({ status: 200, body: file_fixture('../universal/compras_ok.json').read }, { status: 200, body: segunda.to_json })
    ferramenta(params).call
    corrigida = ferramenta(params.merge('titular' => titular.merge('email' => 'fulano.novo@exemplo.test'))).call
    expect(JSON.parse(corrigida)['link_de_pagamento']).to eq(link_novo)
    expect(a_request(:post, "#{base}/v1/Compras")).to have_been_made.twice
  end

  it 'repetição idêntica depois de vencer o link (24 h na Universal) gera carrinho e link novos' do
    link_novo = 'https://pagamento.universal-assistance.com/?IdCarrinho=bm92by1saW5r'
    segunda = JSON.parse(file_fixture('../universal/compras_ok.json').read)
                  .merge('codigoCarrinho' => 987_655, 'urlVoucher' => link_novo)
    stub_request(:post, "#{base}/v1/Compras")
      .to_return({ status: 200, body: file_fixture('../universal/compras_ok.json').read }, { status: 200, body: segunda.to_json })
    ferramenta(params).call
    # A cotação só vale no dia (`do_dia?`): quem envelhece aqui é só a proposta guardada.
    vencida = cotacao.reload.proposta.merge('gerada_em' => (23.hours + 1.minute).ago.iso8601)
    cotacao.update!(proposta: vencida)
    expect(JSON.parse(ferramenta(params).call)['link_de_pagamento']).to eq(link_novo)
    expect(a_request(:post, "#{base}/v1/Compras")).to have_been_made.twice
  end

  # #3263: a Universal recusa a compra nova do mesmo viajante enquanto o voucher do carrinho anterior, mesmo não pago,
  # está "Ativo". A proposta nova cancela o anterior antes de comprar, e só quando o `statusPagamento` dele é vazio.
  describe 'carrinho anterior da cotação' do
    def status_do_anterior = "#{base}/v1/StatusPagamento/987654"
    def cancelamento = "#{base}/v1/Cancelamento/987654"
    def compras = "#{base}/v1/Compras"
    def link_novo = 'https://pagamento.universal-assistance.com/?IdCarrinho=b3V0cm8tY2FycmluaG8='
    def corrigidos = params.merge('titular' => titular.merge('email' => 'fulano.novo@exemplo.test'))
    def anterior = Autonomia::Agents::Tools::Native::SeguroViagem::CarrinhoAnterior
    def falhas = Autonomia::Agents::Tools::Native::SeguroViagem::Falhas
    def notas = conversa.messages.where(private: true).pluck(:content)
    def nota(caso) = I18n.t("autonomia.contratados.universal.notas.#{caso}")

    before do
      segunda = JSON.parse(file_fixture('../universal/compras_ok.json').read)
                    .merge('codigoCarrinho' => 987_655, 'urlVoucher' => link_novo)
      stub_request(:post, compras)
        .to_return({ status: 200, body: file_fixture('../universal/compras_ok.json').read }, { status: 200, body: segunda.to_json })
      ferramenta(params).call
    end

    def anterior_responde(corpo, status: 200)
      stub_request(:get, status_do_anterior).to_return(status: status, body: corpo.is_a?(String) ? corpo : corpo.to_json)
    end

    def sem_compra_nova
      expect(a_request(:post, compras)).to have_been_made.once
      expect(cotacao.reload.proposta['codigo_carrinho']).to eq(987_654)
    end

    it 'dado corrigido com o anterior sem pagamento (statusPagamento vazio): cancela uma vez, compra e guarda o novo' do
      anterior_responde({ 'statusVoucher' => 'Ativo', 'statusPagamento' => '' })

      expect(JSON.parse(ferramenta(corrigidos).call)['link_de_pagamento']).to eq(link_novo)

      expect(a_request(:put, cancelamento).with(body: '{}')).to have_been_made.once
      expect(a_request(:post, compras)).to have_been_made.twice
      expect(cotacao.reload.proposta).to include('codigo_carrinho' => 987_655, 'link' => link_novo)
      expect(cotacao.proposta).not_to include('situacao')
    end

    %w[Cancelado CANCELADO].each do |cancelado|
      it "anterior já cancelado (#{cancelado}): não chama o cancelamento e compra o novo" do
        anterior_responde({ 'statusVoucher' => 'Cancelado', 'statusPagamento' => cancelado })

        expect(JSON.parse(ferramenta(corrigidos).call)['link_de_pagamento']).to eq(link_novo)

        expect(a_request(:put, cancelamento)).not_to have_been_made
        expect(cotacao.reload.proposta['codigo_carrinho']).to eq(987_655)
      end
    end

    # Cancelar é irreversível: só o vazio cancela. Pago ainda sem `pago_em`, em pagamento, valor novo ou ausente: recusa.
    ['Pago', 'Aguardando Pagamento', 'Em Processamento', nil].each do |pagamento|
      it "anterior com statusPagamento #{pagamento.inspect}: nem cancela nem compra, recusa com nota à equipe" do
        anterior_responde({ 'statusVoucher' => 'Ativo', 'statusPagamento' => pagamento, 'dataPagamento' => '2026-11-24T14:00:00' })
        expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar).with('pagamento_do_anterior_em_aberto', anything)

        expect(ferramenta(corrigidos).call).to eq(anterior::TEXTO_EM_ABERTO)

        expect(a_request(:put, cancelamento)).not_to have_been_made
        sem_compra_nova
        expect(notas).to eq([nota('anterior_em_aberto')])
      end
    end

    ['[]', '{}', '{"statusVoucher":"Ativo"}'].each do |corpo|
      it "situação do anterior que não se lê (#{corpo}): nem cancela nem compra" do
        anterior_responde(corpo)

        expect(ferramenta(corrigidos).call).to eq(anterior::TEXTO_EM_ABERTO)

        expect(a_request(:put, cancelamento)).not_to have_been_made
        sem_compra_nova
      end
    end

    it 'cancelamento sem sucesso: não compra e passa pelas falhas, sem dizer que gerou' do
      stub_request(:put, cancelamento).to_return(status: 200, body: { 'msg' => 'Não foi possível', 'sucesso' => false }.to_json)
      expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar).with('indisponivel', anything)

      expect(ferramenta(corrigidos).call).to eq(falhas::TEXTO_INDISPONIVEL)

      sem_compra_nova
      expect(cotacao.proposta).not_to include('situacao')
    end

    it 'cancelamento recusado pela Universal (400): não compra, e não pede dado ao cliente' do
      stub_request(:put, cancelamento).to_return(status: 400, body: { 'status' => 400, 'message' => 'Carrinho inválido' }.to_json)

      expect(ferramenta(corrigidos).call).to eq(falhas::TEXTO_INDISPONIVEL)

      sem_compra_nova
    end

    it 'cancelamento sem resposta (timeout): não compra' do
      stub_request(:put, cancelamento).to_timeout

      expect(ferramenta(corrigidos).call).to eq(falhas::TEXTO_INDISPONIVEL)

      sem_compra_nova
    end

    it 'situação do anterior fora (500): não cancela nem compra' do
      anterior_responde('', status: 500)

      expect(ferramenta(corrigidos).call).to eq(falhas::TEXTO_INDISPONIVEL)

      expect(a_request(:put, cancelamento)).not_to have_been_made
      sem_compra_nova
    end

    # Cancelou o anterior e a compra nova não saiu: o link anterior morreu. A cotação guarda isso (a varredura e o
    # lembrete largam a proposta), a equipe recebe nota e o modelo sabe, antes do texto da falha.
    describe 'cancelou o anterior e a compra nova não saiu' do
      def anterior_marcado_cancelado(aviso = nota('anterior_cancelado_sem_nova'))
        expect(a_request(:put, cancelamento)).to have_been_made.once
        expect(a_request(:post, compras)).to have_been_made.twice
        expect(notas).to include(aviso)
        cotacao_marcada
      end

      def cotacao_marcada
        expect(cotacao.reload.proposta).to include('codigo_carrinho' => 987_654, 'situacao' => 'cancelado')
        expect(Time.zone.iso8601(cotacao.proposta['cancelado_na_troca_em'])).to eq(Time.current)
      end

      {
        'a seguradora recusa (400)' => { status: 400, body: { 'status' => 400, 'message' => 'Recusado' }.to_json },
        'erro da seguradora (500)' => { status: 500, body: '' }
      }.each do |caso, resposta|
        it "#{caso}: texto da falha com o aviso do link anterior, nota e cotação marcada" do
          stub_request(:post, compras).to_return(resposta)

          texto = ferramenta(corrigidos).call

          expect(texto).to start_with(anterior::TEXTO_CANCELADO_SEM_NOVA)
          expect(texto).to include(resposta[:status] == 400 ? falhas::TEXTO_COMPRA_RECUSADA_COM_RESPOSTA : falhas::TEXTO_INDISPONIVEL)
          expect(texto).not_to include(falhas::TEXTO_INVALIDO)
          anterior_marcado_cancelado
        end
      end

      # #3265: o 400 da compra depois do cancelamento cita o carrinho anterior na nota.
      it 'a seguradora recusa (400): a nota da compra recusada cita o carrinho anterior' do
        stub_request(:post, compras).to_return(status: 400, body: { 'status' => 400, 'message' => 'Recusado' }.to_json)

        ferramenta(corrigidos).call

        expect(notas).to include(I18n.t('autonomia.contratados.universal.notas.compra_recusada_com_anterior', carrinhos: '987654'))
        expect(notas.join).not_to include('Recusado')
      end

      it 'compra sem resposta (timeout): indisponível, com o aviso do link anterior' do
        stub_request(:post, compras).to_timeout

        expect(ferramenta(corrigidos).call).to eq("#{anterior::TEXTO_CANCELADO_SEM_NOVA} #{falhas::TEXTO_INDISPONIVEL}")

        anterior_marcado_cancelado
      end

      it 'compra sem link: sem_link, com o aviso do link anterior; a nota e a cotação citam o carrinho sem link' do
        stub_request(:post, compras).to_return(status: 200, body: { codigoCarrinho: 987_655 }.to_json)

        expect(ferramenta(corrigidos).call).to eq("#{anterior::TEXTO_CANCELADO_SEM_NOVA} #{falhas::TEXTO_SEM_LINK}")

        anterior_marcado_cancelado(I18n.t('autonomia.contratados.universal.notas.anterior_cancelado_sem_link', carrinho: 987_655))
        expect(notas).to include(nota('sem_link'))
        expect(notas.join).to include('987655')
        expect(cotacao.proposta['carrinho_sem_link']).to eq(987_655)
      end

      [ActiveRecord::LockWaitTimeout, ActiveRecord::QueryCanceled].each do |estouro|
        it "espera do lock estourada ao marcar (#{estouro.name.demodulize}): nota e texto saem, nada levanta" do
          allow(Autonomia::Agents::CotacaoDeViagem).to receive(:ultima_da_conversa).and_return(cotacao)
          travas = 0
          allow(cotacao).to receive(:lock!).and_wrap_original do |original, *argumentos|
            travas += 1
            raise estouro if travas == 2

            original.call(*argumentos)
          end
          stub_request(:post, compras).to_timeout

          expect(ferramenta(corrigidos).call).to eq("#{anterior::TEXTO_CANCELADO_SEM_NOVA} #{falhas::TEXTO_INDISPONIVEL}")

          expect(travas).to eq(2)
          expect(notas).to include(nota('anterior_cancelado_sem_nova'))
          expect(cotacao.reload.proposta).not_to include('situacao')
        end
      end

      it 'a nova tentativa, mesmo com o dado anterior, não devolve o link morto: compra de novo sem cancelar' do
        stub_request(:post, compras).to_timeout
        ferramenta(corrigidos).call
        anterior_responde({ 'statusVoucher' => 'Cancelado', 'statusPagamento' => 'Cancelado' })
        stub_request(:post, compras).to_return(status: 200, body: JSON.parse(file_fixture('../universal/compras_ok.json').read)
                                                                     .merge('codigoCarrinho' => 987_656, 'urlVoucher' => link_novo).to_json)

        expect(JSON.parse(ferramenta(params).call)['link_de_pagamento']).to eq(link_novo)

        expect(a_request(:put, cancelamento)).to have_been_made.once
        expect(cotacao.reload.proposta).to include('codigo_carrinho' => 987_656)
        expect(cotacao.proposta).not_to include('situacao', 'carrinho_sem_link')
      end
    end

    it 'chamada idêntica: devolve a proposta guardada sem nenhuma chamada à Universal' do
      WebMock::RequestRegistry.instance.reset!

      expect(JSON.parse(ferramenta(params).call)['numero_do_carrinho']).to eq(987_654)

      expect(a_request(:any, ->(uri) { uri.host == 'api-br.universal-assistance.com' })).not_to have_been_made
    end

    it 'mesma chave com o link vencido: cancela o anterior e gera o novo' do
      cotacao.update!(proposta: cotacao.reload.proposta.merge('gerada_em' => (23.hours + 1.minute).ago.iso8601))

      expect(JSON.parse(ferramenta(params).call)['link_de_pagamento']).to eq(link_novo)

      expect(a_request(:put, cancelamento)).to have_been_made.once
    end
  end

  # #3266: o cliente volta outro dia e a Bia cota de novo a mesma viagem. O carrinho não pago da cotação antiga deixa o
  # voucher "Ativo" na Universal, que recusaria a compra nova: ele sai antes, com a mesma regra do carrinho anterior.
  describe 'carrinho de outra cotação da mesma viagem' do
    def status_da_antiga = "#{base}/v1/StatusPagamento/987654"
    def cancelamento_da_antiga = "#{base}/v1/Cancelamento/987654"
    def compras = "#{base}/v1/Compras"
    def link_novo = 'https://pagamento.universal-assistance.com/?IdCarrinho=b3V0cm8tY2FycmluaG8='
    def anterior = Autonomia::Agents::Tools::Native::SeguroViagem::CarrinhoAnterior
    def falhas = Autonomia::Agents::Tools::Native::SeguroViagem::Falhas
    def notas = conversa.messages.where(private: true).pluck(:content)
    def nota(caso) = I18n.t("autonomia.contratados.universal.notas.#{caso}")
    # A ordem das chamadas que mudam algo na Universal: o cancelamento vem antes da compra.
    def ordem = (@ordem ||= [])

    let(:da_antiga) do
      { 'chave' => 'antiga', 'codigo_do_plano' => 'P1', 'codigo_carrinho' => 987_654, 'gerada_em' => 2.hours.ago.iso8601,
        'link' => 'https://pagamento.universal-assistance.com/?IdCarrinho=YW50aWdh' }
    end

    def cotacao_nova(pedido_mudado = {}, proposta: nil)
      Autonomia::Agents::CotacaoDeViagem.create!(account: account, conversation: conversa, agent: contratado,
                                                 id_cotacao: 'COT-TESTE-2', planos: cotacao.planos, proposta: proposta,
                                                 pedido: cotacao.pedido.merge(pedido_mudado))
    end

    def antiga_responde(corpo)
      stub_request(:get, status_da_antiga).to_return(status: 200, body: corpo.is_a?(String) ? corpo : corpo.to_json)
    end

    def antiga_intacta
      expect(cotacao.reload.proposta).to eq(da_antiga)
    end

    # A cotação nova que já tem carrinho (987656) de uma proposta com outro dado.
    def nova_com_carrinho
      cotacao_nova(proposta: { 'chave' => 'outra', 'codigo_carrinho' => 987_656, 'gerada_em' => Time.current.iso8601,
                               'link' => 'https://pagamento.universal-assistance.com/?IdCarrinho=bm92YQ==' })
    end

    def carrinho_da_nova_responde(corpo)
      stub_request(:get, "#{base}/v1/StatusPagamento/987656").to_return(status: 200, body: corpo.to_json)
    end

    # Uma segunda cotação antiga da mesma viagem (987653), as duas sem pagamento; o cancelamento dela entra na ordem.
    # -> [a segunda antiga, a cotação nova]
    def duas_antigas_sem_pagamento
      segunda = Autonomia::Agents::CotacaoDeViagem.create!(account: account, conversation: conversa, agent: contratado,
                                                           id_cotacao: 'COT-TESTE-3', planos: cotacao.planos,
                                                           pedido: cotacao.pedido,
                                                           proposta: da_antiga.merge({ 'codigo_carrinho' => 987_653 }))
      antiga_responde({ 'statusPagamento' => '' })
      stub_request(:get, "#{base}/v1/StatusPagamento/987653").to_return(status: 200, body: { 'statusPagamento' => '' }.to_json)
      stub_request(:put, "#{base}/v1/Cancelamento/987653").to_return(lambda { |_pedido|
        ordem << :cancelamento
        { status: 200, body: { 'msg' => 'Carrinho cancelado com sucesso!', 'sucesso' => true }.to_json }
      })
      [segunda, cotacao_nova]
    end

    before do
      cotacao.update!(proposta: da_antiga)
      nova_compra = JSON.parse(file_fixture('../universal/compras_ok.json').read)
                        .merge({ 'codigoCarrinho' => 987_655, 'urlVoucher' => link_novo }).to_json
      stub_request(:post, compras).to_return(lambda { |_pedido|
        ordem << :compra
        { status: 200, body: nova_compra }
      })
      stub_request(:put, cancelamento_da_antiga).to_return(lambda { |_pedido|
        ordem << :cancelamento
        { status: 200, body: { 'msg' => 'Carrinho cancelado com sucesso!', 'sucesso' => true }.to_json }
      })
    end

    it 'antiga sem pagamento (statusPagamento vazio): cancela a antiga antes, compra a nova e marca a antiga' do
      nova = cotacao_nova
      antiga_responde({ 'statusVoucher' => 'Ativo', 'statusPagamento' => '' })

      expect(JSON.parse(ferramenta(params).call)['link_de_pagamento']).to eq(link_novo)

      expect(ordem).to eq(%i[cancelamento compra])
      expect(a_request(:put, cancelamento_da_antiga).with(body: '{}')).to have_been_made.once
      expect(nova.reload.proposta.slice('codigo_carrinho', 'link', 'situacao')).to eq({ 'codigo_carrinho' => 987_655, 'link' => link_novo })
      expect(cotacao.reload.proposta).to include({ 'codigo_carrinho' => 987_654, 'situacao' => 'cancelado' })
      expect(Time.zone.iso8601(cotacao.proposta['cancelado_na_troca_em'])).to eq(Time.current)
      expect(notas).to be_empty
    end

    %w[Cancelado CANCELADO].each do |cancelado|
      it "antiga já cancelada na Universal (#{cancelado}): só compra a nova" do
        nova = cotacao_nova
        antiga_responde({ 'statusVoucher' => 'Cancelado', 'statusPagamento' => cancelado })

        expect(JSON.parse(ferramenta(params).call)['link_de_pagamento']).to eq(link_novo)

        expect(ordem).to eq([:compra])
        expect(nova.reload.proposta['codigo_carrinho']).to eq(987_655)
        antiga_intacta
      end
    end

    [{ 'statusPagamento' => 'Pago' }, { 'statusPagamento' => 'Aguardando Pagamento' }, { 'statusPagamento' => nil }, '[]'].each do |corpo|
      it "antiga paga, em pagamento ou ilegível (#{corpo.inspect}): recusa com nota, sem cancelar nem comprar" do
        nova = cotacao_nova
        antiga_responde(corpo)
        expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar).with('pagamento_do_anterior_em_aberto', anything)

        expect(ferramenta(params).call).to eq(anterior::TEXTO_EM_ABERTO)

        expect(a_request(:put, cancelamento_da_antiga)).not_to have_been_made
        expect(a_request(:post, compras)).not_to have_been_made
        expect(notas).to eq([nota('anterior_em_aberto')])
        expect(nova.reload.proposta).to be_nil
        antiga_intacta
      end
    end

    it 'viagem diferente (outra data): não lê nem cancela a antiga, e compra a nova' do
      nova = cotacao_nova({ 'data_saida' => '2027-03-02', 'data_retorno' => '2027-03-06' })

      expect(JSON.parse(ferramenta(params).call)['link_de_pagamento']).to eq(link_novo)

      expect(a_request(:get, status_da_antiga)).not_to have_been_made
      expect(ordem).to eq([:compra])
      expect(nova.reload.proposta['codigo_carrinho']).to eq(987_655)
      antiga_intacta
    end

    it 'antiga já marcada como cancelada, ou de outro agente: não é lida' do
      cotacao.update!(proposta: da_antiga.merge({ 'situacao' => 'cancelado' }))
      outro = Autonomia::Agents::Agent.create!(account: account, name: 'Outra', agent_type: 'sdr', instruction: 'retrato',
                                               config: { 'contratado' => { 'modelo' => 'seguro_viagem_universal' } })
      Autonomia::Agents::CotacaoDeViagem.create!(account: account, conversation: conversa, agent: outro, id_cotacao: 'o-1',
                                                 planos: [], pedido: cotacao.pedido,
                                                 proposta: da_antiga.merge({ 'codigo_carrinho' => 987_657 }))
      cotacao_nova

      expect(JSON.parse(ferramenta(params).call)['link_de_pagamento']).to eq(link_novo)

      expect(a_request(:get, ->(uri) { uri.path.start_with?('/v1/StatusPagamento') })).not_to have_been_made
      expect(ordem).to eq([:compra])
    end

    # Todos os status são lidos antes de qualquer cancelamento. A antiga é lida primeiro e pode ser cancelada; o carrinho
    # desta cotação, lido por último, está em pagamento: se o cancelamento viesse junto com a leitura, a antiga já teria
    # caído. Nenhum PUT prova que tudo é lido antes.
    it 'a antiga está sem pagamento e o carrinho da nova está em pagamento: nenhum cancelamento, nenhuma compra' do
      nova = nova_com_carrinho
      antiga_responde({ 'statusPagamento' => '' })
      carrinho_da_nova_responde({ 'statusPagamento' => 'Aguardando Pagamento' })

      expect(ferramenta(params).call).to eq(anterior::TEXTO_EM_ABERTO)

      expect(a_request(:get, status_da_antiga)).to have_been_made.once
      expect(a_request(:put, cancelamento_da_antiga)).not_to have_been_made
      expect(a_request(:put, ->(uri) { uri.path.start_with?('/v1/Cancelamento') })).not_to have_been_made
      expect(ordem).to be_empty
      expect(nova.reload.proposta['codigo_carrinho']).to eq(987_656)
      antiga_intacta
    end

    # Correção 1 do #3268: a antiga já foi cancelada quando o cancelamento do carrinho desta cotação falha. O link da
    # antiga morreu: o modelo sabe, a equipe recebe nota e a antiga fica marcada, sem compra.
    it 'cancelou a antiga e o cancelamento do carrinho da nova falhou: aviso do link anterior, nota e antiga marcada' do
      nova = nova_com_carrinho
      antiga_responde({ 'statusPagamento' => '' })
      carrinho_da_nova_responde({ 'statusPagamento' => '' })
      stub_request(:put, "#{base}/v1/Cancelamento/987656")
        .to_return(status: 200, body: { 'msg' => 'Não foi possível', 'sucesso' => false }.to_json)

      expect(ferramenta(params).call).to eq("#{anterior::TEXTO_CANCELADO_SEM_NOVA} #{falhas::TEXTO_INDISPONIVEL}")

      expect(ordem).to eq([:cancelamento])
      expect(a_request(:put, "#{base}/v1/Cancelamento/987656")).to have_been_made.once
      expect(a_request(:post, compras)).not_to have_been_made
      expect(notas).to include(nota('anterior_cancelado_sem_nova'))
      expect(cotacao.reload.proposta).to include({ 'codigo_carrinho' => 987_654, 'situacao' => 'cancelado' })
      expect(nova.reload.proposta.slice('codigo_carrinho', 'situacao')).to eq({ 'codigo_carrinho' => 987_656 })
    end

    it 'duas antigas da mesma viagem sem pagamento: cancela as duas antes da compra e marca as duas' do
      segunda, nova = duas_antigas_sem_pagamento

      expect(JSON.parse(ferramenta(params).call)['link_de_pagamento']).to eq(link_novo)

      expect(ordem).to eq(%i[cancelamento cancelamento compra])
      expect(a_request(:put, cancelamento_da_antiga)).to have_been_made.once
      expect(a_request(:put, "#{base}/v1/Cancelamento/987653")).to have_been_made.once
      expect([cotacao, segunda].map { |antiga| antiga.reload.proposta['situacao'] }).to eq(%w[cancelado cancelado])
      expect(nova.reload.proposta['codigo_carrinho']).to eq(987_655)
    end

    it 'duas antigas canceladas e a seguradora recusou a compra (400): a nota cita os dois carrinhos' do
      segunda, nova = duas_antigas_sem_pagamento
      stub_request(:post, compras).to_return(status: 400, body: { 'status' => 400, 'message' => 'Recusado' }.to_json)

      ferramenta(params).call

      expect(a_request(:put, ->(uri) { uri.path.start_with?('/v1/Cancelamento') })).to have_been_made.twice
      expect(a_request(:post, compras)).to have_been_made.once
      expect(notas).to include(I18n.t('autonomia.contratados.universal.notas.compra_recusada_com_anterior', carrinhos: '987654, 987653'))
      expect([cotacao, segunda].map { |antiga| antiga.reload.proposta['situacao'] }).to eq(%w[cancelado cancelado])
      expect(nova.reload.proposta).to be_nil
    end

    it 'cotação de outra conversa, mesma viagem: não é lida' do
      cotacao.update!(proposta: da_antiga.merge({ 'situacao' => 'cancelado' }))
      outra_conversa = create(:conversation, account: account, inbox: inbox)
      Autonomia::Agents::CotacaoDeViagem.create!(account: account, conversation: outra_conversa, agent: contratado,
                                                 id_cotacao: 'o-2', planos: [], pedido: cotacao.pedido,
                                                 proposta: da_antiga.merge({ 'codigo_carrinho' => 987_658 }))
      cotacao_nova

      expect(JSON.parse(ferramenta(params).call)['link_de_pagamento']).to eq(link_novo)

      expect(a_request(:get, ->(uri) { uri.path.start_with?('/v1/StatusPagamento') })).not_to have_been_made
      expect(ordem).to eq([:compra])
    end

    # Correção 1 do #3268: a chave da nota vale a cotação e os carrinhos cancelados, não a conversa inteira.
    it 'a nota do link anterior cancelado é uma por cotação e carrinhos: a repetição não duplica, carrinho novo sim' do
      2.times { anterior.compra_nao_saiu(cotacao, nil, 'x', cancelados: [987_654]) }
      anterior.compra_nao_saiu(cotacao, nil, 'x', cancelados: [987_653])

      expect(notas.count(nota('anterior_cancelado_sem_nova'))).to eq(2)
    end

    it 'cancelamento da antiga sem sucesso: não compra, e a antiga não é marcada' do
      cotacao_nova
      antiga_responde({ 'statusPagamento' => '' })
      stub_request(:put, cancelamento_da_antiga)
        .to_return(status: 200, body: { 'msg' => 'Não foi possível', 'sucesso' => false }.to_json)

      expect(ferramenta(params).call).to eq(falhas::TEXTO_INDISPONIVEL)

      expect(a_request(:post, compras)).not_to have_been_made
      antiga_intacta
    end

    # O cancelamento não volta atrás: a antiga fica marcada. Na nova fica só a marca da compra sem resposta (#3697).
    it 'cancelou a antiga e a compra não saiu (timeout): aviso do link anterior, nota e antiga marcada' do
      nova = cotacao_nova
      antiga_responde({ 'statusPagamento' => '' })
      stub_request(:post, compras).to_timeout

      expect(ferramenta(params).call).to eq("#{anterior::TEXTO_CANCELADO_SEM_NOVA} #{falhas::TEXTO_INDISPONIVEL}")

      expect(notas).to include(nota('anterior_cancelado_sem_nova'))
      expect(cotacao.reload.proposta).to include({ 'codigo_carrinho' => 987_654, 'situacao' => 'cancelado' })
      expect(nova.reload.proposta.keys).to eq([Autonomia::Agents::Tools::Native::SeguroViagem::CompraSemResposta::CHAVE])
    end

    it 'cancelou a antiga e a seguradora recusou a compra (400): a nota da compra recusada cita o carrinho da antiga' do
      nova = cotacao_nova
      antiga_responde({ 'statusPagamento' => '' })
      stub_request(:post, compras).to_return(status: 400, body: { 'status' => 400, 'message' => 'Recusado' }.to_json)

      texto = ferramenta(params).call

      expect(texto).to start_with(anterior::TEXTO_CANCELADO_SEM_NOVA)
      expect(texto).to include(falhas::TEXTO_COMPRA_RECUSADA_COM_RESPOSTA)
      expect(notas).to include(nota('anterior_cancelado_sem_nova'),
                               I18n.t('autonomia.contratados.universal.notas.compra_recusada_com_anterior', carrinhos: '987654'))
      expect(cotacao.reload.proposta['situacao']).to eq('cancelado')
      expect(nova.reload.proposta).to be_nil
    end
  end

  # #3247: seguro pago não se refaz.
  describe 'proposta já paga' do
    let(:paga) do
      { 'chave' => 'x', 'codigo_do_plano' => 'P1', 'codigo_carrinho' => 987_654, 'link' => 'https://pagamento.exemplo.test/',
        'gerada_em' => Time.current.iso8601, 'pago_em' => '2026-11-24T10:00:00', 'voucher_enviado_em' => '2026-11-24T10:05:00' }
    end

    def cotacao_nova(pedido_mudado = {})
      pedido = cotacao.pedido.merge('universal' => { 'tipoTarifa' => 2 }).merge(pedido_mudado)
      Autonomia::Agents::CotacaoDeViagem.create!(account: account, conversation: conversa, agent: contratado,
                                                 id_cotacao: 'COT-TESTE-2', planos: cotacao.planos, pedido: pedido)
    end

    def sem_chamada_a_fora
      expect(a_request(:post, "#{base}/v1/Compras")).not_to have_been_made
      expect(Autonomia::Agents::Tools::Native::SeguroViagem::EnderecoDoCep).not_to have_received(:buscar)
    end

    it 'cotação com pago_em: recusa proposta_ja_paga, sem Universal, sem CEP e com a proposta intacta' do
      cotacao.update!(proposta: paga)
      expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar).with('proposta_ja_paga', anything)
      expect(ferramenta(params).call).to eq(described_class::TEXTO_JA_PAGO)
      sem_chamada_a_fora
      expect(cotacao.reload.proposta).to eq(paga)
    end

    it 'chave idêntica com o link vencido (> 23 h): recusa, sem carrinho novo' do
      cotacao.update!(proposta: paga.merge('gerada_em' => (23.hours + 1.minute).ago.iso8601))
      expect(ferramenta(params).call).to eq(described_class::TEXTO_JA_PAGO)
      sem_chamada_a_fora
      expect(cotacao.reload.proposta['pago_em']).to eq('2026-11-24T10:00:00')
    end

    it 'dado corrigido (outro e-mail) numa cotação paga: recusa, o pago_em fica' do
      cotacao.update!(proposta: paga)
      expect(ferramenta(params.merge('titular' => titular.merge('email' => 'fulano.novo@exemplo.test'))).call)
        .to eq(described_class::TEXTO_JA_PAGO)
      sem_chamada_a_fora
      expect(cotacao.reload.proposta['voucher_enviado_em']).to be_present
    end

    it 'cotação anterior paga + cotação nova da mesma viagem: recusa, sem Universal e sem CEP' do
      cotacao.update!(proposta: paga)
      nova = cotacao_nova('destinos' => ['PT'])
      expect(ferramenta(params).call).to eq(described_class::TEXTO_JA_PAGO)
      sem_chamada_a_fora
      expect(nova.reload.proposta).to be_nil
    end

    it 'a mesma viagem com outra ordem de idades e de destinos também é a mesma viagem' do
      cotacao.update!(proposta: paga, pedido: cotacao.pedido.merge('destinos' => %w[PT ES], 'idades' => [45, 10]))
      cotacao_nova('destinos' => %w[ES PT], 'idades' => [10, 45])
      expect(ferramenta(params).call).to eq(described_class::TEXTO_JA_PAGO)
      sem_chamada_a_fora
    end

    it 'cotação anterior paga + cotação nova de OUTRA viagem (outra data): gera normalmente' do
      cotacao.update!(proposta: paga)
      nova = cotacao_nova('data_saida' => '2027-03-02', 'data_retorno' => '2027-03-06')
      expect(JSON.parse(ferramenta(params).call)['link_de_pagamento']).to be_present
      expect(a_request(:post, "#{base}/v1/Compras")).to have_been_made.once
      expect(nova.reload.proposta['codigo_carrinho']).to be_present
      expect(cotacao.reload.proposta['pago_em']).to eq('2026-11-24T10:00:00')
    end

    it 'cotação anterior da mesma viagem SEM pago_em não impede' do
      cotacao.update!(proposta: paga.except('pago_em', 'voucher_enviado_em'))
      cotacao_nova
      expect(JSON.parse(ferramenta(params).call)['link_de_pagamento']).to be_present
    end

    it 'cotação paga de OUTRO agente na conversa não impede' do
      outro = Autonomia::Agents::Agent.create!(account: account, name: 'Outra', agent_type: 'sdr', instruction: 'retrato',
                                               config: { 'contratado' => { 'modelo' => 'seguro_viagem_universal' } })
      Autonomia::Agents::CotacaoDeViagem.create!(account: account, conversation: conversa, agent: outro, id_cotacao: 'o-1',
                                                 planos: [], pedido: cotacao.pedido, proposta: paga)
      expect(JSON.parse(ferramenta(params).call)['link_de_pagamento']).to be_present
    end

    # A varredura do pagamento grava `pago_em` entre a primeira conferência e o lock: o `with_lock` relê a cotação.
    it 'pago_em gravado depois da primeira conferência: a conferência sob o lock recusa, sem Universal' do
      gravada = false
      conferencia = Autonomia::Agents::Tools::Native::SeguroViagem::PropostaPaga
      allow(conferencia).to receive(:impedindo).and_wrap_original do |original, *argumentos|
        resultado = original.call(*argumentos)
        unless gravada
          gravada = true
          Autonomia::Agents::CotacaoDeViagem.where(id: cotacao.id).update_all(proposta: paga) # rubocop:disable Rails/SkipsModelValidations
        end
        resultado
      end
      expect(ferramenta(params).call).to eq(described_class::TEXTO_JA_PAGO)
      expect(a_request(:post, "#{base}/v1/Compras")).not_to have_been_made
      expect(cotacao.reload.proposta).to eq(paga)
    end
  end

  it 'repetição idêntica devolve o link guardado sem buscar o CEP (fonte de CEP fora)' do
    primeira = ferramenta(params).call
    expect(Autonomia::Agents::Tools::Native::SeguroViagem::EnderecoDoCep).not_to receive(:buscar)
    expect(ferramenta(params).call).to eq(primeira)
    expect(a_request(:post, "#{base}/v1/Compras")).to have_been_made.once
  end

  it 'a chave guardada não é o hash simples dos CPFs nem leva o segredo cru' do
    ferramenta(params).call
    chave = cotacao.reload.proposta['chave']
    expect(chave).not_to eq(Digest::SHA256.hexdigest([cotacao.id, 'P1', ['52998224725']].join('|')))
    expect(chave).not_to eq(OpenSSL::HMAC.hexdigest('SHA256', Rails.application.secret_key_base,
                                                    [cotacao.id, 'P1', ['52998224725']].join('|')))
    expect(chave.length).to eq(64)
  end

  it 'outro plano é outra proposta' do
    ferramenta(params).call
    ferramenta(params.merge('codigo_do_plano' => 'P2')).call
    expect(a_request(:post, "#{base}/v1/Compras")).to have_been_made.twice
    expect(cotacao.reload.proposta['codigo_do_plano']).to eq('P2')
  end

  it 'código inexistente recusa sem chamar a Universal' do
    expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar)
      .with('plano_inexistente', hash_including(faltando: ['codigo_do_plano']))
    ferramenta(params.merge('codigo_do_plano' => 'P9')).call
    expect(a_request(:post, "#{base}/v1/Compras")).not_to have_been_made
  end

  it 'plano sem preço guardado: recusa como inexistente, sem chamar a Universal' do
    sem_preco = cotacao.planos.map { |item| item['codigo'] == 'P1' ? item.merge('preco_total' => nil) : item }
    cotacao.update!(planos: sem_preco)
    expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar)
      .with('plano_inexistente', hash_including(faltando: ['codigo_do_plano']))
    ferramenta(params).call
    expect(a_request(:post, "#{base}/v1/Compras")).not_to have_been_made
  end

  it 'faixa mudou: recotar, registrado (não conta como escrita feita)' do
    expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar).with('recotar', hash_including(faltando: ['idades']))
    ferramenta(params_com_titular_nascido_em('1960-01-10')).call
    expect(a_request(:post, "#{base}/v1/Compras")).not_to have_been_made
  end

  it 'cotação de ontem: recotar' do
    cotacao.update!(created_at: 2.days.ago)
    expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar).with('recotar', anything)
    ferramenta(params).call
    expect(a_request(:post, "#{base}/v1/Compras")).not_to have_been_made
  end

  it 'sem cotação na conversa recusa' do
    Autonomia::Agents::CotacaoDeViagem.delete_all
    expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar).with('sem_cotacao', anything)
    ferramenta(params).call
    expect(a_request(:post, "#{base}/v1/Compras")).not_to have_been_made
  end

  it 'sem conversa não gera' do
    expect(ferramenta(params, entrega: nil).call).to include('proposta_sem_conversa')
    expect(a_request(:post, "#{base}/v1/Compras")).not_to have_been_made
  end

  it 'CPF inválido recusa com o campo, sem chamar a Universal' do
    expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar)
      .with('pedido_invalido', hash_including(faltando: ['titular.cpf']))
    ferramenta(params.merge('titular' => titular.merge('cpf' => '5299822472'))).call
    expect(a_request(:post, "#{base}/v1/Compras")).not_to have_been_made
  end

  it 'viajantes a mais que os da cotação: recusa a quantidade' do
    outro = { 'nome_completo' => 'Ciclana de Teste', 'cpf' => '111.444.777-35', 'data_nascimento' => '2014-07-01' }
    expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar).with('quantidade_de_viajantes', anything)
    ferramenta(params.merge('demais_viajantes' => [outro])).call
    expect(a_request(:post, "#{base}/v1/Compras")).not_to have_been_made
  end

  it 'endereço que não sai pelo CEP: recusa sem afirmar CEP errado' do
    allow(Autonomia::Agents::Tools::Native::SeguroViagem::EnderecoDoCep).to receive(:buscar).and_return(nil)
    expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar)
      .with('cep_nao_encontrado', hash_including(faltando: ['titular.cep']))
    expect(ferramenta(params).call).to include('Confirme o CEP')
    expect(a_request(:post, "#{base}/v1/Compras")).not_to have_been_made
  end

  [ActiveRecord::LockWaitTimeout, ActiveRecord::QueryCanceled].each do |estouro|
    it "espera do lock estourada (#{estouro.name.demodulize}): recusa nomeada, sem POST" do
      allow(Autonomia::Agents::CotacaoDeViagem).to receive(:ultima_da_conversa).and_return(cotacao)
      allow(cotacao).to receive(:lock!).and_raise(estouro)
      expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar).with('proposta_em_andamento', anything)
      expect(ferramenta(params).call).to eq(described_class::TEXTO_EM_ANDAMENTO)
      expect(a_request(:post, "#{base}/v1/Compras")).not_to have_been_made
      expect(cotacao.reload.proposta).to be_nil
    end
  end

  it 'tempo do banco estourado depois de travar (já na compra) não vira proposta_em_andamento' do
    allow(Autonomia::Agents::CotacaoDeViagem).to receive(:ultima_da_conversa).and_return(cotacao)
    allow(cotacao).to receive(:update!).and_raise(ActiveRecord::QueryCanceled)
    expect(Autonomia::Agents::Tools::Recusa).not_to receive(:registrar).with('proposta_em_andamento', anything)
    expect { ferramenta(params).call }.to raise_error(ActiveRecord::QueryCanceled)
  end

  it 'CEP único sem logradouro e bairro: a compra sai com eles nulos (R17)' do
    allow(Autonomia::Agents::Tools::Native::SeguroViagem::EnderecoDoCep).to receive(:buscar)
      .and_return('cep' => '01310100', 'cidade' => 'São Paulo', 'uf' => 'SP')
    ferramenta(params).call
    sem_rua = lambda do |requisicao|
      titular = JSON.parse(requisicao.body)['DadosTitular']
      titular['Endereco'].nil? && titular['Bairro'].nil? && titular['Cidade'] == 'São Paulo'
    end
    expect(a_request(:post, "#{base}/v1/Compras").with(&sem_rua)).to have_been_made.once
  end

  it 'compra com carrinho e sem urlVoucher: passa pelas falhas (sem link), não monta link pelo número (#3244)' do
    stub_request(:post, "#{base}/v1/Compras").to_return(status: 200, body: { codigoCarrinho: 987_654 }.to_json)
    expect(Autonomia::Agents::Tools::Native::SeguroViagem::Falhas).to receive(:sem_link)
      .with(acao: 'gerar_proposta_seguro_viagem', agent: contratado, conversation: conversa).and_call_original
    ferramenta(params).call
    expect(cotacao.reload.proposta).to be_nil
  end

  # #3265: o 400 da compra vem depois do resumo confirmado: não é "corrija o dado" por padrão, e a equipe fica sabendo.
  it 'a seguradora recusa a compra (400): nota à equipe, texto sem mandar corrigir dado, nada guardado' do
    falhas = Autonomia::Agents::Tools::Native::SeguroViagem::Falhas
    stub_request(:post, "#{base}/v1/Compras").to_return(status: 400, body: file_fixture('../universal/compras_400.json').read)
    expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar).with('compra_recusada', anything)

    texto = ferramenta(params).call

    expect(texto).to start_with(falhas::TEXTO_COMPRA_RECUSADA_COM_RESPOSTA)
    expect(texto).to include(Autonomia::Agents::Tools::Recusa::AVISO_DE_DADO_EXTERNO, 'incompatível com a tarifa do produto')
    expect(texto).not_to include(falhas::TEXTO_INVALIDO, 'Corrija')
    notas = conversa.messages.where(private: true).pluck(:content)
    expect(notas).to eq([I18n.t('autonomia.contratados.universal.notas.compra_recusada')])
    expect(notas.join).not_to include('tarifa', 'Fulano', '52998224725')
    expect(cotacao.reload.proposta).to be_nil
  end

  it 'proposta guardada não tem dado pessoal' do
    ferramenta(params).call
    expect(cotacao.reload.proposta.to_json).not_to include('52998224725', 'Fulano', '@')
  end

  it 'o log não leva dado pessoal (debug, info, warn e error; texto e bloco)' do
    linhas = []
    %i[debug info warn error].each do |nivel|
      allow(Rails.logger).to receive(nivel).and_wrap_original do |_original, *args, &bloco|
        linhas.concat(args.map(&:to_s))
        linhas << bloco&.call.to_s
        true
      end
    end
    ferramenta(params).call
    pessoais = ['52998224725', 'Fulano', 'fulano@exemplo.test', '987654321', 'Beltrana', '11912345678']
    expect(linhas.join("\n")).not_to include(*pessoais)
  end

  # #3697: a compra chegou à Universal e a resposta não voltou em 40 s. O carrinho pode existir sem que o número dele
  # chegasse aqui; a venda não pode travar esperando a equipe descobrir por quê.
  describe 'compra sem resposta (40 s)' do
    def compras = "#{base}/v1/Compras"
    def falhas = Autonomia::Agents::Tools::Native::SeguroViagem::Falhas
    def sem_resposta = Autonomia::Agents::Tools::Native::SeguroViagem::CompraSemResposta
    def notas = conversa.messages.where(private: true).pluck(:content)
    def recusa = { status: 400, body: { 'status' => 400, 'message' => 'Já consta um voucher para essa viagem' }.to_json }
    def compra_ok = { status: 200, body: file_fixture('../universal/compras_ok.json').read }
    def marca = cotacao.reload.proposta.to_h[sem_resposta::CHAVE]

    def estoura_e_depois(*respostas)
      stub_request(:post, compras).to_raise(Net::ReadTimeout).then.to_return(*respostas)
    end

    it 'a leitura de 40 s estoura: a tentativa fica marcada na cotação, sem dado pessoal, e o modelo tenta uma vez de novo' do
      stub_request(:post, compras).to_raise(Net::ReadTimeout)

      expect(ferramenta(params).call).to eq(falhas::TEXTO_INDISPONIVEL)

      expect(marca).to include('codigo_do_plano' => 'P1', 'tentada_em' => Time.current.iso8601)
      expect(marca['chave']).to be_present
      expect(cotacao.proposta).not_to include('link', 'codigo_carrinho')
      expect(cotacao.proposta.to_json).not_to include('52998224725', 'Fulano', '@', 'Beltrana')
    end

    it 'a Universal não tinha criado o carrinho: a nova tentativa compra e a venda segue sozinha' do
      estoura_e_depois(compra_ok)
      ferramenta(params).call

      saida = JSON.parse(ferramenta(params).call)

      expect(saida['link_de_pagamento']).to eq('https://pagamento.universal-assistance.com/?IdCarrinho=c2VtLWRhZG8tcmVhbA==')
      expect(cotacao.reload.proposta).not_to have_key(sem_resposta::CHAVE)
      expect(a_request(:post, compras)).to have_been_made.twice
    end

    it 'a Universal segura o carrinho e recusa: a equipe sabe o que fazer, o modelo não passa a conversa nem pede dado' do
      estoura_e_depois(recusa)
      ferramenta(params).call
      expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar).with('compra_sem_resposta_presa', anything)

      texto = ferramenta(params).call

      expect(texto).to eq(sem_resposta::TEXTO_PRESA)
      expect(texto).not_to include('Passe a conversa para a equipe agora', 'Já consta')
      presa = notas.find { |nota| nota.include?('02/02/2027') }
      expect(presa).to include('06/02/2027', '24/11/2026')
      expect(notas.join).not_to include(I18n.t('autonomia.contratados.universal.notas.compra_recusada'), 'Já consta', 'Fulano',
                                        '52998224725')
    end

    it 'depois que a equipe cancela o carrinho, o pedido seguinte com os mesmos dados compra sem pedir nada de novo' do
      estoura_e_depois(recusa, compra_ok)
      ferramenta(params).call
      ferramenta(params).call

      saida = JSON.parse(ferramenta(params).call)

      expect(saida['numero_do_carrinho']).to eq(987_654)
      expect(cotacao.reload.proposta).to include('codigo_carrinho' => 987_654).and(satisfy { |p| !p.key?(sem_resposta::CHAVE) })
    end

    it 'a recusa repetida na mesma tentativa não duplica a nota' do
      estoura_e_depois(recusa)
      ferramenta(params).call
      2.times { ferramenta(params).call }

      expect(notas.count { |nota| nota.include?('02/02/2027') }).to eq(1)
    end

    it 'a marca de outra cotação da mesma viagem também vale (o cliente cotou de novo)' do
      stub_request(:post, compras).to_raise(Net::ReadTimeout)
      ferramenta(params).call
      Autonomia::Agents::CotacaoDeViagem.create!(account: account, conversation: conversa, agent: contratado,
                                                 id_cotacao: 'COT-TESTE-2', planos: cotacao.planos, pedido: cotacao.pedido)
      stub_request(:post, compras).to_return(recusa)

      expect(ferramenta(params).call).to eq(sem_resposta::TEXTO_PRESA)
    end

    it 'a marca de outra cotação vencida por uma compra que saiu depois não vale (a recusa é outra coisa)' do
      stub_request(:post, compras).to_raise(Net::ReadTimeout)
      ferramenta(params).call
      travel 1.minute
      Autonomia::Agents::CotacaoDeViagem.create!(account: account, conversation: conversa, agent: contratado,
                                                 id_cotacao: 'COT-TESTE-2', planos: cotacao.planos, pedido: cotacao.pedido,
                                                 proposta: { 'chave' => 'outra', 'codigo_do_plano' => 'P1', 'codigo_carrinho' => 987_654,
                                                             'link' => 'https://pagamento.universal-assistance.com/?IdCarrinho=YQ==',
                                                             'gerada_em' => Time.current.iso8601 })
      stub_request(:post, compras).to_return(recusa)

      expect(ferramenta(params).call).to include(falhas::TEXTO_COMPRA_RECUSADA_COM_RESPOSTA)
    end

    it 'passadas 24 h, a recusa volta a ser a recusa de sempre' do
      stub_request(:post, compras).to_raise(Net::ReadTimeout)
      ferramenta(params).call
      vencida = marca.merge('tentada_em' => 25.hours.ago.iso8601)
      cotacao.update!(proposta: cotacao.reload.proposta.merge(sem_resposta::CHAVE => vencida))
      stub_request(:post, compras).to_return(recusa)

      expect(ferramenta(params).call).to start_with(falhas::TEXTO_COMPRA_RECUSADA_COM_RESPOSTA)
    end

    # #3971: o TLS também falha na leitura, com a compra já entregue. Antes, isso contava como "nem chegou".
    it 'a Universal corta o TLS depois de receber a compra: a tentativa fica marcada e a recusa seguinte é o carrinho preso' do
      stub_request(:post, compras).to_raise(OpenSSL::SSL::SSLError).then.to_return(recusa)

      expect(ferramenta(params).call).to eq(falhas::TEXTO_INDISPONIVEL)
      expect(marca).to include('codigo_do_plano' => 'P1')
      expect(ferramenta(params).call).to eq(sem_resposta::TEXTO_PRESA)
    end

    # A única chamada HTTP deste caminho é a compra: não há carrinho anterior, e o CEP é simulado.
    it 'a conexão que nem abriu não deixa marca' do
      allow(Net::HTTP).to receive(:new).and_wrap_original do |original, *args|
        original.call(*args).tap { |http| allow(http).to receive(:start).and_raise(OpenSSL::SSL::SSLError) }
      end

      expect(ferramenta(params).call).to eq(falhas::TEXTO_INDISPONIVEL)
      expect(cotacao.reload.proposta).to be_nil
      expect(a_request(:post, compras)).not_to have_been_made
    end
  end
end
