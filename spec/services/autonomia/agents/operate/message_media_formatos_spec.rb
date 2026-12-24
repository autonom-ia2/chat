require 'rails_helper'

# #3991 (PR 2): todo agente Autonomia, fora a Lia, lê na conversa os formatos da base de conhecimento, e o vídeo pela fala. O que
# não abre vira aviso com o caminho, nunca silêncio nem erro técnico. Os arquivos são de verdade (zip com o XML do Office,
# planilha do Axlsx): exercitam o leitor da base de cada formato.
RSpec.describe Autonomia::Agents::Operate::MessageMedia do
  let(:account) { create(:account) }
  # Um canal de cliente (a API): o widget do site só aceita os tipos da lista dele, e o .md e o Word genérico não passariam.
  let(:inbox) { create(:channel_api, account: account).inbox }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Bot', agent_type: 'custom', status: :active, enabled: true, instruction: 'Atenda.')
  end
  # Sem gravar: o extrator só lê o tipo, e a Lia gravada pede a configuração da cotação.
  let(:lia) { Autonomia::Agents::Agent.new(account: account, name: 'Lia', agent_type: 'insurance_quote') }
  let(:docx_tipo) { 'application/vnd.openxmlformats-officedocument.wordprocessingml.document' }
  let(:avisos) { Autonomia::Agents::Operate::FormatosDaConversa::AVISOS }

  def zip(entradas)
    Zip::OutputStream.write_buffer do |saida|
      entradas.each do |nome, conteudo|
        saida.put_next_entry(nome)
        saida.write(conteudo)
      end
    end.string
  end

  def docx(*paragrafos)
    corpo = paragrafos.map { |texto| "<w:p><w:r><w:t>#{texto}</w:t></w:r></w:p>" }.join
    zip('word/document.xml' => '<?xml version="1.0" encoding="UTF-8"?><w:document ' \
                               "xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"><w:body>#{corpo}</w:body></w:document>")
  end

  def pptx(texto)
    zip('ppt/slides/slide1.xml' => '<?xml version="1.0" encoding="UTF-8"?><p:sld ' \
                                   'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" ' \
                                   'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"><p:cSld><p:spTree><p:sp>' \
                                   "<p:txBody><a:p><a:r><a:t>#{texto}</a:t></a:r></a:p></p:txBody></p:sp></p:spTree></p:cSld></p:sld>")
  end

  def xlsx(*linhas)
    Axlsx::Package.new.tap { |pacote| pacote.workbook.add_worksheet(name: 'Frota') { |aba| linhas.each { |linha| aba.add_row(linha) } } }
                  .to_stream.read
  end

  def mensagem_com(*arquivos)
    create(:message, account: account, conversation: conversation, inbox: inbox).tap do |mensagem|
      arquivos.each do |bytes, nome, tipo, file_type = :file|
        anexo = mensagem.attachments.new(account_id: account.id, file_type: file_type)
        # O tipo que o canal declarou, sem o Marcel adivinhar pelos bytes: é o que chega do WhatsApp.
        anexo.file.attach(io: StringIO.new(bytes), filename: nome, content_type: tipo, identify: false)
        anexo.save!
      end
    end
  end

  def documentos(mensagem, quem = agent)
    described_class.new(messages: [mensagem], agent: quem).extract.documents
  end

  describe 'os formatos da base, na conversa' do
    {
      'Word (.docx)' => -> { [docx('Contrato 12/2026', 'Garantia de 5% do valor'), 'contrato.docx', docx_tipo] },
      'PowerPoint (.pptx)' => lambda {
        [pptx('Proposta comercial da frota'), 'proposta.pptx',
         'application/vnd.openxmlformats-officedocument.presentationml.presentation']
      },
      'CSV' => -> { ["placa;modelo\nABC1D23;Onix\n", 'frota.csv', 'text/csv'] },
      'texto' => -> { ["Quero cotar a frota toda.\nSão 3 carros.", 'pedido.txt', 'text/plain'] },
      'JSON' => -> { ['{"placa": "ABC1D23", "modelo": "Onix"}', 'carro.json', 'application/json'] },
      'Markdown' => -> { ["# Pedido\n\n**Placa** ABC1D23", 'pedido.md', 'text/markdown'] }
    }.each do |formato, arquivo|
      it "lê #{formato} pelo leitor da base", :aggregate_failures do
        bytes, nome, tipo = instance_exec(&arquivo)

        doc = documentos(mensagem_com([bytes, nome, tipo])).sole

        expect(doc).to include(name: nome)
        expect(doc).not_to have_key(:aviso)
        expect(doc[:text]).to be_present
        expect(doc[:checksum]).to be_present
      end
    end

    it 'o Word traz o texto dos parágrafos' do
      doc = documentos(mensagem_com([docx('Contrato 12/2026', 'Garantia de 5% do valor'), 'contrato.docx', docx_tipo])).sole

      expect(doc[:text]).to include('Contrato 12/2026', 'Garantia de 5% do valor')
    end

    it 'a planilha traz a aba e as células' do
      doc = documentos(mensagem_com([xlsx(%w[placa modelo], %w[ABC1D23 Onix]), 'frota.xlsx',
                                     'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'])).sole

      expect(doc[:text]).to include('Frota', 'ABC1D23 | Onix')
    end

    it 'o tipo genérico cede à extensão: o Word como "arquivo qualquer" e o CSV salvo no Windows', :aggregate_failures do
      word = [docx('Contrato 12/2026'), 'contrato.docx', 'application/octet-stream']
      csv = ["placa;modelo\nABC1D23;Onix\n", 'frota.csv', 'application/vnd.ms-excel']

      docs = documentos(mensagem_com(word, csv))

      expect(docs.map { |doc| doc[:name] }).to eq(%w[contrato.docx frota.csv])
      expect(docs).to all(satisfy { |doc| !doc[:aviso] })
      expect(docs.first[:text]).to include('Contrato 12/2026')
    end

    it 'corta o texto no mesmo teto de caracteres do PDF' do
      stub_const('Autonomia::Agents::Config::MAX_DOCUMENT_CHARS', 50)

      doc = documentos(mensagem_com(['a' * 500, 'longo.txt', 'text/plain'])).sole

      expect(doc[:text].length).to eq(50)
    end
  end

  describe 'o que não abre: aviso com o caminho, nunca silêncio' do
    it 'o Word antigo (.doc) pede o mesmo arquivo em PDF ou .docx', :aggregate_failures do
      doc = documentos(mensagem_com(["\xD0\xCF\x11\xE0".b, 'contrato.doc', 'application/msword'])).sole

      expect(doc).to include(name: 'contrato.doc', aviso: true, text: avisos[:formato])
      expect(doc[:text]).to include('PDF', '.docx', '.doc')
    end

    it 'o Excel antigo (.xls) também', :aggregate_failures do
      doc = documentos(mensagem_com(["\xD0\xCF\x11\xE0".b, 'frota.xls', 'application/vnd.ms-excel'])).sole

      expect(doc).to include(aviso: true, text: avisos[:formato])
    end

    it 'o Word quebrado (não é zip) não derruba o turno e não mostra o erro', :aggregate_failures do
      doc = documentos(mensagem_com(['isto não é um Word', 'contrato.docx', docx_tipo])).sole

      expect(doc).to include(aviso: true, text: avisos[:nao_abriu])
      expect(doc[:text]).not_to include('docx_parse_failed', 'Zip')
    end

    it 'o JSON quebrado também', :aggregate_failures do
      doc = documentos(mensagem_com(['{"placa": ', 'carro.json', 'application/json'])).sole

      expect(doc).to include(aviso: true, text: avisos[:nao_abriu])
    end

    it 'o Word grande demais nem é baixado' do
      stub_const('Autonomia::Agents::Config::MAX_DOCUMENT_BYTES', 10)
      allow(Autonomia::Agents::Knowledge::Processors::Docx).to receive(:new)

      doc = documentos(mensagem_com([docx('Contrato'), 'contrato.docx', docx_tipo])).sole

      expect(doc).to include(aviso: true, text: avisos[:grande])
      expect(Autonomia::Agents::Knowledge::Processors::Docx).not_to have_received(:new)
    end

    it 'o Word que passa do teto do leitor é grande, não "com senha"' do
      leitor = instance_double(Autonomia::Agents::Knowledge::Processors::Docx)
      allow(leitor).to receive(:extract).and_raise(Autonomia::Agents::Knowledge::Processors::Base::ExtractionError, 'docx_too_large')
      allow(Autonomia::Agents::Knowledge::Processors::Docx).to receive(:new).and_return(leitor)

      doc = documentos(mensagem_com([docx('Contrato'), 'contrato.docx', docx_tipo])).sole

      expect(doc).to include(aviso: true, text: avisos[:grande])
    end

    it 'o arquivo sem texto (o Word só de imagem) pede uma foto' do
      doc = documentos(mensagem_com([docx(''), 'scan.docx', docx_tipo])).sole

      expect(doc).to include(aviso: true, text: avisos[:sem_texto])
    end
  end

  # #3998 — a foto que não chega ao modelo vira aviso, no mesmo molde dos documentos; na Lia, como antes, fica de fora calada.
  describe 'a foto que o modelo não vê: aviso com o caminho, nunca silêncio' do
    let(:png) { File.binread(Rails.root.join('spec/assets/sample.png')) }

    it 'a foto mandada como documento acima do teto pede a foto de novo, menor', :aggregate_failures do
      stub_const('Autonomia::Agents::Config::MAX_IMAGE_BYTES', png.bytesize - 1)

      resultado = described_class.new(messages: [mensagem_com([png, 'IMG_2031.png', 'image/png'])], agent: agent).extract

      expect(resultado.images).to eq([])
      expect(resultado.documents.sole).to include(name: 'IMG_2031.png', aviso: true, text: avisos[:foto_grande])
    end

    it 'a foto além do teto de cada vez pede que o cliente mande de novo, sozinha', :aggregate_failures do
      fotos = Array.new(Autonomia::Agents::Config::MAX_IMAGES_PER_MESSAGE + 1) { |indice| [png, "foto#{indice + 1}.png", 'image/png', :image] }

      resultado = described_class.new(messages: [mensagem_com(*fotos)], agent: agent).extract

      expect(resultado.images.size).to eq(Autonomia::Agents::Config::MAX_IMAGES_PER_MESSAGE)
      expect(resultado.documents.sole).to include(name: "foto#{fotos.size}.png", aviso: true, text: avisos[:foto_alem_do_teto])
    end

    it 'a foto num formato que o modelo não vê pede uma foto comum, mesmo grande (menor não abriria)', :aggregate_failures do
      stub_const('Autonomia::Agents::Config::MAX_IMAGE_BYTES', png.bytesize - 1)

      documento = documentos(mensagem_com([png, 'foto.heic', 'image/heic', :image])).sole

      expect(documento).to include(name: 'foto.heic', aviso: true, text: avisos[:foto_formato])
    end

    it 'a foto que não baixou agora pede a foto de novo, e o turno segue', :aggregate_failures do
      anexos = mensagem_com([png, 'foto.png', 'image/png', :image]).attachments.to_a
      allow(anexos.sole.file.blob).to receive(:download).and_raise(ActiveStorage::FileNotFoundError)

      resultado = described_class.new(attachments: anexos, agent: agent).extract

      expect(resultado.images).to eq([])
      expect(resultado.documents.sole).to include(name: 'foto.png', aviso: true, text: avisos[:foto_nao_vista])
    end

    it 'a foto vista não traz aviso' do
      resultado = described_class.new(messages: [mensagem_com([png, 'foto.png', 'image/png', :image])], agent: agent).extract

      expect([resultado.images.size, resultado.documents]).to eq([1, []])
    end

    it 'na Lia, a foto grande segue de fora sem aviso, como antes' do
      stub_const('Autonomia::Agents::Config::MAX_IMAGE_BYTES', png.bytesize - 1)

      resultado = described_class.new(messages: [mensagem_com([png, 'foto.png', 'image/png', :image])], agent: lia).extract

      expect([resultado.images, resultado.documents]).to eq([[], []])
    end

    it 'na Lia, a foto além do teto também segue de fora sem aviso' do
      fotos = Array.new(Autonomia::Agents::Config::MAX_IMAGES_PER_MESSAGE + 1) { |indice| [png, "foto#{indice + 1}.png", 'image/png', :image] }

      resultado = described_class.new(messages: [mensagem_com(*fotos)], agent: lia).extract

      expect([resultado.images.size, resultado.documents]).to eq([Autonomia::Agents::Config::MAX_IMAGES_PER_MESSAGE, []])
    end
  end

  describe 'o que fica para os próximos turnos e o que não se lê' do
    it 'o texto do Word fica no anexo, para o histórico; o do PDF segue com o leitor do CRM', :aggregate_failures do
      mensagem = mensagem_com([docx('Apólice 123'), 'apolice.docx', docx_tipo],
                              [File.binread(Rails.root.join('spec/assets/sample.pdf')), 'apolice.pdf', 'application/pdf'])

      documentos(mensagem)

      word, pdf = mensagem.attachments.order(:id).map(&:reload)
      expect(word.meta['ai_text']).to include('Apólice 123')
      expect(pdf.meta.to_h).not_to have_key('ai_text')
    end

    it 'o turno seguinte usa o que ficou no anexo, sem baixar de novo: o texto e o motivo do que não abriu', :aggregate_failures do
      lido = mensagem_com([docx('Apólice 123'), 'apolice.docx', docx_tipo])
      quebrado = mensagem_com(['isto não é um Word', 'quebrado.docx', docx_tipo])
      documentos(lido)
      documentos(quebrado)
      allow(Autonomia::Agents::Knowledge::Processors::Docx).to receive(:new)

      expect(documentos(lido).sole[:text]).to include('Apólice 123')
      expect(documentos(quebrado).sole).to include(aviso: true, text: avisos[:nao_abriu])
      expect(Autonomia::Agents::Knowledge::Processors::Docx).not_to have_received(:new)
    end

    it 'o arquivo que ainda não chegou ao storage, ou o leitor que falta no servidor, não fica gravado como quebrado', :aggregate_failures do
      word = mensagem_com([docx('Apólice 123'), 'apolice.docx', docx_tipo])
      planilha = mensagem_com([xlsx(%w[placa], %w[ABC1D23]), 'frota.xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'])
      allow(Autonomia::Agents::Knowledge::Processors::Docx).to receive(:new).and_raise(ActiveStorage::FileNotFoundError)
      allow(Autonomia::Agents::Knowledge::Processors::Xlsx).to receive(:new)
        .and_raise(Autonomia::Agents::Knowledge::Processors::Base::UnsupportedFormat, 'xlsx_support_unavailable')

      expect(documentos(word).sole).to include(aviso: true, text: avisos[:nao_leu_agora])
      expect(documentos(planilha).sole).to include(aviso: true, text: avisos[:nao_leu_agora])
      gravado = [word, planilha].map { |mensagem| mensagem.attachments.sole.reload.meta.to_h }
      expect(gravado.map { |meta| meta.key?(Autonomia::Agents::Operate::LeituraDoArquivo::SEM_LEITURA) }).to eq([false, false])

      allow(Autonomia::Agents::Knowledge::Processors::Docx).to receive(:new).and_call_original
      expect(documentos(word).sole[:text]).to include('Apólice 123')
    end

    it 'o texto guardado para os próximos turnos leva a marca de corte', :aggregate_failures do
      stub_const('Autonomia::Agents::Config::MAX_DOCUMENT_CHARS', 60)
      mensagem = mensagem_com([docx('Cláusula longa ' * 20), 'contrato.docx', docx_tipo])

      documentos(mensagem)

      guardado = mensagem.attachments.sole.reload.meta['ai_text']
      expect(guardado.length).to eq(60)
      expect(guardado).to end_with(Autonomia::Agents::Config::TRUNCATION_SUFFIX)
    end

    it 'a assinatura do e-mail e o convite de calendário ficam de fora, sem aviso' do
      mensagem = mensagem_com([docx('Apólice 123'), 'apolice.docx', docx_tipo], ['assinatura', 'smime.p7s', 'application/pkcs7-signature'],
                              ['assinatura', 'smime.p7s', 'application/x-pkcs7-signature'], ['BEGIN:VCALENDAR', 'convite.ics', 'text/calendar'],
                              ['BEGIN:VCALENDAR', 'reuniao.ics', 'application/octet-stream'])

      expect(documentos(mensagem).map { |doc| doc[:name] }).to eq(['apolice.docx'])
    end

    it 'a mensagem que o cliente apagou não é lida' do
      mensagem = mensagem_com([docx('Apólice 123'), 'apolice.docx', docx_tipo])
      mensagem.update!(content_attributes: { 'deleted_by_contact_at' => Time.current.iso8601 })

      expect(documentos(mensagem)).to eq([])
    end

    it 'na ligação (`videos: false`) o vídeo não vai ao transcritor', :aggregate_failures do
      allow(Crm::Ai::TranscriptionClient).to receive(:new)
      mensagem = mensagem_com([File.binread(Rails.root.join('spec/assets/sample.mp4')), 'batida.mp4', 'video/mp4', :video])

      expect(described_class.new(messages: [mensagem], agent: agent).extract(videos: false).documents).to eq([])
      expect(Crm::Ai::TranscriptionClient).not_to have_received(:new)
    end
  end

  # #4213: a associação não tem ordem, e o banco pode devolver primeiro um anexo já alterado. Os anexos entram carregados na ordem
  # trocada, para o teste não depender do banco.
  describe 'os primeiros são os que o cliente mandou primeiro' do
    def trocada(*nomes)
      mensagem_com(*nomes.map { |nome| ["texto de #{nome}", nome, 'text/plain'] }).tap do |mensagem|
        mensagem.association(:attachments).target = mensagem.attachments.sort_by(&:id).reverse
      end
    end

    it 'o teto deixa de fora o último que ele mandou, mesmo quando o banco devolve esse primeiro' do
      docs = documentos(trocada('um.txt', 'dois.txt', 'tres.txt'))

      expect(docs.map { |doc| [doc[:name], doc[:aviso].present?] }).to eq([['um.txt', false], ['dois.txt', false], ['tres.txt', true]])
    end

    it 'a ordem das mensagens é a que o turno passou' do
      antiga = trocada('um.txt', 'dois.txt')
      nova = trocada('tres.txt', 'quatro.txt')

      docs = described_class.new(messages: [nova, antiga], agent: agent).extract.documents

      expect(docs.pluck(:name)).to eq(%w[tres.txt quatro.txt um.txt dois.txt])
    end

    it 'o anexo ainda sem id fica depois dos gravados, na ordem em que entrou' do
      mensagem = mensagem_com(['um', 'um.txt', 'text/plain'])
      novos = %w[dois.zip tres.zip].map do |nome|
        Attachment.new(account_id: account.id, file_type: :file).tap do |anexo|
          anexo.file.attach(io: StringIO.new('x'), filename: nome, content_type: 'application/zip', identify: false)
        end
      end
      mensagem.association(:attachments).target = novos + mensagem.attachments.to_a

      expect(documentos(mensagem).pluck(:name)).to eq(%w[um.txt dois.zip tres.zip])
    end
  end

  describe 'o especialista e os anexos anteriores (`documents`)' do
    it 'leem o Word e deixam de fora o que não abre, sem aviso', :aggregate_failures do
      mensagem = mensagem_com([docx('Apólice 123'), 'apolice.docx', docx_tipo], ["\xD0\xCF\x11\xE0".b, 'velho.doc', 'application/msword'],
                              ['isto não é um Word', 'quebrado.docx', docx_tipo])

      docs = described_class.new(messages: [mensagem], agent: agent).documents

      expect(docs.map { |doc| doc[:name] }).to eq(['apolice.docx'])
      expect(docs.sole[:text]).to include('Apólice 123')
    end
  end

  describe 'a Lia não muda (regra da casa)' do
    it 'lê só PDF, e o que não lê segue de fora, sem aviso', :aggregate_failures do
      mensagem = mensagem_com([docx('Apólice 123'), 'apolice.docx', docx_tipo], ["\xD0\xCF\x11\xE0".b, 'velho.doc', 'application/msword'],
                              [File.binread(Rails.root.join('spec/assets/sample.mp4')), 'video.mp4', 'video/mp4', :video])
      allow(Crm::Ai::TranscriptionClient).to receive(:new)

      expect(documentos(mensagem, lia)).to eq([])
      expect(described_class.new(messages: [mensagem], agent: lia).documents).to eq([])
      expect(Crm::Ai::TranscriptionClient).not_to have_received(:new)
    end

    it 'o PDF ela continua lendo' do
      mensagem = mensagem_com([File.binread(Rails.root.join('spec/assets/sample.pdf')), 'apolice.pdf', 'application/pdf'])

      expect(documentos(mensagem, lia).sole).to include(name: 'apolice.pdf')
    end
  end

  describe 'o vídeo' do
    let(:video) { File.binread(Rails.root.join('spec/assets/sample.mp4')) }
    let(:transcricoes) { instance_double(Crm::Ai::TranscriptionClient) }

    before do
      allow(Crm::Ai::CredentialResolver).to receive(:new)
        .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'k', source: 'teste' }))
      allow(Crm::Ai::TranscriptionClient).to receive(:new).and_return(transcricoes)
    end

    it 'a fala vira documento (não áudio: a resposta por voz é só de quem mandou áudio) e fica no anexo', :aggregate_failures do
      allow(transcricoes).to receive(:transcribe).and_return('O carro bateu na traseira, olha o amassado.')
      mensagem = mensagem_com([video, 'batida.mp4', 'video/mp4', :video])

      resultado = described_class.new(messages: [mensagem], agent: agent).extract

      expect(resultado.transcripts).to eq([])
      expect(resultado.documents.sole).to include(name: 'batida.mp4')
      expect(resultado.documents.sole[:text]).to include('Fala do vídeo', 'O carro bateu na traseira')
      expect(mensagem.attachments.sole.reload.meta['transcribed_text']).to eq('O carro bateu na traseira, olha o amassado.')
    end

    it 'sem fala: o aviso pede uma foto ou que o cliente conte o que é' do
      allow(transcricoes).to receive(:transcribe).and_return('  ')

      doc = documentos(mensagem_com([video, 'paisagem.mp4', 'video/mp4', :video])).sole

      expect(doc).to include(aviso: true, text: avisos[:video_sem_fala])
    end

    it 'a transcrição falha: o mesmo aviso, sem o erro' do
      allow(transcricoes).to receive(:transcribe).and_raise(Crm::Ai::TranscriptionClient::Error, 'limite')

      doc = documentos(mensagem_com([video, 'batida.mp4', 'video/mp4', :video])).sole

      expect(doc).to include(aviso: true, text: avisos[:video_sem_fala])
    end

    it 'o .mov do iPhone e o vídeo da conta sem chave de IA não vão ao transcritor, e o aviso não diz que não há fala',
       :aggregate_failures do
      allow(transcricoes).to receive(:transcribe)

      mov = documentos(mensagem_com([video, 'batida.mov', 'video/quicktime', :video])).sole
      expect(mov).to include(aviso: true, text: avisos[:video_nao_ouvido])

      allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(instance_double(Crm::Ai::CredentialResolver, resolve: nil))
      sem_chave = documentos(mensagem_com([video, 'batida.mp4', 'video/mp4', :video])).sole
      expect(sem_chave).to include(aviso: true, text: avisos[:video_nao_ouvido])
      expect(sem_chave[:text]).not_to include('nenhuma', 'chave', 'credencial')
      expect(transcricoes).not_to have_received(:transcribe)
    end

    it 'um vídeo por mensagem: o segundo vira aviso e não é pago', :aggregate_failures do
      allow(transcricoes).to receive(:transcribe).and_return('Primeiro vídeo.')

      docs = documentos(mensagem_com([video, 'um.mp4', 'video/mp4', :video], [video, 'dois.mp4', 'video/mp4', :video]))

      expect(docs.first[:text]).to include('Primeiro vídeo.')
      expect(docs.last).to include(name: 'dois.mp4', aviso: true, text: avisos[:video_alem_do_teto])
      expect(transcricoes).to have_received(:transcribe).once
    end
  end
end
