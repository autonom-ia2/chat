# O que a agente de voz mandou por escrito durante a ligação (o resumo, o link, o PDF, o voucher) chegou ao WhatsApp do
# cliente (#3642 M2)? A ponte pergunta a cada volta (Waha::Ligacoes::Ia::MensagensNaLigacao) e a voz fica sabendo:
# - entregue (✓✓): vira contexto, sem fala. Ela pode dizer "já deve estar aí" e não pergunta à toa se chegou;
# - lido (✓✓ azul): contexto também. Ela não pergunta se chegou e nunca comenta que ele abriu (desenho 4.5.1, regra 6);
# - nada de ✓✓ em ESPERA: contexto. Se ele disser que não está vendo, ou se o próximo passo depender da mensagem, ela
#   fala o principal na ligação, sem jargão;
# - não saiu (`failed`): fala, agora. Ela diz que não conseguiu mandar e fala o principal; o que ele precisa ter na mão
#   vai no combinado da ligação, com a equipe (Voz::Ferramentas#encerrar, o turno de depois chama a equipe);
# - chegou (ou foi visto) depois do "ainda não" ou do "não saiu": contexto, para avisar em meia frase.
#
# O status vem da caixa (o conector WAHA devolve entregue e lido; Messages::StatusUpdateService). Em 3 dias de
# produção (11/12/2026), 101 de 101 mensagens do robô ganharam ✓✓, a entregue em ~7,6 s (p95 10,3 s): ESPERA fica
# acima disso, para não alarmar à toa.
#
# Quais mensagens: as do robô depois da abertura da sessão (Ligacao::DESDE) que a voz mandou, reconhecidas pelo que
# carregam: a marca desta ligação (Ferramentas::MARCA_DO_ENVIO, o `mandar_por_escrito`) ou a marca de material de
# ferramenta (o PDF, o voucher). A resposta do agente de texto, inclusive a de um evento que chega durante a ligação
# (Operate::ResponderAoEvento), e a da equipe ficam de fora. O filtro é em Ruby: o `content_attributes` é gravado em
# JSON duplo (ver Tools::PendenciaDeEnvio), e `->>` no SQL não o lê.
#
# Cada aviso vai uma vez, e só para a frente (ORDEM): o "lido" que chega antes do "entregue" não volta atrás.
class Autonomia::Agents::Voz::EntregaNaLigacao
  MARCA = Autonomia::Agents::Voz::Ferramentas::MARCA_DO_ENVIO
  MATERIAL = [Autonomia::Agents::Tools::EntregaPublicada::CHAVE, Autonomia::Agents::Tools::EntregaDeArquivo::EXECUCAO_CHAVE].freeze
  EVENTOS = [Autonomia::Agents::Tools::Evento::CHAVE, Autonomia::Agents::Tools::EventoDaViagem::CHAVE,
             Autonomia::Agents::Tools::EventoDaGarantia::CHAVE, Autonomia::Agents::Tools::EventoDaCobertura::CHAVE].freeze
  ESPERA = 15.seconds
  ORDEM = %i[ainda_nao nao_saiu entregue visto].freeze
  # Só o que não saiu pede fala: o cliente precisa de outro caminho. O resto vira contexto, que ela usa quando o assunto
  # voltar (desenho 4.5.4: ela avisa que mandou e segue; não comenta a entrega por conta própria).
  FALAR = %i[nao_saiu].freeze
  MAX_O_QUE = 120

  ENTREGUE = 'O que você mandou por escrito nesta ligação (%<o_que>s) já chegou no WhatsApp do cliente. Se o assunto ' \
             'for esse, pode dizer que já deve estar aí, no máximo uma vez, sem pedir para ele abrir agora. Não pergunte ' \
             'se chegou.'.freeze
  VISTO = 'O cliente já abriu a conversa onde está o que você mandou por escrito (%<o_que>s). Isso não quer dizer que ' \
          'leu tudo. Não pergunte se chegou e nunca comente que ele abriu ou viu: se for falar do conteúdo, fale como se ' \
          'ele ainda não tivesse lido.'.freeze
  AINDA_NAO = 'O que você mandou por escrito (%<o_que>s) ainda não apareceu no WhatsApp do cliente. Não comente isso por ' \
              'conta própria. Só se ele disser que não está vendo, ou se o próximo passo depender da mensagem (o link para ' \
              'pagar), diga numa frase leve que às vezes demora um pouquinho para aparecer e fale o principal na ligação. ' \
              'Se já falou o principal, diga só que a mensagem vai ficar na conversa para quando ele puder ver. Uma vez só ' \
              'nesta ligação. Não fale de sistema, de sinal nem de envio.'.freeze
  NAO_SAIU = 'Agora, uma vez só: o que você mandou por escrito (%<o_que>s) não saiu. Diga numa frase simples, sem termo ' \
             'técnico e sem culpar o celular dele, algo como "não consegui te mandar a mensagem agora". Se o que importa ' \
             'dá para falar (preço, data, plano), fale o principal na ligação. Se é algo que ele precisa ter na mão (o ' \
             'link para pagar, o PDF, o voucher), diga que isso chega por aqui no WhatsApp depois da ligação e, ao encerrar, ' \
             'ponha no combinado que precisa ir por escrito, marcando que depende da equipe. Não tente mandar de novo ' \
             'agora.'.freeze
  CHEGOU_DEPOIS = 'Chegou agora no WhatsApp do cliente o que você mandou por escrito (%<o_que>s). Se você tinha dito que ' \
                  'podia demorar ou que não tinha saído, avise em meia frase, na sua próxima fala, que já deve estar aí. ' \
                  'Se não tinha dito, não comente. Nunca diga que ele abriu ou viu.'.freeze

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
    @call.conversation.messages.outgoing.where(private: false, sender_type: 'AgentBot').where('messages.id > ?', @desde)
         .where.not(id: @avisos.select { |_id, aviso| aviso == ORDEM.last }.keys)
         .includes(:attachments).reorder(:id).to_a.select { |mensagem| da_ligacao?(mensagem) }
  end

  def da_ligacao?(mensagem)
    atributos = mensagem.content_attributes.to_h.stringify_keys
    return true if atributos[MARCA].to_s == @call.id.to_s

    atributos.values_at(*MATERIAL).any?(&:present?) && atributos.values_at(*EVENTOS).all?(&:blank?)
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
    return CHEGOU_DEPOIS if %i[entregue visto].include?(aviso) && %i[ainda_nao nao_saiu].include?(anterior)

    { ainda_nao: AINDA_NAO, nao_saiu: NAO_SAIU, entregue: ENTREGUE, visto: VISTO }.fetch(aviso)
  end

  # O começo do texto e quantos arquivos, para a voz saber de qual mensagem se trata. O texto é da própria agente.
  def o_que(mensagem)
    arquivos = mensagem.attachments.size
    partes = [mensagem.content.to_s.squish.truncate(MAX_O_QUE).presence, (arquivos.positive? ? "#{arquivos} arquivo(s)" : nil)]
    JSON.generate(partes.compact.join(' + ').presence || 'uma mensagem')
  end
end
