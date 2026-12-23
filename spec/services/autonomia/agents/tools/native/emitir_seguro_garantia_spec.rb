require 'rails_helper'

# #3967 — a emissão pela ferramenta: só com a minuta na conversa e o sim do cliente. A trava contra a segunda emissão tem spec
# própria (`seguro_garantia/emissao_spec`). A Akad é de mentira (`AkadGarantia`).
RSpec.describe Autonomia::Agents::Tools::Native::EmitirSeguroGarantia do
  include AkadGarantia

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:conversa) { create(:conversation, account: account, assignee: nil) }
  let(:agente) { Autonomia::Agents::Agent.create!(account: account, name: 'Garantia', agent_type: 'custom') }
  let(:emissoes) { Autonomia::Agents::EmissaoDeGarantia }
  let(:cotacao) { cotacao_de_garantia(conversa, agente) }
  let(:no_turno) { Autonomia::Agents::Tools::Native::SeguroGarantia::CotacaoNoTurno }

  around { |exemplo| no_ambiente_da_akad { exemplo.run } }

  before do
    enable_test_encryption!
    travel_to Time.utc(2026, 12, 16, 15, 0, 0)
    acesso_akad(agente)
    stub_request(:get, "#{AkadGarantia::API}/reports/api/policies/installments/NoAut")
      .with(query: hash_including('number' => AkadGarantia::CERTIFICADO)).to_return(status: 200, body: akad_fixture('boletos').to_json)
  end

  # Cada chamada é o turno de um "sim" novo, a não ser que o exemplo passe o turno.
  def emitir(turno: turno_do_sim(conversa), **troca)
    saida = described_class.new(agent: agente, params: aceite_da_garantia(**troca), delivery: turno).call
    saida.start_with?('{') ? JSON.parse(saida) : saida
  end

  def notas
    conversa.messages.where(private: true).pluck(:content)
  end

  it 'emite, guarda o sim do cliente sem o e-mail, e a segunda chamada não emite de novo', :aggregate_failures do
    pedidos = stub_akad
    minuta_na_conversa(cotacao)

    expect(emitir).to include('situacao' => 'emitida', 'certificado' => AkadGarantia::CERTIFICADO, 'valor_garantido' => 'R$ 12.000,00',
                              'primeiro_vencimento' => '01/02/2030')
    expect(emitir).to include('situacao' => 'emitida', 'ja_estava_emitida' => true)
    expect(pedidos[:emissao]).to have_been_requested.once
    expect(emissoes.sole.aceite).to include('preco' => 250.0, 'parcela' => include('vezes' => 2, 'valor' => 125.0))
    expect(emissoes.sole.aceite).to have_key('mensagem')
    expect(emissoes.sole.to_json).not_to include('cliente@exemplo.test')
    expect(Autonomia::Agents::Contratados::AcompanharGarantiaJob).to have_been_enqueued.with(emissoes.sole.id).at_least(:once)
    expect(no_turno.texto(conversation: conversa, agent: agente)).to include('"situacao":"emitida"')
  end

  # #4017: o órgão sem telefone na Receita. A Akad recusa sem ele, e o número da conversa vai no lugar.
  it 'segurado sem telefone: a emissão leva o número do WhatsApp da conversa', :aggregate_failures do
    pedidos = stub_akad
    pessoais = cotacao.dados_pessoais
    cotacao.update!(dados_pessoais: pessoais.merge('para_emitir' => pessoais['para_emitir'].merge(
      'segurado' => pessoais.dig('para_emitir', 'segurado').merge('phoneNumber' => '')
    )))
    conversa.contact.update!(phone_number: '+5511937010000')
    minuta_na_conversa(cotacao)

    expect(emitir).to include('situacao' => 'emitida')
    expect(a_request(:post, "#{AkadGarantia::API}/quotation/api/proposal")
      .with(body: hash_including('PersonalData' => hash_including('phoneNumber' => '(11) 93701 0000')))).to have_been_made.once
    expect(a_request(:post, "#{AkadGarantia::API}/checkout/api/checkout")
      .with(body: hash_including('insuredData' => hash_including('phoneNumber' => '(11) 93701 0000')))).to have_been_made.once
    expect(pedidos[:proposta]).to have_been_requested.once
  end

  it 'o número da conversa só vale do Brasil: outro sai vazio, sem virar um DDD falso', :aggregate_failures do
    conversa = Struct.new(:contact)
    contato = Struct.new(:phone_number)
    numeros = ['+5511937010000', '+551131133000', '+14155552671', '+351912345678', nil].map do |numero|
      Autonomia::Agents::Tools::Native::SeguroGarantia::QuemPede.da_conversa(conversa.new(contato.new(numero)))
    end

    expect(numeros).to eq(['(11) 93701 0000', '(11) 3113 3000', '', '', ''])
    expect(Autonomia::Agents::Tools::Native::SeguroGarantia::QuemPede.da_conversa(conversa.new(nil))).to eq('')
  end

  it 'a lista sem a primeira parcela desta emissão: não diz vencimento nenhum', :aggregate_failures do
    stub_akad
    minuta_na_conversa(cotacao)
    segundo, primeiro = akad_fixture('boletos')

    [[segundo], [segundo.merge('number' => '2/3')], [primeiro.merge('number' => '1/3')]].each do |lista|
      stub_request(:get, "#{AkadGarantia::API}/reports/api/policies/installments/NoAut")
        .with(query: hash_including('number' => AkadGarantia::CERTIFICADO)).to_return(status: 200, body: lista.to_json)

      expect(emitir).to include('situacao' => 'emitida', 'valor_garantido' => 'R$ 12.000,00')
      expect(emitir).not_to have_key('primeiro_vencimento')
    end
  end

  it 'sem o sim, sem e-mail válido, com parcela que não existe ou com a minuta errada: nada é chamado', :aggregate_failures do
    pedidos = stub_akad
    minuta_na_conversa(cotacao)

    expect(emitir(resumo_confirmado: false)).to eq(described_class::TEXTO_SEM_SIM)
    expect(emitir(email: 'sem-arroba', parcelas: 9)).to include('parcelas, email')
    expect(emitir(numero_da_minuta: '999')).to eq(described_class::TEXTO_SEM_COTACAO)
    expect(emitir(valor_garantido: 99_000)).to eq(described_class::TEXTO_OUTRO_VALOR)
    expect(pedidos[:login]).not_to have_been_requested
  end

  it 'a minuta não chegou ao cliente: marca a minuta e não emite', :aggregate_failures do
    pedidos = stub_akad
    minuta_na_conversa(cotacao, status: :failed)
    turno = turno_do_sim(conversa)

    expect(emitir(turno: turno)).to eq(described_class::TEXTO_SEM_MINUTA)
    expect(turno.cartoes).to eq([described_class::Minuta.cartao(cotacao)])
    expect(pedidos[:proposta]).not_to have_been_requested
  end

  it 'a minuta ainda está na fila do WhatsApp: espera, sem mandar outra; aceita pelo canal, emite', :aggregate_failures do
    stub_akad
    canal = create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false)
    no_whatsapp = create(:conversation, account: account, inbox: canal.inbox, assignee: nil)
    minuta = minuta_na_conversa(cotacao_de_garantia(no_whatsapp, agente))
    turno = turno_do_sim(no_whatsapp)

    expect(emitir(turno: turno)).to eq(described_class::TEXTO_SEM_MINUTA)
    expect(turno.cartoes).to be_empty
    minuta.update!(source_id: 'wamid.teste')
    # O "sim" de antes de a minuta chegar não vale: ele ainda não tinha visto o PDF.
    expect(emitir(turno: turno)).to eq(described_class::TEXTO_SEM_SIM)
    expect(emitir(turno: turno_do_sim(no_whatsapp))).to include('situacao' => 'emitida')
  end

  it 'a minuta parada há mais de dez minutos: avisa a equipe, em vez de repetir que está saindo', :aggregate_failures do
    stub_akad
    canal = create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false)
    no_whatsapp = create(:conversation, account: account, inbox: canal.inbox, assignee: nil)
    minuta_na_conversa(cotacao_de_garantia(no_whatsapp, agente), created_at: 11.minutes.ago)

    expect(emitir(turno: turno_do_sim(no_whatsapp))).to eq(described_class::TEXTO_MINUTA_FALHOU)
    expect(no_whatsapp.messages.where(private: true).sole.content).to include(AkadGarantia::MINUTA)
  end

  describe 'o sim do cliente' do
    it 'de antes da minuta não vale', :aggregate_failures do
      pedidos = stub_akad
      turno = turno_do_sim(conversa)
      minuta_na_conversa(cotacao)

      expect(emitir(turno: turno)).to eq(described_class::TEXTO_SEM_SIM)
      expect(pedidos[:login]).not_to have_been_requested
    end

    it 'escrito nos segundos em que a minuta ainda estava saindo não vale: ele não tinha visto o PDF', :aggregate_failures do
      pedidos = stub_akad
      minuta_na_conversa(cotacao, created_at: 3.seconds.ago)

      expect(emitir(turno: turno_do_sim(conversa))).to eq(described_class::TEXTO_SEM_SIM)
      expect(pedidos[:login]).not_to have_been_requested
    end

    it 'seguido de "obrigado" depois que a minuta chegou: o sim continua sendo o de antes, e não vale', :aggregate_failures do
      pedidos = stub_akad
      minuta_na_conversa(cotacao, created_at: 11.seconds.ago)
      cliente_escreve(conversa, 'Sim').update!(created_at: 2.seconds.ago)
      juntas = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil,
                                                      origin_message_id: cliente_escreve(conversa, 'Obrigado').id)

      expect(emitir(turno: juntas)).to eq(described_class::TEXTO_SEM_SIM)
      expect(pedidos[:login]).not_to have_been_requested

      create(:message, account: account, inbox: conversa.inbox, conversation: conversa, message_type: :outgoing, content: 'Viu a minuta?')
      expect(emitir).to include('situacao' => 'emitida')
    end

    it 'mensagem antiga importada do WhatsApp depois da minuta não anula o sim' do
      stub_akad
      minuta_na_conversa(cotacao)
      cliente_escreve(conversa, 'Bom dia').update!(created_at: 3.days.ago, additional_attributes: { 'trazida_id' => '7' })
      cliente_escreve(conversa, 'Sim')

      expect(emitir).to include('situacao' => 'emitida')
    end

    it 'com o segundo pedaço da nossa resposta entre as duas, continua não valendo: o turno lê as duas juntas' do
      stub_akad
      minuta_na_conversa(cotacao, created_at: 11.seconds.ago)
      cliente_escreve(conversa, 'Sim').update!(created_at: 3.seconds.ago)
      create(:message, account: account, inbox: conversa.inbox, conversation: conversa, message_type: :outgoing, content: 'Posso emitir?',
                       content_attributes: { 'autonomia_chunk_index' => 1 })

      expect(emitir).to eq(described_class::TEXTO_SEM_SIM)
    end

    it 'ele escreve "espere" enquanto a proposta vai: não emite, e a garantia fica livre', :aggregate_failures do
      pedidos = stub_akad
      minuta_na_conversa(cotacao)
      stub_request(:post, "#{AkadGarantia::API}/quotation/api/proposal").to_return do
        cliente_escreve(conversa, 'Espere')
        { status: 200, body: akad_fixture('cotacao').to_json }
      end

      expect(emitir).to eq(described_class::TEXTO_CLIENTE_ESCREVEU)
      expect(pedidos[:emissao]).not_to have_been_requested
      expect(emissoes.count).to eq(0)
    end

    it 'alguém da equipe assume a conversa enquanto a proposta vai: não emite, e a equipe conclui', :aggregate_failures do
      pedidos = stub_akad
      minuta_na_conversa(cotacao)
      pessoa = create(:user, account: account)
      stub_request(:post, "#{AkadGarantia::API}/quotation/api/proposal").to_return do
        conversa.update_columns(assignee_id: pessoa.id) # rubocop:disable Rails/SkipsModelValidations
        { status: 200, body: akad_fixture('cotacao').to_json }
      end

      expect(emitir).to eq(described_class::TEXTO_DA_EQUIPE)
      expect(pedidos[:emissao]).not_to have_been_requested
      expect(emissoes.count).to eq(0)
    end

    it 'alguém da equipe já estava na conversa quando a emissão começou: também não emite', :aggregate_failures do
      pedidos = stub_akad
      minuta_na_conversa(cotacao)
      turno = turno_do_sim(conversa)
      conversa.update!(assignee: create(:user, account: account))

      expect(emitir(turno: turno)).to eq(described_class::TEXTO_DA_EQUIPE)
      expect(pedidos[:proposta]).not_to have_been_requested
      expect(emissoes.count).to eq(0)
    end

    it 'a mensagem nova que o turno leu volta ao modelo uma vez; a chamada seguinte emite', :aggregate_failures do
      stub_akad
      minuta_na_conversa(cotacao)
      turno = turno_do_sim(conversa)
      nova = cliente_escreve(conversa, 'Em duas vezes mesmo')
      turno.leitura = instance_double(Autonomia::Agents::Operate::LeituraNoTurno, ler_agora: nil)
      turno.ler_no_turno([nova.id])

      expect(emitir(turno: turno)).to eq(described_class::TEXTO_CLIENTE_ESCREVEU)
      expect(emitir(turno: turno)).to include('situacao' => 'emitida')
    end

    it 'o turno do aviso do sistema (o lembrete de vencimento) não emite', :aggregate_failures do
      pedidos = stub_akad
      minuta_na_conversa(cotacao)
      turno = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil, evento: 'lembrete_de_vencimento')

      expect(emitir(turno: turno)).to eq(described_class::TEXTO_TURNO_DE_EVENTO)
      expect(pedidos[:emissao]).not_to have_been_requested
      expect(emissoes.count).to eq(0)
    end

    it 'na ligação não há mensagem: vale o que foi dito, e a ligação fica no registro', :aggregate_failures do
      stub_akad
      minuta_na_conversa(cotacao)
      turno = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil)
      turno.na_ligacao!(instance_double(Call, id: 42))

      expect(emitir(turno: turno)).to include('situacao' => 'emitida')
      expect(emissoes.sole.aceite).to include('ligacao' => 42, 'preco' => 250.0)
      expect(emissoes.sole.aceite).not_to have_key('mensagem')
    end

    it 'na ligação, o "espere" escrito no WhatsApp enquanto a proposta vai também segura a emissão', :aggregate_failures do
      pedidos = stub_akad
      minuta_na_conversa(cotacao)
      turno = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil)
      turno.na_ligacao!(instance_double(Call, id: 42))
      stub_request(:post, "#{AkadGarantia::API}/quotation/api/proposal").to_return do
        cliente_escreve(conversa, 'Espere')
        { status: 200, body: akad_fixture('cotacao').to_json }
      end

      expect(emitir(turno: turno)).to eq(described_class::TEXTO_CLIENTE_ESCREVEU)
      expect(pedidos[:emissao]).not_to have_been_requested
    end
  end

  it 'com responsável na conversa, a minuta não chega ao cliente: a equipe conclui, sem chamar a Akad', :aggregate_failures do
    pedidos = stub_akad
    cotacao
    conversa.update!(assignee: create(:user, account: account))

    expect(emitir).to eq(described_class::TEXTO_DA_EQUIPE)
    expect(pedidos[:login]).not_to have_been_requested
  end

  it 'já emitida, e cotada de novo com outro valor: responde e conta no contexto o valor da apólice', :aggregate_failures do
    stub_akad
    minuta_na_conversa(cotacao)
    emitir
    minuta_na_conversa(cotacao_de_garantia(conversa, agente, numero: '444', valor_garantido: 99_000.0))

    expect(emitir(numero_da_minuta: '444', valor_garantido: 99_000)).to include('ja_estava_emitida' => true, 'valor_garantido' => 'R$ 12.000,00')
    expect(no_turno.texto(conversation: conversa, agent: agente)).to include('R$ 12.000,00')
    expect(no_turno.texto(conversation: conversa, agent: agente)).not_to include('99.000')
  end

  it 'já emitida, e o pedido de agora tem outro nome: a equipe confere, e o cliente não ouve que já tem', :aggregate_failures do
    pedidos = stub_akad
    minuta_na_conversa(cotacao_de_garantia(conversa, agente, garantia: { outra_garantia: 'lote 1' }))
    emitir

    minuta_na_conversa(cotacao_de_garantia(conversa, agente, numero: '444', garantia: { outra_garantia: 'Lote nº 01' }))
    expect(emitir(numero_da_minuta: '444')).to include('ja_estava_emitida' => true)

    minuta_na_conversa(cotacao_de_garantia(conversa, agente, numero: '555', garantia: { outra_garantia: 'garantia adicional do lote 1' }))
    expect(emitir(numero_da_minuta: '555')).to eq(described_class::TEXTO_DA_EQUIPE)
    expect(notas.sole).to include('555')
    expect(pedidos[:emissao]).to have_been_requested.once
  end

  # #4061: a chave é a mesma, mas o que está escrito não: o cliente não pode ouvir que já tem a garantia que não saiu.
  it 'já emitida, e a de agora tem outra ação, outra modalidade, outro contrato ou outro segurado: a equipe confere', :aggregate_failures do
    pedidos = stub_akad
    primeira = cotacao_de_garantia(conversa, agente, garantia: { modalidade: 'trabalhista', acao: 'cobranca', numero_do_documento: 'CT-A-123/2026' })
    minuta_na_conversa(primeira)
    emitir

    trocas = [{ acao: 'cumprimento_de_sentenca' }, { modalidade: 'execucao_fiscal' }, { numero_do_documento: 'CT-B-123/2026' }]
    trocas.each_with_index do |troca, indice|
      trocada = primeira.cotacao['garantia'].merge(troca.stringify_keys)
      minuta_na_conversa(cotacao_de_garantia(conversa, agente, numero: "n#{indice}", garantia: trocada))
      expect(emitir(numero_da_minuta: "n#{indice}")).to eq(described_class::TEXTO_DA_EQUIPE)
    end

    outro = cotacao_de_garantia(conversa, agente, numero: 'n9', garantia: primeira.cotacao['garantia'])
    segurado = outro.para_emitir['segurado'].merge('identity' => AkadGarantia::OUTRA_PARTE)
    outro.update!(dados_pessoais: outro.dados_pessoais.merge('para_emitir' => outro.para_emitir.merge('segurado' => segurado)))
    minuta_na_conversa(outro)
    expect(emitir(numero_da_minuta: 'n9')).to eq(described_class::TEXTO_DA_EQUIPE)

    minuta_na_conversa(cotacao_de_garantia(conversa, agente, numero: 'n10', garantia: primeira.cotacao['garantia']))
    expect(emitir(numero_da_minuta: 'n10')).to include('ja_estava_emitida' => true)
    expect(pedidos[:emissao]).to have_been_requested.once
  end

  it 'já emitida, e o mesmo número escrito de outro jeito: responde que já tem; a sigla faz outro contrato', :aggregate_failures do
    stub_akad
    minuta_na_conversa(cotacao)
    emitir

    minuta_na_conversa(cotacao_de_garantia(conversa, agente, numero: '444', garantia: { numero_do_documento: 'Pregão nº 12/2026' }))
    expect(emitir(numero_da_minuta: '444')).to include('ja_estava_emitida' => true)

    minuta_na_conversa(cotacao_de_garantia(conversa, agente, numero: '555', garantia: { numero_do_documento: 'OS-12/2026' }))
    expect(emitir(numero_da_minuta: '555')).to eq(described_class::TEXTO_DA_EQUIPE)
  end

  it 'num processo com apólice, a outra ação aparece no contexto ao lado da emitida, e já com a equipe', :aggregate_failures do
    stub_akad
    primeira = cotacao_de_garantia(conversa, agente, garantia: { modalidade: 'trabalhista', acao: 'cobranca' })
    minuta_na_conversa(primeira)
    emitir
    cotacao_de_garantia(conversa, agente, numero: '444', garantia: primeira.cotacao['garantia'].merge('acao' => 'execucao'))

    contexto = no_turno.texto(conversation: conversa, agent: agente)
    expect(contexto).to include('"numero_da_minuta":"444"', '"emissao_com_a_equipe":true', AkadGarantia::MINUTA, '"situacao":"emitida"')
    expect(no_turno.abertura(conversation: conversa, agent: agente)).not_to include('já foi emitido')
  end

  it 'num processo com apólice cuja cotação foi apagada, a equipe confere: não há como saber se é a mesma', :aggregate_failures do
    pedidos = stub_akad
    primeira = cotacao_de_garantia(conversa, agente, garantia: { modalidade: 'trabalhista', acao: 'cobranca' })
    minuta_na_conversa(primeira)
    emitir
    emissoes.sole.update!(cotacao: nil)
    minuta_na_conversa(cotacao_de_garantia(conversa, agente, numero: '444', garantia: primeira.cotacao['garantia'].merge('acao' => 'execucao')))

    expect(emitir(numero_da_minuta: '444')).to eq(described_class::TEXTO_DA_EQUIPE)
    expect(pedidos[:emissao]).to have_been_requested.once
  end

  it 'a minuta não sai da Akad: passa à equipe, sem emitir', :aggregate_failures do
    stub_akad(minuta: 500)
    cotacao

    expect(emitir).to eq(described_class::TEXTO_MINUTA_FALHOU)
    expect(notas.sole).to include(AkadGarantia::MINUTA)
  end

  # Duas garantias na mesma conversa: a última cotada não pode sair no lugar da que o cliente aceitou.
  it 'emite a garantia da minuta aceita, e não a última cotada; a corrigida não vale mais', :aggregate_failures do
    stub_akad
    minuta_na_conversa(cotacao)
    cotacao_de_garantia(conversa, agente, numero: '222', chave_da_garantia: 'g-2')

    expect(emitir).to include('situacao' => 'emitida')
    expect(emissoes.sole.cotacao).to eq(cotacao)
    cotacao_de_garantia(conversa, agente, numero: '333', chave_da_garantia: 'g-2')
    expect(emitir(numero_da_minuta: '222')).to eq(described_class::TEXTO_SEM_COTACAO)
  end

  it 'contragarantia a assinar, pessoa, exigência a conferir ou cotação em análise: é com a equipe, sem chamar a Akad', :aggregate_failures do
    pedidos = stub_akad
    [{ garantia: { contragarantia: true } }, { garantia: { pessoa: true } }, { garantia: { exigencia: true } },
     { garantia: { modalidade: 'civel' } }, { pendente: true }].each_with_index do |caso, indice|
      cotacao_de_garantia(conversa, agente, numero: "n#{indice}", chave_da_garantia: "c#{indice}", **caso)

      expect(emitir(numero_da_minuta: "n#{indice}")).to eq(described_class::TEXTO_DA_EQUIPE)
    end
    expect(notas.size).to eq(5)
    expect(pedidos[:login]).not_to have_been_requested
  end

  # #3984: o que o cliente não soube dizer, o agente supôs; o "sim" ao resumo não basta.
  describe 'cotação com dado suposto' do
    let(:texto_dos_supostos) { format(described_class::TEXTO_SUPOSTOS, supostos: 'inicio: 2026-12-20') }
    let(:suposta) { cotacao_de_garantia(conversa, agente, garantia: { supostos: { 'inicio' => '2026-12-20' } }) }

    # A hora da última recusa, que a pergunta na ligação precisa ter começado depois.
    def perguntado_em
      suposta.reload.cotacao.dig('supostos_perguntados', 'em')
    end

    def agente_pergunta(content: 'O início do contrato é 20/12/2026?')
      create(:message, account: account, inbox: conversa.inbox, conversation: conversa, message_type: :outgoing, content: content,
                       sender: create(:agent_bot, account: account), content_attributes: { 'autonomia_agent_id' => agente.id })
    end

    it 'só emite com a resposta do cliente à pergunta: o sim de antes dela não vale, nem o "obrigado" que chegou antes', :aggregate_failures do
      pedidos = stub_akad
      minuta_na_conversa(suposta)
      turno = turno_do_sim(conversa)

      expect(emitir(turno: turno)).to eq(texto_dos_supostos)
      expect(emitir(turno: turno, supostos_confirmados: true)).to eq(texto_dos_supostos)
      expect(emitir(supostos_confirmados: true)).to eq(texto_dos_supostos)
      expect(pedidos[:login]).not_to have_been_requested

      agente_pergunta
      expect(emitir(supostos_confirmados: true)).to include('situacao' => 'emitida')
      expect(emissoes.sole.aceite).to include('supostos' => { 'inicio' => '2026-12-20' })
      # A que já saiu responde sem perguntar de novo.
      expect(emitir).to include('situacao' => 'emitida', 'ja_estava_emitida' => true)
    end

    it 'a pergunta feita só em áudio conta: quem fala por áudio também fecha' do
      stub_akad
      minuta_na_conversa(suposta)

      expect(emitir).to eq(texto_dos_supostos)
      agente_pergunta(content: '')
      expect(emitir(supostos_confirmados: true)).to include('situacao' => 'emitida')
    end

    it 'a pergunta que o canal recusou não conta' do
      stub_akad
      minuta_na_conversa(suposta)

      expect(emitir).to eq(texto_dos_supostos)
      agente_pergunta.update!(status: :failed)
      expect(emitir(supostos_confirmados: true)).to eq(texto_dos_supostos)
    end

    it 'o preço que chegou não vale pela pergunta que o canal recusou depois dele', :aggregate_failures do
      stub_akad
      minuta_na_conversa(suposta)

      expect(emitir).to eq(texto_dos_supostos)
      agente_pergunta(content: 'O preço é R$ 250,00.')
      agente_pergunta.update!(status: :failed)
      expect(emitir(supostos_confirmados: true)).to eq(texto_dos_supostos)
      agente_pergunta
      expect(emitir(supostos_confirmados: true)).to include('situacao' => 'emitida')
    end

    # #3989: o bloco recusado pode ser o que dizia a data suposta, e o "está certo?" que chegou não basta.
    it 'o bloco com o dado suposto recusado pelo canal e o seguinte entregue: o sim não vale; a pergunta refeita vale', :aggregate_failures do
      stub_akad
      minuta_na_conversa(suposta)

      expect(emitir).to eq(texto_dos_supostos)
      agente_pergunta(content: 'Usei o início em 20/12/2026.').update!(status: :failed)
      agente_pergunta(content: 'Está certo?')
      expect(emitir(supostos_confirmados: true)).to eq(texto_dos_supostos)
      # A falha de antes da pergunta refeita não trava o cliente.
      agente_pergunta
      expect(emitir(supostos_confirmados: true)).to include('situacao' => 'emitida')
    end

    it 'a pergunta que o canal recusa só durante a proposta à Akad não emite: a pergunta volta', :aggregate_failures do
      pedidos = stub_akad
      minuta_na_conversa(suposta)
      expect(emitir).to eq(texto_dos_supostos)
      pergunta = agente_pergunta
      metodo, caminho = AkadGarantia::ROTAS[:proposta]
      stub_request(metodo, "#{AkadGarantia::API}#{caminho}").to_return do
        pergunta.update!(status: :failed)
        { status: 200, body: akad_fixture('cotacao').to_json }
      end

      expect(emitir(supostos_confirmados: true)).to eq(texto_dos_supostos)
      expect(pedidos[:emissao]).not_to have_been_requested
    end

    it 'o bloco que a equipe reenviou pelo painel anula a pergunta: recusado de novo (sem a marca do agente) ou entregue' do
      stub_akad
      minuta_na_conversa(suposta)
      expect(emitir).to eq(texto_dos_supostos)
      create(:message, account: account, inbox: conversa.inbox, conversation: conversa, message_type: :outgoing, status: :failed,
                       content: 'Usei o início em 20/12/2026.', sender: create(:agent_bot, account: account))
      agente_pergunta(content: 'Está certo?')

      expect(emitir(supostos_confirmados: true)).to eq(texto_dos_supostos)
    end

    it 'o bloco reenviado pelo painel que chegou depois do sim não vale pelo sim de antes; a pergunta refeita vale', :aggregate_failures do
      stub_akad
      minuta_na_conversa(suposta)
      expect(emitir).to eq(texto_dos_supostos)
      bloco = agente_pergunta(content: 'Usei o início em 20/12/2026.')
      bloco.update!(status: :failed)
      agente_pergunta(content: 'Está certo?')
      sim = turno_do_sim(conversa)
      bloco.update!(status: :sent)

      expect(emitir(turno: sim, supostos_confirmados: true)).to eq(texto_dos_supostos)
      agente_pergunta
      expect(emitir(supostos_confirmados: true)).to include('situacao' => 'emitida')
    end

    it 'recusada, a chamada repetida no mesmo turno só com o parâmetro trocado não emite', :aggregate_failures do
      stub_akad
      minuta_na_conversa(suposta)

      expect(emitir).to eq(texto_dos_supostos)
      agente_pergunta(content: 'O boleto vence em 30 dias.')
      turno = turno_do_sim(conversa)
      expect(emitir(turno: turno)).to eq(texto_dos_supostos)
      expect(emitir(turno: turno, supostos_confirmados: true)).to eq(texto_dos_supostos)
      agente_pergunta
      expect(emitir(supostos_confirmados: true)).to include('situacao' => 'emitida')
    end

    it 'o boleto de outra garantia, que sai sozinho, não é a pergunta nem anula o sim', :aggregate_failures do
      stub_akad
      minuta_na_conversa(suposta)
      boleto = lambda do
        agente_pergunta(content: nil).update!(content_attributes: { 'autonomia_agent_id' => agente.id, 'autonomia_documento_garantia' => '1' })
      end

      expect(emitir).to eq(texto_dos_supostos)
      boleto.call
      expect(emitir(supostos_confirmados: true)).to eq(texto_dos_supostos)
      agente_pergunta
      turno = turno_do_sim(conversa)
      boleto.call
      expect(emitir(turno: turno, supostos_confirmados: true)).to include('situacao' => 'emitida')
    end

    it 'a emissão em curso não dispensa a pergunta; a que parou no meio pode ter saído e responde em conferência', :aggregate_failures do
      stub_akad
      minuta_na_conversa(suposta)
      outra = emissoes.create!(account: account, conversation: conversa, chave_da_garantia: suposta.chave_da_garantia, tentativa: 'outra',
                               estado: emissoes::EMITINDO, tentada_em: 10.seconds.ago, parcelas: 1)

      expect(emitir(supostos_confirmados: true)).to eq(texto_dos_supostos)
      outra.update!(tentada_em: 10.minutes.ago)
      expect(emitir).to eq(described_class::TEXTO_INCERTA)
    end

    it 'o sim ao primeiro bloco do resumo, antes do bloco que pergunta o suposto, não vale', :aggregate_failures do
      stub_akad
      minuta_na_conversa(suposta)

      expect(emitir).to eq(texto_dos_supostos)
      agente_pergunta(content: 'O preço é R$ 250,00.')
      fechado = cliente_escreve(conversa, 'Fechado')
      agente_pergunta
      no_fechado = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil, origin_message_id: fechado.id)
      expect(emitir(turno: no_fechado, supostos_confirmados: true)).to eq(texto_dos_supostos)
      expect(emitir(turno: turno_do_sim(conversa), supostos_confirmados: true)).to include('situacao' => 'emitida')
    end

    it 'na ligação, só vale uma fala nova do cliente depois da recusa', :aggregate_failures do
      stub_akad
      minuta_na_conversa(suposta)
      fala = ->(lado, texto) { { 'lado' => lado, 'texto' => texto } }
      ligacao = create(:call, conversation: conversa, status: 'in_progress', meta: { 'falas_ao_vivo' => [fala.call('cliente', 'Pode emitir')] })
      turno = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil)
      turno.na_ligacao!(ligacao)

      expect(emitir(turno: turno, supostos_confirmados: true)).to eq(texto_dos_supostos)
      expect(emitir(turno: turno, supostos_confirmados: true)).to eq(texto_dos_supostos)
      # O "pode emitir" de antes, transcrito com atraso, entra antes da fala da agente: não é resposta.
      atrasada = [fala.call('cliente', 'Pode emitir'), fala.call('cliente', 'pode emitir já')]
      ligacao.update!(meta: { 'falas_ao_vivo' => atrasada })
      expect(emitir(turno: turno, supostos_confirmados: true)).to eq(texto_dos_supostos)
      pergunta = fala.call('agente', 'O início é 20/12?').merge('comecou' => perguntado_em + 1)
      ligacao.update!(meta: { 'falas_ao_vivo' => atrasada + [pergunta, fala.call('cliente', 'Isso')] })
      expect(emitir(turno: turno, supostos_confirmados: true)).to include('situacao' => 'emitida')
    end

    # #3988: a fala é gravada quando acaba de ser transcrita.
    it 'na ligação, a fala que já saía na hora da recusa e a frase da espera não são a pergunta', :aggregate_failures do
      stub_akad
      minuta_na_conversa(suposta)
      fala = ->(lado, texto, inicio = {}) { { 'lado' => lado, 'texto' => texto, **inicio } }
      ligacao = create(:call, conversation: conversa, status: 'in_progress', meta: { 'falas_ao_vivo' => [] })
      turno = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil)
      turno.na_ligacao!(ligacao)

      expect(emitir(turno: turno, supostos_confirmados: true)).to eq(texto_dos_supostos)
      recusa = perguntado_em
      falas = [fala.call('agente', 'Vou emitir, um instante', 'comecou' => recusa - 2), fala.call('cliente', 'Tá'),
               fala.call('agente', 'Só mais um instante', 'comecou' => recusa + 1, 'espera' => true), fala.call('cliente', 'Tá bom'),
               fala.call('agente', 'Uma fala de antes desta versão'), fala.call('cliente', 'Pode'),
               fala.call('agente', 'Está certo?', 'comecou' => recusa + 2, 'cortada' => true), fala.call('cliente', 'Pode emitir')]
      ligacao.update!(meta: { 'falas_ao_vivo' => falas })
      expect(emitir(turno: turno, supostos_confirmados: true)).to eq(texto_dos_supostos)

      pergunta = fala.call('agente', 'Usei o início em 20/12. Está certo?', 'comecou' => perguntado_em + 1)
      ligacao.update!(meta: { 'falas_ao_vivo' => falas + [pergunta, fala.call('cliente', 'Está')] })
      expect(emitir(turno: turno, supostos_confirmados: true)).to include('situacao' => 'emitida')
    end

    # #3988: no Live, a transcrição chega fora de ordem; o fim de cada fala no relógio da sessão (`fim_ms`) diz quem veio antes.
    it 'na ligação pelo Live, a resposta é a fala que terminou depois da pergunta, em qualquer ordem de gravação', :aggregate_failures do
      stub_akad
      minuta_na_conversa(suposta)
      fala = ->(lado, texto, inicio = {}) { { 'lado' => lado, 'texto' => texto, **inicio } }
      ligacao = create(:call, conversation: conversa, status: 'in_progress', meta: { 'falas_ao_vivo' => [] })
      turno = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil)
      turno.na_ligacao!(ligacao)

      expect(emitir(turno: turno, supostos_confirmados: true)).to eq(texto_dos_supostos)
      pergunta = fala.call('agente', 'Usei o início em 20/12. Está certo?', 'comecou' => perguntado_em + 1, 'fim_ms' => 50_000)
      # O "sim" dito antes da pergunta, transcrito depois dela.
      antes = [pergunta, fala.call('cliente', 'Sim', 'fim_ms' => 47_000)]
      ligacao.update!(meta: { 'falas_ao_vivo' => antes })
      expect(emitir(turno: turno, supostos_confirmados: true)).to eq(texto_dos_supostos)

      # A resposta, gravada antes da pergunta que terminou de transcrever depois.
      refeita = pergunta.merge('comecou' => perguntado_em + 1, 'fim_ms' => 60_000)
      ligacao.update!(meta: { 'falas_ao_vivo' => antes + [fala.call('cliente', 'Está', 'fim_ms' => 62_000), refeita] })
      expect(emitir(turno: turno, supostos_confirmados: true)).to include('situacao' => 'emitida')
    end

    it 'na ligação, a pergunta dita enquanto o áudio se perdeu na volta do motor não vale', :aggregate_failures do
      stub_akad
      minuta_na_conversa(suposta)
      ligacao = create(:call, conversation: conversa, status: 'in_progress', meta: { 'falas_ao_vivo' => [] })
      turno = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil)
      turno.na_ligacao!(ligacao)

      expect(emitir(turno: turno, supostos_confirmados: true)).to eq(texto_dos_supostos)
      falas = [{ 'lado' => 'agente', 'texto' => 'Usei o dia 20. Está certo?', 'comecou' => perguntado_em + 1 },
               { 'lado' => 'cliente', 'texto' => 'Sim' }]
      ligacao.update!(meta: { 'falas_ao_vivo' => falas, 'audio_perdido_ate' => perguntado_em + 3 })
      expect(emitir(turno: turno, supostos_confirmados: true)).to eq(texto_dos_supostos)
      # Enquanto o áudio ainda volta, nem a pergunta de depois vale.
      falas += [{ 'lado' => 'agente', 'texto' => 'Está certo?', 'comecou' => perguntado_em + 1 }, { 'lado' => 'cliente', 'texto' => 'Sim' }]
      ligacao.update!(meta: { 'falas_ao_vivo' => falas, 'audio_caido' => true })
      expect(emitir(turno: turno, supostos_confirmados: true)).to eq(texto_dos_supostos)
    end

    it 'vencida, responde que venceu, sem perguntar antes' do
      stub_akad
      cotacao_de_garantia(conversa, agente, expira_em: 1.minute.ago, garantia: { supostos: { 'inicio' => '2026-12-20' } })

      expect(emitir).to eq(described_class::TEXTO_VENCIDA)
    end
  end

  it 'o número do documento trocou depois da cotação: a equipe emite, e a nota diz os dois números', :aggregate_failures do
    pedidos = stub_akad
    cotacao_de_garantia(conversa, agente, garantia: { numero_trocado: true, numero_anterior: '012/2026', numero_do_documento: 'CT-45/2027' })

    expect(emitir).to eq(described_class::TEXTO_DA_EQUIPE)
    expect(notas.sole).to include('012/2026', 'CT-45/2027')
    expect(pedidos[:login]).not_to have_been_requested
  end

  it 'a troca do número registrada depois, noutra conversa, também leva a emissão para a equipe', :aggregate_failures do
    pedidos = stub_akad
    outra = create(:conversation, account: account, assignee: nil)
    minuta_na_conversa(cotacao)
    cotacao_de_garantia(outra, agente, numero: '222', chave_da_garantia: 'g-2', chave_anterior: 'g-1')
    expect(emitir).to eq(described_class::TEXTO_DA_EQUIPE)

    nova = cotacao_de_garantia(conversa, agente, numero: '333', chave_da_garantia: 'g-3')
    cotacao_de_garantia(outra, agente, numero: '444', chave_da_garantia: 'g-3', garantia: { numero_trocado: true })
    minuta_na_conversa(nova)
    expect(emitir(numero_da_minuta: '333')).to eq(described_class::TEXTO_DA_EQUIPE)
    expect(pedidos[:login]).not_to have_been_requested
  end

  it 'a minuta vencida não sai mais para o cliente' do
    vencida = cotacao_de_garantia(conversa, agente, expira_em: 1.minute.ago)

    expect(described_class::Minuta.motivo_para_nao_postar(described_class::Minuta.cartao(vencida), conversa)).to eq('cotacao_vencida')
  end

  it 'com a equipe e dado suposto: vai para a equipe, sem pedir a confirmação à toa' do
    stub_akad
    cotacao_de_garantia(conversa, agente, garantia: { exigencia: true, supostos: { 'inicio' => '2026-12-20' } })

    expect(emitir).to eq(described_class::TEXTO_DA_EQUIPE)
  end

  it 'a minuta trocada por outra, que nunca chegou ao cliente, não sai: a emissão diz que venceu', :aggregate_failures do
    pedidos = stub_akad
    cotacao_de_garantia(conversa, agente, expira_em: 1.minute.ago)
    turno = turno_do_sim(conversa)

    expect(emitir(turno: turno)).to eq(described_class::TEXTO_VENCIDA)
    expect(turno.cartoes).to be_empty
    expect(pedidos[:proposta]).not_to have_been_requested
  end

  it 'o preço mudou na proposta: não emite, e a cotação antiga não volta como repetida', :aggregate_failures do
    pedidos = stub_akad(proposta: akad_fixture('cotacao').merge('totalAmount' => 300.0))
    minuta_na_conversa(cotacao)

    expect(emitir).to eq(described_class::TEXTO_VENCIDA)
    expect(cotacao.reload).to be_vencida
    expect(pedidos[:emissao]).not_to have_been_requested
  end

  it 'a Akad não confirmou: a equipe confere, e chamar de novo não emite', :aggregate_failures do
    pedidos = stub_akad(emissao: 502)
    minuta_na_conversa(cotacao)

    2.times { expect(emitir).to eq(described_class::TEXTO_INCERTA) }
    expect(pedidos[:emissao]).to have_been_requested.once
    expect(notas.sole).to include('pode ter sido emitida', AkadGarantia::MINUTA)
    expect(no_turno.texto(conversation: conversa, agent: agente)).to include('em_conferencia')
  end

  it 'a Akad recusou a emissão: nada saiu, e a equipe fica sabendo', :aggregate_failures do
    stub_akad
    stub_request(:post, "#{AkadGarantia::API}/checkout/api/checkout")
      .to_return(status: 400, body: akad_fixture('cotacao_segurado_nao_aceito').to_json)
    minuta_na_conversa(cotacao)

    expect(emitir).to eq(described_class::TEXTO_RECUSADA)
    expect(emissoes.count).to eq(0)
    expect(notas.size).to eq(1)
  end

  describe 'o contexto do turno seguinte' do
    it 'leva cada garantia uma vez, a mais nova primeiro, sem documento de ninguém', :aggregate_failures do
      minuta_na_conversa(cotacao)
      cotacao_de_garantia(conversa, agente, numero: '222', chave_da_garantia: 'g-2', expira_em: 1.hour.ago)

      texto = no_turno.texto(conversation: conversa, agent: agente)

      expect(texto.index('222')).to be < texto.index(AkadGarantia::MINUTA)
      expect(texto).to include('"vencida":true', '"minuta_enviada":true', 'R$ 250,00')
      expect(texto).not_to include(AkadGarantia::ORGAO, 'ACACIAS', '44.44')
    end

    it 'a cotação em análise vai sem o preço, e a ligação não a retoma', :aggregate_failures do
      cotacao_de_garantia(conversa, agente, pendente: true)

      expect(no_turno.texto(conversation: conversa, agent: agente)).not_to include('R$')
      expect(no_turno.abertura(conversation: conversa, agent: agente)).to be_nil
    end

    it 'a primeira frase da ligação acompanha em que pé a garantia está', :aggregate_failures do
      cotacao
      expect(no_turno.abertura(conversation: conversa, agent: agente)).to include('já tinha cotado')
      minuta_na_conversa(cotacao)
      expect(no_turno.abertura(conversation: conversa, agent: agente)).to include('te mandei pelo WhatsApp a minuta')
      cotacao.update!(expira_em: 1.hour.ago)
      expect(no_turno.abertura(conversation: conversa, agent: agente)).to include('o preço já venceu')
    end

    it 'sem cotação, nada' do
      expect(no_turno.texto(conversation: conversa, agent: agente)).to be_nil
    end
  end
end
