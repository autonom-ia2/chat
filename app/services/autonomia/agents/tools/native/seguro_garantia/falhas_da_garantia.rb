# AS FALHAS DA AKAD nas ferramentas do Seguro Garantia (#3967), no molde das do Seguro Auto (`SeguroAuto::FalhasDoAuto`):
# atualiza o acesso quando o erro é do acesso, deixa uma nota privada para a equipe, registra a recusa e devolve ao modelo o que
# fazer. O texto ao modelo não traz status, credencial nem a mensagem da seguradora.
module Autonomia::Agents::Tools::Native::SeguroGarantia::FalhasDaGarantia
  Codigos = Autonomia::Seguradoras::Akad::Codigos
  Recusa = Autonomia::Agents::Tools::Recusa
  NOTAS = 'autonomia.contratados.akad.notas'.freeze

  TEXTO_PASSAR = 'A seguradora recusou o acesso da corretora. Não tente de novo. Passe a conversa para a equipe agora e diga ao ' \
                 'cliente só que alguém da equipe vai continuar, sem falar do erro.'.freeze
  TEXTO_INDISPONIVEL = 'O sistema da seguradora não respondeu. Tente uma vez de novo; se falhar de novo, passe a conversa para a ' \
                       'equipe, sem mostrar o erro.'.freeze
  TEXTO_INVALIDO = 'A seguradora não aceitou o pedido, e nada foi feito nela. Confira com o cliente os valores, as datas e os ' \
                   'números do documento e chame de novo uma vez; se falhar de novo, passe a conversa para a equipe, sem mostrar ' \
                   'o erro.'.freeze
  TEXTO_NAO_ENCONTRADO = 'Não achei quem pede a garantia por esse número. Peça ao cliente para conferir só o CNPJ (ou o CEP, se ' \
                         'for uma pessoa) e chame de novo.'.freeze
  TEXTO_NAO_ACEITO = 'A seguradora não faz garantia para quem está pedindo. Diga ao cliente em uma frase que por aqui não saiu ' \
                     'para esse contratante e passe a conversa para a equipe ver outra opção. A nota para a equipe já foi ' \
                     'deixada.'.freeze

  module_function

  # -> o texto que o modelo lê. `acao` é o slug da ferramenta que chamou.
  def tratar(erro, acao:, agent:, conversation:)
    case erro.codigo
    when Codigos::ACESSO_RECUSADO then recusado(acao, agent, conversation)
    when Codigos::SEM_PERMISSAO then sem_permissao(acao, agent, conversation)
    when Codigos::PEDIDO_INVALIDO then invalido(acao, agent, conversation)
    when Codigos::CNPJ_NAO_ENCONTRADO then nao_encontrado(acao, agent, conversation)
    when Codigos::SEGURADO_NAO_ACEITO then nao_aceito(acao, agent, conversation)
    else indisponivel(acao, agent, conversation)
    end
  end

  def recusado(acao, agent, conversation)
    marcar_recusado(agent, conversation)
    nota(conversation, 'acesso_recusado', acao)
    Recusa.registrar('acesso_recusado', slug: acao, agente: agent, conversa: conversation&.id)
    TEXTO_PASSAR
  end

  # O login passou, e a Akad não deixa este acesso cotar ou emitir. O acesso não é marcado como recusado, porque trocar a senha não
  # resolve: quem libera é a Akad, e a nota diz à corretora o que pedir.
  def sem_permissao(acao, agent, conversation)
    nota(conversation, 'sem_permissao', acao)
    Recusa.registrar('acesso_recusado', slug: acao, agente: agent, conversa: conversation&.id)
    TEXTO_PASSAR
  end

  # A nota só na segunda falha seguida da ação (#4019): a primeira manda tentar de novo, e a nova tentativa costuma dar certo.
  def indisponivel(acao, agent, conversation)
    desistiu = Autonomia::Agents::Tools::SeguradoraSemResposta.desistiu?(seguradora: 'akad', acao: acao, conversa_id: conversation&.id)
    nota(conversation, 'indisponivel', acao) if desistiu
    Recusa.registrar('indisponivel', slug: acao, agente: agent, conversa: conversation&.id)
    TEXTO_INDISPONIVEL
  end

  def invalido(acao, agent, conversation)
    Recusa.registrar('pedido_invalido', slug: acao, agente: agent, conversa: conversation&.id)
    TEXTO_INVALIDO
  end

  def nao_encontrado(acao, agent, conversation)
    Recusa.registrar('quem_pede_nao_encontrado', slug: acao, agente: agent, conversa: conversation&.id,
                                                 faltando: %w[documento_de_quem_pede])
    TEXTO_NAO_ENCONTRADO
  end

  def nao_aceito(acao, agent, conversation)
    nota(conversation, 'quem_pede_nao_aceito', acao)
    Recusa.registrar('quem_pede_nao_aceito', slug: acao, agente: agent, conversa: conversation&.id)
    TEXTO_NAO_ACEITO
  end

  # O login recusado não guarda o que ele podia antes. Se o acesso mudou depois que este turno o leu (a corretora trocou a
  # senha), a recusa é do antigo e não derruba o novo: por isso um UPDATE só, condicionado ao que foi lido.
  # Melhor esforço dentro de uma falha: só o erro do banco é resgatado.
  def marcar_recusado(agent, conversation)
    acesso = agent.acesso_da_seguradora
    return if acesso.nil?

    novo = { estado: 'recusado', motivo: Codigos::ACESSO_RECUSADO, capacidades: {}, updated_at: Time.current }
    acesso.class.where(id: acesso.id, updated_at: acesso.updated_at).update_all(novo) # rubocop:disable Rails/SkipsModelValidations
    acesso.reload
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.warn("[autonomia][seguro_garantia] acesso_nao_marcado agente=#{agent&.id} conv=#{conversation&.id} #{e.class}")
  end

  # Uma nota por conversa, falha e assunto (a ação, ou a cotação).
  def nota(conversation, falha, assunto, **dados)
    Autonomia::Insurance::NotaNaHora.postar(conversation, chave: chave_da_nota(conversation, falha, assunto)) do
      I18n.t("#{NOTAS}.#{falha}", **dados)
    end
  end

  # A nota já está na conversa? `nota` devolve nil tanto para a repetida quanto para a que falhou.
  def avisada?(conversation, falha, assunto)
    chave = chave_da_nota(conversation, falha, assunto)
    conversation.messages.where(private: true).where('content_attributes::text LIKE ?', "%#{Autonomia::Insurance::NotaNaHora::CHAVE}%")
                .any? { |message| message.content_attributes.to_h[Autonomia::Insurance::NotaNaHora::CHAVE].to_s == chave }
  end

  def chave_da_nota(conversation, falha, assunto)
    "akad:#{falha}:#{assunto}:#{conversation&.id}"
  end

  private_class_method :recusado, :sem_permissao, :indisponivel, :invalido, :nao_encontrado, :nao_aceito, :marcar_recusado
end
