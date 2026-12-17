# A COMPRA SEM RESPOSTA do Seguro Viagem (#3697): o que `gerar_proposta_seguro_viagem` faz quando o `POST /v1/Compras`
# pode ter chegado à Universal e a resposta não voltou (tempo de leitura de 40 s, conexão cortada, 5xx, 2xx ilegível:
# `Universal::Cliente::Erro#pode_ter_feito?`).
#
# POR QUÊ. A Universal pode ter criado o carrinho sem que o número dele chegasse aqui. Sem o número, ninguém o consulta
# nem o cancela (a API só acha o carrinho pelo número), e a Universal recusa a compra seguinte do mesmo viajante para a
# mesma viagem enquanto o voucher dele está "Ativo", mesmo sem pagamento. Antes, a tentativa sumia junto com a transação
# desfeita, a recusa seguinte virava `compra_recusada` e a conversa ia para a equipe sem que ninguém soubesse por quê.
#
# A MARCA (`marcar`), sob o lock da cotação, na mesma transação da compra, que agora termina sem erro: a proposta ganha
# `compra_sem_resposta` com a chave, o plano e `tentada_em`. O resto da proposta fica como estava (o carrinho anterior,
# se houver, segue o caminho de sempre). Não impede nada: a próxima tentativa compra de novo, porque a Universal pode
# não ter criado o carrinho, e então a venda segue sozinha. A compra que sai grava a proposta nova inteira, e a marca
# some junto.
#
# A RECUSA SEGUINTE (`presa`, `tratar`): com a marca viva (24 h, o tempo em que a Universal mantém o carrinho não pago)
# nesta cotação ou em outra da mesma viagem nesta conversa, a recusa da compra (4xx) é o carrinho que ficou preso. A
# equipe recebe uma nota com o que fazer (cancelar aquele carrinho no portal) e com o fato de que a venda volta sozinha
# depois; o modelo não passa a conversa nem pede dado de novo, e diz ao cliente que a equipe avisa ali quando o link puder
# sair. Cancelado o carrinho, a próxima chamada com os mesmos dados compra e devolve o link. Quem decide se a resposta da
# seguradora fala de duplicidade não é uma lista de palavras: com a marca viva, a recusa é tratada como o carrinho preso,
# e a nota diz à equipe o que fazer se não houver carrinho no portal.
#
# Sem dado pessoal na marca, na nota e no log: só a cotação, as datas da viagem e a hora da tentativa.
module Autonomia::Agents::Tools::Native::SeguroViagem::CompraSemResposta
  Falhas = Autonomia::Agents::Tools::Native::SeguroViagem::Falhas
  PropostaPaga = Autonomia::Agents::Tools::Native::SeguroViagem::PropostaPaga

  CHAVE = 'compra_sem_resposta'.freeze
  # A Universal cancela o carrinho não pago 24 h depois da compra; passado isso, a recusa é outra coisa.
  VALIDADE = 24.hours
  TEXTO_PRESA = 'A compra anterior desta viagem ficou sem resposta da seguradora, e ela ainda segura aquele pedido; por ' \
                'isso recusou este. A equipe já foi avisada para liberar. Não passe a conversa e não peça nenhum dado de ' \
                'novo. Diga ao cliente, sem falar de erro, que a seguradora está liberando a proposta e que a equipe avisa ' \
                'aqui na conversa assim que o link puder sair. Quando o cliente voltar a pedir o link, chame esta ' \
                'ferramenta de novo com os mesmos dados.'.freeze

  module_function

  # A compra, sob o lock da cotação. -> [resposta da compra, nil], ou [nil, erro] quando ela pode ter sido feita sem
  # resposta: aí a marca fica gravada e o erro não sobe (a transação termina sem erro e guarda a marca). Os outros erros
  # sobem, como sempre.
  def comprar(cliente, pedido, cotacao:, chave:, plano:)
    [cliente.comprar(pedido), nil]
  rescue Autonomia::Seguradoras::Universal::Cliente::Erro => e
    raise unless e.pode_ter_feito?

    marcar(cotacao, chave: chave, plano: plano)
    [nil, e]
  end

  # -> o texto ao modelo quando a compra nova não saiu. Sem `erro`, ela voltou sem link (`Falhas.sem_link`). A recusa
  # da compra com uma compra sem resposta ainda valendo nesta viagem é o carrinho preso (`tratar`); o resto segue
  # `Falhas.tratar_compra`. `anteriores`: o `CarrinhosAnteriores` da chamada (a cotação e o que a nota do 400 cita).
  def texto_da_falha(erro, anteriores, acao:, agent:, conversation:)
    quem = { acao: acao, agent: agent, conversation: conversation }
    return Falhas.sem_link(**quem) if erro.nil?

    presa = presa(anteriores.cotacao, agent) if erro.codigo == Autonomia::Seguradoras::Universal::Codigos::PEDIDO_INVALIDO
    return tratar(presa, **quem) if presa

    Falhas.tratar_compra(erro, da_compra: anteriores.da_compra, **quem)
  end

  # `chave`: a da proposta (`ChaveDaProposta`).
  def marcar(cotacao, chave:, plano:)
    marca = { 'chave' => chave, 'codigo_do_plano' => plano['codigo'], 'tentada_em' => Time.current.iso8601 }
    cotacao.update!(proposta: cotacao.proposta.to_h.merge(CHAVE => marca))
    Rails.logger.info("[autonomia][seguro_viagem] compra_sem_resposta cotacao=#{cotacao.id}")
  end

  # -> a cotação com a marca viva (esta, ou outra deste agente na conversa que é a mesma viagem), ou nil. A marca mais
  # velha que a última proposta gerada nesta viagem não vale: uma compra saiu depois dela, e a recusa é outra coisa.
  def presa(cotacao, agent)
    viagem = Autonomia::Agents::CotacaoDeViagem.where(conversation_id: cotacao.conversation_id, autonomia_agent_id: agent.id)
                                               .order(id: :desc).select { |uma| PropostaPaga.mesma_viagem?(uma, cotacao) }
    ultima_compra = viagem.filter_map { |uma| momento(uma.proposta.to_h['gerada_em']) }.max
    viagem.find { |uma| viva?(uma) && (ultima_compra.nil? || tentada_em(uma) > ultima_compra) }
  end

  # -> o texto ao modelo, com a recusa registrada e a nota à equipe (uma por cotação e tentativa).
  def tratar(presa, acao:, agent:, conversation:)
    Autonomia::Agents::Tools::Recusa.registrar('compra_sem_resposta_presa', slug: acao, agente: agent, conversa: conversation&.id)
    tentada_em = tentada_em(presa)
    Autonomia::Insurance::NotaNaHora.postar(conversation, chave: "universal:compra_sem_resposta:#{presa.id}:#{tentada_em.to_i}") do
      I18n.t("#{Falhas::NOTAS}.compra_sem_resposta", hora: hora(tentada_em, agent), saida: data(presa.pedido.to_h['data_saida']),
                                                     volta: data(presa.pedido.to_h['data_retorno']))
    end
    TEXTO_PRESA
  end

  def viva?(cotacao)
    momento = tentada_em(cotacao)
    momento.present? && momento > VALIDADE.ago
  end

  def tentada_em(cotacao)
    momento(cotacao.proposta.to_h.dig(CHAVE, 'tentada_em'))
  end

  def momento(iso)
    Time.zone.parse(iso.to_s)
  rescue ArgumentError
    nil
  end

  # A hora no fuso da conta, como a equipe lê o horário da conversa.
  def hora(momento, agent)
    momento.in_time_zone(Crm::Timezone::Resolver.new(account: agent.account).zone_or_default).strftime('%d/%m/%Y %H:%M')
  end

  def data(iso)
    Date.iso8601(iso.to_s).strftime('%d/%m/%Y')
  rescue Date::Error
    iso.to_s
  end

  private_class_method :marcar, :viva?, :tentada_em, :momento, :hora, :data
end
