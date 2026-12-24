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

  def consultar(acao: nil, **params)
    saida, veio = ferramentas.executar(consulta::SLUG, params.to_json, call_id: SecureRandom.hex(4))
    expect(veio).to eq(acao)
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
    outra = conversa_na(create(:inbox, account: account))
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
      expect { resposta = consultar(cobertura: true, acao: :vai_por_escrito) }.to have_enqueued_job(volta).once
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

    it 'não fica pronta a tempo: a resposta vai por escrito depois, e o resumo sabe que ela já vai' do
      stub_const("#{described_class}::ESPERA", 0.seconds)

      resposta = nil
      expect { resposta = consultar(cobertura: true, acao: :vai_por_escrito) }
        .to have_enqueued_job(volta).with(conversa.id, include('agente' => agent.id, 'apolice' => apolice.id))
      expect(resposta).to include('situacao' => 'lendo', 'orientacao' => described_class::ORIENTACOES[:lendo])
      expect(call.reload.meta[described_class::A_CAMINHO]).to be(true)
    end

    it 'a leitura que desistiu não deixa ninguém esperando na linha' do
      Carteira::Coberturas.pedir(apolice, agora: true)
      Carteira::Coberturas.desistiu!(apolice.reload)
      allow(described_class).to receive(:sleep)

      expect(described_class.leu?(apolice)).to be(false)
      expect(described_class).not_to have_received(:sleep)
    end
  end

  it 'as orientações da ligação em que ele fica sem os seguros também começam pela emergência' do
    expect(described_class::ORIENTACOES.except(:lendo).values).to all(start_with(consulta::EMERGENCIA))
    expect(described_class::ORIENTACOES.keys - consulta::ORIENTACOES.keys).to be_empty
  end
end
