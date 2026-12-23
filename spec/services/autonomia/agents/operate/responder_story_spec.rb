require 'rails_helper'

# #4011: a pessoa respondeu a um story da empresa, ou compartilhou um. Com a flag, o agente recebe a imagem e a regra; sem ela, o
# pedido ao modelo é o de antes, byte a byte. O Answerer e o PromptBuilder são os de verdade: só o cliente da IA é dublado.
RSpec.describe Autonomia::Agents::Operate::Responder do
  let(:account) { create(:account, locale: 'pt_BR', internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:canal) { create(:channel_instagram, account: account) }
  let(:inbox) { canal.inbox }
  let(:agent_bot) { create(:agent_bot, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
  let(:agent_inbox) do
    Autonomia::Agents::AgentInbox.create!(agent: criar_principal(account), inbox: inbox, account: account, agent_bot: agent_bot)
  end
  let(:link) { 'https://www.example.com/story?signature=segredo-do-link' }
  let(:foto) { Rails.root.join('spec/assets/avatar.png').binread }
  let(:imagem) { { type: 'input_image', image_url: "data:image/png;base64,#{Base64.strict_encode64(foto)}" } }
  let(:regras) { Autonomia::Agents::Operate::StoryNoTurno::Regras }
  let(:pedidos) { [] }
  let(:passa) { false }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', AI_HUMANIZE_DELIVERY: 'false', AI_AGENT_MEDIA: 'true') { example.run }
  end

  before do
    account.enable_features!('contato_relacao', 'agente_sabe_quem_fala')
    conversation.update!(ai_assignee: agent_bot)
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('www.example.com').and_return(['93.184.216.34'])
    allow(Crm::Ai::CredentialResolver).to receive(:new)
      .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'k', source: 'teste' }))
    cliente = instance_double(Crm::Ai::ResponsesClient)
    allow(cliente).to receive(:create_with_tool_executor) do |**pedido|
      pedidos << pedido
      { text: { reply: 'Certo!', confidence: 0.9, should_handoff: passa, handoff_reason: nil, used_snippet_ids: [],
                answered_from_knowledge: false }.to_json }
    end
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
  end

  def escreve(texto, tipo: :incoming, **extras)
    create(:message, account: account, conversation: conversation, inbox: inbox, message_type: tipo, content: texto, **extras)
  end

  # Como o builder grava a resposta a um story (Messages::Instagram::BaseMessageBuilder#save_story_id).
  def responde_ao_story(texto = 'Tem no M?', url: link, id: 'story-1', **extras)
    escreve(texto, content_attributes: { story_id: id, story_url: url, image_type: 'ig_story_reply' }, **extras).tap do |mensagem|
      mensagem.attachments.create!(account: account, file_type: :ig_story, external_url: url)
    end
  end

  def compartilha_story(url: link)
    escreve('Story compartilhado', content_attributes: { image_type: 'ig_story' }).tap do |mensagem|
      mensagem.attachments.create!(account: account, file_type: :ig_story, external_url: url)
    end
  end

  def abre(url = link, corpo: foto, tipo: 'image/png')
    stub_request(:get, url).to_return(status: 200, body: corpo, headers: { 'Content-Type' => tipo })
  end

  def a_meta_diz(dados, id: 'story-1', status: 200)
    stub_request(:get, "https://graph.instagram.com/v22.0/#{id}").with(query: hash_including('fields' => include('thumbnail_url')))
                                                                 .to_return(status: status, body: dados.to_json)
  end

  def responder(mensagem)
    described_class.new(conversation: conversation.reload, agent_inbox: agent_inbox, reply_to_message_id: mensagem.id).perform
  end

  def imagens = pedidos.last[:input].flat_map { |item| Array(item[:content]) }.select { |parte| parte[:type] == 'input_image' }
  def contexto = pedidos.last[:input].select { |item| item[:role] == 'developer' }.to_json

  it 'a resposta a um story leva a imagem e a regra, e nada fica guardado', :aggregate_failures do
    abre

    responder(responde_ao_story)

    expect(imagens).to eq([imagem])
    expect(contexto).to include(regras::RESPOSTA, regras::A_IMAGEM, 'imagem 1 deste turno')
    expect(contexto).not_to include(regras::NAO_ABRIU)
    expect(contexto).not_to include('segredo-do-link')
    expect(ActiveStorage::Attachment.where(record_type: 'Attachment')).to be_empty
  end

  it 'a foto que a pessoa mandou vem antes, e a regra diz qual imagem é o story', :aggregate_failures do
    abre
    responde_ao_story
    com_foto = escreve('Igual a este')
    anexo = com_foto.attachments.new(account: account, file_type: :image)
    anexo.file.attach(io: StringIO.new('GIF89a'), filename: 'foto.gif', content_type: 'image/gif')
    anexo.save!

    responder(com_foto)

    expect(imagens.pluck(:image_url)).to match([start_with('data:image/gif'), imagem[:image_url]])
    expect(contexto).to include('imagem 2 deste turno')
  end

  it 'duas mensagens sobre o mesmo story abrem uma imagem só', :aggregate_failures do
    abre
    responde_ao_story

    responder(responde_ao_story('E quanto custa?'))

    expect(imagens).to eq([imagem])
    expect(a_request(:get, link)).to have_been_made.once
  end

  it 'a saudação automática da caixa não torna antigo o story que acabou de chegar', :aggregate_failures do
    stub_request(:get, link).to_return(status: 404)
    a_meta_diz({ error: { code: 100 } }, status: 400)
    mensagem = responde_ao_story
    escreve('Olá! Já vamos te atender.', tipo: :template)

    responder(mensagem)

    expect(contexto).to include(regras::RESPOSTA, regras::NAO_ABRIU)
    expect(contexto).not_to include(regras::DE_NOVO)
  end

  describe 'mais de um story no turno' do
    let(:outro) { 'https://www.example.com/outro-story' }
    let(:outra_foto) { 'GIF89a' }

    before { abre(outro, corpo: outra_foto, tipo: 'image/gif') }

    def stories
      texto = pedidos.last[:input].flat_map { |item| item[:content] }.pluck(:text).compact.find { |t| t.include?(regras::ABERTURA) }
      JSON.parse(texto.split(regras::ABERTURA).last.lines.first)['stories']
    end

    it 'a regra diz de quais mensagens cada story é o assunto, na volta ao primeiro também', :aggregate_failures do
      abre
      responde_ao_story('Quanto custa?')
      responde_ao_story('Tem no M?', url: outro, id: 'story-2')

      responder(responde_ao_story('E no azul?'))

      expect(imagens.pluck(:image_url)).to match([imagem[:image_url], start_with('data:image/gif')])
      expect(stories.pluck('imagem', 'mensagens')).to eq([['imagem 1 deste turno', [1, 3]], ['imagem 2 deste turno', [2]]])
      expect(contexto).to include(regras::MAIS_DE_UM)
    end

    it 'só o story em vídeo é marcado como capa', :aggregate_failures do
      abre(corpo: 'video', tipo: 'video/mp4')
      abre('https://www.example.com/capa')
      a_meta_diz({ media_type: 'VIDEO', thumbnail_url: 'https://www.example.com/capa' })
      responde_ao_story

      responder(responde_ao_story('E esse?', url: outro, id: 'story-2'))

      expect(stories.pluck('imagem')).to eq(['imagem 1 deste turno, só a capa do vídeo', 'imagem 2 deste turno'])
    end

    it 'o que não abre não tira a vaga do próximo', :aggregate_failures do
      stub_const('Autonomia::Agents::Config::MAX_IMAGES_PER_MESSAGE', 1)
      stub_request(:get, link).to_return(status: 404)
      a_meta_diz({ error: { code: 100 } }, status: 400)
      responde_ao_story

      responder(responde_ao_story('E esse?', url: outro, id: 'story-2'))

      expect(imagens.pluck(:image_url)).to match([start_with('data:image/gif')])
      expect(stories.pluck('imagem')).to eq(['não abriu', 'imagem 1 deste turno'])
    end
  end

  it 'story compartilhado leva a regra própria: o produto pode não ser da empresa', :aggregate_failures do
    abre

    responder(compartilha_story)

    expect(imagens).to eq([imagem])
    expect(contexto).to include(regras::COMPARTILHADO)
    expect(contexto).not_to include(regras::RESPOSTA)
  end

  describe 'o story em vídeo' do
    let(:capa) { 'https://www.example.com/capa' }

    before { abre(corpo: 'video', tipo: 'video/mp4') }

    it 'o da empresa vai pela capa, e a regra diz que é só a capa', :aggregate_failures do
      abre(capa)
      a_meta_diz({ media_type: 'VIDEO', media_url: 'https://www.example.com/video', thumbnail_url: capa })

      responder(responde_ao_story)

      expect(imagens).to eq([imagem])
      expect(contexto).to include(regras::CAPA)
    end

    context 'when the inbox is a Facebook Page with Instagram' do
      let(:canal) { create(:channel_instagram_fb_page, account: account, instagram_id: 'ig-1') }
      let(:inbox) { create(:inbox, account: account, channel: canal) }

      it 'a capa vem com o token da Página', :aggregate_failures do
        abre(capa)
        na_meta = stub_request(:get, %r{\Ahttps://graph\.facebook\.com/v[\d.]+/story-1})
                  .with(headers: { 'Authorization' => "Bearer #{canal.page_access_token}" })
                  .to_return(status: 200, body: { media_type: 'VIDEO', thumbnail_url: capa }.to_json)

        responder(responde_ao_story)

        expect(na_meta).to have_been_requested
        expect(imagens).to eq([imagem])
      end
    end

    it 'sem capa, ou com a recusa da Meta, o agente sabe que não viu', :aggregate_failures do
      a_meta_diz({ error: { code: 100, message: 'nao existe' } }, status: 400)

      responder(responde_ao_story)

      expect(imagens).to be_empty
      expect(contexto).to include(regras::NAO_ABRIU, 'não abriu')
      expect(contexto).not_to include(regras::CAPA)
    end

    it 'o compartilhado não tem capa: nem pergunta à Meta', :aggregate_failures do
      responder(compartilha_story)

      expect(imagens).to be_empty
      expect(contexto).to include(regras::NAO_ABRIU)
      expect(a_request(:get, /graph\.instagram\.com/)).not_to have_been_made
    end
  end

  describe 'quando não abre' do
    it 'link vencido: pede o story da empresa à Meta, e a imagem não é tratada como capa', :aggregate_failures do
      stub_request(:get, link).to_return(status: 404)
      abre('https://www.example.com/novo-link')
      a_meta_diz({ media_type: 'IMAGE', media_url: 'https://www.example.com/novo-link' })

      responder(responde_ao_story)

      expect(imagens).to eq([imagem])
      expect(contexto).not_to include(regras::CAPA)
    end

    it 'rede fora do ar: segue sem a imagem, sem outra tentativa', :aggregate_failures do
      stub_request(:get, link).to_timeout

      expect(responder(responde_ao_story).status).to eq(:replied)

      expect(imagens).to be_empty
      expect(contexto).to include(regras::NAO_ABRIU)
      expect(a_request(:get, /graph\.instagram\.com/)).not_to have_been_made
    end

    it 'formato que o modelo não vê: conta como não aberto', :aggregate_failures do
      abre(corpo: 'BM', tipo: 'image/bmp')

      responder(responde_ao_story)

      expect(imagens).to be_empty
      expect(contexto).to include(regras::NAO_ABRIU)
    end

    it 'erro inesperado não cala o agente, e o log não leva o link', :aggregate_failures do
      allow(SafeFetch).to receive(:fetch).and_raise(ArgumentError, link)
      allow(Rails.logger).to receive(:warn).and_call_original

      expect(responder(responde_ao_story).status).to eq(:replied)
      expect(imagens).to be_empty
      expect(contexto).to include(regras::NAO_ABRIU)
      expect(Rails.logger).to have_received(:warn).with(/nao_abriu .*motivo=ArgumentError\z/)
      expect(Rails.logger).not_to have_received(:warn).with(include('www.example.com'))
    end

    it 'agente que não lê fotos: o link nem é aberto', :aggregate_failures do
      with_modified_env(AI_AGENT_MEDIA: 'false') { responder(responde_ao_story) }

      expect(a_request(:get, link)).not_to have_been_made
      expect(contexto).to include(regras::NAO_ABRIU)
    end
  end

  describe 'a pergunta seguinte ("e o azul?")' do
    before { abre }

    def turno_anterior(quando: 1.hour.ago)
      responde_ao_story(created_at: quando)
      escreve('Tem sim!', tipo: :outgoing, sender: agent_bot, created_at: quando + 1.minute)
    end

    it 'antes de 24 horas, o último story é aberto de novo', :aggregate_failures do
      turno_anterior

      responder(escreve('E o azul?'))

      expect(imagens).to eq([imagem])
      expect(contexto).to include(regras::DE_NOVO, regras::RESPOSTA)
    end

    it 'se não abre mais, nada é acrescentado: vale o que já foi dito', :aggregate_failures do
      turno_anterior
      stub_request(:get, link).to_return(status: 404)
      a_meta_diz({ error: { code: 100 } }, status: 400)

      responder(escreve('E o azul?'))

      expect(imagens).to be_empty
      expect(contexto).not_to include('Story do Instagram')
    end

    it 'depois de 24 horas, não', :aggregate_failures do
      turno_anterior(quando: 25.hours.ago)

      responder(escreve('E o azul?'))

      expect(a_request(:get, link)).not_to have_been_made
      expect(contexto).not_to include('Story do Instagram')
    end

    it 'com uma menção depois dele, o story de antes não é mais o assunto' do
      turno_anterior
      mencao = escreve('Ana mencionou você no story: ', content_attributes: { image_type: 'story_mention' })
      mencao.attachments.create!(account: account, file_type: :story_mention, external_url: 'https://www.example.com/mencao')
      abre('https://www.example.com/mencao')

      responder(mencao)

      expect(a_request(:get, link)).not_to have_been_made
    end
  end

  describe 'viu, mas não sabe o que ela perguntou' do
    let(:passa) { true }

    before { abre }

    it 'o sinal de passagem do modelo segue o caminho de sempre' do
      account.disable_features!('agente_so_informa')

      responder(responde_ao_story)

      expect(Autonomia::Agents::AgentEvent.handed_off.where(conversation_id: conversation.id).count).to eq(1)
    end

    it 'com `agente_so_informa`, vira o aviso de sempre, e a Atribuição decide', :aggregate_failures do
      account.enable_features!('agente_so_informa')

      responder(responde_ao_story)

      expect(Autonomia::Agents::AgentEvent.handed_off).to be_empty
      expect(Autonomia::Agents::AgentEvent.avisou_que_chama_alguem.where(conversation_id: conversation.id).count).to eq(1)
    end
  end

  describe 'pessoa próxima' do
    let(:perguntas) { [] }

    before do
      abre
      conversation.contact.update!(relacao: :proxima, relacao_marcada_em: 1.day.ago)
      allow(Autonomia::Agents::Operate::AssuntoComPessoaProxima).to receive(:new) do |mensagem:, **|
        perguntas << mensagem
        instance_double(Autonomia::Agents::Operate::AssuntoComPessoaProxima, da_empresa?: mensagem.include?('quanto'))
      end
    end

    it 'quem decide sabe que é resposta a um story, e o story não é aberto antes da decisão', :aggregate_failures do
      expect(responder(responde_ao_story('Que lindo!')).status).to eq(:skipped)

      expect(perguntas.sole).to include('Que lindo!', '[a pessoa respondeu a um story da empresa]')
      expect(a_request(:get, link)).not_to have_been_made
      expect(pedidos).to be_empty
    end

    it 'sobre a empresa: o agente vê o story, e a regra de não oferecer vem por último', :aggregate_failures do
      responder(responde_ao_story('Esse tá quanto?'))

      expect(imagens).to eq([imagem])
      texto = pedidos.last[:input].flat_map { |item| Array(item[:content]) }.pluck(:text).compact.find { |t| t.include?(regras::ABERTURA) }
      expect(texto).to end_with(Autonomia::Agents::QuemFala::PROXIMA)
    end
  end

  # O mesmo turno com e sem o story no anexo: sem a flag, os dois pedidos são o mesmo, e o esquema da resposta é o de hoje.
  describe 'sem a flag' do
    before do
      account.disable_features!('agente_sabe_quem_fala')
      freeze_time
    end

    it 'o pedido ao modelo é idêntico ao de antes, e o link não é aberto', :aggregate_failures do
      expect(Autonomia::Agents::Operate::StoryNoTurno).not_to receive(:new)
      mensagem = responde_ao_story
      responder(mensagem)
      conversation.messages.outgoing.destroy_all
      mensagem.attachments.destroy_all
      conversation.update!(ai_assignee: agent_bot)
      responder(mensagem.reload)

      expect(pedidos.size).to eq(2)
      expect(pedidos.first.except(:leitura)).to eq(pedidos.last.except(:leitura))
      expect(pedidos.last[:schema]).to eq(Autonomia::Agents::PromptBuilder::ANSWER_SCHEMA)
      expect(imagens).to be_empty
      expect(contexto).not_to include('Story do Instagram')
      expect(a_request(:get, link)).not_to have_been_made
    end
  end

  it 'o esquema da resposta é o mesmo com e sem a flag', :aggregate_failures do
    abre
    responder(responde_ao_story)
    account.disable_features!('agente_sabe_quem_fala')
    responder(responde_ao_story('E esse?', id: 'story-2'))

    expect(pedidos.size).to eq(2)
    expect(pedidos.first[:schema]).to eq(pedidos.last[:schema])
  end

  describe 'quem fica fora' do
    def do_turno(**extras)
      mensagem = responde_ao_story
      entrega = Autonomia::Agents::Tools::Delivery.new(conversation: conversation, agent_inbox: agent_inbox, **extras)
      Autonomia::Agents::Operate::StoryNoTurno.do_turno(delivery: entrega, recentes: [mensagem], fotos: 0)
    end

    it 'o turno da passagem, o de evento e a Lia', :aggregate_failures do
      expect(do_turno).to be_present
      expect(do_turno(passagem: 1)).to be_nil
      expect(do_turno(evento: 'concluida')).to be_nil

      agent_inbox.agent.agent_type = 'insurance_quote'
      expect(do_turno).to be_nil
    end
  end
end
