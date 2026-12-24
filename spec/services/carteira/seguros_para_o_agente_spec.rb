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
                             preco_total_em_reais: 1250.5, coberturas: described_class::SEM_COBERTURAS }])
  end

  it 'a placa não vai na descrição do bem, e a que o cliente mandou aponta o seguro dela' do
    seguro('EX-1', bem: 'Carro Exemplo 2022 Placa: ABC1D23', placa: 'ABC1D23', fim_vigencia: hoje + 10)
    seguro('EX-2', bem: 'Carro Exemplo 2022 DEF4G56', fim_vigencia: hoje + 20)
    dos_dois = ->(placa) { described_class.new(account, dele, placa: placa).call[:seguros].pluck(:o_que_esta_segurado, :placa) }

    expect(dos_dois.call('def-4g56')).to eq([['Carro Exemplo 2022', nil], ['Carro Exemplo 2022', described_class::E_A_DELE]])
    expect(dos_dois.call('AAA1B23')).to eq([['Carro Exemplo 2022', nil]] * 2)
    expect(dos_dois.call(nil)).to eq([['Carro Exemplo 2022', nil]] * 2)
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
                                         'Colisão | limite: a conferir com a equipe'])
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

      expect(texto.call(cobertura: true, conversa: conversa)).to eq(described_class::LENDO)
      expect(ver.call(cobertura: true, conversa: conversa).lendo).to eq(apolice)
      expect(texto.call(conversa: conversa)).to eq(described_class::A_LER)
      expect(ver.call(conversa: conversa).lendo).to be_nil
      expect(texto.call(cobertura: true)).to eq(described_class::SEM_COBERTURAS)

      evento = Autonomia::Agents::Tools::EventoDaCobertura
      create(:message, account: account, conversation: conversa, message_type: :outgoing,
                       content_attributes: { evento::CHAVE => evento.do_pedido(apolice.reload).marca })
      expect(texto.call(cobertura: true, conversa: conversa)).to eq(described_class::SEM_COBERTURAS)

      [[], [{ 'nome' => 'Vidros', 'contratada' => true }]].each do |linhas|
        apolice.update!(coberturas: { 'linhas' => linhas })
        expect(ver.call(cobertura: true, conversa: conversa)).to have_attributes(lendo: nil, lida: apolice)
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
      com_coberturas(seguro('VALE', bem: 'Carro Exemplo de Nome Comprido 1.0 Flex 2024'), longa, 'incompleta' => true)
      11.times { |n| seguro("EX-2026-00000#{n}", inicio_vigencia: hoje + 5, bem: 'Carro Exemplo de Nome Comprido 1.0 Flex 2024') }
      resposta = described_class.new(account, dele, seguro: '1').call
      orientacao = Autonomia::Agents::Tools::Native::SegurosDoCliente::ORIENTACOES[:seguros]

      expect(resposta[:seguros].first[:coberturas].last).to eq(described_class::HA_MAIS_COBERTURAS)
      expect({ situacao: 'seguros', orientacao: orientacao, hoje: hoje, **resposta }.to_json.length)
        .to be < Autonomia::Agents::Tools::Bound::MAX_OUTPUT_CHARS

      Carteira::Apolice.find_each { |a| a.update!(bem: "#{'Carro Exemplo de Nome Comprido ' * 5}ABC1D23", ramo_original: 'Automóvel Individual' * 2) }
      resposta = described_class.new(account, dele, seguro: '1', placa: 'ABC1D23').call
      expect(resposta[:seguros].size).to eq(described_class::MAXIMO)
      telefones = Array.new(Carteira::AssistenciaPelaPlaca::TELEFONES) { |n| "#{n}#{'x' * 49}: 0800 000 0004 / 4004-000#{n}" }
      assistencia = { seguradora: 'Seguradora Exemplo de Nome Comprido', telefones: telefones }
      expect({ situacao: 'seguros', orientacao: orientacao, hoje: hoje, **resposta, atencao: Carteira::FichaDoNumero::OUTRO_A_CONFERIR,
               assistencia: assistencia }.to_json.length)
        .to be < Autonomia::Agents::Tools::Bound::MAX_OUTPUT_CHARS
    end
  end

  it 'avisa quando há mais seguros do que mostra' do
    11.times { |n| seguro("EX-#{n}") }

    expect(described_class.new(account, dele).call).to include(ha_mais: true, seguros: have_attributes(size: described_class::MAXIMO))
  end
end
