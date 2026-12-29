# As conversas em que o Ensaio roda um gatilho de conversa (#2498): as recentes que quem ensaia enxerga, pelo mesmo
# filtro da lista de conversas. Só lê. O par do gatilho de card é o CardsDoEnsaio (#2631), com a mesma interface.
# Nos gatilhos de etiqueta (G10), com a etiqueta escolhida, só as que a têm: no "posta", como se ela acabasse de entrar;
# no "tirada", as que a perderiam (como o "saiu da etapa" do card).
class Autonomia::Automacao::ConversasDoEnsaio
  def initialize(gatilho:, conta:, usuario:)
    @tipo = gatilho['tipo']
    @etiqueta = gatilho['etiqueta']
    @conta = conta
    @usuario = usuario
  end

  def recentes(limite) = visiveis.includes(:contact).reorder(last_activity_at: :desc, id: :desc).limit(limite).to_a

  # Pelo número que a pessoa vê; fora do alcance de quem pede, é como se não existisse (RecordNotFound).
  def um(display_id) = visiveis.find_by!(display_id: display_id)

  def base(conversa) = { conversa_id: conversa.display_id, nome: conversa.contact&.name, ultima_atividade: conversa.last_activity_at }

  # A mensagem do gatilho e o fato que o Contexto do ensaio recebe: no "mensagem que falhou" (G53), a própria mensagem.
  def gatilho_de(conversa)
    mensagem = ::Autonomia::Automacao::MensagemDoGatilho.de(conversa, @tipo)
    [mensagem, (mensagem if ::Autonomia::Automacao::MensagemDoGatilho.falhou?(@tipo))]
  end

  # Sem a mensagem que o gatilho pede (no "mensagem criada", G53 no "mensagem que falhou"), sem a ligação dos gatilhos de
  # ligação (#3637) ou com a resposta automática de e-mail (a régua da Escuta).
  def motivo(conversa, mensagem, _fato)
    faltando = ::Autonomia::Automacao::MensagemDoGatilho.faltando(@tipo, mensagem)
    return faltando if faltando
    return ::Autonomia::Automacao::Ligacao::FORA_DO_ENSAIO[@tipo] if sem_ligacao?(conversa)

    'resposta_automatica' if resposta_automatica?(conversa, mensagem)
  end

  private

  # #4265: no "conversa criada", a última mensagem de uma conversa antiga não diz como ela nasceu: aqui vale só a marca
  # da conversa, sem uma consulta para cada uma.
  def resposta_automatica?(conversa, mensagem)
    escuta = ::Autonomia::Automacao::Escuta
    return escuta.email_automatico?(conversa, @tipo, mensagem) if @tipo == 'conversa.criada'

    escuta.resposta_automatica?(conversa, @tipo, mensagem)
  end

  def sem_ligacao?(conversa)
    ligacao = ::Autonomia::Automacao::Ligacao
    ligacao.da_ligacao?(@tipo) && !ligacao.na_conversa?(conversa, @tipo)
  end

  def visiveis
    escopo = @etiqueta.present? ? @conta.conversations.tagged_with(@etiqueta, on: :labels) : @conta.conversations
    ::Conversations::PermissionFilterService.new(escopo, @usuario, @conta, for_reading: true).perform
  end
end
