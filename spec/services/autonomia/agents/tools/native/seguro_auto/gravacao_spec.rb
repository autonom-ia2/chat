require 'rails_helper'

# #3273 (T11, correção 1): a gravação anual de um plano na Justos e o PDF da cotação logo depois, com a rede fora de
# transação e a escrita por compare-and-set na gravação. Só WebMock, a fixture anonimizada do PUT e um PDF fictício:
# nenhum exemplo chama a Justos.
RSpec.describe Autonomia::Agents::Tools::Native::SeguroAuto::Gravacao do
  let(:api) { 'https://api.justos.com.br' }
  let(:token_url) { 'https://parceiro.exemplo.test/token' }
  let(:pdf_url) { 'https://pdf.exemplo.test/cotacao' }
  let(:quote_id) { '00000000-0000-4000-8000-000000000001' }
  let(:coverages_url) { "#{api}/brokers/quote/#{quote_id}/coverages" }
  let(:pdf) { "%PDF-1.7\n#{'conteudo ' * 10}".b }
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account, inbox: create(:inbox, account: account)) }
  let(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Justos', agent_type: 'sdr', instruction: 'retrato',
                                     config: { 'contratado' => { 'modelo' => 'seguro_auto_justos' } })
  end
  let(:selecao_completo) { { 'roubo-e-furto' => 'theft-total-loss', 'colisao-e-desastres-naturais' => 'franquia-10' } }
  let(:selecao_roubo) { { 'roubo-e-furto' => 'theft-total-loss' } }
  let(:cotacao) do
    Autonomia::Agents::CotacaoDeAuto.create!(
      account: account, conversation: conversation, agent: agent, quote_id: quote_id, chave_do_pedido: 'chave-teste',
      planos: [{ 'chave' => 'completo', 'nome' => 'Completo', 'selecao' => selecao_completo },
               { 'chave' => 'roubo_e_furto', 'nome' => 'Roubo e Furto', 'selecao' => selecao_roubo }]
    )
  end
  let(:cliente) { Autonomia::Seguradoras::Justos::Cliente.new(broker_id: 'corretora-teste', cnpj: '12.345.678/0001-90') }
  let(:ordem) { [] }

  around do |exemplo|
    with_modified_env(JUSTOS_TOKEN_URL: token_url, JUSTOS_PDF_COTACAO_URL: pdf_url, JUSTOS_ISS: nil, JUSTOS_API_URL: nil) do
      exemplo.run
    end
  end

  before do
    stub_request(:get, token_url).with(query: { 'iss' => 'hub2you' }).to_return(status: 200, body: { 'token' => 'jwt-teste' }.to_json)
    stub_request(:post, "#{api}/brokers/auth/api-token").to_return(status: 200, body: { 'token' => 'bearer-teste' }.to_json)
  end

  # `durante`: o que acontece no banco enquanto o PUT está na rede (outra gravação, para o conflito).
  def stub_put(selecao, durante: nil)
    stub_request(:put, coverages_url).with(body: { 'coverages_selected' => selecao, 'policy_type' => 'annual' })
                                     .to_return do
      ordem << [:put, ActiveRecord::Base.connection.open_transactions]
      durante&.call
      { status: 200, body: file_fixture('justos/put_coverages_annual.json').read }
    end
  end

  def stub_pdf(**resposta)
    stub_request(:get, pdf_url).with(query: { 'id' => quote_id }).to_return do
      ordem << [:pdf, ActiveRecord::Base.connection.open_transactions]
      { status: 200, body: pdf, headers: { 'Content-Type' => 'application/pdf' } }.merge(resposta)
    end
  end

  def gravar(chave_do_plano: 'completo', com_pdf: true, registro: cotacao)
    described_class.gravar!(cliente: cliente, cotacao: registro, chave_do_plano: chave_do_plano, com_pdf: com_pdf)
  end

  it 'PUT sempre com policy_type annual antes do PDF' do
    put = stub_put(selecao_completo)
    stub_pdf

    resultado = gravar

    expect(put).to have_been_requested.once
    expect(ordem.map(&:first)).to eq(%i[put pdf])
    expect(resultado).to include(gravado: true, pdf: true)
  end

  it 'a rede fica fora de transação: o PUT e o PDF rodam sem transação aberta pela gravação' do
    stub_put(selecao_completo)
    stub_pdf
    sem_gravacao = ActiveRecord::Base.connection.open_transactions

    gravar

    expect(ordem.map(&:last)).to eq([sem_gravacao, sem_gravacao])
  end

  it 'gravacao sobe a cada PUT, e o PDF guardado aponta a gravação dele' do
    stub_put(selecao_completo)
    stub_put(selecao_roubo)
    stub_pdf

    primeira = gravar[:cotacao]
    segunda = gravar(chave_do_plano: 'roubo_e_furto')[:cotacao]

    expect(primeira.gravado['gravacao']).to eq(1)
    expect(segunda.gravado).to include('chave' => 'roubo_e_furto', 'selecao' => selecao_roubo, 'gravacao' => 2)
    expect(segunda.pdf['gravacao']).to eq(2)
    expect(cotacao.reload.gravado['gravacao']).to eq(2)
  end

  it 'PDF guardado é o do plano recém-gravado: os bytes do GET depois do PUT, com a finalidade da entrega' do
    stub_put(selecao_roubo)
    stub_pdf

    gravada = gravar(chave_do_plano: 'roubo_e_furto')[:cotacao]
    blob = ActiveStorage::Blob.find(gravada.pdf['blob_id'])

    expect(gravada.gravado['chave']).to eq('roubo_e_furto')
    expect(blob.download).to eq(pdf)
    expect(blob.content_type).to eq('application/pdf')
    expect(blob.filename.to_s).to eq('cotacao-seguro-auto.pdf')
    expect(blob.metadata).to include('autonomia_finalidade' => 'cotacao_auto_do_turno')
    expect(blob.metadata).not_to have_key('autonomia_tool_run_id')
  end

  it 'PDF falhou: pdf false e gravado true; o pdf guardado não muda e o log leva só ids e o código' do
    stub_put(selecao_completo)
    stub_pdf(status: 500, body: 'erro')
    avisos = []
    allow(Rails.logger).to receive(:warn) { |linha| avisos << linha }

    resultado = gravar

    expect(resultado).to include(gravado: true, pdf: false)
    expect(resultado[:cotacao].gravado['gravacao']).to eq(1)
    expect(cotacao.reload.pdf).to eq({})
    linha = avisos.find { |texto| texto.include?('pdf_nao_saiu') }
    expect(linha).to include("cotacao=#{cotacao.id}", 'codigo=indisponivel')
    expect(linha).not_to include(quote_id)
  end

  it 'erro no PUT sobe, nada é gravado e o PDF não é pedido' do
    stub_request(:put, coverages_url).to_return(status: 422, body: { 'message' => 'cobertura inválida' }.to_json)
    pdf_pedido = stub_pdf

    expect { gravar }.to raise_error(Autonomia::Seguradoras::Justos::Cliente::Erro) { |erro| expect(erro.codigo).to eq('pedido_invalido') }
    expect(cotacao.reload.gravado).to eq({})
    expect(pdf_pedido).not_to have_been_requested
  end

  it 'sem PDF (antes do convert): só o PUT anual' do
    stub_put(selecao_completo)
    pdf_pedido = stub_pdf

    expect(gravar(com_pdf: false)).to include(gravado: true, pdf: false)
    expect(pdf_pedido).not_to have_been_requested
  end

  # R-T11-2: cotar g1 e escolher g2 no mesmo turno, com o PDF de g2 falhando: o PDF de g1 não vale mais.
  it 'gravação sem PDF novo esvazia o PDF anterior' do
    stub_put(selecao_completo)
    stub_put(selecao_roubo)
    stub_request(:get, pdf_url).with(query: { 'id' => quote_id })
                               .to_return({ status: 200, body: pdf, headers: { 'Content-Type' => 'application/pdf' } }, { status: 500, body: 'erro' })

    expect(gravar[:cotacao].pdf['gravacao']).to eq(1)
    segunda = gravar(chave_do_plano: 'roubo_e_furto')

    expect(segunda).to include(gravado: true, pdf: false)
    expect(segunda[:cotacao].gravado).to include('chave' => 'roubo_e_furto', 'gravacao' => 2)
    expect(cotacao.reload.pdf).to eq({})
  end

  it 'outra gravação entrou enquanto o PUT estava na rede: nada vale, o PDF baixado é apagado e a escrita é indisponível' do
    outra = -> { Autonomia::Agents::CotacaoDeAuto.find(cotacao.id).update!(gravado: { 'chave' => 'roubo_e_furto', 'gravacao' => 5 }) }
    stub_put(selecao_completo, durante: outra)
    stub_pdf

    expect { gravar }.to raise_error(Autonomia::Seguradoras::Justos::Cliente::Erro) { |erro| expect(erro.codigo).to eq('indisponivel') }
    expect(cotacao.reload.gravado).to include('gravacao' => 6, 'incerto' => true)
    expect(cotacao.gravado).not_to have_key('chave')
    expect(cotacao.pdf).to eq({})
    expect(ActiveStorage::PurgeJob).to have_been_enqueued.once
  end

  it 'o lock curto não veio a tempo: indisponível, nada gravado e o PDF baixado vai para a limpeza' do
    stub_put(selecao_completo)
    stub_pdf
    travas = 0
    allow(Autonomia::Agents::Tools::Native::SeguroAuto::TravaDaProposta).to receive(:com_cotacao).and_wrap_original do |original, *args, &bloco|
      travas += 1
      raise ActiveRecord::LockWaitTimeout if travas > 1

      original.call(*args, &bloco)
    end

    expect { gravar }.to raise_error(Autonomia::Seguradoras::Justos::Cliente::Erro) { |erro| expect(erro.codigo).to eq('indisponivel') }
    expect(cotacao.reload.gravado.except('gravando')).to eq({})
    expect(ActiveStorage::PurgeJob).to have_been_enqueued.once
  end

  it 'a subida do arquivo falhou: a linha do blob vai para a limpeza, e o plano segue gravado sem PDF' do
    stub_put(selecao_completo)
    stub_pdf
    allow(ActiveStorage::Blob).to receive(:build_after_unfurling).and_wrap_original do |original, **kwargs|
      original.call(**kwargs).tap { |blob| allow(blob).to receive(:upload_without_unfurling).and_raise(ActiveStorage::IntegrityError) }
    end

    expect(gravar).to include(gravado: true, pdf: false)
    expect(cotacao.reload.pdf).to eq({})
    expect(ActiveStorage::PurgeJob).to have_been_enqueued.once
  end

  # Correção 2 (R2): escolher (com PDF) e gerar a proposta (sem PDF) do MESMO plano no mesmo turno: o PDF não some calado.
  it 'gravação sem pedido de PDF do mesmo plano mantém o PDF da base, com a gravação nova' do
    stub_put(selecao_completo)
    stub_pdf

    primeira = gravar[:cotacao]
    segunda = gravar(com_pdf: false)

    expect(segunda).to include(gravado: true, pdf: true)
    expect(segunda[:cotacao].gravado['gravacao']).to eq(2)
    expect(cotacao.reload.pdf).to eq('blob_id' => primeira.pdf['blob_id'], 'gravacao' => 2)
  end

  it 'gravação sem pedido de PDF de outro plano: o PDF da base não vale mais' do
    stub_put(selecao_completo)
    stub_put(selecao_roubo)
    stub_pdf

    gravar
    segunda = gravar(chave_do_plano: 'roubo_e_furto', com_pdf: false)

    expect(segunda).to include(gravado: true, pdf: false)
    expect(cotacao.reload.pdf).to eq({})
  end

  it 'chamada dentro de uma transação: ArgumentError antes de qualquer rede' do
    put = stub_put(selecao_completo)

    expect { Autonomia::Agents::CotacaoDeAuto.transaction { gravar } }.to raise_error(ArgumentError)
    expect(put).not_to have_been_requested
  end

  it 'erro de banco ao salvar a linha do blob sobe (C9), sem PDF guardado' do
    stub_put(selecao_completo)
    stub_pdf
    allow(ActiveStorage::Blob).to receive(:build_after_unfurling).and_wrap_original do |original, **kwargs|
      original.call(**kwargs).tap { |blob| allow(blob).to receive(:save!).and_raise(ActiveRecord::StatementInvalid, 'falha fictícia') }
    end

    expect { gravar }.to raise_error(ActiveRecord::StatementInvalid)
    expect(cotacao.reload.pdf).to eq({})
  end

  it 'trava uma cópia lida do banco: a cotação suja de quem chama não levanta e não é a devolvida' do
    stub_put(selecao_completo)
    stub_pdf
    suja = cotacao.tap { |registro| registro.expira_em = 1.hour.from_now }

    resultado = gravar(registro: suja)

    expect(resultado[:cotacao]).not_to equal(suja)
    expect(resultado[:cotacao].id).to eq(suja.id)
  end

  describe 'a reserva de gravação sob a trava da proposta (T14 correção 2)' do
    impedida = Autonomia::Agents::Tools::Native::SeguroAuto::ReservaDaGravacao::Impedida

    def com_gravando(dono, tentada_em)
      cotacao.update!(gravado: { 'gravacao' => 1, 'chave' => 'completo', 'selecao' => selecao_completo,
                                 'gravando' => { 'dono' => dono, 'tentada_em' => tentada_em.iso8601 } })
    end

    it 'a reserva fica commitada durante o PUT e sai com a escrita' do
      durante_o_put = nil
      stub_put(selecao_completo, durante: -> { durante_o_put = Autonomia::Agents::CotacaoDeAuto.find(cotacao.id).gravado['gravando'] })
      stub_pdf

      resultado = gravar

      expect(durante_o_put).to include('dono' => be_present, 'tentada_em' => be_present)
      expect(resultado[:cotacao].gravado).not_to have_key('gravando')
      expect(cotacao.reload.gravado).not_to have_key('gravando')
    end

    it 'reserva recente de outra chamada (um PUT desta cotação na rede): indisponível, sem PUT, a reserva dela fica' do
      put = stub_put(selecao_roubo)
      com_gravando('outra-chamada', 10.seconds.ago)

      expect { gravar(chave_do_plano: 'roubo_e_furto') }.to raise_error(Autonomia::Seguradoras::Justos::Cliente::Erro) do |erro|
        expect(erro.codigo).to eq('indisponivel')
      end
      expect(put).not_to have_been_requested
      expect(cotacao.reload.gravado.dig('gravando', 'dono')).to eq('outra-chamada')
    end

    it 'reserva mais velha que EM_CURSO é abandonada: substituída, o PUT sai e a gravação vale' do
      put = stub_put(selecao_roubo)
      stub_pdf
      com_gravando('outra-chamada', (Autonomia::Agents::Tools::Native::SeguroAuto::PropostaNoMesmoCarro::EM_CURSO + 1.second).ago)

      resultado = gravar(chave_do_plano: 'roubo_e_furto')

      expect(put).to have_been_requested.once
      expect(resultado[:cotacao].gravado).to include('chave' => 'roubo_e_furto', 'gravacao' => 2)
      expect(cotacao.reload.gravado).not_to have_key('gravando')
    end

    it 'o dono substituído que chega à escrita: conflito, indisponível, e a reserva do dono novo fica' do
      novo_dono = lambda do
        linha = Autonomia::Agents::CotacaoDeAuto.find(cotacao.id)
        linha.update!(gravado: linha.gravado.merge('gravando' => { 'dono' => 'dono-novo', 'tentada_em' => Time.current.iso8601 }))
      end
      stub_put(selecao_completo, durante: novo_dono)

      expect { gravar(com_pdf: false) }.to raise_error(Autonomia::Seguradoras::Justos::Cliente::Erro) do |erro|
        expect(erro.codigo).to eq('indisponivel')
      end
      expect(cotacao.reload.gravado).to include('incerto' => true, 'gravacao' => 1)
      expect(cotacao.gravado.dig('gravando', 'dono')).to eq('dono-novo')
    end

    it 'exceção no PUT que não é do cliente: sobe, e a reserva sai (ensure)' do
      allow(cliente).to receive(:gravar_anual).and_raise(RuntimeError, 'falha fictícia')

      expect { gravar }.to raise_error(RuntimeError, 'falha fictícia')
      expect(cotacao.reload.gravado).to eq({})
    end

    it 'o banco falha ao soltar a reserva: o erro original do PUT é o que sobe (T14 correção 3)' do
      allow(cliente).to receive(:gravar_anual).and_raise(RuntimeError, 'falha fictícia')
      travas = 0
      allow(Autonomia::Agents::Tools::Native::SeguroAuto::TravaDaProposta).to receive(:com_cotacao).and_wrap_original do |original, *args, &bloco|
        travas += 1
        raise ActiveRecord::ConnectionNotEstablished, 'banco fora' if travas > 1

        original.call(*args, &bloco)
      end

      expect { gravar }.to raise_error(RuntimeError, 'falha fictícia')
      expect(cotacao.reload.gravado).to have_key('gravando')
    end

    it 'a proposta deste carro impede o PUT antes da rede: Impedida, sem reserva' do
      put = stub_put(selecao_completo)
      cotacao.update!(proposta: { 'chave' => 'k', 'estado' => 'gerada', 'plano' => 'completo' })

      expect { gravar }.to raise_error(impedida) { |erro| expect(erro.com_proposta.id).to eq(cotacao.id) }
      expect(put).not_to have_been_requested
      expect(cotacao.reload.gravado).to eq({})
    end

    it 'a reserva da própria proposta (a chave dela, reservada) deixa o PUT sair; outra chave não' do
      put = stub_put(selecao_completo)
      cotacao.update!(proposta: { 'chave' => 'k', 'estado' => 'reservada', 'tentada_em' => Time.current.iso8601 })
      chamar = lambda do |chave|
        described_class.gravar!(cliente: cliente, cotacao: cotacao, chave_do_plano: 'completo', com_pdf: false, reserva_da_proposta: chave)
      end

      expect { chamar.call('outra') }.to raise_error(impedida)
      expect(chamar.call('k')).to include(gravado: true)
      expect(put).to have_been_requested.once
    end
  end

  it 'plano que não existe na cotação é erro de programação, sem chamar a Justos' do
    expect { gravar(chave_do_plano: 'ajuste_9') }.to raise_error(ArgumentError)
    expect(a_request(:put, coverages_url)).not_to have_been_made
  end
end
