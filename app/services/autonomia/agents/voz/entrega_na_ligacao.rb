# O que a agente de voz mandou por escrito durante a ligação (o resumo, o link, o PDF, o voucher) chegou ao WhatsApp do
# cliente (#3642 M2)? A ponte pergunta a cada volta (Waha::Ligacoes::Ia::MensagensNaLigacao) e a voz fica sabendo:
# - entregue (✓✓): vira contexto, sem fala. Ela pode dizer "já deve estar aí" e não pergunta à toa se chegou;
# - lido (✓✓ azul): contexto também. Ela não pergunta se chegou e nunca comenta que ele abriu (desenho 4.5.1, regra 6);
# - não saiu (`failed`) ou nada de ✓✓ em ESPERA: ela oferece falar o principal na ligação, sem jargão. É o caminho que
#   não depende da mensagem;
# - chegou depois de ela ter dito que podia demorar: contexto, para avisar em meia frase.
#
# O status vem da caixa (o conector WAHA devolve entregue e lido; Messages::StatusUpdateService). Em 3 dias de
# produção (11/12/2026), 101 de 101 mensagens do robô ganharam ✓✓, a entregue em ~7,6 s (p95 10,3 s): ESPERA fica
# acima disso, para não alarmar à toa.
#
# Quais mensagens: as que saíram nesta ligação, depois da abertura da sessão (Ligacao::DESDE), com a marca da ligação
# (Ferramentas::MARCA_DO_ENVIO, o `mandar_por_escrito`) ou pelo robô sem responder mensagem (o material das
# ferramentas), como o turno de depois as separa (Voz::DepoisDaLigacao#mandada_na_ligacao?). A resposta do agente de
# texto e a da equipe ficam de fora.
#
# Cada aviso vai uma vez, e só para a frente (ORDEM): o "lido" que chega antes do "entregue" não volta atrás.
class Autonomia::Agents::Voz::EntregaNaLigacao
  MARCA = Autonomia::Agents::Voz::Ferramentas::MARCA_DO_ENVIO
  RESPOSTAS_DO_TEXTO = Autonomia::Agents::Voz::DepoisDaLigacao::RESPOSTAS_DO_TEXTO
  ESPERA = 15.seconds
  ORDEM = %i[ainda_nao nao_saiu entregue visto].freeze
  # Pedem fala: são os que dão ao cliente outro caminho. Os outros só informam.
  FALAR = %i[ainda_nao nao_saiu].freeze
  MAX_O_QUE = 120

  ENTREGUE = 'O que você mandou por escrito nesta ligação (%<o_que>s) já chegou no WhatsApp do cliente. Se o assunto ' \
             'for esse, pode dizer que já deve estar aí. Não pergunte se chegou.'.freeze
  VISTO = 'O cliente já abriu no WhatsApp o que você mandou por escrito (%<o_que>s). Não pergunte se chegou e nunca ' \
          'comente que ele abriu ou viu: siga o assunto sabendo que ele já tem a mensagem.'.freeze
  AINDA_NAO = 'O que você mandou por escrito (%<o_que>s) ainda não apareceu no WhatsApp do cliente. Assim que puder ' \
              'falar, numa frase leve e sem falar de sistema, sinal ou status, diga que pode demorar um pouquinho para ' \
              'aparecer aí e ofereça falar agora o principal. Se você já falou o principal, não repita: só diga que a ' \
              'mensagem fica na conversa.'.freeze
  NAO_SAIU = 'O que você mandou por escrito (%<o_que>s) não conseguiu sair. Assim que puder falar, numa frase e sem ' \
             'termos técnicos, diga que não conseguiu mandar agora e fale o principal na ligação.'.freeze
  CHEGOU_DEPOIS = 'Agora chegou no WhatsApp do cliente o que você mandou por escrito (%<o_que>s). Se você tinha dito que ' \
                  'podia demorar, avise em meia frase que já deve estar aí.'.freeze

  Novidade = Data.define(:texto, :falar)

  def initialize(call)
    @call = call
    @desde = call.meta.to_h[Waha::Ligacoes::Ia::Ligacao::DESDE].to_i
    @avisos = {}
  end

  # As novidades desde a última pergunta, uma por mensagem que mudou. [] quando nada mudou.
  def novidades(agora = Time.current)
    escritas.filter_map { |mensagem| novidade(mensagem, agora) }
  end

  private

  def escritas
    @call.conversation.messages.outgoing.where(private: false).where('messages.id > ?', @desde)
         .where("messages.content_attributes ->> '#{MARCA}' = ? OR messages.sender_type = 'AgentBot'", @call.id.to_s)
         .where.not(id: @avisos.select { |_id, aviso| aviso == ORDEM.last }.keys)
         .includes(:attachments).reorder(:id).to_a.select { |mensagem| da_ligacao?(mensagem) }
  end

  # O robô que responde mensagem é o agente de texto, não a voz (a resposta de passagem, a de uma pergunta escrita).
  def da_ligacao?(mensagem)
    atributos = mensagem.content_attributes.to_h
    atributos[MARCA].to_s == @call.id.to_s || atributos.values_at(*RESPOSTAS_DO_TEXTO).all?(&:blank?)
  end

  def novidade(mensagem, agora)
    aviso = aviso_de(mensagem, agora)
    anterior = @avisos[mensagem.id]
    return if aviso.nil? || (anterior && ORDEM.index(aviso) <= ORDEM.index(anterior))

    @avisos[mensagem.id] = aviso
    Rails.logger.info("[voz] entrega na ligação call=#{@call.id} message=#{mensagem.id} aviso=#{aviso}")
    Novidade.new(texto: format(texto_de(aviso, anterior), o_que: o_que(mensagem)), falar: FALAR.include?(aviso))
  end

  def aviso_de(mensagem, agora)
    case mensagem.status
    when 'read' then :visto
    when 'delivered' then :entregue
    when 'failed' then :nao_saiu
    else :ainda_nao if agora - mensagem.created_at >= ESPERA
    end
  end

  def texto_de(aviso, anterior)
    return CHEGOU_DEPOIS if aviso == :entregue && FALAR.include?(anterior)

    { ainda_nao: AINDA_NAO, nao_saiu: NAO_SAIU, entregue: ENTREGUE, visto: VISTO }.fetch(aviso)
  end

  # O começo do texto e quantos arquivos, para a voz saber de qual mensagem se trata. O texto é da própria agente.
  def o_que(mensagem)
    arquivos = mensagem.attachments.size
    partes = [mensagem.content.to_s.squish.truncate(MAX_O_QUE).presence, (arquivos.positive? ? "#{arquivos} arquivo(s)" : nil)]
    JSON.generate(partes.compact.join(' + ').presence || 'uma mensagem')
  end
end
