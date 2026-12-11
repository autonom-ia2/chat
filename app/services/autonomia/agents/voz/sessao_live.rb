# A sessão do GPT-Live da ligação (#3659): o endereço e as mensagens que o motor de voz Live manda
# (Waha::Ligacoes::Ia::MotorDeVoz::Live). A chave é a da conta, como na Realtime (Voz::Sessao.chave e .cabecalhos).
#
# O que muda em relação à Realtime:
# - o áudio é PCM a 16 kHz nos dois sentidos, a taxa do motor WAHA: nada é reamostrado;
# - a instrução é fixa depois do início: no meio da ligação só se acrescenta (`orientar`, que faz a agente agir e falar,
#   e `contexto`, que ela só fica sabendo), até MAX_DO_ACRESCIMO caracteres por vez (o limite do Live é de 500 tokens);
# - as ferramentas não ficam no modelo de voz: vão para um backend (APOIO), pela delegação do Responses. O backend
#   decide a chamada, o Rails executa e devolve (`saida_da_ferramenta` e `seguir`).
#
# O preço de cada modelo: o Live por minuto (Crm::Ai::PricingDaVoz) e o backend por token (Crm::Ai::Pricing).
module Autonomia::Agents::Voz::SessaoLive
  MODELO = 'gpt-live-1.1'.freeze
  APOIO = 'gpt-6-sol'.freeze
  ESFORCO = 'low'.freeze
  TAXA = 16_000
  # As duas vozes de português do Brasil do Live, pelo gênero gravado no agente (`config['voice']`).
  VOZES = { 'feminina' => 'bossa', 'masculina' => 'tempo' }.freeze
  FEMININA = 'feminina'.freeze
  MAX_DO_ACRESCIMO = 1_200
  # 100 ms de silêncio, o tamanho dos pedaços do Live.
  MUDO = ("\x00".b * (TAXA * 2 / 10)).freeze
  # O pedido que grava a saudação (o das provas de 10/12/2026: a agente diz o texto exato e para).
  GRAVAR = 'Diga agora exatamente esta frase, com naturalidade de conversa ao telefone, e depois fique em silêncio: "%<texto>s"'.freeze
  # A saudação acabou de tocar para o cliente (tocada pela ponte, não pelo modelo): ele precisa saber o que "disse".
  SAUDOU = 'Você acabou de dizer ao telefone, na sua voz: "%<fala>s". Não repita a saudação; escute e responda o que a ' \
           'pessoa disser.'.freeze
  # O Live só recebe texto: a imagem que o cliente manda no WhatsApp durante a ligação não chega a ele.
  IMAGEM = 'O cliente mandou uma imagem agora no WhatsApp, durante esta ligação. Você não consegue ver imagem na ligação: ' \
           'se ela importar para o assunto, peça para ele contar o que é.'.freeze

  module_function

  def endereco(chave)
    "#{Autonomia::Agents::Voz::Sessao.base(chave)}/v1/live/sessions"
  end

  # Como Config.voice_for lê o gênero: sem a voz gravada, feminina.
  def feminina?(agent)
    agent.config.to_h['voice'].to_s.strip.downcase != 'masculina'
  end

  def voz(agent)
    VOZES.fetch(feminina?(agent) ? FEMININA : 'masculina')
  end

  # `ferramentas`: no formato do Responses (Voz::Ferramentas#schemas_do_apoio). `apoio`: a instrução do backend.
  def iniciar(agent:, instrucoes:, ferramentas:, apoio:)
    delegacao = { type: 'responses',
                  responses: { model: APOIO, reasoning: { effort: ESFORCO }, instructions: apoio, tools: ferramentas, tool_choice: 'auto' } }
    { type: 'session.start', session: sessao(agent, instrucoes).merge(delegation: delegacao) }
  end

  # A sessão curta que grava a saudação na voz do agente: sem ferramentas, só o pedido da fala.
  def gravar(agent:, instrucoes:, texto:)
    pedido = { type: 'message', role: 'developer', content: [{ type: 'input_text', text: format(GRAVAR, texto: texto) }] }
    { type: 'session.start', session: sessao(agent, instrucoes).merge(input: [pedido]) }
  end

  def sessao(agent, instrucoes)
    { model: MODELO, instructions: instrucoes, audio: { format: { type: 'audio/pcm', rate: TAXA }, output: { voice: voz(agent) } } }
  end

  def audio(pcm)
    { type: 'session.input_audio.append', audio: Base64.strict_encode64(pcm) }
  end

  # A agente age conforme a orientação, e fala (a pergunta do silêncio, a despedida).
  def orientar(texto)
    { type: 'session.instructions.append', delegation_id: nil, content: texto.to_s.truncate(MAX_DO_ACRESCIMO) }
  end

  # A agente fica sabendo, sem falar por causa disso (o que o cliente mandou no WhatsApp).
  def contexto(texto)
    { type: 'session.thinking.append', delegation_id: nil, content: texto.to_s.truncate(MAX_DO_ACRESCIMO) }
  end

  def saudou(fala)
    orientar(format(SAUDOU, fala: fala))
  end

  # Um item do que o cliente mandou no WhatsApp (Voz::ChegouNaLigacao, no formato da Realtime) como contexto do Live.
  def chegou(item)
    partes = Array(item[:content])
    return contexto(IMAGEM) if partes.any? { |parte| parte[:type] == 'input_image' }

    contexto(partes.filter_map { |parte| parte[:text] }.join(' '))
  end

  def saida_da_ferramenta(id, saida)
    { type: 'response.item.create', item: { type: 'function_call_output', call_id: id, output: saida } }
  end

  def seguir
    { type: 'response.create' }
  end

  def fechar
    { type: 'session.close' }
  end
end
