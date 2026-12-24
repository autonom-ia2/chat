require 'rails_helper'

# #4030 — o que o agente lê dos seguros do cliente confirmado. Os dados são fictícios.
RSpec.describe Carteira::SegurosParaOAgente, :aggregate_failures do
  let(:account) { conta_com_carteira }
  let(:pessoa) { create(:contact, account: account, name: 'Nome Da Ficha') }
  let(:cpf) { '10020030088' }
  let(:dele) { Carteira::Apolice.where(account_id: account.id, dono_documento: cpf) }
  let(:hoje) { Carteira::Selo.hoje(account) }

  def seguro(numero, **campos)
    criar_apolice(pessoa, numero: numero, seguradora: 'Seguradora Exemplo', dono_documento: cpf, **campos)
  end

  def seguros
    described_class.new(account, dele).call[:seguros]
  end

  it 'traz os dados do seguro, sem o CPF, os dados pessoais nem o nome da ficha' do
    seguro('EX-1', bem: 'Carro Exemplo', valor_centavos: 125_050, inicio_vigencia: hoje - 10, fim_vigencia: hoje + 30,
                   segurado_nascimento: '1985-03-10', placa: 'ABC1D23', cep: '01001000')

    expect(seguros).to eq([{ seguro: 1, tipo: 'auto', seguradora: 'Seguradora Exemplo', numero_da_apolice: 'EX-1',
                             o_que_esta_segurado: 'Carro Exemplo',
                             comeca: (hoje - 10).iso8601, termina: (hoje + 30).iso8601, situacao: 'valendo hoje', dias_para_terminar: 30,
                             preco_total_em_reais: 1250.5, pagamento: described_class::SEM_PARCELAS, coberturas: described_class::SEM_COBERTURAS }])
  end

  it 'a placa não vai na descrição do bem, e a que o cliente mandou aponta o seguro dela' do
    seguro('EX-1', bem: 'Carro Exemplo 2022 Placa: ABC1D23', placa: 'ABC1D23', fim_vigencia: hoje + 10)
    seguro('EX-2', bem: 'Carro Exemplo 2022 DEF4G56', fim_vigencia: hoje + 20)
    dos_dois = ->(placa) { described_class.new(account, dele, placa: placa).call[:seguros].pluck(:o_que_esta_segurado, :placa) }

    expect(dos_dois.call('def-4g56')).to eq([['Carro Exemplo 2022', nil], ['Carro Exemplo 2022', described_class::E_A_DELE]])
    expect(dos_dois.call('AAA1B23')).to eq([['Carro Exemplo 2022', nil]] * 2)
    expect(dos_dois.call(nil)).to eq([['Carro Exemplo 2022', nil]] * 2)
  end

  it 'com dois seguros da mesma placa, a marca vai no que a consulta pediu' do
    2.times { |n| seguro("EX-#{n}", bem: 'Carro Exemplo 2022', placa: 'ABC1D23', fim_vigencia: hoje + 10 + n) }
    marcas = ->(**consulta) { described_class.new(account, dele, placa: 'ABC1D23', **consulta).call[:seguros].pluck(:placa) }

    expect(marcas.call).to eq([described_class::E_A_DELE, described_class::TAMBEM_E_A_DELE])
    expect(marcas.call(seguro: '2')).to eq([described_class::TAMBEM_E_A_DELE, described_class::E_A_DELE])
  end

  it 'só os deste CPF, nesta conta, com o que vale primeiro e sem os muito antigos' do
    seguro('VENCIDO', fim_vigencia: hoje - 5)
    seguro('CANCELADO', fim_vigencia: hoje + 90, cancelado_em: Time.current)
    seguro('ANTIGO', fim_vigencia: hoje - 400)
    seguro('VALE', fim_vigencia: hoje + 60)
    seguro('DE-OUTRO', dono_documento: '40050060007')
    seguro('SEM-DONO', dono_documento: nil)
    create(:carteira_apolice, dono_documento: cpf)

    expect(seguros.pluck(:numero_da_apolice, :situacao)).to eq([['VALE', 'valendo hoje'], %w[VENCIDO venceu], %w[CANCELADO cancelado]])
  end

  it 'na renovação antecipada, a que vale hoje vem primeiro, e a nova diz que ainda não começou' do
    antiga = seguro('ANTIGA', fim_vigencia: hoje + 5, renovado_em: Time.current)
    seguro('NOVA', inicio_vigencia: hoje + 5, fim_vigencia: hoje + 370, apolice_anterior: antiga)
    expect(seguros.pluck(:numero_da_apolice, :situacao))
      .to eq([['ANTIGA', 'valendo hoje, e já renovado'], ['NOVA', 'ainda não começou a valer']])

    antiga.update!(fim_vigencia: hoje - 1)
    expect(seguros.pluck(:numero_da_apolice)).to eq(['NOVA'])
  end

  it 'a renovada que terminou fica enquanto a nova não tem dono' do
    seguro('ANTIGA', fim_vigencia: hoje - 5, renovado_em: Time.current)

    expect(seguros.pluck(:situacao)).to eq(['terminou e já foi renovado; a apólice nova está com a equipe'])
  end

  describe 'as coberturas' do
    let(:lidas) do
      [{ 'nome' => 'Vidros', 'contratada' => true, 'limite' => '2 usos', 'franquia' => 'R$ 350,00' },
       { 'nome' => 'Carro reserva', 'contratada' => false }, { 'nome' => 'Colisão', 'contratada' => true, 'conferir' => ['limite'] }]
    end

    def com_coberturas(apolice, linhas = lidas, **mais)
      guardar_pdf_na(apolice)
      apolice.update!(coberturas: { 'linhas' => linhas, **mais }, coberturas_do_pdf: apolice.pdf.blob_id)
    end

    def do_agente(**opcoes)
      described_class.new(account, dele, **opcoes).call[:seguros].pluck(:numero_da_apolice, :coberturas).to_h
    end

    it 'vão no único seguro que vale, numa linha cada, e o vencido fica sem' do
      com_coberturas(seguro('VALE'))
      com_coberturas(seguro('VENCEU', fim_vigencia: hoje - 1))

      expect(do_agente).to eq('VENCEU' => nil,
                              'VALE' => ['Vidros | limite: 2 usos | franquia: R$ 350,00', 'Carro reserva | NÃO contratada',
                                         "Colisão | limite: #{described_class::A_CONFERIR}"])
    end

    it 'com mais de um valendo, só as do seguro pedido, tenha ele número ou não' do
      com_coberturas(seguro('EX-1'))
      com_coberturas(seguro('EX-2'))

      expect(do_agente.values).to eq([described_class::PARA_VER] * 2)
      expect(do_agente(seguro: '2')).to include('EX-1' => described_class::PARA_VER, 'EX-2' => include('Carro reserva | NÃO contratada'))

      Carteira::Apolice.find_by!(numero: 'EX-1').update!(cancelado_em: Time.current)
      expect(do_agente(seguro: '9')['EX-2']).to include('Carro reserva | NÃO contratada')
    end

    it 'as do PDF que foi trocado não valem, e a lista longa avisa que há mais' do
      apolice = com_coberturas(seguro('VALE')) && Carteira::Apolice.find_by!(numero: 'VALE')
      apolice.update!(coberturas_do_pdf: 0)
      expect(do_agente['VALE']).to eq(described_class::SEM_COBERTURAS)
      allow(Carteira::Coberturas).to receive(:liberada?).and_return(true)
      expect { do_agente }.to have_enqueued_job(Carteira::LerCoberturasJob)

      longa = Array.new(60) { |n| { 'nome' => "#{n} #{'x' * 150}", 'contratada' => true } }
      apolice.update!(coberturas_do_pdf: apolice.pdf.blob_id, coberturas: { 'linhas' => longa })
      expect(do_agente['VALE'].last).to eq(described_class::HA_MAIS_COBERTURAS)
    end

    it 'a que ainda não foi lida passa na frente das leituras da rotina' do
      allow(Carteira::Coberturas).to receive(:liberada?).and_return(true)
      guardar_pdf_na(seguro('VALE'))

      expect { do_agente }.to have_enqueued_job(Carteira::LerCoberturasJob).on_queue('leituras_agora')
    end

    it 'enquanto lê, só diz que já responde a quem perguntou de cobertura, onde consegue voltar e uma vez por leitura' do
      allow(Carteira::Coberturas).to receive(:liberada?).and_return(true)
      apolice = seguro('VALE')
      guardar_pdf_na(apolice)
      conversa = create(:conversation, account: account)
      ver = ->(**opcoes) { described_class.new(account, dele, **opcoes).tap(&:call) }
      texto = ->(**opcoes) { described_class.new(account, dele, **opcoes).call[:seguros].sole[:coberturas] }

      expect(texto.call(perguntou: ['cobertura'], conversa: conversa)).to eq(described_class::LENDO)
      expect(ver.call(perguntou: ['cobertura'], conversa: conversa).lendo).to eq('cobertura' => apolice)
      expect(texto.call(conversa: conversa)).to eq(described_class::A_LER)
      expect(ver.call(conversa: conversa).lendo).to be_empty
      expect(texto.call(perguntou: ['cobertura'])).to eq(described_class::SEM_COBERTURAS)

      evento = Autonomia::Agents::Tools::EventoDaCobertura
      create(:message, account: account, conversation: conversa, message_type: :outgoing,
                       content_attributes: { evento::CHAVE => evento.do_pedido(apolice.reload).marca })
      expect(texto.call(perguntou: ['cobertura'], conversa: conversa)).to eq(described_class::SEM_COBERTURAS)

      [[], [{ 'nome' => 'Vidros', 'contratada' => true }]].each do |linhas|
        apolice.update!(coberturas: { 'linhas' => linhas })
        expect(ver.call(perguntou: ['cobertura'], conversa: conversa)).to have_attributes(lendo: {}, lidas: { 'cobertura' => apolice })
      end
    end

    it 'na lista que não cabe, o telefone da assistência vem primeiro, mesmo sendo a última linha da apólice' do
      guincho = { 'nome' => 'Guincho', 'contratada' => true, 'telefone' => '0800 000 0004' }
      longa = Array.new(60) { |n| { 'nome' => "#{n} #{'x' * 100}", 'contratada' => true } }
      com_coberturas(seguro('VALE'), [*longa, guincho])
      expect(do_agente['VALE'].first).to eq('Guincho | telefone: 0800 000 0004')

      Carteira::Apolice.find_by!(numero: 'VALE').update!(coberturas: { 'linhas' => [*longa.first(3), guincho] })
      expect(do_agente['VALE'].last).to eq('Guincho | telefone: 0800 000 0004')
    end

    it 'a leitura incompleta avisa, e a resposta inteira cabe no teto da ferramenta' do
      longa = Array.new(60) { |n| lidas.first.merge('nome' => "Vidro #{n}") }
      parcelas = Array.new(Carteira::Coberturas::Pagamento::MAXIMO) do |n|
        { 'vencimento' => (hoje + n.months).iso8601, 'valor_centavos' => 124_000 + n }
      end
      pagamento = { 'quantidade' => 24, 'forma' => 'Débito em conta corrente', 'parcelas' => parcelas, 'incompleta' => true }
      com_coberturas(seguro('VALE', bem: 'Carro Exemplo de Nome Comprido 1.0 Flex 2024'), longa, 'incompleta' => true, 'pagamento' => pagamento)
      11.times { |n| seguro("EX-2026-00000#{n}", inicio_vigencia: hoje + 5, bem: 'Carro Exemplo de Nome Comprido 1.0 Flex 2024') }
      resposta = described_class.new(account, dele, seguro: '1').call
      orientacao = Autonomia::Agents::Tools::Native::SegurosDoCliente::ORIENTACOES[:seguros]

      expect(resposta[:seguros].first[:coberturas].last).to eq(described_class::HA_MAIS_COBERTURAS)
      expect({ situacao: 'seguros', orientacao: orientacao, hoje: hoje, **resposta }.to_json.length)
        .to be < Autonomia::Agents::Tools::Bound::MAX_OUTPUT_CHARS

      # O pior caso: oito seguros da mesma placa, todos valendo e com preço. Sobra folga, porque o corte tira o fim sem avisar.
      bem = 'Carro Exemplo de Nome Comprido ' * 5
      Carteira::Apolice.find_each do |a|
        a.update!(bem: "#{bem}ABC1D23", ramo_original: 'Automóvel Individual' * 2, inicio_vigencia: hoje - 5, valor_centavos: 287_461)
      end
      resposta = described_class.new(account, dele, seguro: '1', placa: 'ABC1D23').call
      expect(resposta[:seguros].size).to eq(described_class::MAXIMO)
      expect(resposta[:seguros].pluck(:placa).tally).to eq(described_class::E_A_DELE => 1, described_class::TAMBEM_E_A_DELE => 7)
      telefones = Array.new(Carteira::AssistenciaPelaPlaca::TELEFONES) { |n| "#{n}#{'x' * 49}: 0800 000 0004 / 4004-000#{n}" }
      assistencia = { seguradora: 'Seguradora Exemplo de Nome Comprido', telefones: telefones }
      consulta = Autonomia::Agents::Tools::Native::SegurosDoCliente
      pdf = format([consulta::PDF_VAI_JUNTO, consulta::PDF_NO_WHATSAPP].max_by(&:length), bem: " (#{bem.truncate(described_class::BEM_MAXIMO)})")
      expect({ situacao: 'seguros', orientacao: orientacao, hoje: hoje, **resposta, atencao: Carteira::FichaDoNumero::OUTRO_A_CONFERIR,
               assistencia: assistencia, pdf: pdf }.to_json.length)
        .to be < Autonomia::Agents::Tools::Bound::MAX_OUTPUT_CHARS - 300
    end
  end

  # #4146
  describe 'o pagamento' do
    def com_pagamento(apolice, pagamento)
      guardar_pdf_na(apolice)
      apolice.update!(coberturas: { 'linhas' => [], 'pagamento' => pagamento }.compact, coberturas_do_pdf: apolice.pdf.blob_id)
      apolice
    end

    def do_agente(**opcoes) = described_class.new(account, dele, **opcoes).call[:seguros].to_h { |um| um.values_at(:numero_da_apolice, :pagamento) }

    it 'diz as parcelas, a próxima e a forma, só do seguro de que ele fala, sem o corretor' do
      parcelas = [{ 'vencimento' => (hoje - 1).iso8601, 'valor_centavos' => 126_050 }, { 'vencimento' => hoje.iso8601, 'valor_centavos' => 24_000 }]
      com_pagamento(seguro('VALE'), { 'quantidade' => 2, 'forma' => 'Pix', 'parcelas' => parcelas, 'corretor' => { 'nome' => 'Corretora Amostra' } })
      esperado = { quantas: 2, forma: 'Pix', proxima: "#{hoje.iso8601}: R$ 240,00",
                   parcelas: ["#{(hoje - 1).iso8601}: R$ 1.260,50", "#{hoje.iso8601}: R$ 240,00"] }
      expect(do_agente).to eq('VALE' => esperado)

      uma = [{ 'vencimento' => hoje.iso8601, 'valor_centavos' => 24_590 }]
      com_pagamento(seguro('OUTRO'), { 'quantidade' => 10, 'parcelas' => uma, 'incompleta' => true })
      expect(do_agente).to eq('VALE' => nil, 'OUTRO' => nil)
      expect(do_agente(seguro: '2')).to eq('VALE' => nil, 'OUTRO' => { quantas: 10, parcelas: ["#{hoje.iso8601}: R$ 245,90"],
                                                                       atencao: described_class::Pagamento::INCOMPLETO })
    end

    it 'sem os vencimentos, diz quantas são e quanto é cada uma' do
      com_pagamento(seguro('VALE'), { 'quantidade' => 6, 'valor_de_cada_centavos' => 47_910 })

      expect(do_agente).to eq('VALE' => { quantas: 6, valor_de_cada: 'R$ 479,10' })
    end

    it 'a apólice que não diz as parcelas vai para a equipe, e o vencido não fala delas' do
      com_pagamento(seguro('VALE'), { 'corretor' => { 'nome' => 'Corretora Amostra' } })
      com_pagamento(seguro('VENCEU', fim_vigencia: hoje - 1), { 'quantidade' => 2 })

      expect(do_agente).to eq('VALE' => described_class::SEM_PARCELAS, 'VENCEU' => nil)
    end

    it 'o que só tem as coberturas lidas é lido na hora, e só quando ele pergunta da parcela: a leitura é paga' do
      allow(Carteira::Coberturas).to receive(:liberada?).and_return(true)
      apolice = com_pagamento(seguro('VALE'), nil)
      conversa = create(:conversation, account: account)

      expect { expect(do_agente(conversa: conversa)).to eq('VALE' => described_class::PARCELAS_A_LER) }.not_to have_enqueued_job
      consulta = described_class.new(account, dele, perguntou: ['parcela'], conversa: conversa)
      expect { expect(consulta.call[:seguros].sole[:pagamento]).to eq(described_class::LENDO) }
        .to have_enqueued_job(Carteira::LerCoberturasJob).on_queue('leituras_agora')
      expect(consulta.lendo).to eq('parcela' => apolice)
    end
  end

  # #4184: o que a lista não responde é procurado no texto da apólice.
  describe 'o texto da apólice' do
    let(:conversa) { create(:conversation, account: account) }
    let(:trecho) { { 'trecho' => "Alagamento:\ncoberto", 'pagina' => 3, 'do_seguro' => true } }
    let(:procura) { instance_double(Carteira::Coberturas::Procura, call: Carteira::Coberturas::Procura::Achado.new([trecho], true)) }

    before do
      allow(Carteira::Coberturas).to receive(:liberada?).and_return(true)
      allow(Carteira::Coberturas::Procura).to receive(:new).and_return(procura)
    end

    def lida(apolice, guardado = {}, arquivo: 'apolice_auto.pdf')
      guardar_pdf_na(apolice, conteudo: Rails.root.join('spec/fixtures/carteira', arquivo).binread)
      Carteira::Coberturas.gravar(apolice, coberturas: { 'linhas' => [], 'pagamento' => {}, **guardado }, coberturas_do_pdf: apolice.pdf.blob_id)
      apolice
    end

    def consulta(**opcoes)
      described_class.new(account, dele, perguntou: ['texto'], procurar: 'enchente?', conversa: conversa, **opcoes)
    end

    it 'procura no seguro de que ele fala, no mesmo turno, e traz o trecho com a página e se é dele ou regra geral' do
      lida(seguro('EX-1', fim_vigencia: hoje + 10))
      seguro('EX-2', fim_vigencia: hoje + 20)
      expect(consulta(seguro: '1').call)
        .to match(outros: described_class::OUTROS,
                  seguros: [include(seguro: 1, numero_da_apolice: 'EX-1',
                                    procura: [{ pagina: 3, de: 'do seguro dele', diz: 'Alagamento: coberto' }])])
      expect(procura).to have_received(:call).with('enchente?').once
      expect(consulta(seguro: '1').call[:seguros].sole[:como_responder]).to include('sem depender de como quebrou', 'A exclusão só tira')

      trecho['do_seguro'] = false
      expect(consulta(seguro: '1').call[:seguros].sole[:procura].sole[:de]).to eq('regra geral')
    end

    it 'o que não está escrito é resposta, e a equipe só entra quando não deu para saber' do
      lida(seguro('VALE'))
      achado = Carteira::Coberturas::Procura::Achado
      { achado.new([], true) => described_class::Procura::NAO_APARECE, achado.new([], false) => described_class::Procura::NAO_DEU,
        nil => described_class::Procura::NAO_DEU }.each do |achou, resposta|
        allow(procura).to receive(:call).and_return(achou)
        expect(consulta.call[:seguros].sole[:procura]).to eq(resposta)
      end
      expect(described_class::Procura::NAO_APARECE).to include('pergunte se ele quer que a equipe veja', 'Só a chame se ele disser que sim')
    end

    it 'quando um trecho não conferiu, ou não coube, o agente conta o que veio e não garante a cobertura' do
      lida(seguro('VALE'))
      achado = Carteira::Coberturas::Procura::Achado
      allow(procura).to receive(:call).and_return(achado.new([trecho], true, true))
      expect(consulta.call[:seguros].sole[:procura]).to match([include(diz: 'Alagamento: coberto'), described_class::Procura::FALTOU])
      # Conferiu na segunda leitura, mas o que a primeira viu ficou de fora: também não garante.
      [achado.new([trecho], true, true), achado.new([trecho], false, false)].each do |achou|
        allow(procura).to receive(:call).and_return(achou)
        expect(consulta.call[:seguros].sole).not_to have_key(:como_responder)
      end

      longo = trecho.merge('trecho' => 'a' * 1_900)
      allow(procura).to receive(:call).and_return(achado.new([longo, longo.merge('trecho' => 'b' * 1_900)], true, false))
      expect(consulta.call[:seguros].sole[:procura]).to match([include(pagina: 3), described_class::Procura::FALTOU])
    end

    it 'três cláusulas grandes cabem, e o que não couber perde a tabela em volta antes de ficar de fora' do
      lida(seguro('VALE'))
      grande, segunda, terceira = %w[a b d].map { |letra| trecho.merge('trecho' => letra * 1_000) }
      [[grande, segunda, terceira], [grande, segunda, trecho.merge('trecho' => "#{'b' * 600}#{'c' * 900}", 'curto' => 'c' * 900)]].each do |achados|
        allow(procura).to receive(:call).and_return(Carteira::Coberturas::Procura::Achado.new(achados, true, false))
        vieram = consulta.call[:seguros].sole[:procura]

        expect(vieram.pluck(:diz)).to eq(['a' * 1_000, 'b' * 1_000, achados.last['curto'] || ('d' * 1_000)])
        expect(consulta.call.to_json.length).to be < described_class::ESPACO_DO_TEXTO
      end
    end

    # #4204: a tabela inteira, três vezes, empurrava a exclusão para fora, e o agente mandava a pergunta para a equipe.
    it 'a mesma tabela em volta de cada linha vai uma vez só, e a exclusão cabe' do
      lida(seguro('VALE'))
      tabela = "Para-brisa R$ 420,00 #{'x' * 1_300} Farol R$ 310,00"
      achados = [trecho.merge('trecho' => tabela.last(1_200)), trecho.merge('trecho' => tabela), trecho.merge('trecho' => tabela.first(1_250)),
                 trecho.merge('trecho' => 'Não estão cobertos arranhões.', 'pagina' => 4)]
      allow(procura).to receive(:call).and_return(Carteira::Coberturas::Procura::Achado.new(achados, true, false))
      dele = consulta.call[:seguros].sole

      expect(dele[:procura].pluck(:diz)).to eq([tabela, 'Não estão cobertos arranhões.'])
      expect(dele).to have_key(:como_responder)

      # O curto com dois lugares da página não está dentro do inteiro, e o inteiro foi.
      dois = trecho.merge('trecho' => "Farol R$ 310,00 #{'x' * 900} Farol R$ 310,00", 'curto' => 'Farol R$ 310,00 Farol R$ 310,00')
      allow(procura).to receive(:call).and_return(Carteira::Coberturas::Procura::Achado.new([dois], true, false))
      expect(consulta.call[:seguros].sole).to have_key(:como_responder)

      # O maior encurta e perderia a linha que estava só nele: ela vai à parte, e nada falta.
      um, outro = %w[e f].map { |letra| trecho.merge('trecho' => letra * 1_000) }
      maior = trecho.merge('trecho' => "#{'g' * 900}#{'h' * 600}", 'curto' => 'g' * 900)
      achados = [um, outro, maior, trecho.merge('trecho' => 'h' * 90)]
      allow(procura).to receive(:call).and_return(Carteira::Coberturas::Procura::Achado.new(achados, true, false))
      expect(consulta.call[:seguros].sole[:procura].pluck(:diz)).to eq(['e' * 1_000, 'f' * 1_000, 'g' * 900, 'h' * 90])
    end

    it 'sem saber de qual seguro ele fala, mostra a lista e não procura' do
      2.times { |n| lida(seguro("EX-#{n}")) }

      expect(consulta.call[:seguros].size).to eq(2)
      expect(procura).not_to have_received(:call)
    end

    it 'o que a leitura não trouxe manda procurar, e não chamar a equipe' do
      lida(seguro('VALE'))
      dados = described_class.new(account, dele).call[:seguros].sole

      expect(dados).to include(coberturas: described_class::PROCURE, pagamento: described_class::PROCURE)
      expect([described_class::HA_MAIS_COBERTURAS, described_class::A_CONFERIR, described_class::PROCURE, described_class::Pagamento::INCOMPLETO])
        .to all(include('`procurar`'))
    end

    it 'o PDF escaneado sem texto guardado é lido enquanto o agente diz que já responde, e ele volta com a resposta' do
      apolice = lida(seguro('VALE'), arquivo: 'apolice_escaneada.pdf')
      um = consulta

      expect { expect(um.call[:seguros].sole[:procura]).to eq(described_class::LENDO) }
        .to have_enqueued_job(Carteira::LerCoberturasJob).on_queue('leituras_agora')
      expect(um.lendo).to eq('texto' => apolice)
      expect(procura).not_to have_received(:call)
    end

    it 'o que espera a corretora e pode ser de outra pessoa não é procurado; o do mesmo carro é, e o vencido avisa' do
      apolice = lida(seguro('VALE'), { 'diferente' => { 'caso' => 'outro' } })
      allow(Carteira::Coberturas::Procura).to receive(:new).and_call_original
      expect(consulta.call[:seguros].sole[:procura]).to eq(described_class::Procura::NAO_DEU)
      expect(Carteira::TextoDoPdf.tem?(apolice.reload)).to be(false)

      allow(Carteira::Coberturas::Procura).to receive(:new).and_return(procura)
      aviso = { 'caso' => 'igual', 'mesmo_documento' => true, 'mesmo_carro' => true }
      { { 'fim_vigencia' => (hoje - 3).iso8601 } => "terminou em #{(hoje - 3).iso8601}",
        { 'inicio_vigencia' => (hoje + 3).iso8601 } => "começa a valer em #{(hoje + 3).iso8601}" }.each do |datas, frase|
        Carteira::Coberturas.gravar(apolice, coberturas: { 'linhas' => [], 'pagamento' => {}, 'diferente' => aviso.merge(datas) })
        expect(consulta.call[:seguros].sole).to include(procura: be_an(Array), apolice_lida: include(frase))
      end
      Carteira::Coberturas.gravar(apolice, coberturas: { 'linhas' => [], 'pagamento' => {}, 'diferente' => aviso })
      expect(consulta.call[:seguros].sole).not_to have_key(:apolice_lida)
    end
  end

  # #4146: de qual seguro é o PDF que o cliente pediu, e se ele pode sair.
  describe 'o PDF' do
    def com_pdf(apolice, guardado = { 'linhas' => [{ 'nome' => 'Vidros', 'contratada' => true }], 'pagamento' => {}, 'so_dele' => true })
      guardar_pdf_na(apolice)
      apolice.update!(coberturas: guardado, coberturas_do_pdf: apolice.pdf.blob_id)
      apolice
    end

    def pdf(**opcoes) = described_class.new(account, dele, perguntou: ['pdf'], **opcoes).tap(&:call).pdf

    it 'é o do único que vale; com dois, o que ele disser, pela posição ou pela placa; sem saber, pergunta' do
      um = com_pdf(seguro('EX-1', placa: 'ABC1D23', fim_vigencia: hoje + 10))
      com_pdf(seguro('VENCEU', fim_vigencia: hoje - 1))
      expect(pdf).to eq(um)

      dois = com_pdf(seguro('EX-2', placa: 'DEF4G56', fim_vigencia: hoje + 20))
      expect(pdf).to eq(described_class::PDF_DE_QUAL)
      expect(pdf(seguro: '2')).to eq(dois)
      expect(pdf(placa: 'abc-1d23')).to eq(um)
    end

    it 'o vencido também sai, quando é o único que ele tem' do
      expect(com_pdf(seguro('VENCEU', fim_vigencia: hoje - 1))).to eq(pdf)
    end

    it 'sem arquivo, ou com o que ainda não se sabe de quem é, vai para a equipe' do
      apolice = seguro('VALE')
      expect(pdf).to eq(described_class::PDF_COM_A_EQUIPE)

      [{ 'linhas' => [{ 'nome' => 'Vidros' }], 'pagamento' => {} }, { 'linhas' => [], 'diferente' => { 'caso' => 'outro' } }].each do |guardado|
        com_pdf(apolice, guardado)
        expect(pdf).to eq(described_class::PDF_COM_A_EQUIPE)
      end
    end

    it 'o que ainda não foi lido é lido agora, e o agente volta com ele' do
      allow(Carteira::Coberturas).to receive(:liberada?).and_return(true)
      apolice = guardar_pdf_na(seguro('VALE'))
      consulta = described_class.new(account, dele, perguntou: ['pdf'], conversa: create(:conversation, account: account))
      consulta.call

      expect(consulta.pdf).to eq(described_class::PDF_LENDO)
      expect(consulta.lendo).to eq('pdf' => apolice)
    end
  end

  it 'avisa quando há mais seguros do que mostra' do
    11.times { |n| seguro("EX-#{n}") }

    expect(described_class.new(account, dele).call).to include(ha_mais: true, seguros: have_attributes(size: described_class::MAXIMO))
  end
end
