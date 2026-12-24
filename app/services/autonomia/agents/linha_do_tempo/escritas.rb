# As mensagens escritas da conversa, como a ligação as recebe (Voz::Instrucao): a outra metade da memória única
# (Autonomia::Agents::LinhaDoTempo), que o texto já tem no histórico dele.
module Autonomia::Agents::LinhaDoTempo::Escritas
  # A mesma janela do texto (#3822, `janela`): o agente é um só, e quem ligou não pode ser menos lembrado do que quem
  # escreveu. Antes eram 20 mensagens, e o agente manda a resposta em partes: 71 de 201
  # conversas com agente passavam disso (30 dias até 12/12/2026, só contagem). O teto do conjunto é menor que o do texto,
  # porque a instrução da ligação tem limite (Voz::Orcamento): ~5 mil tokens, acima da maior conversa medida (~10,5 mil
  # caracteres). Passando dele, saem as mais antigas, inteiras.
  MAX_DAS_MENSAGENS = 16_000
  MAX_LEITURA = 400
  # A leitura do arquivo que saiu de nós: é a proposta, e o preço raramente está nas primeiras linhas.
  MAX_LEITURA_NOSSA = 1_500
  # A leitura que o leitor de mídia e os agentes guardam no anexo (Crm::Ai::LeitorDeMidia::CHAVE), por tipo. O vídeo e o
  # arquivo além do PDF (#3991): a fala e o texto que o turno leu (`Operate::MessageMedia`).
  LEITURA = { 'audio' => %w[áudio transcribed_text], 'image' => %w[imagem ai_caption], 'file' => %w[arquivo ai_text],
              'video' => %w[vídeo transcribed_text] }.freeze

  module_function

  # Das últimas mensagens do cliente em diante (chat#625), com tudo o que foi respondido no meio: a janela do histórico,
  # a mesma no texto (Operate::Responder) e na voz.
  def janela(escritas)
    desde = escritas.incoming.reorder(created_at: :desc, id: :desc)
                    .offset(Autonomia::Agents::Config::HISTORY_MAX_INTERACOES - 1).pick(:created_at)
    desde ? escritas.where(created_at: desde..) : escritas
  end

  # O que o cliente e nós escrevemos. #3759: o cartão da ligação da API oficial não é fala do cliente; a ligação entra pela
  # parte das ligações.
  def todas(conversation)
    Crm::Ai::Ligacoes.sem_cartoes(conversation.messages.where(message_type: %i[incoming outgoing], private: false))
  end

  # As mensagens escritas, da mais antiga à mais recente, cada uma com o dia e a hora (sem eles, "amanhã às 10h" e o preço
  # de outro dia não dizem nada), quem escreveu (o cliente, o próprio agente, ou a pessoa da equipe pelo nome) e a leitura
  # das mídias.
  def linhas(conversation, agent)
    lidas = Carteira::CorteDoHistorico.nesta(janela(todas(conversation)), conversation)
    recentes = lidas.includes(:sender, attachments: { file_attachment: :blob })
                    .reorder(created_at: :desc, id: :desc).limit(Autonomia::Agents::Config::HISTORY_MAX_MESSAGES)
    as_que_cabem(recentes.filter_map { |mensagem| escrita(mensagem, agent, conversation) }).reverse
  end

  def escrita(mensagem, agent, conversation)
    anexos = mensagem.attachments.sort_by(&:id).filter_map { |anexo| leitura(anexo, mensagem.incoming? ? MAX_LEITURA : MAX_LEITURA_NOSSA) }
    texto = [mensagem.content.to_s.squish.presence, *anexos].compact.join(' ')
    return if texto.blank?

    "#{linha_do_tempo.quando(mensagem.created_at, conversation)} · #{autor(mensagem, agent)}: " \
      "#{texto.truncate(Autonomia::Agents::Config::MAX_HISTORY_ITEM_CHARS)}"
  end

  # Da mais recente para trás, até MAX_DAS_MENSAGENS.
  def as_que_cabem(linhas)
    total = 0
    linhas.take_while { |linha| (total += linha.length) <= MAX_DAS_MENSAGENS }
  end

  def autor(mensagem, agent)
    return 'Cliente' if mensagem.incoming?
    return "#{linha_do_tempo.nome(mensagem.sender.name)}, da equipe" if mensagem.sender_type == 'User' && mensagem.sender
    return 'Você' if agent && mensagem.content_attributes.to_h.stringify_keys['autonomia_agent_id'].to_i == agent.id

    'Atendimento'
  end

  def leitura(anexo, teto)
    tipo, chave = LEITURA[anexo.file_type]
    return if tipo.nil?

    texto = anexo.meta.to_h.stringify_keys[chave].to_s.squish
    texto.present? ? "[#{tipo}: #{texto.truncate(teto)}]" : "[#{[tipo, nome_do_arquivo(anexo), 'sem leitura'].compact.join(' ')}]"
  end

  # O nome do arquivo diz o que foi ("Proposta Ana.pdf") quando ninguém o leu. O da foto e o do áudio o WhatsApp inventa.
  def nome_do_arquivo(anexo)
    linha_do_tempo.citado(anexo.file.filename.to_s.truncate(linha_do_tempo::MAX_NOME)) if anexo.file? && anexo.file.attached?
  end

  def linha_do_tempo = Autonomia::Agents::LinhaDoTempo
end
