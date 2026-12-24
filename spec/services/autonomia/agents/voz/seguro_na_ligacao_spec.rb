require 'rails_helper'

# #4147 — o cliente liga e recebe a mesma resposta sobre o seguro que teria no texto. Os dados são fictícios.
RSpec.describe Autonomia::Agents::Voz::SeguroNaLigacao, :aggregate_failures do
  let(:consulta) { Autonomia::Agents::Tools::Native::SegurosDoCliente }
  let(:account) { com_a_carteira!(conta_da_fase2).tap { |conta| conta.enable_features!(consulta::FLAG) } }
  let(:agent) { ligar_o_seguro_no!(criar_principal(account)) }
  let(:canal) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:conversa) { conversa_na(canal.inbox, source_id: '5511900000031') }
  let(:call) { create(:call, conversation: conversa, provider: :whatsapp, status: 'in_progress') }
  let(:ferramentas) { Autonomia::Agents::Voz::Ferramentas.new(agent: agent, conversation: conversa, call: call) }
  let(:cpf) { '10020030088' }
  let!(:apolice) do
    create(:carteira_apolice, account: account, dono_documento: cpf, numero: 'EX-000111', numero_chave: 'EX000111', placa: 'ABC1D23')
  end

  before { ferramentas.leu('Atenda bem.') }

  def conversa_na(inbox, **vinculo)
    contato = create(:contact, account: account)
    create(:conversation, account: account, inbox: inbox, contact: contato,
                          contact_inbox: create(:contact_inbox, contact: contato, inbox: inbox, **vinculo))
  end

  def consultar(**params)
    saida, acao = ferramentas.executar(consulta::SLUG, params.to_json, call_id: SecureRandom.hex(4))
    expect(acao).to be_nil
    JSON.parse(saida)
  end

  def nome_nas_ferramentas(conversation)
    Autonomia::Agents::Voz::Ferramentas.new(agent: agent, conversation: conversation).schemas_do_apoio.pluck(:name)
  end

  def reconhecer_pela_ficha
    conversa.contact.update!(phone_number: '+5511900000031')
    apolice.update!(contact: conversa.contact)
  end

  it 'vai à ligação do WhatsApp oficial, e não à dos outros canais nem à da corretora sem seguro' do
    # No site o texto consulta, e a ligação não: ela é só do WhatsApp.
    outra = conversa_na(create(:channel_widget, account: account).inbox)
    expect(consulta.no_turno?(outra)).to be(true)
    partes = ->(conversation) { Autonomia::Agents::Voz::Instrucao.partes(agent: agent, conversation: conversation) }

    expect(nome_nas_ferramentas(conversa)).to include(consulta::SLUG)
    expect(Autonomia::Agents::Voz::Instrucao.juntar(partes.call(conversa))).to end_with(described_class::BLOCO)
    expect(nome_nas_ferramentas(outra)).not_to include(consulta::SLUG)
    expect(partes.call(outra)[:seguro]).to be_nil

    apolice.destroy!
    expect(nome_nas_ferramentas(conversa)).not_to include(consulta::SLUG)
  end

  it 'sem a opção ligada, a agente não consulta nem fala do seguro' do
    ligar_o_seguro_no!(agent, ligado: false)

    expect(nome_nas_ferramentas(conversa)).not_to include(consulta::SLUG)
    expect(Autonomia::Agents::Voz::Instrucao.partes(agent: agent.reload, conversation: conversa)[:seguro]).to be_nil
  end

  it 'quem liga do número da ficha ouve o seguro dele sem dizer nada, com os dados antes da orientação' do
    reconhecer_pela_ficha

    resposta = consultar
    expect(resposta['seguros'].pluck('numero_da_apolice')).to eq(['EX-000111'])
    expect(resposta.keys).to eq(%w[situacao hoje seguros orientacao])
  end

  it 'quem já confirmou no texto não confirma de novo na ligação, e o contrário também' do
    create(:message, account: account, inbox: canal.inbox, conversation: conversa, message_type: :incoming, content: "meu cpf #{cpf}")
    Carteira::ClienteDoNumero.new(account, conversa.contact_inbox).confirmar(cpf: cpf, placa: 'ABC1D23')

    expect(consultar['situacao']).to eq('seguros')
  end

  it 'o CPF falado vale, e o número fica reconhecido no texto' do
    expect(consultar).to include('situacao' => 'precisa_confirmar', 'orientacao' => described_class::ORIENTACOES[:precisa_confirmar])
    expect(consultar(cpf: '100.200.300-88', placa: 'ABC1D23')['situacao']).to eq('seguros')
    expect(Carteira::ClienteDoNumero.new(account, conversa.contact_inbox).documento).to eq(cpf)
  end

  it 'o CPF que está na memória da ficha, e não na voz de quem liga, não abre o seguro' do
    ferramentas.leu('Pedido de antes: CPF 100.200.300-88, placa ABC1D23')

    expect(consultar(cpf: cpf, placa: 'ABC1D23')).to include('situacao' => 'cpf_nao_escrito',
                                                             'orientacao' => described_class::ORIENTACOES[:cpf_nao_escrito])
    expect(Carteira::Confirmacao.count).to eq(0)
  end

  it 'o CPF de outra ficha não abre nada sem o outro dado certo' do
    expect(consultar(cpf: cpf)['situacao']).to eq('falta_dado')
    expect(consultar(cpf: cpf, placa: 'XYZ9A87')['situacao']).to eq('nao_bateu')
  end

  it 'na batida, só com a placa, vem o telefone da assistência' do
    guardar_pdf_na(apolice)
    apolice.update!(coberturas: { 'linhas' => [{ 'nome' => 'Guincho', 'contratada' => true, 'telefone' => '0800 000 0004' }] },
                    coberturas_do_pdf: apolice.pdf.blob_id)

    expect(consultar(placa: 'ABC1D23')).to include('situacao' => 'falta_cpf', 'assistencia' => include('telefones' => ['Guincho: 0800 000 0004']))
  end

  describe 'a apólice que ainda não foi lida' do
    let(:volta) { Autonomia::Agents::Operate::CoberturaLidaJob }

    before do
      reconhecer_pela_ficha
      guardar_pdf_na(apolice)
      allow(Carteira::Coberturas).to receive(:liberada?).and_return(true)
    end

    it 'fica pronta enquanto ele espera: a resposta sai na ligação, e a volta fica agendada para quem desligar antes de ouvir' do
      allow(described_class).to receive(:sleep) do
        apolice.reload.update!(coberturas: { 'linhas' => [{ 'nome' => 'Vidros', 'contratada' => true }] })
      end

      resposta = nil
      expect { resposta = consultar(cobertura: true) }.to have_enqueued_job(volta).once
      expect { consultar(cobertura: true) }.not_to have_enqueued_job(volta)
      expect(resposta['situacao']).to eq('seguros')
      expect(resposta['seguros'].sole['coberturas']).to eq(['Vidros'])
      evento = Autonomia::Agents::Tools::EventoDaCobertura.do_pedido(apolice.reload)
      expect(evento.falas_na_ligacao(conversa)).to be_empty

      antes = { 'lado' => 'agente', 'texto' => 'Um momento.', 'comecou' => 1.minute.ago.to_f }
      espera = { 'lado' => 'agente', 'texto' => 'Ainda vendo.', 'comecou' => 1.minute.from_now.to_f, 'espera' => true }
      fala = { 'lado' => 'agente', 'texto' => 'Tchau!', 'comecou' => 2.minutes.from_now.to_f, 'cortada' => true }
      call.merge_meta!(Waha::Ligacoes::Ia::Ligacao::FALAS => [antes, espera, fala])
      expect(evento.falas_na_ligacao(conversa)).to eq([{ 'lado' => 'agente', 'texto' => 'Tchau!', 'cortada' => true }])
      expect(evento.motivo_para_calar(conversa)).to be_nil

      evento.ouvida!(conversa)
      expect(evento.motivo_para_calar(conversa)).to eq('ja_respondida')
    end

    it 'a segunda consulta na mesma ligação não apaga a resposta que veio depois da primeira' do
      evento = Autonomia::Agents::Tools::EventoDaCobertura.do_pedido(apolice)
      evento.entregue!(conversa, "voz:#{call.id}:100.0")
      call.merge_meta!(Waha::Ligacoes::Ia::Ligacao::FALAS => [{ 'lado' => 'agente', 'texto' => 'Cobre, sim.', 'comecou' => 110.0 }])
      evento.entregue!(conversa, "voz:#{call.id}:200.0")

      expect(evento.falas_na_ligacao(conversa).pluck('texto')).to eq(['Cobre, sim.'])
    end

    it 'a volta guarda a hora do começo da consulta, por mais que ela demore' do
      stub_const("#{described_class}::ESPERA", 0.seconds)
      freeze_time
      comeco = Time.current.to_f
      allow(Carteira::ClienteDoNumero).to receive(:da_conversa).and_wrap_original do |original, *dados|
        travel(5.seconds)
        original.call(*dados)
      end

      expect { consultar(cobertura: true) }.to have_enqueued_job(volta).with(conversa.id, include('falou_em' => comeco))
    end

    it 'não fica pronta a tempo: a resposta vai por escrito depois, e o resumo sabe que ela já vai' do
      stub_const("#{described_class}::ESPERA", 0.seconds)

      resposta = nil
      expect { resposta = consultar(cobertura: true) }
        .to have_enqueued_job(volta).with(conversa.id, include('agente' => agent.id, 'apolice' => apolice.id, 'falou_em' => kind_of(Float))).once
      expect(resposta).to include('situacao' => 'lendo', 'orientacao' => described_class::ORIENTACOES[:lendo])
      expect(call.reload.meta[described_class::A_CAMINHO]).to be(true)
    end

    # O fim da ligação espera menos que ela: sem a marca antes, a pessoa ouviria da equipe e depois receberia a resposta.
    it 'quem desliga durante a espera já tem a volta agendada, e o fim da ligação sabe disso com a ferramenta ainda rodando' do
      marca = described_class::VAI_POR_ESCRITO
      na_espera = nil
      allow(volta).to receive(:set).and_call_original
      allow(described_class).to receive(:sleep) do
        expect(volta).to have_received(:set).once
        na_espera = Thread.current.thread_variable_get(marca)
        apolice.reload.update!(coberturas: { 'linhas' => [] })
      end
      Thread.current.thread_variable_set(marca, nil)

      consultar(cobertura: true)
      expect(na_espera).to be(true)
      expect(volta).to have_received(:set).once
    ensure
      Thread.current.thread_variable_set(described_class::VAI_POR_ESCRITO, nil)
    end

    it 'a leitura que desistiu não deixa ninguém esperando na linha' do
      Carteira::Coberturas.pedir(apolice, agora: true)
      Carteira::Coberturas.desistiu!(apolice.reload)
      allow(described_class).to receive(:sleep)

      expect(described_class.leu?({ 'cobertura' => apolice })).to be(false)
      expect(described_class).not_to have_received(:sleep)
    end
  end

  # #4146 — a parcela e a apólice, pedidas a quem está falando.
  describe 'a parcela e o PDF' do
    let(:volta) { Autonomia::Agents::Operate::CoberturaLidaJob }
    let(:lidas) { { 'linhas' => [{ 'nome' => 'Vidros', 'contratada' => true }], 'pagamento' => { 'quantidade' => 10 }, 'so_dele' => true } }

    around { |example| with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true') { example.run } }

    before do
      Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: canal.inbox, account: account, agent_bot: create(:agent_bot, account: account))
      reconhecer_pela_ficha
      guardar_pdf_na(apolice)
      allow(Carteira::Coberturas).to receive(:liberada?).and_return(true)
    end

    def lida!(guardado = lidas)
      apolice.reload.update!(coberturas: guardado, coberturas_do_pdf: apolice.pdf.blob_id)
    end

    def pdfs = conversa.messages.reload.outgoing.select { |mensagem| mensagem.attachments.any? }

    def evento(assunto) = Autonomia::Agents::Tools::EventoDaCobertura.do_pedido(apolice.reload, assunto)

    it 'a parcela que a apólice diz é respondida na hora' do
      lida!
      resposta = consultar(parcela: true)

      expect(resposta['situacao']).to eq('seguros')
      expect(resposta['seguros'].sole['pagamento']).to include('quantas' => 10)
    end

    it 'o PDF sai no WhatsApp durante a ligação, e a agente só diz que mandou o que saiu' do
      lida!
      resposta = consultar(pdf: 'mandar')

      expect(pdfs.sole.attachments.sole.file.blob).to eq(apolice.pdf.blob)
      expect(resposta['enviado_na_ligacao']).to include('a apólice em PDF')
      expect(resposta['pdf']).to include('enviado_na_ligacao')
      expect(resposta['pdf']).not_to include('junto com a sua resposta')

      expect(consultar(pdf: 'mandar')['pdf']).to eq(consulta::PDF_JA_FOI)
      expect(consultar(pdf: 'mandar_de_novo')).to have_key('enviado_na_ligacao')
      expect(consultar(pdf: 'mandar_de_novo')['pdf']).to eq(Carteira::SegurosParaOAgente::PDF_COM_A_EQUIPE)
      expect(pdfs.size).to eq(2)
    end

    it 'o PDF que virou nota da equipe não é dito como enviado' do
      lida!
      conversa.update!(assignee: create(:user, account: account, role: :agent))

      resposta = consultar(pdf: 'mandar')
      expect(resposta).to have_key('nao_enviado')
      expect(resposta).not_to have_key('enviado_na_ligacao')
    end

    it 'lido enquanto ele espera na linha, o PDF sai ali, e a volta que estava agendada não manda outro' do
      allow(described_class).to receive(:sleep) { lida!(lidas) }

      expect { expect(consultar(pdf: 'mandar')).to have_key('enviado_na_ligacao') }
        .to have_enqueued_job(volta).with(conversa.id, include('assunto' => 'pdf')).once
      expect(pdfs.size).to eq(1)
      expect(evento('pdf').motivo_para_calar(conversa)).to eq('ja_respondida')
      expect(evento('parcela').motivo_para_calar(conversa)).to be_nil
    end

    it 'não lido a tempo, segue por escrito depois da ligação, e cada assunto tem a volta dele' do
      stub_const("#{described_class}::ESPERA", 0.seconds)

      resposta = nil
      expect { resposta = consultar(parcela: true, pdf: 'mandar') }.to have_enqueued_job(volta).twice
      expect(resposta).to include('situacao' => 'lendo', 'pdf' => Carteira::SegurosParaOAgente::PDF_LENDO,
                                  'orientacao' => described_class::ORIENTACOES[:lendo])
      expect(pdfs).to be_empty
      %w[parcela pdf].each { |assunto| expect(evento(assunto).motivo_para_calar(conversa)).to be_nil }
    end
  end

  it 'as orientações da ligação em que ele fica sem os seguros também começam pela emergência' do
    expect(described_class::ORIENTACOES.except(:lendo).values).to all(start_with(consulta::EMERGENCIA))
    expect(described_class::ORIENTACOES.keys - consulta::ORIENTACOES.keys).to be_empty
  end
end
