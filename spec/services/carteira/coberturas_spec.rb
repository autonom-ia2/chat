require 'rails_helper'

# #4030 — as coberturas lidas do PDF guardado no seguro: quem pede, uma vez por PDF, e o que é guardado. O modelo é um dublê;
# nenhuma chamada paga sai daqui. O PDF é o fictício de spec/fixtures/carteira.
RSpec.describe Carteira::Coberturas, :aggregate_failures do
  include ActiveJob::TestHelper

  let(:account) do
    conta_com_carteira.tap do |conta|
      conta.enable_features!('agente_conhece_seguro')
      Carteira::Leitor::Liberado.ligar!(conta)
      ligar_o_seguro_no!(criar_principal(conta))
    end
  end
  # O número e as datas do PDF fictício; o documento dele é outro, e o número basta.
  let(:apolice) do
    create(:carteira_apolice, account: account, dono_documento: '10020030088', numero: 'EX-2026.001234', numero_chave: 'EX2026001234',
                              inicio_vigencia: '2026-11-12', fim_vigencia: '2027-11-12')
  end
  let(:cliente) { instance_double(Crm::Ai::ResponsesClient) }
  let(:credencial) { instance_double(Autonomia::Prospecting::AiCredential, configured?: true) }

  before do
    travel_to(Time.zone.local(2026, 12, 22, 12))
    allow(Autonomia::Prospecting::AiCredential).to receive(:new).and_return(credencial)
  end

  def guardar_pdf(nome = 'apolice_auto.pdf')
    apolice.pdf.attach(io: Rails.root.join('spec/fixtures/carteira', nome).open, filename: nome, content_type: 'application/pdf', identify: false)
  end

  def responde(*linhas, numero: 'EX-2026.001234', fim: '2027-11-12', endosso: false)
    vazia = { 'contratada' => true, 'limite' => nil, 'franquia' => nil, 'telefone' => nil, 'pagina' => 2 }
    completas = linhas.map { |linha| vazia.merge('trecho' => linha['nome'], **linha) }
    resposta = { numero: numero, fim_vigencia: fim, endosso: endosso, coberturas: completas }
    allow(cliente).to receive(:create).and_return({ text: resposta.to_json, usage: {} })
  end

  def junto?(trecho, nome, valor, outros = [])
    described_class::Perguntar.new(account: account).send(:junto?, trecho, nome, valor, outros)
  end

  def ler
    described_class::Ler.new(apolice.reload, apolice.coberturas_do_pdf, cliente: cliente).call
    apolice.reload
  end

  describe '.pedir' do
    before { guardar_pdf }

    it 'põe na fila uma vez por PDF, só com os ids, e de novo quando o PDF muda' do
      expect { described_class.pedir(apolice) }
        .to have_enqueued_job(Carteira::LerCoberturasJob).with(apolice.id, apolice.pdf.blob_id, Time.current.to_i).on_queue('leituras_longas').once
      expect { described_class.pedir(apolice) }.not_to have_enqueued_job

      guardar_pdf('apolice_empresarial.pdf')
      expect { described_class.pedir(apolice.reload) }.to have_enqueued_job(Carteira::LerCoberturasJob)
    end

    it 'a leitura que se perdeu é pedida de novo no dia seguinte; a que já falhou paga três vezes, um mês depois' do
      expect(Array.new(5) { described_class.pedir(apolice).tap { travel(25.hours) } }).to all(be(true))

      apolice.update!(coberturas_falhas: described_class::INSISTE)
      expect(described_class.pedir(apolice)).to be(false)
      expect { Carteira::CoberturasPendentesJob.perform_now }.not_to have_enqueued_job(Carteira::LerCoberturasJob)

      travel(30.days)
      expect { Carteira::CoberturasPendentesJob.perform_now }.to have_enqueued_job(Carteira::LerCoberturasJob)
      travel(31.days)
      expect(described_class.pedir(apolice)).to be(true)
    end

    it 'com o cliente perguntando, a que não terminou em dez minutos é pedida de novo' do
      described_class.pedir(apolice)
      expect(described_class.lendo?(apolice)).to be(true)

      travel(11.minutes)
      expect(described_class.lendo?(apolice)).to be(false)
      expect(described_class.pedir(apolice)).to be(false)
      expect(described_class.pedir(apolice, agora: true)).to be(true)
      expect(described_class.lendo?(apolice)).to be(true)
    end

    it 'a que a rotina já pediu passa na frente quando o cliente pergunta, uma vez só' do
      described_class.pedir(apolice)
      expect { 2.times { described_class.pedir(apolice, agora: true) } }
        .to have_enqueued_job(Carteira::LerCoberturasJob).on_queue('leituras_agora').once

      travel(25.hours)
      described_class.pedir(apolice)
      apolice.update!(coberturas_falhas: described_class::INSISTE)
      expect { described_class.pedir(apolice, agora: true) }.not_to have_enqueued_job
    end

    it 'a que falhou paga três vezes, depois do prazo, volta para a fila quando o cliente pergunta' do
      described_class.pedir(apolice)
      apolice.update!(coberturas_falhas: described_class::INSISTE)
      travel(31.days)

      expect { described_class.pedir(apolice, agora: true) }.to have_enqueued_job(Carteira::LerCoberturasJob).once
    end

    it 'a que falhou tenta de novo em segundos com o cliente esperando, e em minutos na rotina' do
      described_class.pedir(apolice)
      allow(described_class::Ler).to receive(:new).and_raise(Carteira::Leitor::Campos::Falhou, 'fora do ar')
      { AgentToolsQueue::LEITURAS_AGORA => 30.seconds, AgentToolsQueue::LEITURAS => 5.minutes }.each do |fila, espera|
        job = Carteira::LerCoberturasJob.new(apolice.id, apolice.coberturas_do_pdf).tap { |novo| novo.queue_name = fila }
        na_hora = a_value_within(espera / 5).of(espera.from_now)
        expect { job.perform_now }.to have_enqueued_job(Carteira::LerCoberturasJob).on_queue(fila).at(na_hora)
      end
    end

    it 'a que desistiu não é prometida ao cliente, e a pergunta dele pede outra na hora' do
      described_class.pedir(apolice, agora: true)
      allow(described_class::Ler).to receive(:new).and_raise(Carteira::Leitor::Campos::Falhou, 'fora do ar')
      desistir = lambda do |fila, pedida_em|
        job = Carteira::LerCoberturasJob.new(apolice.id, apolice.coberturas_do_pdf, pedida_em.to_i).tap { |novo| novo.queue_name = fila }
        2.times { job.perform_now }
      end

      desistir.call('leituras_longas', apolice.coberturas_pedidas_em)
      desistir.call('leituras_agora', apolice.coberturas_pedidas_em - 1.minute)
      expect(described_class.lendo?(apolice)).to be(true)

      desistir.call('leituras_agora', apolice.coberturas_pedidas_em)
      expect(described_class.lendo?(apolice)).to be(false)
      travel(2.minutes)
      expect(described_class.pedir(apolice)).to be(false)
      expect { described_class.pedir(apolice, agora: true) }.to have_enqueued_job(Carteira::LerCoberturasJob).on_queue('leituras_agora').once
      expect(described_class.lendo?(apolice)).to be(true)
    end

    it 'duas leituras do mesmo PDF não acontecem ao mesmo tempo' do
      described_class.pedir(apolice)
      leituras = 0
      allow(described_class::Ler).to receive(:new) do
        leituras += 1
        instance_double(described_class::Ler).tap do |leitura|
          allow(leitura).to receive(:call) { Carteira::LerCoberturasJob.perform_now(apolice.id, apolice.coberturas_do_pdf) if leituras == 1 }
        end
      end

      expect { Carteira::LerCoberturasJob.perform_now(apolice.id, apolice.coberturas_do_pdf) }
        .to have_enqueued_job(Carteira::LerCoberturasJob).once
      expect(leituras).to eq(1)
    end

    # #4066
    it 'a marca de que a corretora conferiu o PDF fica quando a leitura é pedida, e só enquanto o PDF é o mesmo' do
      described_class.gravar(apolice, **described_class.conferido(apolice.pdf.blob_id, { 'usar' => 'cadastro' }))
      expect(described_class.de(apolice)).to be_nil

      expect { described_class.pedir(apolice, agora: true) }.to have_enqueued_job(Carteira::LerCoberturasJob).once
      expect(apolice.reload.coberturas).to eq('conferido' => { 'usar' => 'cadastro' })
      expect(described_class.lendo?(apolice)).to be(true)
      expect(described_class.pedir(apolice, agora: true)).to be(false)

      guardar_pdf('apolice_empresarial.pdf')
      described_class.pedir(apolice.reload)
      expect(apolice.reload.coberturas).to be_nil
    end

    it 'a que terminou não é pedida de novo, nem a que não achou nada' do
      described_class.pedir(apolice)
      apolice.update!(coberturas: { 'linhas' => [], 'pagamento' => {} })
      travel(60.days)

      expect(described_class.pedir(apolice)).to be(false)
    end

    # #4146
    it 'a que só tem as coberturas é pedida de novo pelo pagamento, e as coberturas continuam respondendo' do
      described_class.pedir(apolice)
      apolice.update!(coberturas: { 'linhas' => [{ 'nome' => 'Vidros', 'contratada' => true }] })
      expect(described_class.lendo?(apolice)).to be(true)
      travel(11.minutes)

      expect { described_class.pedir(apolice, agora: true) }.to have_enqueued_job(Carteira::LerCoberturasJob).on_queue('leituras_agora').once
      expect(described_class.serve?(apolice.reload, described_class::COBERTURA)).to be(true)
      expect(described_class.pronta?(apolice, described_class::PARCELA)).to be(false)
    end

    # #4184
    it 'a que terminou sem guardar o texto do PDF é pedida de novo quando o cliente pergunta, e só então' do
      described_class.pedir(apolice)
      apolice.update!(coberturas: { 'linhas' => [], 'pagamento' => {} })
      travel(11.minutes)
      expect(described_class.pronta?(apolice, described_class::TEXTO)).to be(false)
      expect { described_class.pedir(apolice) }.not_to have_enqueued_job
      expect { described_class.pedir(apolice, agora: true) }.to have_enqueued_job(Carteira::LerCoberturasJob).on_queue('leituras_agora').once
      expect(described_class.lendo?(apolice)).to be(true)

      Carteira::TextoDoPdf.tirar(apolice)
      travel(11.minutes)
      expect([described_class.pronta?(apolice, described_class::TEXTO), described_class.serve?(apolice, described_class::TEXTO)]).to all(be(true))
      expect(described_class.lendo?(apolice)).to be(false)
      expect(described_class.pedir(apolice, agora: true)).to be(false)
    end

    it 'nada sem a flag, sem a leitura de PDF liberada ou sem a IA da conta' do
      allow(credencial).to receive(:configured?).and_return(false)
      expect { described_class.pedir(apolice) }.not_to have_enqueued_job

      allow(credencial).to receive(:configured?).and_return(true)
      Carteira::Leitor::Liberado.desligar!(account)
      expect { described_class.pedir(apolice) }.not_to have_enqueued_job

      Carteira::Leitor::Liberado.ligar!(account)
      account.disable_features!('agente_conhece_seguro')
      expect { described_class.pedir(apolice) }.not_to have_enqueued_job
    end

    # A leitura é paga: sem agente que responda sobre o seguro, ninguém usaria.
    it 'nada enquanto nenhum agente da conta responde sobre o seguro' do
      agente = Autonomia::Agents::Agent.find_by!(account_id: account.id)
      ligar_o_seguro_no!(agente, ligado: false)
      expect { described_class.pedir(apolice) }.not_to have_enqueued_job
      expect(described_class.confere?(account)).to be(true)

      ligar_o_seguro_no!(agente)
      expect(described_class.liberada?(account)).to be(true)
    end

    # #4145: sem agente, quem usa é o cliente que tem o link da página.
    it 'sem agente, lê só o seguro de quem tem um link de "Meus seguros" que abre, e a rotina continua sem ler' do
      ligar_o_seguro_no!(Autonomia::Agents::Agent.find_by!(account_id: account.id), ligado: false)
      guardar_pdf_na(create(:carteira_apolice, account: account, dono_documento: '40050060007'))
      link = Carteira::LinkDosSeguros.criar!(apolice.contact)
      expect { Carteira::CoberturasPendentesJob.perform_now }.not_to have_enqueued_job(Carteira::LerCoberturasJob)
      expect { Carteira::Apolice.where(account: account).each { |uma| described_class.pedir(uma, agora: true) } }
        .to have_enqueued_job(Carteira::LerCoberturasJob).once
      expect(described_class.lendo?(apolice.reload)).to be(true)

      leitor = described_class::Ler.new(apolice, apolice.coberturas_do_pdf, cliente: cliente)
      allow(described_class::Pagamento).to receive(:new).and_return(instance_double(described_class::Pagamento, call: nil))
      link.update!(cancelado_em: Time.current)
      expect { leitor.call }.not_to(change { apolice.reload.coberturas })
      expect(described_class.lendo?(apolice)).to be(false)

      # Cancelado enquanto a primeira pergunta era respondida: a segunda não é paga.
      link.update!(cancelado_em: nil)
      resposta = { numero: 'EX-2026.001234', fim_vigencia: '2027-11-12', endosso: false, coberturas: [] }.to_json
      allow(cliente).to receive(:create) { link.update!(cancelado_em: Time.current) && { text: resposta, usage: {} } }
      expect { leitor.call }.to(change { apolice.reload.coberturas })
      expect(described_class::Pagamento).not_to have_received(:new)

      link.update!(cancelado_em: nil)
      leitor.call
      expect(described_class::Pagamento).to have_received(:new).once
      expect(described_class.completa?(apolice.reload)).to be(true)
    end
  end

  # Sem isso o PDF de outra pessoa, guardado por engano, iria para o cliente (#4146).
  it 'o PDF só pode ir ao cliente com a leitura confirmando que é só dele; nunca o que espera a corretora nem o trocado' do
    guardar_pdf
    motivo = lambda do |guardado|
      described_class.gravar(apolice, coberturas: guardado, coberturas_do_pdf: apolice.pdf.blob_id)
      described_class.motivo_do_pdf(apolice)
    end

    lidas = { 'linhas' => [{ 'nome' => 'Vidros' }], 'pagamento' => { 'forma' => 'Pix' } }

    expect([nil, lidas, { **lidas, 'conferido' => { 'usar' => 'cadastro' } }, { **lidas, 'so_dele' => true, 'diferente' => { 'caso' => 'outro' } }]
      .map(&motivo)).to eq(%w[pdf_nao_lido pdf_nao_confirmado pdf_nao_confirmado pdf_diferente])
    expect(motivo.call(lidas.slice('linhas'))).to eq('pdf_nao_lido')
    expect(motivo.call({ **lidas, 'so_dele' => true })).to be_nil
    expect(described_class.pdf_reconhecido?(apolice)).to be(true)
    guardar_pdf('apolice_empresarial.pdf')
    expect(described_class.motivo_do_pdf(apolice.reload)).to eq('pdf_nao_lido')
    apolice.pdf.purge
    expect(described_class.motivo_do_pdf(apolice.reload)).to eq('sem_pdf')
  end

  it 'o mesmo arquivo guardado no seguro de outra pessoa não vai ao cliente; no outro seguro dele, vai' do
    outro_dele = create(:carteira_apolice, account: account, dono_documento: apolice.dono_documento)
    [apolice, outro_dele].each { |seguro| guardar_pdf_na(seguro, conteudo: '%PDF-1') }
    described_class.gravar(apolice, coberturas: { 'linhas' => [], 'pagamento' => {}, 'so_dele' => true }, coberturas_do_pdf: apolice.pdf.blob_id)
    expect(described_class.pdf_reconhecido?(apolice)).to be(true)
    expect(described_class.tambem_de_outra_pessoa?(apolice)).to be(false)

    guardar_pdf_na(create(:carteira_apolice, account: account, dono_documento: '40050060007'), conteudo: '%PDF-1')
    expect(described_class.motivo_do_pdf(apolice)).to eq('pdf_de_outra_pessoa')

    described_class.esquecer(apolice)
    expect([described_class.motivo_do_pdf(apolice), described_class.tambem_de_outra_pessoa?(apolice)]).to eq(['pdf_nao_lido', true])
  end

  it 'o mesmo arquivo num seguro sem documento é de outra pessoa quando a ficha é outra; na mesma ficha, não' do
    da_mesma_ficha = create(:carteira_apolice, account: account, contact: apolice.contact, dono_documento: nil)
    [apolice, da_mesma_ficha].each { |seguro| guardar_pdf_na(seguro, conteudo: '%PDF-1') }
    expect(described_class.tambem_de_outra_pessoa?(apolice)).to be(false)

    guardar_pdf_na(create(:carteira_apolice, account: account, dono_documento: nil), conteudo: '%PDF-1')
    expect(described_class.tambem_de_outra_pessoa?(apolice)).to be(true)
  end

  describe 'a leitura' do
    # As duas perguntas são pagas e separadas (#4146). Aqui a do pagamento é um dublê; a conferência dela está em pagamento_spec.
    let(:do_pagamento) { { 'pagamento' => {}, 'numero' => 'EX-2026.001234', 'fim_vigencia' => '2027-11-12' } }
    let(:pagamento) { instance_double(described_class::Pagamento, call: do_pagamento) }
    # O que o leitor dos dados diz do PDF que não é deste seguro (#4066). Por padrão, que não deu para ler.
    let(:do_pdf) { Carteira::Leitor::Resultado.recusado(Carteira::Leitor::Resultado::NAO_DEU, motivo: :sem_texto) }

    before do
      allow(Carteira::Leitor::DoSeguro).to receive(:new) { instance_double(Carteira::Leitor::DoSeguro, call: do_pdf) }
      allow(described_class::Pagamento).to receive(:new).and_return(pagamento)
      guardar_pdf
      described_class.pedir(apolice)
    end

    # O que ficou guardado das coberturas.
    def lidas = ler.coberturas&.except('pagamento')

    it 'guarda só o que está escrito na página, com o valor junto do nome, e diz o que falta conferir' do
      responde({ 'nome' => 'Danos materiais a terceiros', 'limite' => 'R$ 100.000,00', 'trecho' => 'Danos materiais a terceiros: R$ 100.000,00' },
               { 'nome' => 'Danos corporais a terceiros', 'limite' => 'R$ 999.999,00', 'franquia' => 'R$ 3.500,00',
                 'trecho' => 'Danos corporais a terceiros: R$ 100.000,00 Franquia: R$ 3.500,00' },
               { 'nome' => 'Colisão, incêndio e roubo', 'limite' => 'R$ 100.000,00', 'trecho' => 'Colisão, incêndio e roubo: 100% da tabela' },
               { 'nome' => 'Guincho e socorro mecânico', 'telefone' => '0800 000 0004', 'trecho' => 'Guincho e socorro mecânico: 0800 000 0004' })

      expect(lidas).to eq('linhas' => [
                            { 'nome' => 'Danos materiais a terceiros', 'contratada' => true, 'limite' => 'R$ 100.000,00' },
                            { 'nome' => 'Danos corporais a terceiros', 'contratada' => true, 'franquia' => 'R$ 3.500,00',
                              'conferir' => ['limite'] },
                            { 'nome' => 'Colisão, incêndio e roubo', 'contratada' => true, 'conferir' => ['limite'] },
                            { 'nome' => 'Guincho e socorro mecânico', 'contratada' => true, 'telefone' => '0800 000 0004', 'socorro' => false }
                          ])
      expect(described_class.de(apolice)).to eq(apolice.coberturas)
    end

    it 'o símbolo faz parte do valor, e a linha que não está na página deixa a lista incompleta' do
      responde({ 'nome' => 'Colisão, incêndio e roubo', 'limite' => '100', 'franquia' => '100%',
                 'trecho' => 'Colisão, incêndio e roubo: 100% da tabela' },
               { 'nome' => 'Cobertura que não existe' }, { 'nome' => 'Danos materiais a terceiros', 'pagina' => 99 })

      expect(lidas).to eq('incompleta' => true, 'linhas' => [{ 'nome' => 'Colisão, incêndio e roubo', 'contratada' => true,
                                                               'franquia' => '100%', 'conferir' => ['limite'] }])
      expect(junto?('Vidros franquia de 5 usos', 'Vidros', '5%')).to be(false)
    end

    it 'o pedaço de um valor maior não é o valor, e o espaço do cifrão ou da porcentagem não atrapalha' do
      expect(junto?('Para-brisa 1.390,00', 'Para-brisa', '390,00')).to be(false)
      expect(junto?('Para-brisa 1.390,00', 'Para-brisa', '1.390')).to be(false)
      expect(junto?('Para-brisa R$1.390,00', 'Para-brisa', 'R$ 1.390,00')).to be(true)
      expect(junto?('Para-brisa R$ 1.390,00', 'Para-brisa', '1.390,00')).to be(true)
      expect(junto?('Pára - brisa 10 % (mínimo R$ 500,00)', 'Pára-brisa', '10% (mínimo R$ 500,00)')).to be(true)
      expect(junto?('Para-brisa 1. 390,00', 'Para-brisa', '1.390,00')).to be(true)
      expect(junto?('Para-brisa 1. 390,00', 'Para-brisa', '390,00')).to be(false)
      expect(junto?('Assistência 4004-1234/0800 000 0004', 'Assistência', '0800 000 0004')).to be(true)
      expect(junto?('Guincho 200 km/evento', 'Guincho', '200 km')).to be(true)
    end

    it 'o ponto e a vírgula da frase não emendam o valor no que vem depois' do
      expect(junto?('Assistência 4004-0001, 0800 000 0004', 'Assistência', '4004-0001')).to be(true)
      expect(junto?('Assistência 4004-0001, 0800 000 0004', 'Assistência', '0800 000 0004')).to be(true)
      expect(junto?('Guincho 0800 000 0004. 24 horas', 'Guincho', '0800 000 0004')).to be(true)
      expect(junto?('Vidros R$ 350,00. 2 usos', 'Vidros', 'R$ 350,00')).to be(true)
      expect(junto?('Danos elétricos R$ 15.000,00, 10% de franquia', 'Danos elétricos', 'R$ 15.000,00')).to be(true)
      expect(junto?('Vidros 390, 00', 'Vidros', '390,00')).to be(true)
      # O nome inteiro, e não o começo de uma palavra do título.
      expect(junto?('RETROVISORES Farol 980,00 Retrovisor 310,00', 'Retrovisor', '310,00', ['Farol'])).to be(true)
    end

    it 'a linha que se chama só "Franquia" não tira a franquia nem o limite das outras' do
      texto = 'Vidros: franquia R$ 390,00 Danos elétricos franquia 10% limite R$ 15.000,00 Franquia: R$ 3.500,00'
      pagina = Carteira::Leitor::Paginas::Pagina.new(numero: 2, texto: texto)
      responde({ 'nome' => 'Vidros', 'franquia' => 'R$ 390,00', 'trecho' => 'Vidros: franquia R$ 390,00' },
               { 'nome' => 'Danos elétricos', 'limite' => 'R$ 15.000,00', 'trecho' => 'Danos elétricos franquia 10% limite R$ 15.000,00' },
               { 'nome' => 'Franquia', 'franquia' => 'R$ 3.500,00', 'trecho' => 'Franquia: R$ 3.500,00', 'do_veiculo' => true })

      expect(described_class::Perguntar.new(account: account, cliente: cliente).call([pagina])['linhas']).to eq(
        [{ 'nome' => 'Vidros', 'contratada' => true, 'franquia' => 'R$ 390,00' },
         { 'nome' => 'Danos elétricos', 'contratada' => true, 'limite' => 'R$ 15.000,00' },
         { 'nome' => 'Franquia', 'contratada' => true, 'franquia' => 'R$ 3.500,00' }]
      )
    end

    # #4146: a página do carro na emergência liga para este número.
    it 'o socorro é um só: a linha que o modelo marcou, com o telefone conferido; duas marcadas, nenhuma' do
      texto = 'Vidros 0800 000 0005 Guincho 0800 000 0004 Chaveiro'
      pagina = Carteira::Leitor::Paginas::Pagina.new(numero: 2, texto: texto)
      vidros = { 'nome' => 'Vidros', 'telefone' => '0800 000 0005', 'trecho' => 'Vidros 0800 000 0005' }
      guincho = { 'nome' => 'Guincho', 'telefone' => '0800 000 0004', 'trecho' => 'Guincho 0800 000 0004' }
      marcas = lambda do |*linhas|
        responde(*linhas)
        lidas = described_class::Perguntar.new(account: account, cliente: cliente).call([pagina])['linhas']
        lidas.to_h { |linha| [linha['nome'], linha['socorro']] }
      end
      marcada = { 'socorro' => true }

      expect(marcas.call(vidros, guincho.merge(marcada), { 'nome' => 'Chaveiro' })).to eq('Vidros' => false, 'Guincho' => true, 'Chaveiro' => nil)
      expect(marcas.call(vidros.merge(marcada), guincho.merge(marcada))).to eq('Vidros' => false, 'Guincho' => false)
      expect(marcas.call(vidros, { 'nome' => 'Chaveiro', **marcada })).to eq('Vidros' => false, 'Chaveiro' => nil)
      expect(marcas.call(vidros, guincho.merge(marcada, 'telefone' => '0800 999 9999'))).to eq('Vidros' => false, 'Guincho' => nil)
      expect(marcas.call(guincho.merge(marcada, 'contratada' => false))).to eq('Guincho' => false)
    end

    it 'o espaço da porcentagem e a cobertura do meio' do
      expect(junto?('Casco 10 % (mínimo R$ 500,00)', 'Casco', '10% (mínimo R$ 500,00)')).to be(true)
      # O primeiro 390,00 inteiro está depois de outra cobertura.
      expect(junto?('Colisão 1.390,00 Vidros 390,00', 'Colisão', '390,00', ['Vidros'])).to be(false)
    end

    it 'o limite que está depois do nome de outra cobertura é o dela, e fica a conferir' do
      responde({ 'nome' => 'Colisão, incêndio e roubo', 'limite' => 'R$ 100.000,00', 'franquia' => 'R$ 3.500,00',
                 'trecho' => 'Colisão, incêndio e roubo: 100% da tabela de referência Danos materiais a terceiros: R$ 100.000,00 ' \
                             'Danos corporais a terceiros: R$ 100.000,00 Franquia: R$ 3.500,00' },
               { 'nome' => 'Danos materiais a terceiros' })

      expect(ler.coberturas['linhas'].first).to eq('nome' => 'Colisão, incêndio e roubo', 'contratada' => true, 'franquia' => 'R$ 3.500,00',
                                                   'conferir' => ['limite'])
    end

    it 'a franquia do veículo numa linha só dela vale para a colisão, mesmo com o trecho terminando antes; para duas coberturas, não' do
      texto = 'Colisão 100% da FIPE Vidros 10 usos Franquia: R$ 3.500,00'
      pagina = Carteira::Leitor::Paginas::Pagina.new(numero: 2, texto: texto)
      colisao = { 'nome' => 'Colisão', 'franquia' => 'R$ 3.500,00', 'trecho' => 'Colisão 100% da FIPE' }
      vidros = { 'nome' => 'Vidros', 'trecho' => 'Vidros 10 usos' }
      franquia = { 'nome' => 'Franquia', 'franquia' => 'R$ 3.500,00', 'trecho' => 'Franquia: R$ 3.500,00', 'do_veiculo' => true }
      lidas = lambda do |*linhas|
        responde(*linhas)
        described_class::Perguntar.new(account: account, cliente: cliente).call([pagina])['linhas']
      end

      expect(lidas.call(colisao, vidros, franquia).first).to eq('nome' => 'Colisão', 'contratada' => true, 'franquia' => 'R$ 3.500,00')
      expect(lidas.call(colisao, vidros.merge('franquia' => 'R$ 3.500,00'), franquia).first(2)).to all(include('conferir' => ['franquia']))
      expect(lidas.call(colisao, vidros, franquia.merge('franquia' => 'R$ 9.999,00')).first).to include('conferir' => ['franquia'])
    end

    it 'a franquia de outra peça não passa; a única do veículo passa, mesmo depois de outras linhas' do
      conferir = lambda do |*linhas|
        texto = linhas.first['trecho']
        pagina = Carteira::Leitor::Paginas::Pagina.new(numero: 2, texto: texto)
        responde(*linhas)
        described_class::Perguntar.new(account: account, cliente: cliente).call([pagina])['linhas'].first
      end
      errada = { 'nome' => 'Para-brisa', 'franquia' => '120,00', 'trecho' => 'Para-brisa 390,00 Vidro lateral 120,00 Farol 260,00' }
      farol = { 'nome' => 'Farol', 'franquia' => '260,00' }

      expect(conferir.call(errada, { 'nome' => 'Vidro lateral', 'franquia' => '390,00' }, farol)).to include('conferir' => ['franquia'])
      expect(conferir.call(errada, { 'nome' => 'Vidro lateral' }, farol)).to include('franquia' => '120,00')
      # A mesma franquia escrita sem o cifrão em outra linha não é outra franquia.
      expect(conferir.call(errada, { 'nome' => 'Vidro lateral', 'franquia' => 'R$ 120,00' }, farol)).to include('franquia' => '120,00')
    end

    it 'com linhas demais, a da assistência não é a que sai' do
      nomes = Array.new(described_class::Perguntar::MAXIMO + 5) { |n| "Cobertura #{n}" }
      pagina = Carteira::Leitor::Paginas::Pagina.new(numero: 2, texto: "#{nomes.join(' ')} Guincho 0800 000 0004")
      responde(*nomes.map { |nome| { 'nome' => nome } }, { 'nome' => 'Guincho', 'telefone' => '0800 000 0004', 'trecho' => 'Guincho 0800 000 0004' })
      lidas = described_class::Perguntar.new(account: account, cliente: cliente).call([pagina])

      expect(lidas['linhas'].size).to eq(described_class::Perguntar::MAXIMO)
      expect(lidas['linhas'].first).to include('nome' => 'Guincho', 'telefone' => '0800 000 0004')
      expect(lidas['incompleta']).to be(true)
    end

    it 'a leitura de um arquivo com mais páginas do que vão à IA sai incompleta' do
      pagina = Carteira::Leitor::Paginas::Pagina.new(numero: 2, texto: 'Apólice EX-2026.001234 de 12/11/2026 a 12/11/2027 Vidros')
      paginas = instance_double(Carteira::Leitor::Paginas, escolhidas: [pagina], ocr_falhou?: false, total: 20, sem_documento_de_fora?: true)
      allow(Carteira::Leitor::Paginas).to receive(:new).and_return(paginas)
      responde({ 'nome' => 'Vidros' })

      expect(lidas).to eq('linhas' => [{ 'nome' => 'Vidros', 'contratada' => true }], 'incompleta' => true)
    end

    it 'o seguro corrigido durante a leitura não recebe a resposta conferida com os dados velhos' do
      allow(cliente).to receive(:create) do
        corrigida = Carteira::Apolice.find(apolice.id)
        corrigida.update!(numero: 'EX-7', numero_chave: 'EX7')
        expect(described_class.pedir(corrigida)).to be(true)
        { text: { numero: 'EX-2026.001234', fim_vigencia: '2027-11-12', endosso: false, coberturas: [] }.to_json, usage: {} }
      end

      expect(ler.coberturas).to be_nil
    end

    it 'o endosso só traz o que mudou: a lista sai incompleta' do
      responde({ 'nome' => 'Danos materiais a terceiros' }, endosso: true)

      expect(ler.coberturas).to include('incompleta' => true)
    end

    it 'o PDF de outra apólice não vai ao modelo, e corrigir o seguro faz ler de novo' do
      allow(cliente).to receive(:create)
      apolice.update!(inicio_vigencia: '2025-11-12', fim_vigencia: '2026-11-12')
      described_class.pedir(apolice)
      expect(lidas).to eq('linhas' => [])
      expect(cliente).not_to have_received(:create)

      apolice.update!(inicio_vigencia: '2026-11-12', fim_vigencia: '2027-11-12')
      expect(described_class.pedir(apolice)).to be(true)
      responde({ 'nome' => 'Danos materiais a terceiros' })
      expect(ler.coberturas['linhas'].size).to eq(1)
    end

    it 'o PDF do outro carro da mesma pessoa, com as mesmas datas, não vale; nem o da renovação, que cita o número antigo' do
      apolice.update!(dono_documento: '12345678909', numero: 'EX-9', numero_chave: 'EX9')
      allow(Carteira::Leitor::Ancora).to receive(:new).and_wrap_original do |original, *args|
        original.call(*args).tap { |ancora| allow(ancora).to receive(:documento).and_return('12345678909') }
      end
      described_class.pedir(apolice)
      responde({ 'nome' => 'Danos materiais a terceiros' })
      expect(lidas).to eq('linhas' => [])

      # O seguro que terminou em 12/11/2026: a data e o número dele estão neste PDF, que é o da renovação.
      apolice.update!(numero: 'EX-2026.001234', numero_chave: 'EX2026001234', inicio_vigencia: nil, fim_vigencia: '2026-11-12')
      described_class.pedir(apolice)
      responde({ 'nome' => 'Danos materiais a terceiros' })
      expect(lidas).to eq('linhas' => [])
    end

    # #4066
    describe 'o PDF diferente do cadastro' do
      let(:do_pdf) do
        campos = { 'numero' => 'EX-2026.001234', 'inicio_vigencia' => '2026-11-12', 'fim_vigencia' => '2027-11-12',
                   'segurado_documento' => '10020030088' }
        Carteira::Leitor::Resultado.lido(campos: campos, paginas_total: 2, paginas_enviadas: [1, 2])
      end
      let(:aviso) do
        { 'caso' => 'igual', 'numero' => 'EX-2026.001234', 'inicio_vigencia' => '2026-11-12', 'fim_vigencia' => '2027-11-12',
          'mesmo_documento' => true }
      end

      it 'guarda o que ele diz, sem o CPF, e não paga outra leitura' do
        apolice.update!(numero: 'EX-9', numero_chave: 'EX9')
        described_class.pedir(apolice)
        responde({ 'nome' => 'Danos materiais a terceiros' })

        2.times { ler }

        expect(apolice.coberturas).to eq('linhas' => [], 'pagamento' => {}, 'diferente' => aviso.merge('mesmo_carro' => false))
        expect(Carteira::Leitor::DoSeguro).to have_received(:new).once
        expect(described_class.pedir(apolice, agora: true)).to be(false)
      end

      it 'também quando as datas nem estão escritas nele, sem perguntar das coberturas' do
        allow(cliente).to receive(:create)
        apolice.update!(inicio_vigencia: '2024-01-10', fim_vigencia: '2025-01-10')
        described_class.pedir(apolice)

        expect(lidas).to eq('linhas' => [], 'diferente' => aviso.merge('mesmo_carro' => false))
        expect(cliente).not_to have_received(:create)
      end

      # #4184: a placa deste PDF é a EXM0A00.
      describe 'da mesma pessoa e do mesmo carro' do
        let(:danos) { { 'nome' => 'Danos materiais a terceiros', 'contratada' => true } }
        let(:do_pagamento) { { 'pagamento' => { 'quantidade' => 10 }, 'numero' => 'EX-2026.001234', 'fim_vigencia' => '2027-11-12' } }

        def com(**cadastro)
          apolice.update!(numero: 'EX-9', numero_chave: 'EX9', placa: 'EXM0A00', **cadastro)
          described_class.pedir(apolice)
          responde({ 'nome' => 'Danos materiais a terceiros' })
          ler
        end

        it 'responde pelo que está nele, e o aviso para a corretora continua; o arquivo não sai' do
          com

          expect(apolice.coberturas).to eq('linhas' => [danos], 'pagamento' => { 'quantidade' => 10 },
                                           'diferente' => aviso.merge('mesmo_carro' => true))
          expect(cliente).to have_received(:create).once
          expect(described_class::ASSUNTOS.index_with { |assunto| described_class.serve?(apolice, assunto) })
            .to eq('cobertura' => true, 'parcela' => true, 'pdf' => false, 'texto' => false)
          expect(described_class.motivo_do_pdf(apolice)).to eq('pdf_diferente')
          expect(described_class.pode_procurar?(apolice)).to be(true)
          expect(Carteira::Pdf::Conferencia.aviso(apolice)).to include('caso' => 'igual')
          expect(Carteira::ComAEquipe.motivo_do_pdf(apolice, ['texto'])).to be_nil
          expect(Carteira::ComAEquipe.motivo_do_pdf(apolice, ['pdf'])).to eq(Carteira::ComAEquipe::PDF_DIFERENTE)
        end

        it 'também quando nem as datas do cadastro estão nele, ou quando ele é o da renovação' do
          com(inicio_vigencia: '2024-01-10', fim_vigencia: '2025-01-10')
          expect(apolice.coberturas).to include('linhas' => [danos], 'diferente' => include('caso' => 'igual', 'mesmo_carro' => true))

          com(inicio_vigencia: '2025-11-12', fim_vigencia: '2026-11-12')
          expect(apolice.coberturas).to include('linhas' => [danos], 'diferente' => include('caso' => 'renovacao', 'mesmo_carro' => true))
        end

        it 'com outra placa, ou sem placa no cadastro, continua parado, e nada dele responde' do
          ['ABC1D23', nil].each do |placa|
            com(placa: placa)

            expect(apolice.coberturas).to eq('linhas' => [], 'pagamento' => {}, 'diferente' => aviso.merge('mesmo_carro' => false))
            expect(described_class.pode_procurar?(apolice)).to be(false)
            described_class.esquecer(apolice)
          end
        end

        it 'a folha da placa que o OCR não leu é tentada de novo, sem pagar outra vez, e o agente passa a responder' do
          texto = 'Segurada CPF 100.200.300-88 Apólice EX-2026.001234 de 12/11/2026 a 12/11/2027 Danos materiais a terceiros'
          sem_a_placa, com_a_placa = [texto, "#{texto} Placa EXM0A00"].map do |escrito|
            instance_double(Carteira::Leitor::Paginas, escolhidas: [Carteira::Leitor::Paginas::Pagina.new(numero: 2, texto: escrito)],
                                                       ocr_falhou?: true, total: 2, sem_documento_de_fora?: true, lida?: true)
          end
          allow(Carteira::Leitor::Paginas).to receive(:new).and_return(sem_a_placa)
          expect { com }.to raise_error(Carteira::Leitor::Campos::Falhou, 'ocr')
          expect(apolice.reload.coberturas['diferente']).to eq(aviso)
          expect { ler }.to raise_error(Carteira::Leitor::Campos::Falhou, 'ocr')
          expect(cliente).to have_received(:create).once
          expect(Carteira::Leitor::DoSeguro).to have_received(:new).once

          allow(Carteira::Leitor::Paginas).to receive(:new).and_return(com_a_placa)
          expect(ler.coberturas).to include('linhas' => [danos], 'diferente' => aviso.merge('mesmo_carro' => true))
        end

        # O que o anexar guardou, ou o de antes da #4184: o aviso sem a marca do carro.
        it 'o aviso guardado sem ninguém ter visto a placa é lido quando o cliente pergunta, uma vez, e a versão da tela não muda' do
          [['EXM0A00', true], ['ABC1D23', false]].each do |placa, mesmo|
            apolice.update!(numero: 'EX-9', numero_chave: 'EX9', placa: placa)
            described_class.gravar(apolice, coberturas: { 'linhas' => [], 'pagamento' => {}, 'diferente' => aviso },
                                            coberturas_do_pdf: apolice.pdf.blob_id, coberturas_pedidas_em: nil, coberturas_falhas: 0)
            versao = Carteira::Pdf::Conferencia.versao(apolice, aviso)
            expect(described_class::ASSUNTOS.index_with { |assunto| described_class.pronta?(apolice, assunto) })
              .to eq('cobertura' => false, 'parcela' => false, 'pdf' => true, 'texto' => false)
            expect(described_class.pedir(apolice, agora: true)).to be(true)
            responde({ 'nome' => 'Danos materiais a terceiros' })
            ler

            expect(apolice.coberturas).to include('linhas' => (mesmo ? [danos] : []), 'diferente' => aviso.merge('mesmo_carro' => mesmo))
            expect(apolice.coberturas['pagamento']).to eq(mesmo ? { 'quantidade' => 10 } : nil)
            expect(Carteira::Pdf::Conferencia.versao(apolice, apolice.coberturas['diferente'])).to eq(versao)
            expect(described_class.completa?(apolice)).to be(true)
          end
          expect(Carteira::Leitor::DoSeguro).not_to have_received(:new)
        end

        it 'com o CPF que não dá para comparar, com o de outra pessoa ou com o número de outro seguro, também' do
          sem_cpf = do_pdf.campos.except('segurado_documento')
          de_outro = do_pdf.campos.merge('segurado_documento' => '40050060007', 'segurado_nome' => 'Outra Pessoa')
          [sem_cpf, de_outro].each do |campos|
            lido = Carteira::Leitor::Resultado.lido(campos: campos, paginas_total: 2, paginas_enviadas: [1, 2])
            allow(Carteira::Leitor::DoSeguro).to receive(:new).and_return(instance_double(Carteira::Leitor::DoSeguro, call: lido))
            com
            expect(described_class.parado?(apolice.coberturas)).to be(true)
            described_class.esquecer(apolice)
          end

          allow(Carteira::Leitor::DoSeguro).to receive(:new).and_return(instance_double(Carteira::Leitor::DoSeguro, call: do_pdf))
          create(:carteira_apolice, account: account, numero: 'EX-2026.001234', numero_chave: 'EX2026001234', fim_vigencia: '2027-11-12')
          com
          expect(apolice.coberturas).to include('linhas' => [], 'diferente' => include('caso' => 'numero'))
          expect(described_class.parado?(apolice.coberturas)).to be(true)
        end
      end

      it 'conferido pela corretora, é lido mesmo diferente, e a marca fica com as coberturas' do
        apolice.update!(numero: 'EX-9', numero_chave: 'EX9')
        marca = { 'usar' => 'cadastro', 'aviso' => aviso }
        described_class.gravar(apolice, **described_class.conferido(apolice.pdf.blob_id, marca))
        responde({ 'nome' => 'Danos materiais a terceiros' })

        expect(lidas).to eq('linhas' => [{ 'nome' => 'Danos materiais a terceiros', 'contratada' => true }], 'conferido' => marca)
        expect(described_class.de(apolice)).to eq(apolice.coberturas)
        expect(Carteira::Leitor::DoSeguro).not_to have_received(:new)
      end

      it 'de outro documento, vai ao modelo sem o do seguro, para as páginas dele não serem ignoradas' do
        described_class.gravar(apolice, **described_class.conferido(apolice.pdf.blob_id, { 'usar' => 'certo', 'outro_documento' => true }))
        perguntar = instance_double(described_class::Perguntar, call: { 'linhas' => [] })
        allow(described_class::Perguntar).to receive(:new).and_return(perguntar)
        ler

        expect(perguntar).to have_received(:call).with(anything, documento: nil)
      end

      it 'depois de conferido, saber de quem é o seguro não apaga o que foi lido; mudar o número ou a data apaga' do
        described_class.gravar(apolice, coberturas: { 'linhas' => [], 'conferido' => { 'usar' => 'pdf' } })
        apolice.update!(dono_documento: '12345678909')
        expect(apolice.reload.coberturas).to be_present

        apolice.update!(fim_vigencia: '2027-11-20')
        expect(apolice.reload).to have_attributes(coberturas: nil, coberturas_do_pdf: nil)
      end
    end

    # #4222: o PDF é a apólice de Marina Exemplo de Souza, e o cadastro tem outro número e outras datas.
    describe 'o PDF que a IA disse que não é uma apólice' do
      let(:do_pdf) { Carteira::Leitor::Resultado.recusado(Carteira::Leitor::Resultado::NAO_E_APOLICE) }
      let(:danos) { { 'nome' => 'Danos materiais a terceiros', 'contratada' => true } }

      before do
        apolice.contact.update!(name: 'Marina Exemplo de Souza')
        apolice.update!(dono_documento: nil, numero: 'EX-9', numero_chave: 'EX9', inicio_vigencia: '2024-01-10', fim_vigencia: '2025-01-10')
        responde({ 'nome' => 'Danos materiais a terceiros' })
      end

      def dizer_que_e
        described_class::EApolice.marcar(apolice)
        described_class.pedir(apolice, agora: true)
      end

      it 'espera a corretora dizer se é' do
        described_class.pedir(apolice)

        expect(lidas).to eq('linhas' => [], 'diferente' => { 'caso' => 'nao_e_apolice' })
      end

      it 'com a palavra dela, as coberturas são lidas e respondem, sem perguntar de novo se é uma apólice' do
        dizer_que_e

        expect(lidas).to eq('linhas' => [danos], 'e_apolice' => {})
        expect(described_class.serve?(apolice, described_class::COBERTURA)).to be(true)
        expect(Carteira::Leitor::DoSeguro).not_to have_received(:new)
      end

      it 'o papel em que o dono do seguro não está escrito não é lido, e o aviso não volta' do
        apolice.contact.update!(name: 'Renata Amostra Lima')
        dizer_que_e

        expect(lidas).to eq('linhas' => [], 'e_apolice' => {})
        expect(cliente).not_to have_received(:create)
      end

      describe 'com o número de outro seguro da conta' do
        let(:do_pdf) do
          campos = { 'numero' => 'EX-2026.001234', 'fim_vigencia' => '2027-11-12' }
          Carteira::Leitor::Resultado.lido(campos: campos, paginas_total: 2, paginas_enviadas: [1, 2])
        end

        it 'continua parado, com o aviso' do
          create(:carteira_apolice, account: account, numero: 'EX-2026.001234', numero_chave: 'EX2026001234', fim_vigencia: '2027-11-12')
          dizer_que_e

          expect(lidas).to include('linhas' => [], 'diferente' => include('caso' => 'numero'))
        end

        it 'continua com o aviso quando a IA repete que não é uma apólice' do
          create(:carteira_apolice, account: account, numero: 'EX-2026.001234', numero_chave: 'EX2026001234', fim_vigencia: '2027-11-12')
          nao = Carteira::Leitor::Resultado.recusado(Carteira::Leitor::Resultado::NAO_E_APOLICE)
          allow(Carteira::Leitor::DoSeguro).to receive(:new).and_return(instance_double(Carteira::Leitor::DoSeguro, call: nao))
          dizer_que_e

          expect(lidas).to include('linhas' => [], 'diferente' => include('caso' => 'numero'))
        end

        it 'também quando este seguro está sem número e termina no mesmo dia' do
          create(:carteira_apolice, account: account, numero: 'EX-2026.001234', numero_chave: 'EX2026001234', fim_vigencia: '2027-11-12')
          apolice.update!(numero: nil, numero_chave: nil, fim_vigencia: '2027-11-12')
          dizer_que_e

          expect(lidas).to include('linhas' => [], 'diferente' => include('caso' => 'numero'))
        end
      end

      it 'corrigir o cadastro faz ler de novo sem perder a palavra dela; trocar o PDF a apaga' do
        dizer_que_e
        ler
        apolice.update!(fim_vigencia: '2025-01-20')
        expect(apolice.reload).to have_attributes(coberturas: { 'e_apolice' => {} }, coberturas_do_pdf: apolice.pdf.blob_id)
        expect(described_class.lendo?(apolice)).to be(false)

        described_class.esquecer(apolice)
        expect(apolice.reload.coberturas).to be_nil
      end

      it 'o papel que confere com o cadastro não ganha o aviso' do
        apolice.update!(numero: 'EX-2026.001234', numero_chave: 'EX2026001234', inicio_vigencia: '2026-11-12', fim_vigencia: '2027-11-12')
        described_class.pedir(apolice)
        responde({ 'nome' => 'Danos materiais a terceiros' }, fim: '2026-11-12', numero: 'EX-2026.001243')

        expect(lidas).to eq('linhas' => [])
      end
    end

    it 'a IA que falhou ao ler a diferença sobe para a nova tentativa, contada como paga' do
      falhou = Carteira::Leitor::Resultado.recusado(Carteira::Leitor::Resultado::NAO_DEU, motivo: :modelo_falhou)
      allow(Carteira::Leitor::DoSeguro).to receive(:new).and_return(instance_double(Carteira::Leitor::DoSeguro, call: falhou))
      apolice.update!(inicio_vigencia: '2024-01-10', fim_vigencia: '2025-01-10')
      described_class.pedir(apolice)

      expect { ler }.to raise_error(Carteira::Leitor::Campos::Falhou, 'diferenca')
      expect(apolice.reload).to have_attributes(coberturas: nil, coberturas_falhas: 1)
    end

    it 'a IA fora do ar ao ler a diferença também sobe, sem contar como paga' do
      fora = Carteira::Leitor::Resultado.recusado(Carteira::Leitor::Resultado::NAO_DEU, motivo: :ia_fora_do_ar)
      allow(Carteira::Leitor::DoSeguro).to receive(:new).and_return(instance_double(Carteira::Leitor::DoSeguro, call: fora))
      apolice.update!(inicio_vigencia: '2024-01-10', fim_vigencia: '2025-01-10')
      described_class.pedir(apolice)

      expect { ler }.to raise_error(Carteira::Leitor::Campos::Falhou, 'diferenca')
      expect(apolice.reload).to have_attributes(coberturas: nil, coberturas_falhas: 0)

      # Com as datas e o documento dele no PDF e outro número, a pergunta das coberturas foi paga antes.
      allow(Carteira::Leitor::Ancora).to receive(:new).and_wrap_original do |original, *args|
        original.call(*args).tap { |ancora| allow(ancora).to receive(:documento).and_return('12345678909') }
      end
      apolice.update!(numero: 'EX-9', numero_chave: 'EX9', inicio_vigencia: '2026-11-12', fim_vigencia: '2027-11-12')
      described_class.pedir(apolice)
      responde({ 'nome' => 'Danos materiais a terceiros' })
      expect { ler }.to raise_error(Carteira::Leitor::Campos::Falhou, 'diferenca')
      expect(apolice.reload).to have_attributes(coberturas: nil, coberturas_falhas: 1)
    end

    it 'a data ou o número que o modelo leu errado não é outra apólice: tenta de novo' do
      [{ fim: '2027-12-12' }, { numero: 'EX-2026.001243' }].each do |errado|
        responde({ 'nome' => 'Danos materiais a terceiros' }, **errado)
        expect { ler }.to raise_error(Carteira::Leitor::Campos::Falhou, 'leitura_errada')
      end
      expect(apolice.reload).to have_attributes(coberturas: nil, coberturas_falhas: 2)

      # A data é a de outra apólice, escrita no PDF: o número lido errado não muda isso.
      responde({ 'nome' => 'Danos materiais a terceiros' }, fim: '2026-11-12', numero: 'EX-2026.001243')
      expect(lidas).to eq('linhas' => [])
    end

    it 'não paga outra leitura quando roda de novo, nem quando a resposta não coube' do
      cortadas = [Crm::Ai::ResponsesClient::Error.new('empty_response', incomplete_reason: 'max_output_tokens')]
      allow(cliente).to receive(:create) { cortadas.any? ? raise(cortadas.pop) : { text: '{', incomplete_reason: 'max_output_tokens' } }
      2.times { ler }
      expect(cliente).to have_received(:create).once
      expect(apolice.coberturas).to eq('linhas' => [], 'pagamento' => {})

      apolice.update!(coberturas: nil)
      2.times { ler }
      expect(cliente).to have_received(:create).twice
    end

    it 'a resposta do PDF que foi trocado no meio não é guardada, e o pedido antigo não lê o novo' do
      antigo = apolice.reload.coberturas_do_pdf
      allow(cliente).to receive(:create) do
        guardar_pdf_na(Carteira::Apolice.find(apolice.id))
        { text: { coberturas: [] }.to_json, usage: {} }
      end
      expect(ler.coberturas).to be_nil

      described_class.pedir(apolice)
      described_class::Ler.new(apolice.reload, antigo, cliente: cliente).call
      expect(cliente).to have_received(:create).once
    end

    it 'a falha do modelo sobe para a nova tentativa, sem o texto da apólice; o arquivo quebrado fica sem cobertura' do
      allow(cliente).to receive(:create).and_raise(Crm::Ai::ResponsesClient::Error, 'texto da apólice')
      expect { ler }.to raise_error(Carteira::Leitor::Campos::Falhou, 'Crm::Ai::ResponsesClient::Error')
      expect(apolice.reload.coberturas_falhas).to eq(1)

      allow(cliente).to receive(:create).and_raise(Crm::Ai::ResponsesClient::Error.new('sem crédito', status: 429))
      expect { ler }.to raise_error(Carteira::Leitor::Campos::Falhou)
      expect(apolice.reload.coberturas_falhas).to eq(1)

      guardar_pdf_na(apolice)
      described_class.pedir(apolice.reload)
      expect(lidas).to eq('linhas' => [])
    end

    it 'o OCR que falhou não vira "sem cobertura": sobe para a nova tentativa' do
      vazias = instance_double(Carteira::Leitor::Paginas, escolhidas: [], ocr_falhou?: true, total: 2, sem_documento_de_fora?: false)
      allow(Carteira::Leitor::Paginas).to receive(:new).and_return(vazias)

      expect { ler }.to raise_error(Carteira::Leitor::Campos::Falhou, 'ocr')
      expect(apolice.reload.coberturas).to be_nil
    end

    # #4146
    describe 'o pagamento' do
      let(:parcelas) { { 'quantidade' => 10, 'forma' => 'Pix', 'corretor' => { 'nome' => 'Corretora Amostra' } } }
      let(:do_pagamento) { { 'pagamento' => parcelas, 'numero' => 'EX-2026.001234', 'fim_vigencia' => '2027-11-12' } }

      it 'fica junto das coberturas, e o corretor não vai na resposta ao cliente' do
        responde({ 'nome' => 'Danos materiais a terceiros' })
        ler

        expect(apolice.coberturas.keys).to contain_exactly('linhas', 'pagamento')
        expect(described_class.pagamento_de(apolice)).to eq(parcelas)
        expect(described_class.parcelas_de(apolice)).to eq('quantidade' => 10, 'forma' => 'Pix')
        expect(described_class.completa?(apolice)).to be(true)
      end

      it 'a quantidade contada na lista só vale com as páginas ao lado lidas: a tabela pode continuar nelas' do
        paginas = apolice.pdf.open { |arquivo| Carteira::Leitor::Paginas.new(arquivo.path, maximo: 12, seguintes: true).escolhidas.size }
        guardado = lambda do |contadas, total|
          allow(pagamento).to receive(:call).and_return({ **do_pagamento, 'contadas' => contadas }.compact)
          allow_any_instance_of(Carteira::Leitor::Paginas).to receive(:total).and_return(total) # rubocop:disable RSpec/AnyInstance
          described_class.gravar(apolice, coberturas: { 'linhas' => [] })
          ler.coberturas['pagamento']
        end

        expect(guardado.call([1, paginas], paginas)).to eq(parcelas)
        expect(guardado.call([1, paginas], 40)).to eq(parcelas.except('quantidade').merge('incompleta' => true))
        expect(guardado.call(nil, 40)).to eq(parcelas)
      end

      it 'o PDF só fica confirmado como só dele sem outro segurado, nem no arquivo inteiro' do
        leitura = lambda do |outros, sem_outros|
          allow(pagamento).to receive(:call).and_return({ **do_pagamento, 'outros_segurados' => outros })
          # Só a conferência é trocada: `sem_documento_de_fora?` também lê as páginas, enquanto o arquivo está aberto.
          allow_any_instance_of(Carteira::Leitor::Paginas).to receive(:so_documentos_das_escolhidas?).and_return(sem_outros) # rubocop:disable RSpec/AnyInstance
          described_class.gravar(apolice, coberturas: { 'linhas' => [] })
          ler.coberturas['so_dele']
        end

        expect(leitura.call(false, true)).to be(true)
        expect([leitura.call(true, true), leitura.call(false, false), leitura.call(nil, true)]).to all(be_nil)
      end

      it 'o seguro que já tinha as coberturas paga só a pergunta do pagamento, uma vez' do
        allow(cliente).to receive(:create)
        antes = { 'linhas' => [{ 'nome' => 'Vidros', 'contratada' => true }] }
        described_class.gravar(apolice, coberturas: antes)
        2.times { ler }

        expect(apolice.coberturas).to eq('pagamento' => parcelas, **antes)
        expect(cliente).not_to have_received(:create)
        expect(pagamento).to have_received(:call).once
      end

      it 'a falha nele não perde as coberturas que já foram pagas, e a nova tentativa só faz a que falta' do
        responde({ 'nome' => 'Danos materiais a terceiros' })
        allow(pagamento).to receive(:call).and_raise(described_class::Pergunta::FalhouPago, 'x')
        expect { ler }.to raise_error(Carteira::Leitor::Campos::Falhou)
        expect(apolice.reload).to have_attributes(coberturas: { 'linhas' => [include('nome' => 'Danos materiais a terceiros')] },
                                                  coberturas_falhas: 1)

        allow(pagamento).to receive(:call).and_return(do_pagamento)
        expect(ler.coberturas['pagamento']).to eq(parcelas)
        expect(cliente).to have_received(:create).once
      end

      it 'o de outra apólice, ou a resposta que não coube, fica vazio' do
        de_outra = { **do_pagamento, 'numero' => nil, 'fim_vigencia' => '2026-11-12' }
        [-> { de_outra }, -> { raise described_class::Pergunta::Cortada }].each do |resposta|
          allow(pagamento).to receive(:call) { resposta.call }
          described_class.gravar(apolice, coberturas: { 'linhas' => [] })
          expect(ler.coberturas).to eq('linhas' => [], 'pagamento' => {})
        end
      end
    end

    it 'tirado o PDF, o que foi lido e o dono saem junto; e nada disso vai no JSON do seguro' do
      responde({ 'nome' => 'Danos materiais a terceiros' })
      expect(ler.as_json.keys).not_to include('coberturas')
      expect(apolice.inspect).not_to include('Danos materiais')

      Carteira::Pdf.new(apolice, user: create(:user, account: account)).tirar
      expect(apolice.reload).to have_attributes(coberturas: nil, coberturas_do_pdf: nil, coberturas_pedidas_em: nil, coberturas_falhas: nil,
                                                dono_documento: nil)
    end
  end

  describe Carteira::LerCoberturasJob do
    before { guardar_pdf }

    it 'tenta mais uma vez quando a IA falha e desiste sem estourar; sem a IA da conta, descarta' do
      leitura = instance_double(Carteira::Coberturas::Ler)
      allow(Carteira::Coberturas::Ler).to receive(:new).and_return(leitura)
      allow(leitura).to receive(:call).and_raise(Carteira::Leitor::Campos::Falhou, 'x')
      perform_enqueued_jobs { described_class.perform_later(apolice.id, 1) }
      expect(leitura).to have_received(:call).twice

      allow(leitura).to receive(:call).and_raise(Carteira::Leitor::Campos::SemIa)
      expect { described_class.perform_now(apolice.id, 1) }.not_to raise_error
    end
  end

  describe Carteira::DonoPeloPdfJob do
    let(:resultado) do
      instance_double(Carteira::Leitor::Resultado, lido?: true, motivo: nil,
                                                   campos: { 'numero' => 'EX 2026.001234', 'segurado_documento' => '12345678909' })
    end

    before do
      guardar_pdf
      apolice.update!(dono_documento: nil)
      allow(Carteira::Leitor::DoSeguro).to receive(:new).and_return(instance_double(Carteira::Leitor::DoSeguro, call: resultado))
    end

    it 'o PDF que é deste seguro diz de novo de quem ele é' do
      described_class.perform_now(apolice.id, apolice.pdf.blob_id)
      expect(apolice.reload.dono_documento).to eq('12345678909')
    end

    it 'o PDF de outra apólice, ou o que já foi trocado, não diz nada' do
      described_class.perform_now(apolice.id, 0)
      apolice.update!(numero: 'EX-9', numero_chave: 'EX9')
      described_class.perform_now(apolice.id, apolice.pdf.blob_id)

      expect(apolice.reload.dono_documento).to be_nil
      expect(Carteira::Leitor::DoSeguro).to have_received(:new).once
    end

    # #4066: a corretora desfez a conferência, e cancelou o seguro, enquanto o PDF era lido.
    it 'o PDF que voltou a esperar a corretora não diz de quem é o seguro, e o aviso fica' do
      aviso = { 'caso' => 'outro', 'numero' => 'EX 2026.001234', 'outro_documento' => true }
      leitor = instance_double(Carteira::Leitor::DoSeguro)
      allow(Carteira::Leitor::DoSeguro).to receive(:new).and_return(leitor)
      allow(leitor).to receive(:call) do
        outra_tela = Carteira::Apolice.find(apolice.id)
        Carteira::Coberturas.gravar(outra_tela, cancelado_em: Time.current, **Carteira::Coberturas.a_conferir(apolice.pdf.blob_id, aviso))
        resultado
      end
      described_class.perform_now(apolice.id, apolice.pdf.blob_id)

      expect(apolice.reload.dono_documento).to be_nil
      expect(apolice.coberturas['diferente']).to eq(aviso)
    end

    it 'a IA fora do ar não deixa o seguro sem dono para sempre: tenta de novo, e desiste sem estourar' do
      falhou = Carteira::Leitor::Resultado.recusado(Carteira::Leitor::Resultado::NAO_DEU, motivo: :modelo_falhou)
      leitor = instance_double(Carteira::Leitor::DoSeguro, call: falhou)
      allow(Carteira::Leitor::DoSeguro).to receive(:new).and_return(leitor)
      perform_enqueued_jobs { described_class.perform_later(apolice.id, apolice.pdf.blob_id) }

      expect(leitor).to have_received(:call).exactly(4).times
    end

    it 'só é pedido com PDF, sem dono e na conta que tem o agente' do
      expect { described_class.pedir(apolice) }.to have_enqueued_job(described_class).with(apolice.id, apolice.pdf.blob_id).on_queue('leituras_agora')
      account.disable_features!('agente_conhece_seguro')
      expect { described_class.pedir(apolice.reload) }.not_to have_enqueued_job(described_class)
    end

    it 'corrigir o número pede a leitura; corrigir outro campo, não' do
      pessoa = create(:user, account: account)
      expect { Carteira::Corrigir.new(apolice, { 'bem' => 'Outro' }, user: pessoa).call }.not_to have_enqueued_job(described_class)
      expect { Carteira::Corrigir.new(apolice, { 'numero' => 'EX-7' }, user: pessoa).call }.to have_enqueued_job(described_class)
    end
  end

  describe Carteira::CoberturasPendentesJob do
    it 'pede só do seguro que o agente pode mostrar' do
      guardar_pdf
      sem_dono, cancelado, vencido, sem_pdf = [{ dono_documento: nil }, { cancelado_em: Time.current }, { fim_vigencia: 2.days.ago.to_date }, {}]
                                              .map { |campos| create(:carteira_apolice, account: account, dono_documento: '10020030088', **campos) }
      [sem_dono, cancelado, vencido].each { |outra| guardar_pdf_na(outra) }

      expect { described_class.perform_now }.to have_enqueued_job(Carteira::LerCoberturasJob).once
      expect(apolice.reload.coberturas_pedidas_em).to be_present
      expect(sem_pdf.reload.coberturas_pedidas_em).to be_nil
      expect { described_class.perform_now }.not_to have_enqueued_job(Carteira::LerCoberturasJob)
    end

    # #4146: ler o pagamento da carteira inteira seria uma conta que a corretora não pediu.
    it 'não relê, só pelo pagamento, o PDF que já tem as coberturas; o cliente que pergunta, sim' do
      guardar_pdf
      Carteira::Coberturas.gravar(apolice, coberturas: { 'linhas' => [{ 'nome' => 'Vidros' }] }, coberturas_do_pdf: apolice.pdf.blob_id,
                                           coberturas_pedidas_em: 2.months.ago)

      expect { described_class.perform_now }.not_to have_enqueued_job(Carteira::LerCoberturasJob)
      expect { Carteira::Coberturas.pedir(apolice, agora: true) }.to have_enqueued_job(Carteira::LerCoberturasJob).once
    end

    # #4066: o anexar (Carteira::Pdf::Aceitar) deixa o PDF conferido e sem pedido.
    it 'pede o PDF conferido que ainda não foi lido, e não o que espera a corretora' do
      guardar_pdf
      arquivo = apolice.pdf.blob_id
      Carteira::Coberturas.gravar(apolice, **Carteira::Coberturas.a_conferir(arquivo, { 'caso' => 'igual' }))
      expect { described_class.perform_now }.not_to have_enqueued_job(Carteira::LerCoberturasJob)

      Carteira::Coberturas.gravar(apolice, **Carteira::Coberturas.conferido(arquivo, { 'usar' => 'anexar' }))
      expect { described_class.perform_now }.to have_enqueued_job(Carteira::LerCoberturasJob).once
    end

    it 'com leitura ainda na fila, não marca mais nenhum: o cliente que perguntar passa na frente' do
      guardar_pdf
      allow(Sidekiq::Queue).to receive(:new).with('leituras_longas').and_return(instance_double(Sidekiq::Queue, size: 3))

      expect { described_class.perform_now }.not_to have_enqueued_job(Carteira::LerCoberturasJob)
      expect(apolice.reload.coberturas_pedidas_em).to be_nil
      expect { Carteira::Coberturas.pedir(apolice, agora: true) }.to have_enqueued_job(Carteira::LerCoberturasJob).on_queue('leituras_agora')
    end
  end
end
