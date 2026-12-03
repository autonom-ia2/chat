require 'rails_helper'

# #3355 — os textos que o servidor monta mostram só o nome de quem falou no grupo, e o encaminhar leva só o que ela escreveu.
describe Waha::QuemFalouNoGrupo do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:canal_waha) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1' }) }
  let(:grupo) { create(:conversation, account: account, inbox: canal_waha.inbox) }
  let(:lid) { '123456789012345@lid' }

  around { |exemplo| I18n.with_locale(:pt_BR) { exemplo.run } }

  def mensagem(content, conversa: grupo, **extras)
    create(:message, account: account, conversation: conversa, inbox: conversa.inbox, message_type: :incoming, content: content, **extras)
  end

  # O que o conector gravou entre os asteriscos => o que se mostra.
  {
    'Ana Souza (123456789012345@lid)' => 'Ana Souza',
    'Ana Souza (5511912345678@c.us)' => 'Ana Souza',
    'Ana (Loja) (123456789012345@lid)' => 'Ana (Loja)',
    '5511912345678@c.us' => '+55 11 91234-5678',
    '553188887777@c.us' => '+55 31 8888-7777',
    '5511912345678 (5511912345678@c.us)' => '+55 11 91234-5678',
    '123456789012345@lid' => 'Participante do grupo',
    '   (123456789012345@lid)' => 'Participante do grupo',
    "\u3164\u200E (5511912345678@c.us)" => '+55 11 91234-5678',
    "\u2800 (123456789012345@lid)" => 'Participante do grupo',
    "\uFEFF (123456789012345@lid)" => 'Participante do grupo',
    '123456789012345@lid (123456789012345@lid)' => 'Participante do grupo',
    '5511912345678@c.us (5511912345678@c.us)' => '+55 11 91234-5678',
    '123@c.us' => 'Participante do grupo'
  }.each do |gravado, esperado|
    it "#{gravado.inspect} vira #{esperado.inspect}, e o texto gravado não muda" do
      recebida = mensagem("👥 *#{gravado}*\n\nBom dia")

      expect(described_class.texto(recebida)).to eq("👥 #{esperado}\n\nBom dia")
      expect(described_class.sem_quem_falou(recebida)).to eq('Bom dia')
      expect(recebida.reload.content).to eq("👥 *#{gravado}*\n\nBom dia")
    end
  end

  it 'o que a pessoa escreveu não muda, mesmo igual à linha do conector' do
    escrito = "Fale com Bia (#{lid})\n\n👥 *Bia (#{lid})*\n"
    recebida = mensagem("👥 *Ana (#{lid})*\n\n#{escrito}")

    expect(described_class.sem_quem_falou(recebida)).to eq(escrito)
    expect(described_class.texto(recebida)).to eq("👥 Ana\n\n#{escrito}")
  end

  # A mensagem que chega atrasada ou do histórico ganha a data numa última linha, entre crases.
  ['`🗓️ 3 de dezembro, 10:00`', '`📥🗓️ 3 de dezembro, 10:00`'].each do |data|
    it "a data que o conector acrescenta (#{data}) não sai junto" do
      expect(described_class.sem_quem_falou(mensagem("👥 *Ana (#{lid})*\n\nBom dia\na todos\n#{data}"))).to eq("Bom dia\na todos")
      expect(described_class.sem_quem_falou(mensagem("👥 *Ana (#{lid})*\n\n#{data}"))).to be_nil
    end

    it "#{data} no meio do texto, ou com algo depois, é da pessoa e não muda" do
      ["#{data}\nBom dia", "Bom dia #{data}", "Bom dia\n#{data} ok"].each do |escrito|
        expect(described_class.sem_quem_falou(mensagem("👥 *Ana (#{lid})*\n\n#{escrito}"))).to eq(escrito)
      end
    end
  end

  it 'sem texto da pessoa (foto ou áudio), não sobra nada' do
    expect(described_class.sem_quem_falou(mensagem("👥 *Ana (#{lid})*\n\n"))).to be_nil
    expect(described_class.sem_quem_falou(mensagem("👥 *Ana (#{lid})*\n"))).to be_nil
    expect(described_class.sem_quem_falou(mensagem("👥 *Ana (#{lid})*"))).to be_nil
  end

  [
    'Ana (123456789012345@lid)', "Oi\n👥 *Ana (123456789012345@lid)*", '👥 **Ana (123456789012345@lid)**', '👥 **123456789012345@lid**',
    "👥 *Equipe de vendas*\n\nOi", "👥 *Ana (Loja Centro)*\n\nOi", "👥 *Ana (ana@exemplo.com)*\n\nOi", '👥 *Ana (123456789012345@lid) oi*',
    '👥 *'
  ].each do |escrito|
    it "não muda #{escrito.inspect}, que não é a linha do conector" do
      recebida = mensagem(escrito)

      expect([described_class.texto(recebida), described_class.sem_quem_falou(recebida)]).to eq([escrito, escrito])
    end
  end

  it 'mensagem sem texto volta sem texto' do
    expect([described_class.texto(Message.new), described_class.sem_quem_falou(Message.new)]).to eq([nil, nil])
  end

  # O conector grava como nota o aviso da mensagem que ele não conseguiu trazer.
  ['⚠️ **Aviso**', '🖼️⚠️ **Aviso**'].each do |aviso|
    it "no aviso do conector #{aviso.inspect}, só o nome; nota da equipe que fala dele não muda" do
      nota = mensagem("👥 *Ana (#{lid})*\n\n#{aviso}\nAbra no celular.", message_type: :outgoing, private: true)
      da_equipe = mensagem("👥 *Ana (#{lid})*\n\nVeja: #{aviso}", message_type: :outgoing, private: true)

      expect(described_class.texto(nota)).to eq("👥 Ana\n\n#{aviso}\nAbra no celular.")
      expect(described_class.texto(da_equipe)).to eq(da_equipe.content)
    end
  end

  describe 'o que não é mensagem recebida em caixa WAHA não muda' do
    let(:gravado) { "👥 *Ana (#{lid})*\n\nBom dia" }

    it 'enviada e nota da equipe' do
      expect(described_class.texto(mensagem(gravado, message_type: :outgoing))).to eq(gravado)
      expect(described_class.texto(mensagem(gravado, private: true))).to eq(gravado)
    end

    it 'API sem WAHA' do
      comum = create(:conversation, account: account, inbox: create(:channel_api, account: account).inbox)

      expect(described_class.sem_quem_falou(mensagem(gravado, conversa: comum))).to eq(gravado)
    end

    it 'WhatsApp oficial (a caixa híbrida é o mesmo canal)' do
      canal = create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false)
      oficial = create(:conversation, account: account, inbox: canal.inbox)

      expect(described_class.sem_quem_falou(mensagem(gravado, conversa: oficial))).to eq(gravado)
    end
  end

  describe 'onde aparece' do
    let(:atendente) { create(:user, account: account) }
    let!(:recebida) { mensagem("👥 *Ana Souza (#{lid})*\n\nBom dia, pessoal") }

    it 'no sino e no push' do
      aviso = create(:notification, account: account, user: atendente, notification_type: 'assigned_conversation_new_message',
                                    primary_actor: grupo, secondary_actor: recebida)

      expect(aviso.push_message_body).to include('Ana Souza', 'Bom dia, pessoal')
      expect(aviso.push_message_body).not_to include('@lid')
    end

    it 'no e-mail de aviso' do
      conteudo = ConversationDrop.new(grupo).recent_messages.pluck('content').join

      expect(conteudo).to include('Ana Souza', 'Bom dia, pessoal')
      expect(conteudo).not_to include('@lid')
    end

    it 'na transcrição enviada por e-mail' do
      carteiro = ConversationReplyMailer.new
      allow(ConversationReplyMailer).to receive(:new).and_return(carteiro)
      allow(carteiro).to receive(:smtp_config_set_or_development?).and_return(true)
      corpo = ConversationReplyMailer.conversation_transcript(grupo, 'cliente@example.com').deliver_now.decoded

      expect(corpo).to include('Ana Souza', 'Bom dia, pessoal')
      expect(corpo).not_to include('@lid')
    end

    it 'na ficha da pessoa' do
      linha = Relacionamentos::Ficha::Conversas.new(account.conversations).call.sole

      expect(linha[:trecho]).to eq("👥 Ana Souza\n\nBom dia, pessoal")
    end

    it 'na janela de encaminhar' do
      admin = create(:user, account: account, role: :administrator)
      linha = ConversaCanal::DestinosDoEncaminhamento.new(user: admin, account: account).perform.sole

      expect(linha[:ultima_linha]).to eq('👥 Ana Souza')
    end
  end

  describe 'encaminhar mensagem de grupo' do
    let(:atendente) { create(:user, account: account) }
    let(:destino) { create(:conversation, account: account, inbox: canal_waha.inbox) }

    def encaminhar(original)
      ConversaCanal::Encaminhamento.new(origem: grupo, message_ids: [original.id], destinos: [destino], user: atendente).perform
      destino.messages.outgoing.sole
    end

    it 'sai só com o que a pessoa escreveu, e a original fica como está' do
      original = mensagem("👥 *Ana Souza (5511912345678@c.us)*\n\nBom dia, pessoal")

      expect(encaminhar(original).content).to eq('Bom dia, pessoal')
      expect(original.reload.content).to eq("👥 *Ana Souza (5511912345678@c.us)*\n\nBom dia, pessoal")
    end

    {
      image: ['avatar.png', 'image/png'], audio: ['sample.mp3', 'audio/mpeg'], file: ['sample.pdf', 'application/pdf'],
      video: ['sample.mp4', 'video/mp4']
    }.each do |tipo, (arquivo, mime)|
      it "#{tipo}: com a legenda da pessoa, ou sem legenda quando ela não escreveu" do
        { "👥 *Ana (#{lid})*\n\nOlha isto" => 'Olha isto', "👥 *Ana (#{lid})*\n" => nil,
          "👥 *Ana (#{lid})*\n\n`🗓️ 3 de dezembro, 10:00`" => nil }.each do |gravado, legenda|
          original = mensagem(gravado)
          original.attachments.create!(account_id: account.id, file_type: tipo,
                                       file: fixture_file_upload(Rails.root.join("spec/assets/#{arquivo}"), mime))
          copia = encaminhar(original)

          expect(copia.content.presence).to eq(legenda)
          expect(copia.attachments.sole.file_type).to eq(tipo.to_s)
          copia.destroy!
        end
      end
    end
  end
end
