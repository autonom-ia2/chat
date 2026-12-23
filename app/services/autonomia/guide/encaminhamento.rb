# Para onde vai a pergunta que acabou de chegar (entrega 2 da lista de valor do Guia).
#
# Se a pessoa escreveu enquanto o Guia ainda trabalhava no pedido anterior (`junto_de`), a mensagem entra no
# trabalho em curso (`Pedido.acrescentar`): o Guia a lê na próxima rodada e decide o que fazer — parar, mudar o
# caminho ou seguir. Não sobe um segundo Guia trabalhando ao mesmo tempo, mexendo na mesma conta.
#
# Se não havia trabalho em curso (ou ele já terminou, ou é de outra conversa), a pergunta abre o próprio pedido e
# vai para o `ChatJob`.
module Autonomia::Guide::Encaminhamento
  # A trava do pedido em curso não abriu, ou o Redis falhou: não dá para saber se a mensagem entraria no trabalho.
  # Abrir outro pedido poria dois Guias na mesma conversa; a tela diz que não deu e oferece "Tentar de novo".
  class Ocupado < StandardError; end

  # Cada uma é de cerca de um segundo (`Pedido.com_trava`): juntas, passam da validade da trava e cabem na requisição.
  ESPERAS_PELA_CONVERSA = 12

  module_function

  # A conversa é de quem perguntou, na conta dele (`Conversa.de`): é dela que sai o dono do pedido.
  # -> o pedido em curso que vai ler a mensagem, ou nil quando ela abriu um pedido próprio.
  #
  # `procurar`: a tela sabe acompanhar um pedido que ela não pediu para juntar. A aba aberta antes do deploy não sabe.
  def encaminhar(pedido, conversa:, junto_de:, pergunta:, procurar: false)
    um_de_cada_vez(conversa) do
      turno = ::Autonomia::Guide::Turno.find_by(pedido_id: pedido)
      next turno&.junto_de if ja_encaminhado?(pedido, turno)

      ::Autonomia::Guide::Turno.reabrir(pedido) if turno&.status == ::Autonomia::Guide::Turno::FALHOU
      outro = em_curso(conversa, pedido) if procurar && pergunta['arquivos'].blank?
      juntar_a_um([junto_de, outro].compact_blank.uniq, pedido, conversa, pergunta) || abrir(pedido, conversa, pergunta)
    end
  end

  def juntar_a_um(candidatos, pedido, conversa, pergunta)
    candidatos.find { |candidato| junto?(pedido, conversa, candidato, pergunta['mensagem']) }
  end

  # A mesma pergunta mandada duas vezes ao mesmo tempo (#4083): a segunda, já com a trava, vê que a primeira resolveu.
  def ja_encaminhado?(pedido, turno)
    turno&.junto_de.present? || ::Autonomia::Guide::Retomada.aberto?(pedido) || ::Autonomia::Guide::Pedido.encerrado?(pedido)
  end

  # -> nil: a pergunta tem pedido próprio.
  def abrir(pedido, conversa, pergunta)
    ::Autonomia::Guide::Pedido.abrir(account: conversa.account, user: conversa.user, id: pedido)
    ::Autonomia::Guide::ChatJob.enfileirar(pedido, pergunta)
    nil
  end

  # #4083 — a outra aba não sabe que o Guia está trabalhando nesta conversa, então o pedido em curso também sai do
  # banco: dois Guias ao mesmo tempo fariam a mesma coisa duas vezes. Com anexo, a pergunta segue sozinha: o Guia só lê
  # arquivo no começo do turno.
  # Só o pedido que o vigia conhece: o que se perdeu antes disso não volta, e levaria a pergunta nova com ele.
  def em_curso(conversa, pedido)
    conversa.turnos.where(status: ::Autonomia::Guide::Turno::PENDENTE).where.not(pedido_id: pedido)
            .where(created_at: ::Autonomia::Guide::Pedido::VALIDADE.ago..).reorder(id: :desc).pluck(:pedido_id)
            .find { |id| ::Autonomia::Guide::Retomada.aberto?(id) }
  end

  # Duas abas perguntando no mesmo instante: a segunda só procura o pedido em curso depois de a primeira abrir o dela.
  # Quem a segura leva milésimos, e a de um processo que caiu vence antes de as esperas acabarem.
  def um_de_cada_vez(conversa, &)
    esperas ||= 0
    ::Autonomia::Guide::Pedido.com_trava("conversa:#{conversa.id}", &)
  rescue ::Autonomia::Guide::Pedido::TravaOcupada => e
    esperas += 1
    retry if esperas < ESPERAS_PELA_CONVERSA
    raise Ocupado, e.class.name
  end

  # Só o pedido da MESMA conversa: a mensagem de uma conversa não pode ser respondida dentro de outra.
  def junto?(pedido, conversa, junto_de, mensagem)
    return false unless ::Autonomia::Guide::Turno.exists?(pedido_id: junto_de, conversation_id: conversa.id)

    ::Autonomia::Guide::Pedido.acrescentar(junto_de, account: conversa.account, user: conversa.user, nova: pedido,
                                                     mensagem: mensagem) do
      ::Autonomia::Guide::Turno.juntar(pedido, junto_de)
    end
  rescue ::Autonomia::Guide::Pedido::TravaOcupada, Redis::BaseError => e
    Rails.logger.warn("[autonomia][guide][encaminhamento] junto_de=#{junto_de} #{e.class}")
    raise Ocupado, e.class.name
  end
end
