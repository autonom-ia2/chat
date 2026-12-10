require 'rails_helper'

# #3408 — a lupa da conversa: as mensagens desta conversa que têm as palavras, sem diferença de acento, da mais recente
# para a mais antiga, de 20 em 20.
RSpec.describe 'Busca na conversa', type: :request do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:ana) { create(:user, account: account, role: :agent) }

  before { create(:inbox_member, inbox: inbox, user: ana) }

  def buscar(texto, antes_de: nil, quem: ana, conversa: conversation)
    get "/api/v1/accounts/#{account.id}/conversations/#{conversa.display_id}/busca",
        params: { q: texto, antes_de: antes_de }.compact, headers: quem&.create_new_auth_token
  end

  def mensagem(texto, quando: Time.current, tipo: :incoming, conversa: conversation)
    conversa.messages.create!(account: account, inbox: conversa.inbox, message_type: tipo, content: texto,
                              sender: tipo == :incoming ? conversa.contact : ana, created_at: quando)
  end

  def audio(transcricao)
    com_audio = mensagem(nil)
    anexo = com_audio.attachments.new(account: account, file_type: :audio, meta: { 'transcribed_text' => transcricao })
    anexo.file.attach(io: StringIO.new('audio'), filename: 'audio.ogg', content_type: 'audio/ogg')
    anexo.save!
    com_audio
  end

  def ids
    response.parsed_body['payload'].pluck('id')
  end

  it 'acha pelo texto, sem acento e com as palavras em qualquer ordem, da mais recente para a mais antiga' do
    antiga = mensagem('O boleto da renovação do seguro', quando: 3.days.ago)
    nova = mensagem('Renovacao: segue o BOLETO', quando: 1.hour.ago, tipo: :outgoing)
    mensagem('Só o boleto, sem a outra palavra')
    mensagem('boleto renovação', conversa: create(:conversation, account: account, inbox: inbox))

    buscar('renovacao boleto')

    expect(response).to have_http_status(:ok)
    expect(ids).to eq([nova.id, antiga.id])
    expect(response.parsed_body['tem_mais']).to be(false)
    expect(response.parsed_body['payload'].first).to include('content' => 'Renovacao: segue o BOLETO', 'message_type' => 1)
  end

  it 'acha pelo áudio transcrito e deixa de fora o aviso do sistema' do
    falado = audio('Queria saber do boleto de dezembro')
    mensagem('boleto atualizado', tipo: :activity)

    buscar('boleto')

    expect(ids).to eq([falado.id])
    expect(response.parsed_body['payload'].first['transcribed_text']).to eq('Queria saber do boleto de dezembro')
  end

  describe 'na ligação (#3637)' do
    # A linha da ligação WAHA, como o conector a cria (escrita interna), com o registro da ligação ligado a ela.
    def ligacao_waha(meta, quando: Time.current)
      linha = build(:message, account: account, inbox: inbox, conversation: conversation, message_type: :activity, created_at: quando,
                              content: 'Ligação atendida por Ana', content_attributes: { 'waha_call_summary' => { 'call_id' => 'C1' } })
      Waha::RichNative::InternalWrite.mark!(linha).save!
      create(:call, conversation: conversation, provider: :waha, provider_call_id: 'C1', direction: :outgoing, status: 'completed',
                    message: linha, meta: meta)
      linha
    end

    let(:falas) do
      { 'falas' => [{ 't' => 0, 'lado' => 'cliente', 'texto' => 'Quero cotar o seguro do carro' },
                    { 't' => 5, 'lado' => 'atendente', 'texto' => 'Mando a proposta amanhã' }] }
    end

    it 'acha pelo que se falou, sem acento, e traz o que se falou para a tela mostrar o trecho' do
      linha = ligacao_waha(falas)

      buscar('proposta amanha')

      expect(ids).to eq([linha.id])
      expect(response.parsed_body['payload'].first['texto_da_ligacao']).to eq('Quero cotar o seguro do carro · Mando a proposta amanhã')
    end

    it 'acha pelas falas ao vivo da agente de IA, quando o resumo ainda não guardou as falas' do
      linha = ligacao_waha({ 'falas_ao_vivo' => [{ 't' => 0, 'lado' => 'cliente', 'texto' => 'Meu boleto venceu' }] })

      buscar('boleto')

      expect(ids).to eq([linha.id])
    end

    it 'não acha pela palavra "cliente" do texto corrido, nem pelo texto da linha' do
      ligacao_waha(falas).call.update!(transcript: "Cliente: Quero cotar o seguro do carro\nAtendente: Mando a proposta amanhã")

      buscar('cliente')
      expect(ids).to eq([])

      buscar('atendida')
      expect(ids).to eq([])
    end

    it 'acha a ligação do Twilio e do WhatsApp oficial pela transcrição' do
      voz = mensagem(nil)
      create(:call, conversation: conversation, message: voz, direction: :outgoing, status: 'completed',
                    transcript: 'Preciso da segunda via do boleto')

      buscar('segunda via')

      expect(ids).to eq([voz.id])
      expect(response.parsed_body['payload'].first['texto_da_ligacao']).to eq('Preciso da segunda via do boleto')
    end

    it 'conversa sem ligação: o resultado é o de antes, sem o texto da ligação' do
      mensagem('O boleto chegou')

      buscar('boleto')

      expect(response.parsed_body['payload'].sole).to include('content' => 'O boleto chegou', 'texto_da_ligacao' => nil)
    end
  end

  it 'traz de 20 em 20 e continua a partir da última que veio' do
    achadas = Array.new(21) { |indice| mensagem("boleto #{indice}", quando: (21 - indice).minutes.ago) }

    buscar('boleto')
    expect(ids).to eq(achadas.last(20).reverse.map(&:id))
    expect(response.parsed_body['tem_mais']).to be(true)

    buscar('boleto', antes_de: ids.last)
    expect(ids).to eq([achadas.first.id])
    expect(response.parsed_body['tem_mais']).to be(false)
  end

  it 'passou do teto de tempo: 503, e o teto anterior volta' do
    mensagem('boleto')
    stub_const('SearchService::MensagensDaConversa::TEMPO_MAXIMO', '100ms')
    lenta = Message.where('(SELECT true FROM pg_sleep(0.5))')
    allow_any_instance_of(SearchService::MensagensDaConversa).to receive(:com_as_palavras).and_return(lenta) # rubocop:disable RSpec/AnyInstance

    buscar('boleto')

    expect(response).to have_http_status(:service_unavailable)
    expect(ActiveRecord::Base.connection.select_value('SHOW statement_timeout')).not_to eq('100ms')
  end

  it 'com palavras de menos de 3 letras, não busca' do
    mensagem('bo de boleto')

    buscar('bo de')

    expect(response).to have_http_status(:ok)
    expect(ids).to eq([])
  end

  it 'sem login e fora da caixa, não lê' do
    [nil, create(:user, account: account, role: :agent)].each do |quem|
      buscar('boleto', quem: quem)
      expect(response).to have_http_status(:unauthorized)
    end
  end
end
