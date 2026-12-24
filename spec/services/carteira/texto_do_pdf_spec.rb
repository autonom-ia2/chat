require 'rails_helper'

# #4184 — o texto inteiro do PDF da apólice, guardado ao lado dele. O PDF é o fictício de spec/fixtures/carteira.
RSpec.describe Carteira::TextoDoPdf, :aggregate_failures do
  include ActiveJob::TestHelper

  let(:account) do
    conta_com_carteira.tap do |conta|
      conta.enable_features!('agente_conhece_seguro')
      Carteira::Leitor::Liberado.ligar!(conta)
      ligar_o_seguro_no!(criar_principal(conta))
    end
  end
  let(:apolice) { create(:carteira_apolice, account: account, dono_documento: '10020030088') }
  let(:lidas) { { 'linhas' => [], 'pagamento' => {} } }

  before do
    allow(Autonomia::Prospecting::AiCredential)
      .to receive(:new).and_return(instance_double(Autonomia::Prospecting::AiCredential, configured?: true))
  end

  def com_pdf(nome = 'apolice_auto.pdf', guardado = lidas)
    apolice.pdf.attach(io: Rails.root.join('spec/fixtures/carteira', nome).open, filename: nome, content_type: 'application/pdf', identify: false)
    Carteira::Coberturas.gravar(apolice, coberturas: guardado, coberturas_do_pdf: apolice.pdf.blob_id)
  end

  # O job com as coberturas já lidas: só o texto falta.
  def ler = Carteira::LerCoberturasJob.perform_now(apolice.id, apolice.pdf.blob_id)

  # Os PDFs apagados de verdade, com o que estiver ao lado deles.
  def apagando(&) = perform_enqueued_jobs(only: ActiveStorage::PurgeJob, &)

  def no_ocr(texto)
    processadores = Autonomia::Agents::Knowledge::Processors
    allow(processadores::Rasterizacao).to receive(:pagina) { |_pdf, _indice, **_opcoes, &bloco| bloco.call('pagina.png') }
    allow(processadores::Ocr).to receive(:ler).and_return(texto)
  end

  # O arquivo do texto e a linha dele não existem mais.
  def apagado?(texto) = !ActiveStorage::Blob.exists?(texto.id) && !texto.service.exist?(texto.key)

  describe 'o que é guardado' do
    it 'a leitura do PDF guarda todas as páginas, uma vez, e nada do texto vai para log nem para JSON' do
      com_pdf
      registro = []
      %i[info warn error].each { |nivel| allow(Rails.logger).to receive(nivel) { |linha| registro << linha.to_s } }
      expect(described_class.serve?(apolice)).to be(false)
      2.times { ler }
      texto = described_class.de(apolice.reload)

      expect(texto.paginas.map(&:numero)).to eq([1, 2])
      expect(texto.paginas.map(&:texto).join).to include('Danos materiais a terceiros')
      expect(texto.inteiro).to be(true)
      expect(ActiveStorage::Attachment.where(name: 'texto_da_apolice').count).to eq(1)
      escrito = [texto.inspect, texto.to_json, apolice.to_json, apolice.pdf.blob.texto_da_apolice.blob.to_json, *registro].join
      expect(escrito).not_to include('Danos materiais')
    end

    it 'não guarda o do PDF que espera a corretora conferir, o de conta desligada nem o que ainda não foi lido' do
      com_pdf('apolice_auto.pdf', { 'linhas' => [], 'pagamento' => {}, 'diferente' => { 'caso' => 'outro' } })
      ler
      expect(described_class.tem?(apolice.reload)).to be(false)

      Carteira::Coberturas.gravar(apolice, coberturas: lidas)
      account.disable_features!('agente_conhece_seguro')
      ler
      expect(described_class.tem?(apolice.reload)).to be(false)
    end

    it 'a folha escaneada passa pelo OCR, e a que ele não leu deixa o texto incompleto' do
      com_pdf('apolice_escaneada.pdf')
      no_ocr('Cláusula 7. Alagamento e enchente do veículo')
      ler
      expect(described_class.de(apolice.reload)).to have_attributes(inteiro: true, paginas: all(have_attributes(texto: include('Alagamento'))))

      com_pdf('apolice_escaneada.pdf')
      allow(Autonomia::Agents::Knowledge::Processors::Ocr)
        .to receive(:ler).and_raise(Autonomia::Agents::Knowledge::Processors::Ocr::Falhou, 'tesseract_timeout')
      ler
      expect(described_class.tem?(apolice.reload)).to be(true)
      expect(described_class.serve?(apolice)).to be(false)
    end

    it 'a folha que o OCR não leu é tentada de novo depois de um tempo, até três vezes' do
      com_pdf('apolice_escaneada.pdf')
      no_ocr('Cláusula 7. Alagamento e enchente do veículo')
      falha = Autonomia::Agents::Knowledge::Processors::Ocr::Falhou
      allow(Autonomia::Agents::Knowledge::Processors::Ocr).to receive(:ler).and_raise(falha, 'tesseract_timeout')
      2.times do
        ler
        expect(described_class.tem?(apolice.reload)).to be(true)
        travel(described_class::OUTRA_VEZ + 1.minute)
        expect(described_class.tem?(apolice.reload)).to be(false)
      end
      ler
      travel(described_class::OUTRA_VEZ + 1.minute)
      expect(described_class.tem?(apolice.reload)).to be(true)
    end

    it 'e o texto que veio na outra vez vale' do
      com_pdf('apolice_escaneada.pdf')
      no_ocr('Cláusula 7. Alagamento e enchente do veículo')
      allow(Autonomia::Agents::Knowledge::Processors::Ocr).to receive(:ler).and_raise(Autonomia::Agents::Knowledge::Processors::Ocr::Falhou)
      ler
      travel(described_class::OUTRA_VEZ + 1.minute)
      no_ocr('Cláusula 7. Alagamento e enchente do veículo')
      ler

      expect(described_class.de(apolice.reload)).to have_attributes(inteiro: true)
      travel(1.day)
      expect(described_class.tem?(apolice.reload)).to be(true)
    end

    it 'o PDF que não abre fica marcado como sem texto, e ninguém tenta de novo' do
      guardar_pdf_na(apolice)
      Carteira::Coberturas.gravar(apolice, coberturas: lidas, coberturas_do_pdf: apolice.pdf.blob_id)
      ler

      expect(described_class.tem?(apolice.reload)).to be(true)
      expect(described_class.de(apolice)).to be_nil
      expect(Carteira::Coberturas.falta_o_texto?(apolice)).to be(false)
    end

    it 'o PDF trocado enquanto o texto era tirado não ganha o texto do outro, e o arquivo dele não sobra' do
      com_pdf
      allow(Carteira::Leitor::Paginas).to receive(:new).and_wrap_original do |original, *args, **opcoes|
        guardar_pdf_na(Carteira::Apolice.find(apolice.id))
        original.call(*args, **opcoes)
      end
      antes = ActiveStorage::Blob.where(content_type: described_class::TIPO).count
      described_class.tirar(apolice)

      expect(described_class.tem?(apolice.reload)).to be(false)
      expect(ActiveStorage::Blob.where(content_type: described_class::TIPO).count).to eq(antes)
    end
  end

  describe 'no meio da conversa' do
    it 'tira na hora o texto do PDF digitado, e uma vez só' do
      com_pdf
      2.times { described_class.na_hora(apolice) }

      expect(described_class.serve?(apolice.reload)).to be(true)
      expect(ActiveStorage::Attachment.where(name: 'texto_da_apolice').count).to eq(1)
    end

    it 'não segura o cliente com o escaneado nem com o longo demais; no turno da volta, o escaneado curto é lido' do
      com_pdf('apolice_escaneada.pdf')
      no_ocr('Cláusula 7. Alagamento e enchente do veículo')
      described_class.na_hora(apolice)
      expect(described_class.tem?(apolice.reload)).to be(false)

      described_class.na_hora(apolice, volta: true)
      expect(described_class.serve?(apolice.reload)).to be(true)

      com_pdf
      stub_const('Carteira::TextoDoPdf::NO_TURNO', { paginas: 1, escaneadas: 0 })
      described_class.na_hora(apolice.reload)
      expect(described_class.tem?(apolice)).to be(false)
    end
  end

  # O texto tem dado do cliente: vive e morre com o PDF.
  describe 'quando o PDF sai' do
    let(:texto) { apolice.pdf.blob.texto_da_apolice.blob }

    before do
      com_pdf
      ler
      apolice.reload
      texto
    end

    it 'na troca do PDF, o texto do antigo some' do
      apagando do
        Tempfile.create(['novo', '.pdf'], binmode: true) do |novo|
          novo.write(Rails.root.join('spec/fixtures/carteira/apolice_empresarial.pdf').binread)
          novo.rewind
          enviado = ActionDispatch::Http::UploadedFile.new(tempfile: novo, filename: 'novo.pdf', type: 'application/pdf')
          Carteira::Pdf.new(apolice, user: create(:user, account: account)).guardar(enviado)
        end
      end

      expect(apagado?(texto)).to be(true)
      expect(described_class.tem?(apolice.reload)).to be(false)
    end

    it 'na exclusão do contato, some' do
      apagando { apolice.contact.destroy! }

      expect(Carteira::Apolice.exists?(apolice.id)).to be(false)
      expect(apagado?(texto)).to be(true)
    end

    it 'na exclusão da conta, some' do
      apagando { Autonomia::ExclusaoDaConta.new(account).perform }

      expect(Carteira::Apolice.exists?(apolice.id)).to be(false)
      expect(apagado?(texto)).to be(true)
    end

    it 'com o mesmo arquivo em dois seguros, fica até o último sair' do
      outra = create(:carteira_apolice, account: account)
      outra.pdf.attach(apolice.pdf.blob)
      apagando { apolice.destroy! }
      expect(described_class.serve?(outra.reload)).to be(true)

      apagando { outra.destroy! }
      expect(apagado?(texto)).to be(true)
    end
  end
end
