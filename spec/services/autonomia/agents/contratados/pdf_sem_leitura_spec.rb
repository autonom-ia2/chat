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

  it 'o contrato em Word aparece, para o agente pedir em PDF; a foto tem leitor próprio', :aggregate_failures do
    word = mensagem_com('minuta.docx', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document')
    foto = mensagem_com('foto.png', 'image/png')
    foto.attachments.sole.update!(file_type: :image)

    avisos = described_class.completar(vazio, agent: agente('seguro_garantia_akad'), messages: [word, foto.reload]).documents

    expect(avisos.sole).to include(name: 'minuta.docx', text: described_class::AVISO_DE_OUTRO)
  end

  it 'cinco planilhas não escondem o contrato, nem o PDF que chega com tipo genérico' do
    planilhas = Array.new(5) { |indice| mensagem_com("conta#{indice}.xlsx", 'application/vnd.ms-excel') }
    contrato = mensagem_com('contrato.pdf', 'application/octet-stream')

    avisos = described_class.completar(vazio, agent: agente('seguro_garantia_akad'), messages: [*planilhas, contrato]).documents

    expect(avisos.first).to include(name: 'contrato.pdf', text: described_class::AVISO)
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
