require 'rails_helper'

# #4030 — as coberturas lidas do PDF guardado no seguro: quem pede, uma vez por PDF, e o que é guardado. O modelo é um dublê;
# nenhuma chamada paga sai daqui. O PDF é o fictício de spec/fixtures/carteira.
RSpec.describe Carteira::Coberturas, :aggregate_failures do
  include ActiveJob::TestHelper

  let(:account) do
    conta_com_carteira.tap do |conta|
      conta.enable_features!('agente_conhece_seguro')
      Carteira::Leitor::Liberado.ligar!(conta)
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

  def responde(*linhas)
    vazia = { 'contratada' => true, 'limite' => nil, 'franquia' => nil, 'telefone' => nil, 'pagina' => 2 }
    completas = linhas.map { |linha| vazia.merge('trecho' => linha['nome'], **linha) }
    allow(cliente).to receive(:create).and_return({ text: { coberturas: completas }.to_json, usage: {} })
  end

  def ler
    described_class::Ler.new(apolice.reload, apolice.coberturas_do_pdf, cliente: cliente).call
    apolice.reload
  end

  describe '.pedir' do
    before { guardar_pdf }

    it 'põe na fila uma vez por PDF, só com os ids, e de novo quando o PDF muda' do
      expect { described_class.pedir(apolice) }
        .to have_enqueued_job(Carteira::LerCoberturasJob).with(apolice.id, apolice.pdf.blob_id).on_queue('deferred').once
      expect { described_class.pedir(apolice) }.not_to have_enqueued_job

      guardar_pdf('apolice_empresarial.pdf')
      expect { described_class.pedir(apolice.reload) }.to have_enqueued_job(Carteira::LerCoberturasJob)
    end

    it 'a leitura que se perdeu é pedida de novo no dia seguinte e, na quarta vez, só um mês depois' do
      pedidos = Array.new(5) do
        described_class.pedir(apolice).tap { travel(25.hours) }
      end
      expect(pedidos).to eq([true, true, true, false, false])

      travel(30.days)
      expect(described_class.pedir(apolice)).to be(true)
    end

    it 'a que terminou não é pedida de novo, nem a que não achou nada' do
      described_class.pedir(apolice)
      apolice.update!(coberturas: { 'linhas' => [] })
      travel(60.days)

      expect(described_class.pedir(apolice)).to be(false)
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
  end

  describe 'a leitura' do
    before do
      guardar_pdf
      described_class.pedir(apolice)
    end

    it 'guarda só o que está escrito na página, com o valor junto do nome, e diz o que falta conferir' do
      responde({ 'nome' => 'Danos materiais a terceiros', 'limite' => 'R$ 100.000,00', 'trecho' => 'Danos materiais a terceiros: R$ 100.000,00' },
               { 'nome' => 'Danos corporais a terceiros', 'limite' => 'R$ 999.999,00', 'franquia' => 'R$ 3.500,00',
                 'trecho' => 'Danos corporais a terceiros: R$ 100.000,00 Franquia: R$ 3.500,00' },
               { 'nome' => 'Colisão, incêndio e roubo', 'limite' => 'R$ 100.000,00', 'trecho' => 'Colisão, incêndio e roubo: 100% da tabela' },
               { 'nome' => 'Guincho e socorro mecânico', 'telefone' => '0800 000 0004', 'trecho' => 'Guincho e socorro mecânico: 0800 000 0004' })

      expect(ler.coberturas).to eq('linhas' => [
                                     { 'nome' => 'Danos materiais a terceiros', 'contratada' => true, 'limite' => 'R$ 100.000,00' },
                                     { 'nome' => 'Danos corporais a terceiros', 'contratada' => true, 'franquia' => 'R$ 3.500,00',
                                       'conferir' => ['limite'] },
                                     { 'nome' => 'Colisão, incêndio e roubo', 'contratada' => true, 'conferir' => ['limite'] },
                                     { 'nome' => 'Guincho e socorro mecânico', 'contratada' => true, 'telefone' => '0800 000 0004' }
                                   ])
      expect(described_class.de(apolice)).to eq(apolice.coberturas)
    end

    it 'o símbolo faz parte do valor, e a linha que não está na página deixa a lista incompleta' do
      responde({ 'nome' => 'Colisão, incêndio e roubo', 'limite' => '100', 'franquia' => '100%',
                 'trecho' => 'Colisão, incêndio e roubo: 100% da tabela' },
               { 'nome' => 'Cobertura que não existe' }, { 'nome' => 'Danos materiais a terceiros', 'pagina' => 99 })

      expect(ler.coberturas).to eq('incompleta' => true, 'linhas' => [{ 'nome' => 'Colisão, incêndio e roubo', 'contratada' => true,
                                                                        'limite' => '100', 'franquia' => '100%' }])
      expect(described_class::Perguntar.new(account: account).send(:dentro?, 'Vidros franquia de 5 usos', '5%')).to be(false)
    end

    it 'o PDF de outra apólice não vai ao modelo, nem quando só as datas ou só o documento batem' do
      allow(cliente).to receive(:create)
      apolice.update!(numero: 'EX-9', numero_chave: 'EX9')
      expect(ler.coberturas).to eq('linhas' => [])

      apolice.update!(coberturas: nil, numero: 'EX-2026.001234', numero_chave: 'EX2026001234',
                      inicio_vigencia: '2025-11-12', fim_vigencia: '2026-11-12')
      expect(ler.coberturas).to eq('linhas' => [])
      expect(cliente).not_to have_received(:create)
    end

    it 'não paga outra leitura quando roda de novo, nem quando a resposta não coube' do
      allow(cliente).to receive(:create).and_return({ text: '{', incomplete_reason: 'max_output_tokens' })
      2.times { ler }

      expect(cliente).to have_received(:create).once
      expect(apolice.coberturas).to eq('linhas' => [])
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

      guardar_pdf_na(apolice)
      described_class.pedir(apolice.reload)
      expect(ler.coberturas).to eq('linhas' => [])
    end

    it 'o OCR que falhou não vira "sem cobertura": sobe para a nova tentativa' do
      vazias = instance_double(Carteira::Leitor::Paginas, escolhidas: [], ocr_falhou?: true, total: 2)
      allow(Carteira::Leitor::Paginas).to receive(:new).and_return(vazias)

      expect { ler }.to raise_error(Carteira::Leitor::Campos::Falhou, 'ocr')
      expect(apolice.reload.coberturas).to be_nil
    end

    it 'tirado o PDF, o que foi lido sai junto; e nada disso vai no JSON do seguro' do
      responde({ 'nome' => 'Danos materiais a terceiros' })
      expect(ler.as_json.keys).not_to include('coberturas')
      expect(apolice.inspect).not_to include('Danos materiais')

      Carteira::Pdf.new(apolice, user: create(:user, account: account)).tirar
      expect(apolice.reload).to have_attributes(coberturas: nil, coberturas_do_pdf: nil, coberturas_pedidas_em: nil, coberturas_pedidos: nil)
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
  end
end
