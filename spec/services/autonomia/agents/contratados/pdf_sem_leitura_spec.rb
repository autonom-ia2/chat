require 'rails_helper'

# #3967: o PDF escaneado, grande demais ou além dos primeiros aparece para o agente que sabe ler o documento inteiro.
RSpec.describe Autonomia::Agents::Contratados::PdfSemLeitura do
  let(:account) { create(:account) }
  let(:conversa) { create(:conversation, account: account) }
  let(:vazio) { Autonomia::Agents::Operate::MessageMedia::EMPTY }

  def agente(modelo)
    Autonomia::Agents::Agent.new(account: account, config: { 'contratado' => { 'modelo' => modelo } })
  end

  def mensagem_com(nome, tipo)
    create(:message, account: account, inbox: conversa.inbox, conversation: conversa, message_type: :incoming, content: nil).tap do |mensagem|
      anexo = mensagem.attachments.new(account_id: account.id, file_type: :file)
      anexo.file.attach(io: StringIO.new(nome), filename: nome, content_type: tipo)
      anexo.save!
    end
  end

  it 'conta do PDF que não abriu', :aggregate_failures do
    mensagens = [mensagem_com('edital.pdf', 'application/pdf')]

    avisos = described_class.completar(vazio, agent: agente('seguro_garantia_akad'), messages: mensagens).documents
    expect(avisos.sole).to include(name: 'edital.pdf', text: described_class::AVISO)

    lido = Autonomia::Agents::Operate::MessageMedia::Result.new(images: [], transcripts: [], documents: avisos)
    expect(described_class.completar(lido, agent: agente('seguro_garantia_akad'), messages: mensagens)).to be(lido)
  end

  it 'o contrato em Word também vai à ferramenta (#3991); a foto tem leitor próprio', :aggregate_failures do
    word = mensagem_com('minuta.docx', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document')
    foto = mensagem_com('foto.png', 'image/png')
    foto.attachments.sole.update!(file_type: :image)

    avisos = described_class.completar(vazio, agent: agente('seguro_garantia_akad'), messages: [word, foto.reload]).documents

    expect(avisos.sole).to include(name: 'minuta.docx', text: described_class::AVISO, aviso: true)
  end

  it 'troca o aviso comum do turno pelo da ferramenta, e o arquivo que nem ela abre fica com o comum (#3991)', :aggregate_failures do
    escaneado = mensagem_com('edital.pdf', 'application/pdf')
    velho = mensagem_com('contrato.doc', 'application/msword')
    comuns = Autonomia::Agents::Operate::FormatosDaConversa::AVISOS
    do_turno = [escaneado, velho].map do |mensagem|
      blob = mensagem.attachments.sole.file.blob
      motivo = blob.filename.to_s.end_with?('.pdf') ? :sem_texto : :formato
      { name: blob.filename.to_s, text: comuns[motivo], checksum: blob.checksum, aviso: true }
    end
    lido = Autonomia::Agents::Operate::MessageMedia::Result.new(images: [], transcripts: [], documents: do_turno)

    docs = described_class.completar(lido, agent: agente('seguro_garantia_akad'), messages: [escaneado, velho]).documents

    expect(docs.map { |doc| [doc[:name], doc[:text]] }).to eq([['contrato.doc', comuns[:formato]], ['edital.pdf', described_class::AVISO]])
  end

  it 'as planilhas não escondem o contrato, nem o PDF que chega com tipo genérico' do
    planilhas = Array.new(5) { |indice| mensagem_com("conta#{indice}.xlsx", 'application/vnd.ms-excel') }
    contrato = mensagem_com('contrato.pdf', 'application/octet-stream')

    avisos = described_class.completar(vazio, agent: agente('seguro_garantia_akad'), messages: [*planilhas, contrato]).documents

    expect(avisos.first).to include(name: 'contrato.pdf', text: described_class::AVISO)
  end

  # Os anexos entram carregados na ordem trocada, para o teste não depender do banco.
  it 'além do teto, fica de fora o último que o cliente mandou, mesmo quando o banco devolve esse primeiro (#4213)' do
    mensagem = mensagem_com('edital1.pdf', 'application/pdf')
    (2..(described_class::MAX + 1)).each do |numero|
      anexo = mensagem.attachments.new(account_id: account.id, file_type: :file)
      anexo.file.attach(io: StringIO.new("edital#{numero}"), filename: "edital#{numero}.pdf", content_type: 'application/pdf')
      anexo.save!
    end
    mensagem.association(:attachments).target = mensagem.attachments.sort_by(&:id).reverse

    avisos = described_class.completar(vazio, agent: agente('seguro_garantia_akad'), messages: [mensagem]).documents

    expect(avisos.pluck(:name)).to eq(%w[edital1.pdf edital2.pdf edital3.pdf edital4.pdf edital5.pdf])
  end

  it 'o que o cliente apagou não volta como pedido de leitura' do
    apagada = mensagem_com('edital.pdf', 'application/pdf')
    apagada.update!(content_attributes: { 'deleted_by_contact_at' => Time.current.iso8601 })

    expect(described_class.completar(vazio, agent: agente('seguro_garantia_akad'), messages: [apagada])).to be(vazio)
  end

  it 'para os outros agentes nada muda' do
    mensagens = [mensagem_com('edital.pdf', 'application/pdf')]

    expect(described_class.completar(vazio, agent: agente('seguro_auto_justos'), messages: mensagens)).to be(vazio)
  end
end
