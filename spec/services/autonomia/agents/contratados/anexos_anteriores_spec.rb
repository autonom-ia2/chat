require 'rails_helper'

# T15 (#3273): o contratado com `rele_anexos` relê a apólice que o cliente mandou num turno anterior. PDFs anteriores
# sempre (até 3, com a data do envio); fotos anteriores (até 2) só enquanto a conversa não tem cotação de auto deste
# agente; nada com a mídia desligada; a Bia (sem `rele_anexos`) nunca passa por aqui.
RSpec.describe Autonomia::Agents::Contratados::AnexosAnteriores do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
  let(:agent) { contratado('seguro_auto_justos') }
  let(:processor) { Autonomia::Agents::Knowledge::Processors::Pdf }
  let(:pdf) { File.binread(Rails.root.join('spec/assets/sample.pdf')) }
  let(:png) { File.binread(Rails.root.join('spec/assets/sample.png')) }
  let(:vazio) { Autonomia::Agents::Operate::MessageMedia::EMPTY }

  # O extrator devolve o texto pelo nome do arquivo; um nome que começa com "vazio" simula o escaneado sem camada de texto.
  before do
    allow(processor).to receive(:new) do |source, **|
      instance_double(processor, extract: source.reference.start_with?('vazio') ? '' : "texto de #{source.reference}")
    end
  end

  around { |example| with_modified_env(AI_AGENT_MEDIA: 'true') { example.run } }

  def contratado(modelo)
    Autonomia::Agents::Agent.create!(account: account, name: 'Agente', agent_type: 'sdr', status: :active, enabled: true,
                                     instruction: 'Atenda.', config: { 'contratado' => { 'modelo' => modelo } })
  end

  def mensagem(texto = 'segue', incoming: true, privada: false)
    create(:message, conversation: conversation, account: account, inbox: inbox, private: privada, content: texto,
                     message_type: incoming ? :incoming : :outgoing)
  end

  # `variante` muda os bytes (logo o checksum) sem mudar o que o extrator devolve.
  def anexar(nome, variante: nil, tipo: :file, bytes: nil, **origem)
    anexo = mensagem(**origem).attachments.new(account_id: account.id, file_type: tipo)
    content_type = tipo == :image ? 'image/png' : 'application/pdf'
    anexo.file.attach(io: StringIO.new([bytes || pdf, variante].compact.join), filename: nome, content_type: content_type)
    anexo.save!
    anexo
  end

  def foto(nome, variante: nil)
    anexar(nome, variante: variante, tipo: :image, bytes: png)
  end

  def do_turno(*anexos)
    Autonomia::Agents::Operate::MessageMedia.new(messages: anexos.map(&:message), agent: agent).extract
  end

  # O turno é aberto por uma mensagem nova do cliente, depois dos anexos (ou pela que o exemplo der).
  def completar(resultado = vazio, abriu: mensagem('cota aí'))
    delivery = Autonomia::Agents::Tools::Delivery.new(conversation: conversation, agent_inbox: nil, origin_message_id: abriu.id)
    described_class.completar(resultado, agent: agent, delivery: delivery)
  end

  def nomes(resultado)
    resultado.documents.pluck(:name)
  end

  # Sem dado pessoal; o cofre de teste só para o `encrypts` da coluna `dados_pessoais` não depender do ambiente.
  def cotacao_de!(dono)
    enable_test_encryption!
    Autonomia::Agents::CotacaoDeAuto.create!(account: account, conversation: conversation, agent: dono, quote_id: 'q1',
                                             chave_do_pedido: 'c1')
  end

  describe 'PDFs anteriores' do
    it 'PDF da apólice mandado 3 mensagens antes entra com enviado_em' do
      anexar('apolice.pdf').message.update!(created_at: Time.zone.parse('2026-11-20 13:00'))
      mensagem('quero cotar meu carro')
      mensagem('Me passa a placa e o seu CPF?', incoming: false)
      mensagem('estão na apólice que mandei')

      expect(completar.documents.sole).to eq(name: 'apolice.pdf', text: 'texto de apolice.pdf',
                                             checksum: ActiveStorage::Blob.last.checksum, enviado_em: '20/11/2026')
    end

    it 'mesmo PDF já lido no turno não entra duas vezes' do
      anexar('apolice.pdf')                 # mesmo conteúdo do PDF deste turno
      anexar('crlv.pdf', variante: 'c')
      atual = anexar('apolice (1).pdf')     # veio na rajada, antes da mensagem que abriu o turno

      resultado = completar(do_turno(atual))

      expect(nomes(resultado)).to eq(['apolice (1).pdf', 'crlv.pdf'])
      # uma extração para o turno (apolice (1).pdf) e uma para o anterior inédito (crlv.pdf)
      expect(processor).to have_received(:new).twice
    end

    it 'PDF escaneado não ocupa vaga' do
      anexar('apolice.pdf')
      anexar('vazio-1.pdf', variante: 'v1')
      anexar('vazio-2.pdf', variante: 'v2') # os dois mais recentes são escaneados sem texto

      expect(nomes(completar)).to eq(['apolice.pdf'])
      expect(processor).to have_received(:new).exactly(3).times
    end

    it 'no máximo 3, do mais recente ao mais antigo, em até 6 extrações' do
      %w[velha meio nova recente].each_with_index { |nome, i| anexar("#{nome}.pdf", variante: i.to_s) }
      expect(nomes(completar)).to eq(%w[recente.pdf nova.pdf meio.pdf])

      7.times { |i| anexar("vazio-#{i}.pdf", variante: "v#{i}") }
      expect(nomes(completar)).to eq([])
      expect(processor).to have_received(:new).exactly(3 + described_class::TENTATIVAS).times
    end

    it 'só mensagens públicas do cliente, anteriores à que abriu o turno' do
      anexar('privada.pdf', variante: 'p', privada: true)
      anexar('do-atendente.pdf', variante: 'a', incoming: false)
      anexar('do-cliente.pdf', variante: 'c')
      deste_turno = anexar('deste-turno.pdf', variante: 't')

      expect(nomes(completar(vazio, abriu: deste_turno.message))).to eq(['do-cliente.pdf'])
    end
  end

  describe 'fotos anteriores' do
    it 'foto anterior entra antes da cotação e não entra depois' do
      foto('apolice.png')

      antes = completar
      expect(antes.images.size).to eq(1)
      expect(antes.images.first).to start_with('data:image/png;base64,')

      cotacao_de!(agent)
      expect(completar.images).to be_empty
    end

    it 'a cotação de outro agente na conversa não fecha a releitura das fotos' do
      foto('apolice.png')
      cotacao_de!(contratado('seguro_auto_justos'))

      expect(completar.images.size).to eq(1)
    end

    it 'no máximo 2, e a foto que o turno já leu não entra duas vezes nem ocupa vaga' do
      mais_velha = foto('mais-velha.png', variante: '0')
      foto('velha.png', variante: '1')
      foto('meio.png', variante: '2')
      atual = foto('atual.png', variante: '3') # veio na rajada, antes da mensagem que abriu o turno
      turno = do_turno(atual)

      resultado = completar(turno)

      expect(resultado.images.size).to eq(3) # a do turno e as 2 anteriores mais recentes
      expect(resultado.images.uniq.size).to eq(3)
      expect(resultado.images.first).to eq(turno.images.sole)
      expect(resultado.images).not_to include(do_turno(mais_velha).images.sole)
    end
  end

  describe 'o resultado do turno' do
    it 'devolve um resultado novo: o do turno não muda e as transcrições passam como vieram' do
      anexar('apolice.pdf')
      turno = Autonomia::Agents::Operate::MessageMedia::Result.new(images: [], transcripts: ['áudio deste turno'], documents: [])

      resultado = completar(turno)

      expect(resultado).not_to equal(turno)
      expect(resultado.transcripts).to eq(['áudio deste turno'])
      expect(nomes(resultado)).to eq(['apolice.pdf'])
      expect(turno.documents).to be_empty
    end

    it 'sem anexo anterior: o resultado do turno como veio' do
      expect(completar).to equal(vazio)
    end

    it 'operate_media desligado: nada' do
      anexar('apolice.pdf')
      foto('apolice.png')

      resultado = with_modified_env(AI_AGENT_MEDIA: 'false') { completar }

      expect(resultado).to equal(vazio)
      expect(processor).not_to have_received(:new)
    end

    it 'falha conhecida na busca dos anexos: o resultado do turno como veio, com a classe no log' do
      anexar('apolice.pdf')
      abriu = mensagem('cota aí')
      allow(Attachment).to receive(:where).and_raise(ActiveRecord::StatementInvalid, 'falhou')
      allow(Rails.logger).to receive(:warn)

      expect(completar(vazio, abriu: abriu)).to equal(vazio)
      expect(Rails.logger).to have_received(:warn).with(include('anexos_anteriores_falharam', 'ActiveRecord::StatementInvalid'))
    end
  end

  describe 'agente da Universal (sem rele_anexos)' do
    it 'nenhum anexo anterior' do
      bia = contratado('seguro_viagem_universal')
      agent_inbox = Autonomia::Agents::AgentInbox.create!(agent: bia, inbox: inbox, account: account,
                                                          agent_bot: create(:agent_bot, account: account))
      anexar('apolice.pdf')
      foto('apolice.png')
      mensagem('Recebi, obrigado.', incoming: false) # fecha a rajada: os anexos são de um turno anterior
      abriu = mensagem('cota aí')
      allow(described_class).to receive(:completar)

      media = Autonomia::Agents::Operate::Responder.new(conversation: conversation, agent_inbox: agent_inbox,
                                                        reply_to_message_id: abriu.id).send(:media)

      expect(media.documents).to be_empty
      expect(media.images).to be_empty
      expect(described_class).not_to have_received(:completar)
    end
  end
end
