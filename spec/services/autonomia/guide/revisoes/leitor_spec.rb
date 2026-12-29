require 'rails_helper'

# #4082 — a revisão lê a conversa inteira: o motivo de uma venda perdida costuma estar no meio.
RSpec.describe Autonomia::Guide::Revisoes::Leitor do
  let(:account) { create(:account) }
  let(:conversa) { create(:conversation, account: account) }

  def mensagem(texto, **atributos)
    create(:message, conversation: conversa, account: account, inbox: conversa.inbox, message_type: :incoming, content: texto, **atributos)
  end

  def textos(partes = described_class.new(conversa).partes) = partes.flat_map { |parte| parte[:mensagens].pluck(:texto) }

  it 'traz todas as mensagens, na ordem, numa parte só', :aggregate_failures do
    20.times { |n| mensagem("Mensagem #{n}", created_at: n.minutes.from_now) }
    partes = described_class.new(conversa).partes

    expect(textos(partes)).to eq((0...20).map { |n| "Mensagem #{n}" })
    expect(partes.map { |parte| parte.slice(:parte, :mensagens_omitidas) }).to eq([{ parte: '1 de 1', mensagens_omitidas: 0 }])
  end

  it 'traz a nota interna, marcada, e o que foi dito no áudio', :aggregate_failures do
    mensagem('Cliente achou caro', message_type: :outgoing, private: true)
    audio = mensagem(nil)
    audio.attachments.create!(account_id: account.id, file_type: :audio, meta: { 'transcribed_text' => 'Fechei com outra empresa' },
                              file: { io: StringIO.new('x'), filename: 'a.ogg', content_type: 'audio/ogg' })
    lidas = described_class.new(conversa).partes.first[:mensagens]

    expect(lidas.pluck(:de)).to include('nota interna')
    expect(lidas.pluck(:texto)).to eq(['Cliente achou caro', 'Fechei com outra empresa'])
  end

  def com_anexo(tipo, meta: {}, nome: 'a.ogg', content_type: 'audio/ogg')
    mensagem(nil).attachments.create!(account_id: account.id, file_type: tipo, meta: meta,
                                      file: { io: StringIO.new('x'), filename: nome, content_type: content_type })
  end

  it 'transcreve o áudio que faltava, e o que não abre aparece como não transcrito', :aggregate_failures do
    primeiro = com_anexo(:audio)
    com_anexo(:audio)
    leitor = instance_double(Autonomia::Guide::LeitorDeMidia)
    allow(Autonomia::Guide::LeitorDeMidia).to receive(:new).and_return(leitor)
    allow(leitor).to receive(:ler_anexo) { |anexo| anexo.id == primeiro.id ? 'Achei caro' : raise(Crm::Ai::TranscriptionClient::Error) }

    expect(described_class.new(conversa)).not_to be_vazia
    expect(leitor).not_to have_received(:ler_anexo)
    expect(textos).to eq(['Achei caro', '[áudio recebido, não transcrito]'])
  end

  it 'para antes do próximo áudio quando a pessoa parou a leitura', :aggregate_failures do
    2.times { com_anexo(:audio) }
    leitor = instance_double(Autonomia::Guide::LeitorDeMidia, ler_anexo: 'Achei caro')
    allow(Autonomia::Guide::LeitorDeMidia).to receive(:new).and_return(leitor)
    respostas = [true, false]

    expect { described_class.new(conversa, continua: -> { respostas.shift }).partes }
      .to raise_error(Autonomia::Guide::Revisoes::Revisor::Interrompida)
    expect(leitor).to have_received(:ler_anexo).once
  end

  it 'mostra o arquivo que foi mandado, com tudo o que a plataforma já leu dele' do
    com_anexo(:image, meta: { 'ai_caption' => 'print do preço de outra loja' }, nome: 'a.png', content_type: 'image/png')
    com_anexo(:image, meta: { 'guia_texto_da_imagem' => 'Total R$ 900' }, nome: 'b.png', content_type: 'image/png')
    com_anexo(:file, meta: { 'ai_text' => "#{'x ' * 2000}preço final" }, nome: 'proposta.pdf', content_type: 'application/pdf')
    com_anexo(:file, nome: 'outra.pdf', content_type: 'application/pdf')

    expect(textos).to eq(['[imagem]: print do preço de outra loja', '[imagem]: Total R$ 900',
                          "[documento proposta.pdf]: #{'x ' * 2000}preço final", '[documento recebido]'])
  end

  it 'da ligação, lê o que cada um disse e não transcreve a gravação', :aggregate_failures do
    skip 'ligação é do Enterprise' unless Message.reflect_on_association(:call)
    cartao = mensagem('Ligação', content_type: :voice_call)
    cartao.attachments.create!(account_id: account.id, file_type: :audio, meta: { 'gravacao_da_ligacao' => true },
                               file: { io: StringIO.new('x'), filename: 'l.mp3', content_type: 'audio/mpeg' })
    create(:call, account: account, conversation: conversa, inbox: conversa.inbox, contact: conversa.contact, message: cartao,
                  transcript: "Cliente: Achei caro\nAtendente: Posso rever")

    expect(Autonomia::Guide::LeitorDeMidia).not_to receive(:new)
    expect(described_class.new(conversa).partes.first[:mensagens].map { |uma| uma.slice(:de, :texto) })
      .to eq([{ de: 'ligação', texto: 'Ligação Cliente: Achei caro Atendente: Posso rever' }])
  end

  it 'a conversa comprida vem em partes, sem perder nenhuma mensagem', :aggregate_failures do
    stub_const("#{described_class}::POR_PARTE", 50)
    6.times { |n| mensagem("Mensagem numero #{n}", created_at: n.minutes.from_now) }
    partes = described_class.new(conversa).partes

    expect(partes.size).to be_between(2, described_class::MAX_PARTES)
    expect(textos(partes).size).to eq(6)
  end

  it 'a que passa do máximo de partes diz quantas mensagens faltaram' do
    stub_const("#{described_class}::POR_PARTE", 10)
    8.times { |n| mensagem("Mensagem #{n}", created_at: n.minutes.from_now) }

    expect(described_class.new(conversa).partes.first[:mensagens_omitidas]).to eq(3)
  end

  it 'conversa sem nada escrito nem dito é vazia' do
    mensagem(nil)

    expect(described_class.new(conversa)).to be_vazia
  end
end
