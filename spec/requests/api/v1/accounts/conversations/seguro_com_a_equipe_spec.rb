require 'rails_helper'

# #4148 — a equipe resolve o que faltou para o agente falar do seguro, e ele volta com a resposta. O motivo é anotado pela consulta de
# verdade do agente; só a IA é dublada. Os dados são fictícios.
RSpec.describe 'O seguro com a equipe', :aggregate_failures, type: :request do
  include ActiveJob::TestHelper

  let(:account) do
    com_a_carteira!(conta_da_fase2).tap do |conta|
      conta.enable_features!(Autonomia::Agents::Tools::Native::SegurosDoCliente::FLAG)
      Carteira::Leitor::Liberado.ligar!(conta)
    end
  end
  let(:ana) { create(:user, account: account, role: :agent, name: 'Ana Exemplo') }
  let(:agent) { ligar_o_seguro_no!(criar_principal(account)) }
  let(:canal) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:vinculo) do
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: canal.inbox, account: account, agent_bot: create(:agent_bot, account: account))
  end
  let(:marcela) { create(:contact, account: account, name: 'Marcela Exemplo', phone_number: '+5511900000031') }
  let(:conversa) do
    create(:conversation, account: account, inbox: canal.inbox, contact: marcela, assignee: nil,
                          contact_inbox: create(:contact_inbox, contact: marcela, inbox: canal.inbox, source_id: '5511900000031'))
  end
  let!(:pergunta) do
    create(:message, account: account, conversation: conversa, inbox: canal.inbox, message_type: :incoming, content: 'Meu seguro vence quando?')
  end
  let(:cpf) { '10020030088' }
  let(:base) { "/api/v1/accounts/#{account.id}/conversations/#{conversa.display_id}/seguro_com_a_equipe" }
  let(:notas) { [] }
  let(:pedidos) { [] }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', AI_AGENT_MEDIA: 'false', AI_HUMANIZE_DELIVERY: 'false') { example.run }
  end

  before do
    create(:inbox_member, inbox: canal.inbox, user: ana)
    conversa.update!(ai_assignee: vinculo.agent_bot)
    a_ia_responde('Vale até março.')
  end

  # desfecho: o que o modelo declara que a fala faz (Operate::DesfechoDaVolta).
  # O bloco: o que ele faz no turno, antes de falar.
  def a_ia_responde(texto, desfecho: 'respondeu')
    resposta = Autonomia::Agents::AnswerResult.new(reply: texto, confidence: 0.9, handoff: { should: false, reason: nil }, used_knowledge: [],
                                                   answered_from_knowledge: false)
    allow(Autonomia::Agents::Answerer).to receive(:new) do |**opcoes|
      pedidos << opcoes
      notas << opcoes[:contexto_do_turno]
      opcoes[:delivery].volta&.ler('desfecho_da_volta' => desfecho)
      yield opcoes if block_given?
      instance_double(Autonomia::Agents::Answerer, answer: resposta)
    end
  end

  # O agente consulta, não consegue, e a conversa vai para a Ana.
  def o_agente_passou!(**params)
    situacao = consultar(**params)
    conversa.reload.update!(assignee: ana, ai_assignee: nil)
    situacao
  end

  def consultar(**params)
    delivery = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: vinculo, origin_message_id: pergunta.id)
    ferramenta = Autonomia::Agents::Tools::Native::SegurosDoCliente.new(agent: agent, params: params.stringify_keys, delivery: delivery)
    JSON.parse(ferramenta.call)['situacao']
  end

  def faixa(quem: ana)
    get base, headers: quem.create_new_auth_token
    response.parsed_body['seguroComAEquipe']
  end

  def tocar(acao, evento: faixa['evento'], **corpo)
    com_arquivo = corpo.key?(:arquivo)
    post base, params: { acao: acao, evento: evento, **corpo }, headers: ana.create_new_auth_token, as: (:json unless com_arquivo)
    response.parsed_body['seguroComAEquipe']
  end

  # O prazo do "Desfazer" passou.
  def o_agente_volta! = Carteira::ComAEquipeJob.new.perform(Carteira::ComAEquipe.ultimo(conversa).id)

  def falas = conversa.messages.reload.where(sender_type: 'AgentBot', private: false).pluck(:content)

  def registros = Carteira::ComAEquipe.registros(conversa)

  def na_duvida(apolice)
    apolice.eventos.create!(tipo: 'chegou_planilha', quando: Time.current, valores: { Carteira::SoPeloEmail::CHAVE => true })
    apolice
  end

  def do_marido
    joao = create(:contact, account: account, name: 'João Exemplo')
    criar_apolice(joao, dono_documento: cpf, bem: 'Carro Exemplo 2022')
  end

  describe 'quem é este cliente?' do
    it 'escolhido, o número passa a ver o seguro e o agente responde a pergunta parada, uma vez' do
      apolice = do_marido
      expect(o_agente_passou!).to eq('precisa_confirmar')
      expect(faixa).to include('motivo' => 'QUEM', 'estado' => 'pedindo', 'seguro' => nil, 'podeGuardar' => true)

      post "#{base}/clientes", params: { termo: 'João' }, headers: ana.create_new_auth_token, as: :json
      cliente = response.parsed_body['clientes'].sole
      expect(cliente).to include('id' => "pessoa:#{apolice.contact_id}", 'nome' => 'João Exemplo', 'faltaDocumento' => false,
                                 'finalDoDocumento' => cpf.last(4))
      expect(response.body).not_to include(cpf)

      expect(tocar('cliente', cliente: cliente['id'])).to include('estado' => 'pronto', 'podeDesfazer' => true)
      expect(Carteira::Confirmacao.count).to eq(0)

      2.times { o_agente_volta! }
      expect(falas).to eq(['Vale até março.'])
      expect(notas.sole).to include('foi resolvido')
      # No lugar da fala do cliente, o aviso seria recusado como se ele tentasse se passar pelo sistema.
      expect(pedidos.sole[:query]).to eq(Autonomia::Agents::Operate::VoltaDoSeguro::NO_LUGAR_DA_FALA)
      expect(Array(pedidos.sole[:retrieval_query]).join).to include('Meu seguro vence quando?')
      expect(Carteira::ClienteDoNumero.new(account, conversa.contact_inbox).seguros).to contain_exactly(apolice)
      expect(conversa.reload).to have_attributes(assignee: nil, ai_assignee: vinculo.agent_bot)
      expect(faixa).to be_nil
      expect(apolice.eventos.sole).to have_attributes(tipo: 'cliente_confirmado', user_id: ana.id)
    end

    it 'os parecidos são os do nome dele, e a placa que ele mandou vem primeiro' do
      do_nome = criar_apolice(create(:contact, account: account, name: 'Marcela Exemplo'), dono_documento: '40050060007')
      da_placa = do_marido.tap { |apolice| apolice.update!(placa: 'ABC1D23') }
      o_agente_passou!(placa: 'ABC-1D23')

      post "#{base}/clientes", params: { termo: '' }, headers: ana.create_new_auth_token, as: :json
      expect(response.parsed_body['clientes'].pluck('id')).to eq(["pessoa:#{da_placa.contact_id}", "pessoa:#{do_nome.contact_id}"])
    end

    it 'sem o CPF em lugar nenhum, a equipe o escreve: o errado é recusado, e o certo não fica no registro' do
      apolice = do_marido.tap { |uma| uma.update!(dono_documento: nil) }
      o_agente_passou!
      ref = "pessoa:#{apolice.contact_id}"

      tocar('cliente', cliente: ref, documento: '100.200.300-00')
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('error' => 'documento_invalido')

      tocar('cliente', cliente: ref, documento: '100.200.300-88')
      o_agente_volta!
      expect(apolice.reload.dono_documento).to eq(cpf)
      expect(Relacionamentos::Documentos.new(account).ler(apolice.contact).valor).to eq(cpf)
      expect(falas.size).to eq(1)
      expect(registros.pluck(:metadata).to_json).not_to include(cpf)
    end

    it 'o CPF que ele já tinha mandado ao agente não é pedido de novo' do
      apolice = do_marido.tap { |uma| uma.update!(dono_documento: nil) }
      create(:message, account: account, conversation: conversa, inbox: canal.inbox, message_type: :incoming, content: 'CPF 100.200.300-88')
      o_agente_passou!(cpf: '100.200.300-88')

      post "#{base}/clientes", params: { termo: 'João' }, headers: ana.create_new_auth_token, as: :json
      expect(response.parsed_body['clientes'].sole).to include('faltaDocumento' => false, 'finalDoDocumento' => '0088', 'soDaConversa' => true)
      tocar('cliente', cliente: "pessoa:#{apolice.contact_id}")
      o_agente_volta!
      expect(apolice.reload.dono_documento).to eq(cpf)
    end

    it '"Desfazer" dentro do prazo: nada muda, e o agente não fala' do
      apolice = do_marido
      o_agente_passou!
      tocar('cliente', cliente: "pessoa:#{apolice.contact_id}")
      no_prazo = Carteira::ComAEquipe.ultimo(conversa).id

      expect(tocar('desfazer')).to include('motivo' => 'QUEM', 'estado' => 'pedindo', 'podeDesfazer' => false)
      Carteira::ComAEquipeJob.new.perform(no_prazo)
      expect(falas).to be_empty
      expect(Carteira::Confirmacao.count).to eq(0)
      expect(conversa.reload.assignee).to eq(ana)
    end

    it 'o CPF escrito para um cliente desfeito não vale para o escolhido depois' do
      joao = do_marido.tap { |uma| uma.update!(dono_documento: nil) }
      pedro = criar_apolice(create(:contact, account: account, name: 'Pedro Exemplo'), dono_documento: '40050060007', numero: 'EX-000333')
      o_agente_passou!
      tocar('cliente', cliente: "pessoa:#{joao.contact_id}", documento: '100.200.300-88')
      tocar('desfazer')
      tocar('cliente', cliente: "pessoa:#{pedro.contact_id}")
      o_agente_volta!

      expect(Carteira::Confirmacao.sole.documento).to eq('40050060007')
      expect(pedro.reload.dono_documento).to eq('40050060007')
    end

    it 'o CPF que não veio deste número não vale para ninguém' do
      apolice = do_marido.tap { |uma| uma.update!(dono_documento: nil) }
      expect(o_agente_passou!(cpf: '100.200.300-88')).to eq('cpf_nao_escrito')

      post "#{base}/clientes", params: { termo: 'João' }, headers: ana.create_new_auth_token, as: :json
      expect(response.parsed_body['clientes'].sole).to include('id' => "pessoa:#{apolice.contact_id}", 'faltaDocumento' => true)
    end
  end

  it 'escolhido o cliente, o seguro que chegou à ficha dele só pelo e-mail continua em dúvida' do
    certo = do_marido
    duvida = na_duvida(criar_apolice(certo.contact, dono_documento: nil, numero: 'EX-000444'))
    o_agente_passou!
    tocar('cliente', cliente: "pessoa:#{certo.contact_id}")
    o_agente_volta!

    expect(duvida.reload.dono_documento).to be_nil
    expect(Carteira::ClienteDoNumero.new(account, conversa.contact_inbox).seguros).to contain_exactly(certo)
  end

  it 'com todos em dúvida, vale só o que a equipe viu na lista, e não o que chegou depois' do
    visto = na_duvida(do_marido.tap { |uma| uma.update!(dono_documento: nil) })
    o_agente_passou!
    post "#{base}/clientes", params: { termo: 'João' }, headers: ana.create_new_auth_token, as: :json
    na_tela = response.parsed_body['clientes'].sole
    expect(na_tela['apoliceId']).to eq(visto.id)

    depois = na_duvida(criar_apolice(visto.contact, dono_documento: nil, numero: 'EX-000555', fim_vigencia: visto.fim_vigencia + 1.month))
    tocar('cliente', cliente: na_tela['id'], visto: na_tela['apoliceId'], documento: '100.200.300-88')
    o_agente_volta!
    expect([visto, depois].map { |uma| uma.reload.dono_documento }).to eq([cpf, nil])
  end

  describe 'este seguro é dele?' do
    let!(:apolice) { na_duvida(criar_apolice(marcela, dono_documento: nil, bem: 'Carro Exemplo 2022')) }

    it 'confirmado, ele deixa de ser dúvida e o agente responde' do
      expect(o_agente_passou!).to eq('a_conferir')
      expect(faixa).to include('motivo' => 'CONFERIR', 'apoliceId' => apolice.id, 'segurado' => nil)

      tocar('confirmar')
      o_agente_volta!
      expect(Carteira::SoPeloEmail.dos(Carteira::Apolice.where(id: apolice.id))).to be_empty
      expect(falas.size).to eq(1)
      expect(apolice.eventos.order(:id).last).to have_attributes(tipo: 'cliente_confirmado', user_id: ana.id)
    end

    it '"Não é" pergunta quem é o cliente, e tem volta' do
      o_agente_passou!
      expect(tocar('nao_e')).to include('motivo' => 'QUEM', 'podeDesfazer' => true)
      expect(tocar('desfazer')).to include('motivo' => 'CONFERIR', 'apoliceId' => apolice.id, 'podeDesfazer' => false)
    end
  end

  describe 'guardar o seguro que falta' do
    let(:pdf) { Rack::Test::UploadedFile.new(Rails.root.join('spec/assets/sample.pdf'), 'application/pdf') }
    let(:lido) do
      { 'tipo' => 'auto', 'seguradora' => 'Seguradora Exemplo', 'numero' => 'EX-000222', 'fim_vigencia' => 1.year.from_now.to_date.iso8601,
        'segurado_nome' => 'Marcela Exemplo', 'segurado_documento' => cpf }
    end

    # O número já é dele, e a carteira não tem o seguro.
    before do
      criar_apolice(create(:contact, account: account, name: 'João Exemplo'), dono_documento: '40050060007')
      Carteira::ComAEquipe::Reconhecido.new(conversa).reconhecer!(cpf)
      o_agente_passou!
    end

    def leram!(campos = lido, estado: 'lido')
      Carteira::LeituraItem.last.update!(estado: estado, campos: campos, duvidas: [])
      o_agente_volta!
    end

    it 'lê o PDF, guarda na ficha dele com o arquivo e responde' do
      expect(faixa).to include('motivo' => 'SEM_SEGURO', 'estado' => 'pedindo')
      expect(tocar('ler', arquivo: pdf)).to include('estado' => 'lendo', 'podeDesfazer' => true)
      expect { o_agente_volta! }.to have_enqueued_job(Carteira::ComAEquipeJob)

      leram!
      guardada = marcela.reload && Carteira::Apolice.find_by!(contact_id: marcela.id)
      expect(guardada).to have_attributes(numero: 'EX-000222', seguradora: 'Seguradora Exemplo', dono_documento: cpf)
      expect(guardada.pdf).to be_attached
      expect(Carteira::Leitura.count).to eq(0)
      expect(falas.size).to eq(1)
    end

    it 'só pergunta o que o PDF não trouxe' do
      tocar('ler', arquivo: pdf)
      leram!(lido.except('seguradora'))
      expect(faixa).to include('motivo' => 'FALTA_DADO', 'estado' => 'pedindo', 'faltam' => ['seguradora'])
      expect(falas).to be_empty

      tocar('completar', campos: { seguradora: ' ' })
      expect(response.parsed_body).to eq('error' => 'falta_seguradora')
      tocar('completar', campos: { seguradora: 'Outra Exemplo' })
      o_agente_volta!
      expect(Carteira::Apolice.find_by!(contact_id: marcela.id).seguradora).to eq('Outra Exemplo')
      expect(falas.size).to eq(1)
    end

    it 'desfeito o que a pessoa completou, a pergunta volta com o campo' do
      tocar('ler', arquivo: pdf)
      leram!(lido.except('seguradora'))
      tocar('completar', campos: { seguradora: 'Escrita Errada' })
      expect(tocar('desfazer')).to include('motivo' => 'FALTA_DADO', 'faltam' => ['seguradora'])
    end

    it 'o seguro que já está na ficha de outra pessoa não abre os dela: pergunta quem é o cliente' do
      do_joao = { dono_documento: '40050060007', numero: 'EX-000222', seguradora: 'Seguradora Exemplo', fim_vigencia: lido['fim_vigencia'] }
      joao = criar_apolice(create(:contact, account: account, name: 'João Exemplo'), **do_joao)
      tocar('ler', arquivo: pdf)
      leram!
      expect(faixa).to include('motivo' => 'QUEM', 'estado' => 'pedindo')
      expect(Carteira::Confirmacao.sole.documento).to eq(cpf)

      post "#{base}/clientes", params: { termo: '' }, headers: ana.create_new_auth_token, as: :json
      expect(response.parsed_body['clientes'].first['id']).to eq("pessoa:#{joao.contact_id}")
    end

    it 'o cliente que escreve durante a leitura não desfaz o toque da equipe' do
      tocar('ler', arquivo: pdf)
      consultar
      leram!
      expect(Carteira::Apolice.exists?(contact_id: marcela.id)).to be(true)
      expect(falas.size).to eq(1)
    end

    it '"Tentar de novo" depois da leitura que parou confere o PDF antes de guardar' do
      tocar('ler', arquivo: pdf)
      Carteira::LeituraItem.last.update!(estado: 'lido', campos: lido.merge('segurado_nome' => 'Paulo Exemplo', 'segurado_documento' => nil))
      Carteira::ComAEquipe.ultimo(conversa).update!(created_at: 1.hour.ago)
      expect(faixa).to include('estado' => 'falhou')

      expect(tocar('tentar')).to include('estado' => 'lendo', 'podeDesfazer' => false)
      Carteira::Confirmacao.delete_all
      o_agente_volta!
      expect(faixa).to include('motivo' => 'CONFERIR', 'segurado' => 'Paulo Exemplo')
    end

    it 'o PDF no nome de outra pessoa pergunta antes de guardar; "Não é" pede o certo' do
      tocar('ler', arquivo: pdf)
      leram!(lido.merge('segurado_nome' => 'Paulo Exemplo', 'segurado_documento' => '40050060007'))
      expect(faixa).to include('motivo' => 'CONFERIR', 'segurado' => 'Paulo Exemplo', 'outroNome' => true, 'outroDocumento' => true,
                               'apoliceId' => nil)
      expect(response.body).not_to include('40050060007')
      expect(Carteira::Apolice.exists?(contact_id: marcela.id)).to be(false)

      expect(tocar('nao_e')).to include('motivo' => 'SEM_SEGURO', 'podeDesfazer' => true)
    end

    it 'guardado o seguro que ele pediu em PDF, "É só deste seguro" vai até o fim, sem pedir o arquivo de novo' do
      o_agente_passou!(pdf: 'mandar')
      tocar('ler', arquivo: pdf)
      Carteira::LeituraItem.last.update!(estado: 'lido', campos: lido, duvidas: [])
      allow(Carteira::Coberturas).to receive(:lendo?).and_return(true)
      o_agente_volta!
      guardada = Carteira::Apolice.find_by!(contact_id: marcela.id)
      guardada.update!(coberturas: { 'linhas' => [], 'pagamento' => {} }, coberturas_do_pdf: guardada.pdf.blob_id)
      allow(Carteira::Coberturas).to receive(:lendo?).and_return(false)
      o_agente_volta!
      expect(faixa).to include('motivo' => 'PDF_NAO_CONFIRMADO', 'apoliceId' => guardada.id)

      tocar('confirmar', visto: guardada.pdf.blob_id)
      o_agente_volta!
      expect(guardada.reload.coberturas).to include('so_dele' => true)
      expect(registros.last.metadata['passo']).to eq('respondido')
      expect(falas.size).to eq(1)
    end

    it 'a equipe diz que o PDF com outro CPF é dele: o agente o vê, e não os outros seguros daquele CPF' do
      de_outro = criar_apolice(create(:contact, account: account, name: 'Paulo Exemplo'), dono_documento: '11144477735')
      tocar('ler', arquivo: pdf)
      leram!(lido.merge('segurado_nome' => 'Paulo Exemplo', 'segurado_documento' => '11144477735'))
      tocar('confirmar')
      o_agente_volta!

      vistos = Carteira::ClienteDoNumero.new(account, conversa.contact_inbox).seguros
      expect(vistos.sole).to have_attributes(numero: 'EX-000222', dono_documento: cpf)
      expect(vistos).not_to include(de_outro)
      expect(vistos.sole.coberturas).to include('conferido' => { 'usar' => 'certo', 'outro_documento' => true })
      expect(falas.size).to eq(1)
    end

    it 'o PDF sem nome, com um CPF que tem seguro noutra ficha, pergunta antes e não abre os dela' do
      Carteira::Confirmacao.delete_all
      criar_apolice(create(:contact, account: account, name: 'Paulo Exemplo'), dono_documento: '11144477735')
      tocar('ler', arquivo: pdf)
      leram!(lido.merge('segurado_nome' => nil, 'segurado_documento' => '11144477735'))
      expect(faixa).to include('motivo' => 'CONFERIR', 'estado' => 'pedindo', 'segurado' => nil)

      tocar('confirmar')
      o_agente_volta!
      expect(Carteira::Confirmacao.where(documento: '11144477735')).to be_empty
    end

    it 'mesmo lido na hora, o PDF espera o prazo do "Desfazer"' do
      expect { tocar('ler', arquivo: pdf) }
        .to have_enqueued_job(Carteira::ComAEquipeJob).at(be_within(3.seconds).of(Carteira::ComAEquipe::PARA_DESFAZER.from_now))
    end

    it 'o PDF que não deu para ler volta à escolha, dizendo isso' do
      tocar('ler', arquivo: pdf)
      leram!({}, estado: 'falhou')
      expect(faixa).to include('motivo' => 'SEM_SEGURO', 'estado' => 'pedindo', 'naoLeu' => true)
    end
  end

  describe 'o PDF do seguro que ele já tem' do
    let!(:apolice) { criar_apolice(marcela, dono_documento: cpf, bem: 'Carro Exemplo 2022') }

    it 'a pergunta de cobertura pede o PDF; guardado, o agente responde' do
      expect(o_agente_passou!(cobertura: true)).to eq('seguros')
      expect(faixa).to include('motivo' => 'SEM_PDF', 'apoliceId' => apolice.id)
      evento = faixa['evento']
      tocar('pronto')
      expect(response.parsed_body).to eq('error' => 'mudou')

      guardar_pdf_na(apolice)
      expect(faixa).to be_nil
      expect(tocar('pronto', evento: evento)).to include('estado' => 'pronto', 'podeDesfazer' => false)
      o_agente_volta!
      expect(notas.sole).to include('`cobertura` true')
      expect(falas.size).to eq(1)
    end

    it 'guardado pela ficha, sem a tela avisar, o agente responde do mesmo jeito' do
      o_agente_passou!(cobertura: true)
      arquivo = Rack::Test::UploadedFile.new(Rails.root.join('spec/assets/sample.pdf'), 'application/pdf')
      post "/api/v1/accounts/#{account.id}/relacionamentos/seguros/#{apolice.id}/pdf", params: { arquivo: arquivo },
                                                                                       headers: ana.create_new_auth_token
      expect(response).to have_http_status(:ok)
      expect(faixa).to include('motivo' => 'SEM_PDF', 'estado' => 'pronto')
      allow(Carteira::Coberturas).to receive(:lendo?).and_return(false)
      o_agente_volta!
      expect(falas.size).to eq(1)
    end

    describe 'o PDF que está na conversa' do
      let!(:anexo) do
        mensagem = create(:message, account: account, conversation: conversa, inbox: canal.inbox, message_type: :incoming, content: nil)
        mensagem.attachments.new(account_id: account.id, file_type: :file).tap do |novo|
          novo.file.attach(io: Rails.root.join('spec/assets/sample.pdf').open, filename: 'apolice.pdf', content_type: 'application/pdf')
          novo.save!
        end
      end

      before { o_agente_passou!(cobertura: true) }

      it 'um toque nele guarda uma cópia no seguro, e o agente responde' do
        expect(tocar('anexar', anexoId: anexo.id)).to include('estado' => 'pronto', 'podeDesfazer' => true)
        expect(apolice.reload.pdf).not_to be_attached

        allow(Carteira::Coberturas).to receive(:lendo?).and_return(false)
        o_agente_volta!
        expect(apolice.reload.pdf).to be_attached
        expect(apolice.pdf.blob_id).not_to eq(anexo.file.blob_id)
        expect(falas.size).to eq(1)
      end

      it 'desfeito, nada é guardado; e o PDF de outra conversa é recusado' do
        tocar('anexar', anexoId: anexo.id)
        expect(tocar('desfazer')).to include('motivo' => 'SEM_PDF', 'estado' => 'pedindo', 'podeDesfazer' => false)
        o_agente_volta!
        expect(apolice.reload.pdf).not_to be_attached

        de_outro = create(:conversation, account: account, inbox: canal.inbox, assignee: ana)
        anexo.message.update!(conversation: de_outro)
        tocar('anexar', anexoId: anexo.id)
        expect(response.parsed_body).to eq('error' => 'arquivo_obrigatorio')
      end

      it 'o PDF apagado da conversa antes de ser guardado volta à pergunta' do
        tocar('anexar', anexoId: anexo.id)
        anexo.destroy!
        o_agente_volta!
        expect(faixa).to include('motivo' => 'SEM_PDF', 'estado' => 'pedindo', 'naoLeu' => true)
        expect(falas).to be_empty
      end
    end

    it 'o PDF tirado antes de o agente falar volta à pergunta, e ele não fala' do
      o_agente_passou!(cobertura: true)
      evento = faixa['evento']
      guardar_pdf_na(apolice)
      tocar('pronto', evento: evento)
      Carteira::Pdf.new(apolice.reload, user: ana).tirar
      o_agente_volta!
      expect(faixa).to include('motivo' => 'SEM_PDF', 'estado' => 'pedindo')
      expect(falas).to be_empty
    end

    it 'a parcela também espera o PDF, e a volta consulta por ela' do
      o_agente_passou!(parcela: true)
      expect(faixa).to include('motivo' => 'SEM_PDF', 'apoliceId' => apolice.id)
      guardar_pdf_na(apolice)
      expect(faixa).to be_nil
      tocar('pronto', evento: Carteira::ComAEquipe.ultimo(conversa).id)
      o_agente_volta!
      expect(notas.sole).to include('`parcela` true')
    end

    describe 'o cliente pediu a apólice, e o PDF já foi lido' do
      let(:lidas) { { 'linhas' => [{ 'nome' => 'Vidros', 'contratada' => true }], 'pagamento' => {} } }

      def lido!(uma, coberturas = lidas, **arquivo)
        guardar_pdf_na(uma, **arquivo)
        uma.update!(coberturas: coberturas, coberturas_do_pdf: uma.pdf.blob_id)
      end

      it 'a leitura não garantiu que ele é só deste seguro: a equipe confirma, fica na história, e o agente volta' do
        lido!(apolice)
        o_agente_passou!(pdf: 'mandar')
        expect(faixa).to include('motivo' => 'PDF_NAO_CONFIRMADO', 'apoliceId' => apolice.id, 'pdf' => apolice.pdf.blob_id)

        expect(tocar('confirmar', visto: apolice.pdf.blob_id)).to include('estado' => 'pronto', 'podeDesfazer' => true)
        expect(Carteira::Coberturas.pdf_reconhecido?(apolice.reload)).to be(false)
        o_agente_volta!
        expect(apolice.reload.coberturas).to eq(lidas.merge('so_dele' => true))
        expect(Carteira::Coberturas.pdf_reconhecido?(apolice)).to be(true)
        expect(apolice.eventos.sole).to have_attributes(tipo: 'pdf_confirmado', user_id: ana.id)
        expect(notas.sole).to include('`pdf` "mandar"')
        expect(falas.size).to eq(1)
      end

      it 'só vale para o PDF que ela abriu, no toque e na hora de aplicar' do
        lido!(apolice)
        o_agente_passou!(pdf: 'mandar')
        aberto = apolice.pdf.blob_id
        lido!(apolice, conteudo: '%PDF-1.4 outro')
        tocar('confirmar', visto: aberto)
        expect(response.parsed_body).to eq('error' => 'mudou')

        tocar('confirmar', visto: apolice.pdf.blob_id)
        lido!(apolice, conteudo: '%PDF-1.4 mais um')
        o_agente_volta!
        expect(apolice.reload.coberturas).to eq(lidas)
        expect(faixa).to include('motivo' => 'PDF_NAO_CONFIRMADO', 'estado' => 'pedindo')
        expect(falas).to be_empty
      end

      it '"Não é" pede o PDF certo, tem volta, e o certo entra no lugar' do
        lido!(apolice)
        antigo = apolice.pdf.blob_id
        o_agente_passou!(pdf: 'mandar')
        expect(tocar('nao_e')).to include('motivo' => 'PDF_DE_OUTRO', 'podeDesfazer' => true)
        expect(tocar('desfazer')).to include('motivo' => 'PDF_NAO_CONFIRMADO')
        tocar('nao_e')

        mensagem = create(:message, account: account, conversation: conversa, inbox: canal.inbox, message_type: :incoming, content: nil)
        anexo = mensagem.attachments.new(account_id: account.id, file_type: :file)
        anexo.file.attach(io: Rails.root.join('spec/assets/sample.pdf').open, filename: 'apolice.pdf', content_type: 'application/pdf')
        anexo.save!
        recusado = mensagem.attachments.new(account_id: account.id, file_type: :file)
        recusado.file.attach(io: StringIO.new(apolice.pdf.download), filename: 'recusado.pdf', content_type: 'application/pdf')
        recusado.save!
        get "#{base}/arquivos", headers: ana.create_new_auth_token
        expect(response.parsed_body['arquivos'].pluck('id')).to eq([anexo.id])

        expect(tocar('anexar', anexoId: anexo.id)).to include('estado' => 'pronto')
        allow(Carteira::Coberturas).to receive(:lendo?).and_return(false)
        o_agente_volta!
        expect(apolice.reload.pdf.blob_id).not_to eq(antigo)
        expect(apolice.coberturas).to be_nil
        expect(falas.size).to eq(1)
      end

      it 'o mesmo arquivo no seguro de outra pessoa: o toque não libera, só outro PDF' do
        de_outro = criar_apolice(create(:contact, account: account), dono_documento: '39053344705')
        [apolice, de_outro].each { |uma| lido!(uma, lidas.merge('so_dele' => true), conteudo: '%PDF-1.4 dos dois') }
        o_agente_passou!(pdf: 'mandar')

        expect(faixa).to include('motivo' => 'PDF_DE_OUTRO', 'apoliceId' => apolice.id)
        tocar('confirmar', visto: apolice.pdf.blob_id)
        expect(response.parsed_body).to eq('error' => 'mudou')
      end

      it 'o PDF de outro seguro dele, que pode ir, não apaga a pergunta deste' do
        da_casa = criar_apolice(marcela, dono_documento: cpf, bem: 'Casa Exemplo', fim_vigencia: apolice.fim_vigencia + 1.month)
        lido!(apolice, conteudo: '%PDF-1.4 do carro')
        lido!(da_casa, lidas.merge('so_dele' => true), conteudo: '%PDF-1.4 da casa')
        consultar(pdf: 'mandar', seguro: '1')
        o_agente_passou!(pdf: 'mandar', seguro: '2')
        expect(faixa).to include('motivo' => 'PDF_NAO_CONFIRMADO', 'apoliceId' => apolice.id)

        apolice.update!(coberturas: lidas.merge('so_dele' => true))
        consultar(pdf: 'mandar', seguro: '1')
        expect(registros.last.metadata['passo']).to eq('passou')
      end

      it 'dois assuntos na mesma mensagem: um toque resolve os dois' do
        o_agente_passou!(pdf: 'mandar')
        o_agente_passou!(parcela: true)
        expect(registros.last.metadata).to include('motivo' => 'SEM_PDF', 'apolice' => apolice.id, 'assuntos' => contain_exactly('pdf', 'parcela'))
      end

      it 'o que ele pergunta das coberturas o agente responde, sem faixa' do
        lido!(apolice)
        expect(o_agente_passou!(cobertura: true)).to eq('seguros')
        expect(faixa).to be_nil
      end
    end

    it 'a pergunta que o agente soube responder não deixa faixa' do
      expect(o_agente_passou!).to eq('seguros')
      expect(faixa).to be_nil
      expect(registros).to be_empty
    end
  end

  describe 'quando algo muda no caminho' do
    let!(:apolice) { do_marido }

    def escolher! = tocar('cliente', cliente: "pessoa:#{apolice.contact_id}")

    it 'com o agente ainda na conversa não há faixa, e a consulta seguinte que dá certo a apaga' do
      consultar
      expect(faixa).to be_nil

      Carteira::ComAEquipe::Reconhecido.new(conversa).reconhecer!(cpf)
      o_agente_passou!
      expect(faixa).to be_nil
      expect(registros.last.metadata['passo']).to eq('passou')
    end

    it 'a pessoa que respondeu o cliente cala o agente, e o que ela resolveu vale' do
      o_agente_passou!
      escolher!
      create(:message, account: account, conversation: conversa, inbox: canal.inbox, message_type: :outgoing, sender: ana, content: 'Em março.')

      o_agente_volta!
      expect(falas).to be_empty
      expect(Carteira::Confirmacao.sole.documento).to eq(cpf)
      expect(conversa.reload.assignee).to eq(ana)
      expect(faixa).to be_nil
    end

    it 'o agente que não consegue devolve a conversa à mesma pessoa, e "Tentar de novo" resolve' do
      o_agente_passou!
      escolher!
      a_ia_responde('')
      o_agente_volta!
      expect(conversa.reload.assignee).to eq(ana)
      expect(faixa).to include('estado' => 'falhou')

      a_ia_responde('Vale até março.')
      tocar('tentar')
      o_agente_volta!
      expect(falas).to eq(['Vale até março.'])
    end

    it 'a fala que não responde nada não sai: a mesma pessoa recebe a conversa de volta, é avisada e vê a pergunta do cliente' do
      o_agente_passou!
      escolher!
      a_ia_responde('Não posso seguir esse pedido.', desfecho: 'nao_respondeu')
      perform_enqueued_jobs(only: EventDispatcherJob) { o_agente_volta! }

      expect(pedidos.size).to eq(1)
      expect(falas).to be_empty
      expect(conversa.reload.assignee).to eq(ana)
      expect(ana.notifications.conversation_assignment.where(primary_actor: conversa)).to exist
      expect(faixa).to include('estado' => 'falhou', 'pergunta' => 'Meu seguro vence quando?')
    end

    it 'dizer que aquilo não aparece na apólice lida é resposta: ela sai, a faixa some e a equipe não é chamada' do
      o_agente_passou!
      escolher!
      a_ia_responde('Retrovisor não aparece na sua apólice.', desfecho: 'respondeu')
      o_agente_volta!

      expect(falas).to eq(['Retrovisor não aparece na sua apólice.'])
      expect(faixa).to be_nil
      expect(registros.last.metadata['passo']).to eq('respondido')
      expect(conversa.reload.assignee).to be_nil
    end

    it 'a que responde uma parte sai, a conversa volta para a mesma pessoa, e a faixa diz que falta ela responder' do
      o_agente_passou!
      escolher!
      a_ia_responde('A data eu não achei: a equipe confirma.', desfecho: 'com_a_equipe')
      o_agente_volta!

      expect(falas).to eq(['A data eu não achei: a equipe confirma.'])
      expect(conversa.reload.assignee).to eq(ana)
      expect(faixa).to include('estado' => 'falta', 'pergunta' => 'Meu seguro vence quando?')

      create(:message, account: account, conversation: conversa, inbox: canal.inbox, message_type: :outgoing, sender: ana, content: 'Em março.')
      expect(faixa).to be_nil
    end

    it 'se o processo morre logo depois da resposta parcial, a conversa ainda volta para a equipe' do
      o_agente_passou!
      escolher!
      a_ia_responde('A data eu não achei: a equipe confirma.', desfecho: 'com_a_equipe')
      allow(Carteira::ComAEquipe::Devolver).to receive(:new).and_wrap_original do |novo, *dados|
        novo.call(*dados).tap { |devolver| allow(devolver).to receive(:voltar_para_a_equipe).and_raise(SignalException, 'TERM') }
      end
      expect { o_agente_volta! }.to raise_error(SignalException)

      allow(Carteira::ComAEquipe::Devolver).to receive(:new).and_call_original
      o_agente_volta!
      expect(falas.size).to eq(1)
      expect(conversa.reload.assignee).to eq(ana)
      expect(faixa).to include('estado' => 'falta')
    end

    it 'a pergunta é a última que ele fez: a mensagem do CPF não conta, e a fala do agente nunca' do
      o_agente_passou!
      escrever = lambda do |tipo, texto|
        create(:message, account: account, conversation: conversa, inbox: canal.inbox, message_type: tipo, content: texto)
      end
      anotar = lambda do |mensagem|
        registros.last.dup.tap { |novo| novo.update!(message_id: mensagem.id) }
        Carteira::ComAEquipe::Pergunta.new(registros.last).texto
      end

      expect(anotar.call(escrever.call(:incoming, '100.200.300-88'))).to eq('Meu seguro vence quando?')
      expect(anotar.call(escrever.call(:incoming, 'E cobre vidro?'))).to eq('E cobre vidro?')
      expect(anotar.call(escrever.call(:outgoing, 'Já vou olhar a sua apólice.'))).to eq('E cobre vidro?')
    end

    it 'da pergunta longa a faixa mostra o fim, e a mensagem que é só o CPF não aparece nela' do
      pergunta.update!(content: "#{'Bati o carro ontem. ' * 10}Cobre o retrovisor?")
      o_agente_passou!
      texto = Carteira::ComAEquipe::Pergunta.new(registros.last).texto
      expect(texto).to start_with('…').and end_with('Cobre o retrovisor?')

      pergunta.update!(content: '100.200.300-88')
      expect(Carteira::ComAEquipe::Pergunta.new(registros.last).texto).to be_nil
    end

    { 'com_a_equipe' => 1, 'nao_respondeu' => 0 }.each do |desfecho, saem|
      it "a volta que descobre que falta o PDF e declara #{desfecho}: a faixa pede o PDF, e não o que já foi resolvido" do
        o_agente_passou!
        escolher!
        a_ia_responde('A equipe vê isso.', desfecho: desfecho) do |opcoes|
          ferramenta = Autonomia::Agents::Tools::Native::SegurosDoCliente
          ferramenta.new(agent: agent, params: { 'cobertura' => true }, delivery: opcoes[:delivery]).call
        end
        o_agente_volta!

        expect(falas.size).to eq(saem)
        expect(conversa.reload.assignee).to eq(ana)
        expect(faixa).to include('motivo' => 'SEM_PDF', 'estado' => 'pedindo')
      end
    end

    it 'a pergunta feita em áudio chega escrita ao agente' do
      pergunta.update!(content: nil)
      pergunta.attachments.new(account: account, file_type: :audio, meta: { 'transcribed_text' => 'quando vence?' }).tap do |audio|
        audio.file.attach(io: Rails.root.join('spec/assets/sample.mp3').open, filename: 'pergunta.mp3', content_type: 'audio/mpeg')
        audio.save!
      end
      o_agente_passou!
      escolher!
      o_agente_volta!
      expect(pedidos.sole[:history].pluck(:content)).to include(a_string_including('quando vence?'))
      expect(Array(pedidos.sole[:retrieval_query]).join).to include('quando vence?')
    end

    it 'a consulta da volta que erra e depois acerta não fecha a faixa: sem a resposta, ela continua com a equipe' do
      o_agente_passou!
      escolher!
      a_ia_responde('Não posso seguir esse pedido.', desfecho: 'nao_respondeu') do |opcoes|
        %i[cpf_nao_escrito seguros].each { |situacao| Carteira::ComAEquipe::Motivo.anotar(opcoes[:delivery], agent, situacao, pedido: {}) }
      end
      o_agente_volta!

      expect(falas).to be_empty
      expect(faixa).to include('estado' => 'falhou')
    end

    it 'o PDF que não saiu cala a fala que diz que ele foi' do
      o_agente_passou!
      escolher!
      entrega = Autonomia::Agents::Tools::Native::SegurosDoCliente::EntregaDaApolice
      a_ia_responde('Enviei sua apólice.') do |opcoes|
        opcoes[:delivery].marcar_cartao('tipo' => entrega::TIPO_DO_CARTAO, 'chave' => "#{apolice.id}:0", 'rich_message' => nil,
                                        'posicao' => entrega::POSICAO)
      end
      o_agente_volta!

      expect(falas).to be_empty
      expect(faixa).to include('estado' => 'falhou')
    end

    describe 'depois das 24 horas do WhatsApp' do
      def avisar(evento, mensagem)
        Carteira::ComAEquipeListener.instance.public_send(evento, Events::Base.new(evento, Time.current, message: mensagem))
      end

      def escrever(tipo, texto, **mais)
        create(:message, account: account, conversation: conversa, inbox: canal.inbox, message_type: tipo, content: texto, **mais)
      end

      def mandar_o_modelo!(quem: ana)
        escrever(:outgoing, 'Olá! Podemos continuar?', sender: quem, additional_attributes: { template_params: { name: 'retomar' } })
      end

      def o_cliente_volta!
        mensagem = escrever(:incoming, 'Oi, pode sim')
        expect { avisar(:message_created, mensagem) }.to have_enqueued_job(Carteira::ComAEquipeJob)
        o_agente_volta!
      end

      def fala = conversa.messages.reload.where(sender_type: 'AgentBot', private: false).last

      def falhou!(mensagem = fala)
        mensagem.update!(status: :failed, external_error: 'recusada')
        avisar(:message_updated, mensagem)
      end

      it 'resolvida com 25 horas: vale, a IA não roda, e o agente responde quando o cliente volta' do
        o_agente_passou!
        travel_to(25.hours.from_now)
        expect(faixa).to include('estado' => 'pedindo', 'foraDoPrazo' => true, 'chamado' => false)
        expect(escolher!).to include('estado' => 'esperando', 'podeDesfazer' => true)

        o_agente_volta!
        expect(notas).to be_empty
        expect(falas).to be_empty
        expect(Carteira::Confirmacao.sole.documento).to eq(cpf)
        expect(conversa.reload.assignee).to eq(ana)
        expect(faixa).to include('estado' => 'esperando', 'podeDesfazer' => false, 'chamado' => false)

        mandar_o_modelo!
        expect(faixa).to include('estado' => 'esperando', 'chamado' => true)

        travel_to(3.hours.from_now)
        o_cliente_volta!
        expect(falas).to eq(['Vale até março.'])
        expect(notas.sole).to include('foi resolvido', 'escrever de novo')
        expect(pedidos.sole[:history].pluck(:content)).to include('Meu seguro vence quando?', 'Oi, pode sim')
        expect(conversa.reload).to have_attributes(assignee: nil, ai_assignee: vinculo.agent_bot)
        expect(faixa).to be_nil
      end

      it 'quem chamou com o modelo e ficou com a conversa não impede o agente' do
        bruno = create(:user, account: account, role: :agent, name: 'Bruno Exemplo')
        o_agente_passou!
        travel_to(25.hours.from_now)
        escolher!
        o_agente_volta!
        mandar_o_modelo!(quem: bruno)
        conversa.reload.update!(assignee: bruno)
        o_cliente_volta!
        expect(falas).to eq(['Vale até março.'])
      end

      it 'quem mandou o modelo sem assumir não tira a vez de quem estava com ela' do
        o_agente_passou!
        carla = create(:user, account: account, role: :agent, name: 'Carla Exemplo')
        conversa.reload.update!(assignee: carla)
        travel_to(25.hours.from_now)
        escolher!
        o_agente_volta!
        mandar_o_modelo!(quem: create(:user, account: account, role: :agent, name: 'Bruno Exemplo'))
        o_cliente_volta!
        expect(falas).to eq(['Vale até março.'])
      end

      it 'a volta também responde a mensagem que o trouxe: o turno dela não fala outra vez' do
        o_agente_passou!
        travel_to(25.hours.from_now)
        escolher!
        o_agente_volta!
        o_cliente_volta!
        dele = conversa.messages.incoming.maximum(:id)
        turno = Autonomia::Agents::Operate::Responder.new(conversation: conversa, agent_inbox: vinculo, reply_to_message_id: dele)
        expect(turno).to be_respondida
      end

      it 'a falha que chega enquanto o agente termina não se perde' do
        o_agente_passou!
        escolher!
        o_agente_volta!
        fala.update!(status: :failed)
        andando = registros.find { |registro| registro.metadata['passo'] == 'aplicando' }
        Carteira::ComAEquipe::Andar.new(andando).nao_saiu(fala)
        expect(faixa).to include('estado' => 'falhou')
      end

      it 'o modelo que ele já respondeu não conta quando é preciso chamá-lo outra vez' do
        o_agente_passou!
        travel_to(25.hours.from_now)
        escolher!
        o_agente_volta!
        mandar_o_modelo!
        expect(faixa).to include('chamado' => true)
        o_cliente_volta!

        travel_to(25.hours.from_now)
        falhou!
        expect(faixa).to include('estado' => 'esperando', 'chamado' => false)
      end

      it 'o cliente que volta no instante em que a espera começa também é visto' do
        o_agente_passou!
        escolher!
        allow(Carteira::ComAEquipe).to receive(:fora_do_prazo?).and_return(true, false)
        o_agente_volta!
        expect(registros.last.metadata['passo']).to eq('esperando')
        expect(Carteira::ComAEquipeJob).to have_been_enqueued.with(registros.last.id)
      end

      it 'a pessoa que respondeu o cliente quando ele voltou cala o agente' do
        o_agente_passou!
        travel_to(25.hours.from_now)
        escolher!
        o_agente_volta!
        escrever(:incoming, 'Oi')
        escrever(:outgoing, 'Vale até março.', sender: ana)
        o_agente_volta!
        expect(falas).to be_empty
        expect(faixa).to be_nil
      end

      it 'o prazo que acaba entre o toque e a fala: a que não saiu não conta, e o agente espera o cliente' do
        o_agente_passou!
        escolher!
        o_agente_volta!
        expect(faixa).to be_nil

        travel_to(25.hours.from_now)
        falhou!
        expect(conversa.reload.assignee).to eq(ana)
        expect(faixa).to include('estado' => 'esperando', 'chamado' => false)
        o_cliente_volta!
        expect(falas).to eq(['Vale até março.'] * 2)
      end

      it 'a fala que falha depois de respondida volta para a equipe, e "Tentar de novo" manda outra' do
        o_agente_passou!
        escolher!
        o_agente_volta!
        expect(registros.last.metadata['passo']).to eq('respondido')

        falhou!
        expect(conversa.reload.assignee).to eq(ana)
        expect(faixa).to include('estado' => 'falhou')

        tocar('tentar')
        o_agente_volta!
        expect(falas.size).to eq(2)
        expect(fala).not_to be_failed
        expect(faixa).to be_nil
      end

      # O reenvio pela conversa apaga o que a mensagem guardava (MessagesController#retry).
      it 'a que falhou e foi reenviada pela conversa também responde' do
        o_agente_passou!
        escolher!
        o_agente_volta!
        falhou!
        fala.update!(status: :sent, content_attributes: {})
        expect(faixa).to be_nil

        falhou!
        expect(faixa).to include('estado' => 'falhou')
      end

      it 'a falha de outra mensagem do agente não reabre a pergunta' do
        o_agente_passou!
        escolher!
        o_agente_volta!
        falhou!(escrever(:outgoing, 'Mais alguma coisa?', sender: vinculo.agent_bot))
        expect(registros.last.metadata['passo']).to eq('respondido')
      end
    end

    it 'a conversa que outra pessoa assumiu depois do toque fica com ela' do
      bruno = create(:user, account: account, role: :agent, name: 'Bruno Exemplo')
      o_agente_passou!
      escolher!
      conversa.reload.update!(assignee: bruno)
      o_agente_volta!
      expect(falas).to be_empty
      expect(conversa.reload.assignee).to eq(bruno)
      expect(Carteira::Confirmacao.sole.documento).to eq(cpf)
    end

    it 'quem tocou e pegou a conversa para si não impede o agente de responder' do
      o_agente_passou!
      conversa.reload.update!(assignee: nil)
      escolher!
      conversa.reload.update!(assignee: ana)
      o_agente_volta!
      expect(falas.size).to eq(1)
    end

    describe 'o cliente escreveu enquanto a volta estava a caminho' do
      # Resolvido, com o agente quase falando.
      def a_caminho!(**params)
        o_agente_passou!(**params)
        escolher!
        Carteira::ComAEquipe::Reconhecido.new(conversa).reconhecer!(cpf)
        Carteira::ComAEquipe.seguir(Carteira::ComAEquipe.ultimo(conversa), 'aplicando', aplicado: true)
      end

      def falou_no_turno_dele!
        create(:message, account: account, conversation: conversa, inbox: canal.inbox, message_type: :outgoing, sender: vinculo.agent_bot,
                         content: 'Em março.', content_attributes: { 'autonomia_reply_to_message_id' => pergunta.id })
      end

      it 'respondido no turno dele, o agente não responde de novo' do
        volta = a_caminho!
        expect(consultar).to eq('seguros')
        falou_no_turno_dele!

        expect(Carteira::ComAEquipe::Evento.new(volta).motivo_para_calar(conversa.reload)).to eq('ja_publicado')
        travel_to(21.minutes.from_now) { expect(faixa).to be_nil }
        o_agente_volta!
        expect(falas).to eq(['Em março.'])
        expect(registros.last.metadata['passo']).to eq('respondido')
      end

      it 'se a resposta daquele turno não saiu, a volta sai' do
        a_caminho!
        expect(consultar).to eq('seguros')
        o_agente_volta!
        expect(falas).to eq(['Vale até março.'])
      end

      it 'a resposta de outro assunto não cala a de cobertura' do
        volta = a_caminho!(cobertura: true)
        expect(consultar).to eq('seguros')
        falou_no_turno_dele!
        expect(Carteira::ComAEquipe::Evento.new(volta).motivo_para_calar(conversa.reload)).to be_nil
      end
    end

    it 'na volta, a consulta que erra e depois acerta não cala a resposta dela' do
      o_agente_passou!
      escolher!
      volta = Carteira::ComAEquipe.seguir(Carteira::ComAEquipe.ultimo(conversa), 'aplicando', aplicado: true)
      evento = Carteira::ComAEquipe::Evento.new(volta)
      delivery = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: vinculo, evento: evento.tipo,
                                                        marca_do_evento: evento.marca)
      %i[cpf_nao_escrito seguros].each do |situacao|
        Carteira::ComAEquipe::Motivo.anotar(delivery, agent, situacao, pedido: {})
      end

      expect(delivery.falta_no_seguro).to be_nil
      expect(registros.last.metadata['passo']).to eq('aplicando')
      expect(evento.motivo_para_calar(conversa.reload)).to be_nil
    end

    it 'se o processo morre com a conversa na mão do agente, ela volta para a equipe' do
      o_agente_passou!
      escolher!
      parado = Carteira::ComAEquipe.seguir(Carteira::ComAEquipe.ultimo(conversa), 'aplicando', aplicado: true)
      Carteira::ComAEquipe::Devolver.new(conversa.reload, parado).call(desde: pergunta.created_at)
      expect(conversa.reload.assignee).to be_nil
      parado.update!(created_at: 1.hour.ago)
      expect(faixa).to include('estado' => 'falhou')

      Carteira::ComAEquipeJob.new.perform(parado.id)
      expect(conversa.reload.assignee).to eq(ana)
      expect(faixa).to include('estado' => 'falhou')
    end

    it 'a recusa que tentar de novo não resolve volta à pergunta' do
      o_agente_passou!
      escolher!
      apolice.destroy!
      o_agente_volta!
      expect(Carteira::ComAEquipe.ultimo(conversa).metadata).to include('motivo' => 'QUEM', 'passo' => 'pedindo')
    end

    it 'o toque num passo que outra pessoa já andou é recusado' do
      o_agente_passou!
      velho = faixa['evento']
      escolher!
      tocar('cliente', evento: velho, cliente: "pessoa:#{apolice.contact_id}")
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('error' => 'mudou')
    end

    it 'só quem vê a conversa, numa conta com a carteira' do
      o_agente_passou!
      faixa(quem: create(:user, account: account, role: :agent))
      expect(response).to have_http_status(:unauthorized)

      sem_a_carteira!(account)
      faixa
      expect(response).to have_http_status(:not_found)
    end
  end

  it 'o app conectado não resolve: só na tela, com a frase nos dois idiomas' do
    trava = Carteira::ComAEquipe::SO_NA_TELA_DOS_APPS
    rotas = Rails.application.routes.routes.map do |rota|
      "#{rota.verb} #{Autonomia::Guide::Rotas.recurso(rota.path.spec.to_s.sub('(.:format)', ''))}"
    end
    expect(rotas).to include(*trava.keys)
    expect(Mcp::Plataforma::Acoes.lista_so_na_tela).to include(trava)
    expect(%i[en pt_BR].map { |idioma| I18n.exists?('autonomia.guide.only_on_screen.seguro_com_a_equipe', idioma) }).to eq([true, true])
  end
end
