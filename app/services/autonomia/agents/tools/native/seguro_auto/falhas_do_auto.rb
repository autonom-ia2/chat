# AS FALHAS DA JUSTOS nas ferramentas do Seguro Auto (#3273): o tratamento único que a cotação, a simulação, a escolha
# do plano e a proposta chamam quando o `Justos::Cliente` levanta `Justos::Cliente::Erro`. Segue as falhas do Seguro
# Viagem (`SeguroViagem::Falhas`): atualiza o acesso quando o erro é do acesso, deixa uma nota PRIVADA para a equipe
# (uma por conversa e ação, pela chave da nota), registra a recusa em `Tools::Recusa` e devolve ao modelo o texto que
# ele deve seguir. Tudo chega por argumento; não é incluído nas ferramentas.
#
# NUNCA LEVANTA por causa da nota ou do registro (`NotaNaHora` e `Recusa` já não levantam). As únicas exceções são erro
# de programação: `nota_fora_do_perfil` com motivo fora de `MOTIVOS_DO_PERFIL` e `tratar_proposta` sem `cotacao_id`
# (sem ele a nota da recusa de uma cotação nova da conversa não sairia). O valor que vem do modelo (o parâmetro
# `fora_do_perfil`) é conferido antes pela ferramenta (`PedidoDoAuto`, T12) e nunca chega cru aqui. A gravação do acesso
# recusado é de melhor esforço e resgata só `ActiveRecord::ActiveRecordError` (R-P18). A mensagem curta da Justos
# (`pedido_invalido`) vai só ao modelo, rotulada como dado externo: nunca a log nem à nota. O texto ao modelo não traz
# status HTTP nem credencial.
#
# Placa, chassi ou CPF que a Justos não acha (`nao_encontrado`) não chegam aqui: `VeiculoDoAuto` e `Segurado` os
# devolvem como `Falta` (R-P17). O 4xx da proposta (`tratar_proposta`) vem depois do resumo confirmado: vira
# `proposta_recusada` com nota e não pede correção de dado. A falha do convert sem resposta certa (rede, 5xx, tempo de
# leitura) vira `proposta_auto_incerta`: a proposta pode ter saído na Justos, que não cancela nem consulta pela API, e
# por isso o texto nunca manda tentar de novo.
module Autonomia::Agents::Tools::Native::SeguroAuto::FalhasDoAuto
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  Codigos = Autonomia::Seguradoras::Justos::Codigos
  NOTAS = 'autonomia.contratados.justos.notas'.freeze
  PERFIS = 'autonomia.contratados.justos.perfil'.freeze
  # Os motivos de "fora do perfil" que a nota sabe dizer: os que o cliente conta (o parâmetro `fora_do_perfil` da
  # cotação) e os que o servidor acha (modificação recusada pela Justos, FIPE acima do teto, carro velho demais).
  MOTIVOS_DO_PERFIL = %w[aplicativo taxi eletrico blindado gnv pep modificado fipe idade].freeze

  TEXTO_PASSAR = 'A Justos recusou o acesso da corretora. Não tente de novo. Passe a conversa para a equipe agora e ' \
                 'diga ao cliente só que alguém da equipe vai continuar, sem falar do erro.'.freeze
  TEXTO_INDISPONIVEL = 'O sistema da Justos não respondeu. Tente uma vez de novo; se falhar de novo, passe a conversa ' \
                       'para a equipe, sem mostrar o erro.'.freeze
  TEXTO_INVALIDO = 'A Justos não aceitou o pedido, e nada foi feito nela. Se a resposta da Justos abaixo aponta um dado ' \
                   'que o cliente informou, peça só esse dado e chame de novo. Se ela diz que a Justos recusou o risco ' \
                   'ou que o cliente já tem apólice ativa na Justos, passe a conversa para a equipe, sem mostrar o erro.'.freeze
  TEXTO_INVALIDO_SEM_RESPOSTA = 'A Justos não aceitou o pedido e não disse o motivo. Confira com o cliente a placa, o ' \
                                'CPF e o CEP; se estiverem certos, passe a conversa para a equipe, sem mostrar o erro.'.freeze
  TEXTO_MODIFICADO = 'A Justos não segura carro com modificação. Diga ao cliente em uma frase que a Justos não oferece ' \
                     'este seguro para carro modificado e passe a conversa para a equipe. A nota para a equipe já foi ' \
                     'deixada.'.freeze
  TEXTO_PROPOSTA_RECUSADA = 'A Justos recusou a proposta, e ela não saiu. O cliente já confirmou o resumo: não peça para ' \
                            'ele corrigir dados e não tente de novo. Diga em uma frase que a Justos não aprovou a proposta ' \
                            'com esses dados e passe a conversa para a equipe, sem mostrar o erro.'.freeze
  TEXTO_PROPOSTA_ATIVA = 'A Justos já tem uma proposta ativa para este carro, feita antes por outro caminho, e não criou ' \
                         'outra. Não tente de novo e não diga que gerou. Diga em uma frase que já existe uma proposta ' \
                         'deste carro na Justos e que a equipe vai ver com ele, e passe a conversa para a equipe, sem ' \
                         'mostrar o erro.'.freeze
  TEXTO_PROPOSTA_INCERTA = 'O sistema da Justos não confirmou a proposta, e ela pode ter saído assim mesmo. Não tente de ' \
                           'novo. Diga em uma frase que a equipe vai conferir a proposta e passe a conversa para a equipe, ' \
                           'sem mostrar o erro.'.freeze
  # As falhas do convert em que a Justos respondeu que NÃO aceitou (a proposta certamente não saiu). Qualquer outra
  # (`indisponivel`: rede, tempo de leitura, 5xx, resposta ilegível, token do parceiro fora) é incerta.
  SEM_PROPOSTA = [Codigos::ACESSO_RECUSADO, Codigos::VEICULO_MODIFICADO].freeze
  # O 409 do convert (T14 correção 1): num convert, conflito costuma dizer que a cotação já foi convertida. É incerto, e
  # só no convert; nas outras chamadas o 409 segue como pedido inválido (`Justos::Requisicao`).
  CONFLITO_NO_CONVERT = 409
  # O 400 do convert quando a Justos já tem proposta ativa para o chassi (medido em 29/11): esta chamada não criou nada,
  # mas o carro já tem proposta lá (outro canal, outra conversa, o portal), e só a equipe cancela pelo portal.
  PROPOSTA_ATIVA_NA_JUSTOS = 'proposal_already_exists_for_chassis'.freeze

  module_function

  # -> o texto que o modelo lê. `acao` é o slug da ferramenta que chamou.
  def tratar(erro, acao:, agent:, conversation:)
    case erro.codigo
    when Codigos::ACESSO_RECUSADO then recusado(acao, agent, conversation)
    when Codigos::PEDIDO_INVALIDO then invalido(erro, acao, agent, conversation)
    when Codigos::VEICULO_MODIFICADO then modificado(acao, agent, conversation)
    else indisponivel(acao, agent, conversation)
    end
  end

  # A falha do CONVERT, e só dele (a falha do PUT antes e a do link depois passam por `tratar`): o 4xx (menos o 409) vira
  # `proposta_recusada` (nota com o código da recusa, que é o status HTTP guardado no `Cliente::Erro`, sem a mensagem da
  # Justos, e passar); o acesso recusado e o carro modificado, como em `tratar`; o resto, `proposta_auto_incerta`.
  # `cotacao_id` é obrigatório e entra na chave da nota: a recusa de uma cotação nova da mesma conversa (o cliente cotou
  # de novo) tem nota nova, como na compra do Seguro Viagem (#3268).
  #
  # O código de máquina da Justos (`erro_da_seguradora`, lido pelo campo) separa a proposta ativa de outro caminho
  # (correção 1) e o e-mail de outro CPF, que o cliente resolve (correção 3, `FalhasDoConvert`). A versão FIPE que não
  # confere é decidida antes, pela ferramenta (`VersaoDoConvert`); aqui ela segue `proposta_recusada`, como o resto do 4xx.
  def tratar_proposta(erro, acao:, agent:, conversation:, cotacao_id:)
    raise ArgumentError, 'cotacao_id é obrigatório na falha da proposta' if cotacao_id.nil?
    return proposta_incerta(acao, agent, conversation, cotacao_id) unless proposta_nao_saiu?(erro)

    case motivo_do_convert(erro)
    when :proposta_ativa then proposta_ativa(erro, acao, agent, conversation, cotacao_id)
    when :email_de_outro_cpf then SeguroAuto::FalhasDoConvert.email_de_outro_cpf(erro, acao: acao, agent: agent, conversation: conversation)
    when :recusada then proposta_recusada(erro, acao, agent, conversation, cotacao_id)
    else tratar(erro, acao: acao, agent: agent, conversation: conversation)
    end
  end

  # -> :proposta_ativa, :email_de_outro_cpf, :recusada (o resto do 4xx) ou nil (`SEM_PROPOSTA`).
  def motivo_do_convert(erro)
    case erro.erro_da_seguradora
    when PROPOSTA_ATIVA_NA_JUSTOS then :proposta_ativa
    when SeguroAuto::FalhasDoConvert::EMAIL_DE_OUTRO_CPF then :email_de_outro_cpf
    else :recusada if erro.codigo == Codigos::PEDIDO_INVALIDO
    end
  end

  # A falha do convert em que a Justos respondeu que NÃO aceitou (a proposta certamente não saiu): o 4xx, menos o 409, e
  # `SEM_PROPOSTA`. A mesma regra decide a nota e o texto aqui e o que a `EnvioDaPropostaAuto` faz com a proposta.
  def proposta_nao_saiu?(erro)
    erro.status != CONFLITO_NO_CONVERT && (erro.codigo == Codigos::PEDIDO_INVALIDO || SEM_PROPOSTA.include?(erro.codigo))
  end

  # O 4xx de qualquer chamada que não seja a cotação (`POST /brokers/quote`; o preço, o PUT, o PDF, as consultas) não é
  # sobre um dado que o cliente informou: vira `INDISPONIVEL`, para o texto ao modelo nunca mandar pedir dado ao cliente
  # (T12 correção 1). A cotação traz o dela à parte (`SeguroAuto::Cotacao::PedidoRecusado`); a proposta usa
  # `tratar_proposta`. -> o erro a tratar.
  def fora_da_cotacao(erro)
    return erro unless erro.codigo == Codigos::PEDIDO_INVALIDO

    Autonomia::Seguradoras::Justos::Cliente::Erro.new(Codigos::INDISPONIVEL)
  end

  # A nota "fora do perfil Justos: <motivo>", uma por conversa, qualquer que seja a ação ou o motivo: a conversa já foi
  # para a equipe na primeira. `motivo` é um de `MOTIVOS_DO_PERFIL`; outro valor é erro de programação.
  def nota_fora_do_perfil(conversation:, motivo:)
    raise ArgumentError, "motivo fora do perfil desconhecido: #{motivo}" unless MOTIVOS_DO_PERFIL.include?(motivo)

    Autonomia::Insurance::NotaNaHora.postar(conversation, chave: "justos:fora_do_perfil:#{conversation&.id}") do
      I18n.t("#{NOTAS}.fora_do_perfil", motivo: I18n.t("#{PERFIS}.#{motivo}"))
    end
  end

  def recusado(acao, agent, conversation)
    marcar_recusado(agent, conversation)
    nota(conversation, 'acesso_recusado', acao)
    Autonomia::Agents::Tools::Recusa.registrar('acesso_recusado', slug: acao, agente: agent, conversa: conversation&.id)
    TEXTO_PASSAR
  end

  # A nota só na segunda falha seguida da ação (#4019): a primeira manda tentar de novo, e a nova tentativa costuma dar certo.
  def indisponivel(acao, agent, conversation)
    desistiu = Autonomia::Agents::Tools::SeguradoraSemResposta.desistiu?(seguradora: 'justos', acao: acao, conversa_id: conversation&.id)
    nota(conversation, 'indisponivel', acao) if desistiu
    Autonomia::Agents::Tools::Recusa.registrar('indisponivel', slug: acao, agente: agent, conversa: conversation&.id)
    TEXTO_INDISPONIVEL
  end

  # A mensagem da Justos vem de fora: vai rotulada como dado (`Recusa::AVISO_DE_DADO_EXTERNO`), sem nota (R-P26: quem
  # decide entre pedir o dado e passar para a equipe é o modelo, pela instrução, nunca uma lista de palavras aqui).
  def invalido(erro, acao, agent, conversation)
    Autonomia::Agents::Tools::Recusa.registrar('pedido_invalido', slug: acao, agente: agent, conversa: conversation&.id)
    mensagem = erro.mensagem_da_seguradora.to_s.strip.presence
    return TEXTO_INVALIDO_SEM_RESPOSTA if mensagem.nil?

    "#{TEXTO_INVALIDO} Resposta da Justos (#{Autonomia::Agents::Tools::Recusa::AVISO_DE_DADO_EXTERNO}): \"#{mensagem}\""
  end

  # O HTTP 450 da cotação (`vehicle_has_modifications`): fora do perfil, com a nota do perfil.
  def modificado(acao, agent, conversation)
    nota_fora_do_perfil(conversation: conversation, motivo: 'modificado')
    Autonomia::Agents::Tools::Recusa.registrar('veiculo_modificado', slug: acao, agente: agent, conversa: conversation&.id)
    TEXTO_MODIFICADO
  end

  # O código da recusa na nota é o status HTTP (exemplo 9 do HTML: "nota com o código da recusa, sem dado pessoal"); a
  # mensagem da Justos é texto livre e não vai à nota. Sem status (o pedido nem saiu), a nota diz isso.
  def proposta_recusada(erro, acao, agent, conversation, cotacao_id)
    chave = ['justos', 'proposta_recusada', acao, conversation&.id, cotacao_id].compact.join(':')
    Autonomia::Insurance::NotaNaHora.postar(conversation, chave: chave) do
      I18n.t("#{NOTAS}.proposta_recusada", codigo: erro.status&.to_s || I18n.t("#{NOTAS}.sem_codigo"))
    end
    Autonomia::Agents::Tools::Recusa.registrar('proposta_recusada', slug: acao, agente: agent, conversa: conversation&.id,
                                                                    detalhe: erro.status&.to_s)
    TEXTO_PROPOSTA_RECUSADA
  end

  # A proposta ativa de outro caminho: não é recusa do risco (`proposta_recusada`) nem proposta desta conversa
  # (`proposta_ja_gerada`); a nota diz que só a equipe cancela a outra pelo portal. Uma nota por cotação.
  def proposta_ativa(erro, acao, agent, conversation, cotacao_id)
    chave = ['justos', 'proposta_ativa_na_justos', acao, conversation&.id, cotacao_id].compact.join(':')
    Autonomia::Insurance::NotaNaHora.postar(conversation, chave: chave) { I18n.t("#{NOTAS}.proposta_ativa_na_justos") }
    Autonomia::Agents::Tools::Recusa.registrar('proposta_ativa_na_justos', slug: acao, agente: agent, conversa: conversation&.id,
                                                                           detalhe: erro.status&.to_s)
    TEXTO_PROPOSTA_ATIVA
  end

  # O convert pode ter criado a proposta na Justos sem que a resposta chegasse. Nada foi guardado do nosso lado, e um
  # segundo convert pode duplicar a proposta: a equipe confere no portal antes de refazer. Uma nota por cotação.
  def proposta_incerta(acao, agent, conversation, cotacao_id)
    avisar_proposta_incerta(acao: acao, conversation: conversation, cotacao_id: cotacao_id)
    Autonomia::Agents::Tools::Recusa.registrar('proposta_auto_incerta', slug: acao, agente: agent, conversa: conversation&.id)
    TEXTO_PROPOSTA_INCERTA
  end

  # A nota da proposta incerta, uma por cotação (a chave): a do convert que falhou e a da chamada seguinte que acha o
  # marcador do convert (`gerar_proposta_seguro_auto`, T14) são a mesma nota.
  def avisar_proposta_incerta(acao:, conversation:, cotacao_id:)
    chave = ['justos', 'proposta_incerta', acao, conversation&.id, cotacao_id].compact.join(':')
    Autonomia::Insurance::NotaNaHora.postar(conversation, chave: chave) { I18n.t("#{NOTAS}.proposta_incerta") }
  end

  # Como na conferência recusada: o login recusado não guarda o que ele podia antes. Melhor esforço dentro de uma
  # falha (R-P18): só o erro do banco é resgatado, com a classe no log.
  def marcar_recusado(agent, conversation)
    agent.acesso_da_seguradora&.update!(estado: 'recusado', motivo: Codigos::ACESSO_RECUSADO, capacidades: {})
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.warn("[autonomia][seguro_auto] acesso_nao_marcado agente=#{agent&.id} conv=#{conversation&.id} #{e.class}")
  end

  # Uma nota por conversa e ação: a mesma falha na mesma conversa vira uma só.
  def nota(conversation, falha, acao)
    Autonomia::Insurance::NotaNaHora.postar(conversation, chave: "justos:#{falha}:#{acao}:#{conversation&.id}") do
      I18n.t("#{NOTAS}.#{falha}")
    end
  end

  private_class_method :recusado, :indisponivel, :invalido, :modificado, :proposta_recusada, :proposta_ativa, :proposta_incerta,
                       :motivo_do_convert, :marcar_recusado, :nota
end
