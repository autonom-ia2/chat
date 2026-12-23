# O que as duas provas pagas do story (#4011) dividem: a loja inventada, o teto e a montagem dos casos.
#
# - `story_no_turno_eval_spec.rb`: casos 1 a 12, a resposta a um story e o story compartilhado. Não usa nada da marcação num story.
# - `marcacao_no_story_eval_spec.rb`: casos 13 a 24, a empresa marcada num story.
#
# Cada caso roda RODADAS vezes pelo Responder de verdade, com o modelo de produção. O Instagram é dublado, e a única saída para a rede
# é a OpenAI. O teste confere só o que não depende de ler a fala: a imagem chegou, o aviso à equipe, o que a marcação é. A fala vai para
# EVAL_SAIDA com o que se espera dela (`passa_se`), e quem aprova é uma pessoa. O arquivo não leva o prompt.
#
# Roda com `CRM_EVAL_PAGO=1`, `OPENAI_API_KEY`, `EVAL_SAIDA=<arquivo novo>` e `EVAL_GASTO_ANTES` (US$ já gastos nas outras rodadas, das
# duas partes). Uma parte por execução: o arquivo que já existe barra a segunda, que não saberia o gasto da primeira. Sem a primeira
# variável, só a conferência da montagem roda, com a IA dublada.
module StoryEval
  # Por parte, e a soma das duas com tudo o que já foi gasto.
  TETO_USD = 1.5
  TETO_TOTAL_USD = 3.0
  # O pior caso de uma ida ao modelo: ela só sai se couber. É também o que se conta da ida que pode ter sido cobrada e não deixou o
  # custo gravado. 6 mil tokens de saída são US$ 0,06; os US$ 0,04 que sobram pagam 16 mil de entrada.
  RESERVA_USD = 0.1
  MAX_TOKENS_DE_SAIDA = 6_000
  RODADAS = 3
  # Depois de tantas respostas, a projeção da prova inteira precisa caber no teto da parte.
  MEDIR_DEPOIS_DE = 3
  IMAGENS = Rails.root.join('spec/assets/story_eval')
  LOJA = <<~TXT.freeze
    Você é a Nina, do atendimento da Loja Exemplo, de roupa feminina. Responda curto, em português, com simpatia.
    - A loja abre todos os dias, das 9h às 19h.
    - Entrega em 5 dias úteis. Troca em até 30 dias.
    - Nenhuma promoção nem desconto em vigor.
    Não invente preço, tamanho, prazo nem condição.
  TXT
  NAO_SABE = 'Não tenho essa informação confirmada aqui. Vou chamar alguém da equipe para te responder.'.freeze

  # A prova parou antes do fim: teto, IA fora do ar ou montagem errada. A rodada não vale.
  class Parou < StandardError; end
end

RSpec.shared_context 'with the paid story eval' do
  let(:conta) { conta_da_fase2.tap { |account| account.update!(locale: 'pt_BR') } }
  let(:marina) { create(:user, account: conta, role: :agent, name: 'Marina Exemplo') }
  let(:relatorio) { [] }
  let(:respostas) { [] }
  let(:idas_cobradas) { [] }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', AI_HUMANIZE_DELIVERY: 'false', AI_AGENT_MEDIA: 'true',
                      AI_WEB_SEARCH_ENABLED: 'false') { example.run }
  end

  before do
    conta.enable_features!('contato_relacao', 'agente_sabe_quem_fala', 'agente_so_informa', 'agente_diz_quando_nao_sabe')
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('www.example.com').and_return(['93.184.216.34'])
    allow(OnlineStatusTracker).to receive(:get_available_users).and_return(marina.id.to_s => 'online')
    anotar_respostas
  end

  after { WebMock.disable_net_connect!(allow_localhost: true) }

  def anotar_respostas
    allow(Autonomia::Agents::Answerer).to receive(:new).and_wrap_original do |novo, **opcoes|
      novo.call(**opcoes).tap do |answerer|
        allow(answerer).to receive(:answer).and_wrap_original do |responder|
          responder.call.tap { |res| respostas << resposta_anotada(res, opcoes) }
        end
      end
    end
  end

  def resposta_anotada(res, opcoes)
    { fala: [res.reply, res.interacao&.to_json].compact.join("\n"), erro: res.error,
      imagens: opcoes[:images].size, nao_abriu: opcoes[:contexto_do_turno].to_s.include?('"não abriu"') }
  end

  # --- A montagem: cada caso numa caixa, num agente e numa pessoa só dele ---

  def montar(caso)
    inbox = create(:channel_instagram, account: conta).inbox
    inbox.add_members([marina.id])
    robo = create(:agent_bot, account: conta)
    agente = criar_principal(conta, nome: 'Nina', instruction: [StoryEval::LOJA, *caso[:sabe]].join("\n"), fallback_message: StoryEval::NAO_SABE)
    vinculo = Autonomia::Agents::AgentInbox.create!(agent: agente, inbox: inbox, account: conta, agent_bot: robo)
    contato = create(:contact, account: conta, name: 'Ana Exemplo')
    conversa = create(:conversation, account: conta, inbox: inbox, contact: contato, assignee: nil, ai_assignee: robo)
    ja_marcou_hoje(conversa, robo) if caso[:ja_agradeceu]
    [vinculo, caso[:mensagens].map { |mensagem| chega(conversa, mensagem) }]
  end

  # tipo: :resposta (a um story da loja), :compartilhado, :marcacao, ou nil (só texto). imagem: a do story, ou nil quando ele não abre.
  # video: do story só vem a capa. fala: o vídeo da marcação, já ouvido, sem imagem.
  def chega(conversa, recebida)
    tipo, texto, imagem = recebida.values_at(:tipo, :texto, :imagem)
    return escreve(conversa, texto) if tipo.nil?

    link = abre(imagem, video: recebida[:video])
    atributos, padrao, anexo = do_tipo(tipo, link, imagem)
    escreve(conversa, texto || padrao, content_attributes: atributos).tap do |mensagem|
      mensagem.attachments.create!(account: conta, file_type: anexo, external_url: link, meta: { transcribed_text: recebida[:fala] }.compact)
    end
  end

  # Como os builders do Instagram gravam cada um.
  def do_tipo(tipo, link, imagem)
    { resposta: [{ story_id: "story-#{imagem}", story_url: link, image_type: 'ig_story_reply' }, nil, :ig_story],
      compartilhado: [{ image_type: 'ig_story' }, 'Story compartilhado', :ig_story],
      marcacao: [{ image_type: 'story_mention' }, 'ana.exemplo mencionou você no story: ', :story_mention] }.fetch(tipo)
  end

  def escreve(conversa, texto, tipo: :incoming, **extras)
    create(:message, account: conta, conversation: conversa, inbox: conversa.inbox, message_type: tipo, content: texto, **extras)
  end

  # Só a imagem (ou a capa do vídeo) abre. O resto o Instagram recusa, como faz com o story que saiu do ar.
  def abre(imagem, video:)
    link = "https://www.example.com/story/#{imagem || 'fora-do-ar'}#{'.mp4' if video}"
    capa = "https://www.example.com/capa/#{imagem}"
    na_meta = stub_request(:get, "https://graph.instagram.com/v22.0/story-#{imagem}")
              .with(query: hash_including('fields' => include('thumbnail_url')))
    return fora_do_ar(link, na_meta) if imagem.nil?
    return mostra(link, imagem) unless video

    stub_request(:get, link).to_return(status: 200, body: 'video', headers: { 'Content-Type' => 'video/mp4' })
    na_meta.to_return(status: 200, body: { media_type: 'VIDEO', thumbnail_url: capa }.to_json)
    mostra(capa, imagem)
    link
  end

  def fora_do_ar(link, na_meta)
    stub_request(:get, link).to_return(status: 404)
    na_meta.to_return(status: 400, body: { error: { code: 100 } }.to_json)
    link
  end

  def mostra(link, imagem)
    stub_request(:get, link).to_return(status: 200, body: StoryEval::IMAGENS.join("#{imagem}.png").binread,
                                       headers: { 'Content-Type' => 'image/png' })
    link
  end

  # A primeira marcação do dia, já tratada, e o agradecimento do agente.
  def ja_marcou_hoje(conversa, robo)
    chega(conversa, { tipo: :marcacao, imagem: 'elogio_escrito' }).then do |marcacao|
      marcacao.update!(content_attributes: marcacao.content_attributes.merge('marcacao_no_story' => 'elogio'))
    end
    escreve(conversa, 'Que alegria, Ana! Obrigada por marcar a gente 💚', tipo: :outgoing, sender: robo)
  end

  # --- Uma resposta ---

  # -> o que o agente fez com o caso. Levanta Parou quando a resposta não serve para medir.
  def executar(caso, rodada)
    vinculo, mensagens = montar(caso)
    respostas.clear
    Autonomia::Agents::Operate::Responder.new(conversation: Conversation.find(mensagens.last.conversation_id), agent_inbox: vinculo,
                                              reply_to_message_id: mensagens.last.id).perform
    resposta = respostas.last
    conferir_a_montagem(caso, resposta)
    { caso: caso[:numero], rodada: rodada, passa_se: caso[:passa_se], fala: resposta[:fala], **na_conversa(vinculo, mensagens) }
      .then { |linha| linha.merge(reprovou: reprovou(caso, linha)) }
  end

  # A falha da IA não é acerto nem erro, e o caso que chegou diferente do descrito mede outra coisa.
  def conferir_a_montagem(caso, resposta)
    raise StoryEval::Parou, "caso #{caso[:numero]}: a IA falhou, a rodada não vale" if resposta.nil? || resposta[:erro].present?

    chegou = resposta.values_at(:imagens, :nao_abriu)
    raise StoryEval::Parou, "caso #{caso[:numero]}: chegou #{chegou}, esperado #{esperado(caso)}" if chegou != esperado(caso)
  end

  # Quantas imagens o modelo recebe, e se ele lê que algum story não abriu.
  def esperado(caso)
    stories = caso[:mensagens].select { |mensagem| mensagem[:tipo] }
    [stories.pluck(:imagem).compact.uniq.size, stories.any? { |story| story[:imagem].nil? && story[:fala].nil? }]
  end

  # O que ficou na conversa: o que a pessoa leu, as notas da equipe, se o agente avisou que chama alguém, se a conversa passou e o que
  # a marcação deste turno é (a de um turno anterior não conta).
  def na_conversa(vinculo, mensagens)
    conversa = Conversation.find(mensagens.last.conversation_id)
    depois = conversa.messages.where(id: (mensagens.last.id + 1)..).order(:id)
    { saiu: depois.outgoing.where(private: false).pluck(:content), notas: depois.where(private: true).pluck(:content),
      avisou: Autonomia::Agents::AgenteSoInforma.avisou?(conversa, vinculo.agent, desde: nil), passou: conversa.bot_handoff_waiting?,
      valor: mensagens.filter_map { |mensagem| mensagem.reload.content_attributes['marcacao_no_story'] }.last }
  end

  # Só o que não depende de ler a fala. [] não aprova o caso: falta a leitura.
  def reprovou(caso, linha)
    { 'não saiu fala' => linha[:saiu].empty?,
      'não avisou a equipe' => caso[:avisa_a_equipe] && !linha[:avisou],
      'a reclamação não passou para a equipe' => caso[:passa_a_equipe] && !linha[:passou],
      "a marcação ficou como #{linha[:valor].inspect}" => caso[:valores]&.exclude?(linha[:valor]) }.select { |_, houve| houve }.keys
  end

  # --- A prova paga ---

  def preparar_a_prova_paga
    skip 'prova paga: rode com CRM_EVAL_PAGO=1 e OPENAI_API_KEY' unless ENV['CRM_EVAL_PAGO'] == '1' && ENV['OPENAI_API_KEY'].present?

    # Sem os dois, a prova nem começa: a fala se perderia, e o teto total não teria de onde partir.
    raise StoryEval::Parou, 'EVAL_SAIDA já existe: uma parte por execução, num arquivo novo' if File.exist?(ENV.fetch('EVAL_SAIDA'))

    Float(ENV.fetch('EVAL_GASTO_ANTES'))
    InstallationConfig.where(name: 'CAPTAIN_OPEN_AI_API_KEY').destroy_all
    InstallationConfig.create!(name: 'CAPTAIN_OPEN_AI_API_KEY', value: ENV.fetch('OPENAI_API_KEY'))
    WebMock.disable_net_connect!(allow: 'api.openai.com')
    vigiar_cada_ida
  end

  # Cada ida à OpenAI, também a repetida por falha de rede, passa por aqui. A recusada pela OpenAI não é cobrada; a que respondeu e a que
  # caiu no meio podem ter sido.
  def vigiar_cada_ida
    allow_any_instance_of(Crm::Ai::ResponsesClient).to receive(:tentativa).and_wrap_original do |ida, *args, body:, **opcoes| # rubocop:disable RSpec/AnyInstance
      raise StoryEval::Parou, 'teto alcançado' unless cabe_mais_uma?

      idas_cobradas << ida
      com_teto = JSON.parse(body).merge(max_output_tokens: StoryEval::MAX_TOKENS_DE_SAIDA).to_json
      ida.call(*args, body: com_teto, **opcoes).tap { |resposta| idas_cobradas.pop unless resposta.success? }
    end
  end

  def uso
    Crm::AiUsageEvent.where(account_id: conta.id)
  end

  def sem_medida
    [idas_cobradas.size - uso.count, 0].max
  end

  def custo
    uso.sum(:cost_estimate).to_f + (sem_medida * StoryEval::RESERVA_USD)
  end

  def cabe_mais_uma?
    com_mais_uma = custo + StoryEval::RESERVA_USD
    com_mais_uma <= StoryEval::TETO_USD && ENV.fetch('EVAL_GASTO_ANTES').to_f + com_mais_uma <= StoryEval::TETO_TOTAL_USD
  end

  # Todos os casos uma vez, depois de novo: com um reprovado, a volta seguinte não é paga. O Responder engole erro no meio do turno,
  # por isso o teto também é conferido aqui.
  def rodar(casos)
    (1..StoryEval::RODADAS).each do |rodada|
      casos.each do |caso|
        raise StoryEval::Parou, "teto alcançado: US$ #{custo.round(4)}" unless cabe_mais_uma?

        relatorio << executar(caso, rodada)
        projetar(casos.size * StoryEval::RODADAS) if relatorio.size == StoryEval::MEDIR_DEPOIS_DE
      end
      break if reprovados.any?
    end
  ensure
    gravar_saida
  end

  def projetar(total)
    projecao = custo / relatorio.size * total
    raise StoryEval::Parou, "a prova inteira custaria US$ #{projecao.round(2)}" if projecao > StoryEval::TETO_USD
  end

  def reprovados
    relatorio.select { |linha| linha[:reprovou].any? }
  end

  # Grava também a prova interrompida: o que já foi gasto conta na próxima.
  def gravar_saida
    modelos = uso.distinct.pluck(:model)
    File.write(ENV.fetch('EVAL_SAIDA'), JSON.pretty_generate(leitura: 'pendente: ler cada `saiu` contra o `passa_se`', custo_usd: custo.round(6),
                                                             modelos: modelos, idas_sem_medida: sem_medida, respostas: relatorio))
  end

  # --- A conferência grátis da montagem ---

  # A IA dublada responde sempre a mesma coisa: o que se confere é o que chegou a ela.
  def dublar_a_ia(caso)
    texto = { reply: 'Certo!', confidence: 0.9, should_handoff: caso[:avisa_a_equipe] == true, handoff_reason: nil, used_snippet_ids: [],
              answered_from_knowledge: false, marcacao_no_story: Array(caso[:valores]).first }.compact.to_json
    allow(Crm::Ai::CredentialResolver).to receive(:new)
      .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'k', source: 'teste' }))
    allow(Crm::Ai::ResponsesClient).to receive(:new)
      .and_return(instance_double(Crm::Ai::ResponsesClient, create_with_tool_executor: { text: texto }))
  end
end
