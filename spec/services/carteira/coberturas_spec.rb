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
  let(:apolice) { create(:carteira_apolice, account: account, dono_documento: '10020030088') }
  let(:cliente) { instance_double(Crm::Ai::ResponsesClient) }

  def guardar_pdf(nome = 'apolice_auto.pdf')
    apolice.pdf.attach(io: Rails.root.join('spec/fixtures/carteira', nome).open, filename: nome, content_type: 'application/pdf', identify: false)
  end

  def responde(*linhas)
    vazia = { 'contratada' => true, 'limite' => nil, 'franquia' => nil, 'telefone' => nil, 'pagina' => 2 }
    completas = linhas.map { |linha| vazia.merge(linha) }
    allow(cliente).to receive(:create).and_return({ text: { coberturas: completas }.to_json, usage: {} })
  end

  def ler
    described_class::Ler.new(apolice.reload, cliente: cliente).call
    apolice.reload
  end

  describe '.pedir' do
    before { guardar_pdf }

    it 'põe na fila uma vez por PDF, só com o id, e de novo quando o PDF muda' do
      expect { described_class.pedir(apolice) }.to have_enqueued_job(Carteira::LerCoberturasJob).with(apolice.id).once
      expect { described_class.pedir(apolice) }.not_to have_enqueued_job

      guardar_pdf('apolice_empresarial.pdf')
      expect { described_class.pedir(apolice.reload) }.to have_enqueued_job(Carteira::LerCoberturasJob)
    end

    it 'a leitura que se perdeu é pedida de novo no dia seguinte; a que terminou, não' do
      described_class.pedir(apolice)
      travel(25.hours)
      expect { described_class.pedir(apolice) }.to have_enqueued_job(Carteira::LerCoberturasJob)

      apolice.update!(coberturas: [])
      travel(25.hours)
      expect { described_class.pedir(apolice) }.not_to have_enqueued_job
    end

    it 'nada sem a flag ou sem a leitura de PDF liberada' do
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

    it 'guarda só o que está escrito na página, e marca o valor que não está' do
      responde({ 'nome' => 'Danos materiais a terceiros', 'limite' => 'R$ 100.000,00' },
               { 'nome' => 'Danos corporais a terceiros', 'limite' => 'R$ 999.999,00', 'franquia' => 'R$ 3.500,00' },
               { 'nome' => 'Guincho e socorro mecânico', 'telefone' => '0800 000 0004' }, { 'nome' => 'Cobertura que não existe' },
               { 'nome' => 'Danos materiais a terceiros', 'pagina' => 99 })

      expect(ler.coberturas).to eq([{ 'nome' => 'Danos materiais a terceiros', 'contratada' => true, 'limite' => 'R$ 100.000,00' },
                                    { 'nome' => 'Danos corporais a terceiros', 'contratada' => true, 'franquia' => 'R$ 3.500,00',
                                      'conferir' => true },
                                    { 'nome' => 'Guincho e socorro mecânico', 'contratada' => true, 'telefone' => '0800 000 0004' }])
      expect(described_class.de(apolice)).to eq(apolice.coberturas)
    end

    it 'não paga outra leitura quando roda de novo' do
      responde
      2.times { ler }

      expect(cliente).to have_received(:create).once
      expect(apolice.coberturas).to eq([])
    end

    it 'a resposta do PDF que foi trocado no meio não é guardada' do
      allow(cliente).to receive(:create) do
        Carteira::Apolice.find(apolice.id).pdf.attach(io: StringIO.new('%PDF-1.4 outro'), filename: 'outro.pdf', content_type: 'application/pdf',
                                                      identify: false)
        { text: { coberturas: [] }.to_json, usage: {} }
      end

      expect(ler.coberturas).to be_nil
      expect(described_class.de(apolice)).to be_nil
    end

    it 'a falha do modelo sobe para a nova tentativa, sem o texto da apólice; o arquivo quebrado fica com a lista vazia' do
      allow(cliente).to receive(:create).and_raise(Crm::Ai::ResponsesClient::Error, 'texto da apólice')
      expect { ler }.to raise_error(Carteira::Leitor::Campos::Falhou, 'Crm::Ai::ResponsesClient::Error')

      apolice.pdf.attach(io: StringIO.new('%PDF-1.4 quebrado'), filename: 'quebrado.pdf', content_type: 'application/pdf', identify: false)
      described_class.pedir(apolice.reload)
      expect(ler.coberturas).to eq([])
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
