# A pessoa respondeu ao conserto do cartão escrevendo ou falando, e o Guia propôs a mesma ação de novo, em outra pergunta
# (#4212). A corrigida toma o lugar da antiga e leva as que esperavam atrás dela. Sem isto a antiga, sem resposta, segurava
# a fila (`FilaDeAcoes`), e o resto do pedido nunca aparecia.
#
# Só troca a que estava à vista e pedia conserto, a que o Guia repetiu igual, ou a campanha pronta que o Guia disse que a pessoa
# mudou antes de responder, como a hora (`CartaoAberto`): o cartão que vale é o de baixo. A tela sabe quais saíram por
# `no_lugar_de`: a pessoa não disse "Não".
#
# O toque pode vir no mesmo instante, ou depois, de uma aba que ainda mostra a antiga. Os turnos ficam travados até a
# proposta ser gravada, e quem sai aponta para quem ficou (`CORRIGIDA`, `CHAVE`): o toque atrasado não executa a hora velha
# (`AcaoConfirmada`). Se o toque veio antes, a corrigida chega parada (`JA_FOI`). O mesmo pedido em outra conversa da pessoa
# segue a mesma regra (`OutrasConversas`).
class Autonomia::Guide::TrocaNaFila
  include ::Autonomia::Guide::TrocaNaFila::MesmaAcao

  # A que esperava e deu lugar a outro turno com a mesma ação: fica fora da tela, a pessoa nunca a viu. O valor é o pedido dele.
  CHAVE = 'trocada'.freeze
  # A antiga que deu lugar à corrigida: o pedido do cartão dela.
  CORRIGIDA = 'corrigida_em'.freeze
  # No `acao` da corrigida, para a tela dizer por que ela não pergunta: a antiga foi confirmada enquanto o Guia preparava esta.
  JA_FOI = 'ja_foi'.freeze
  # Na antiga: cada vez que a pessoa confirmou no cartão que tomou o lugar dela. Fica aqui porque a conversa dele pode ser apagada.
  CONFIRMADA_NO_NOVO = 'confirmada_no_novo'.freeze
  # No `acao` da nova: o pedido do cartão pronto de que ela toma o lugar (`CartaoAberto`).
  TROCA = :troca
  # Junto dela, a tela em que a pessoa vê o que já confirmou.
  ONDE_VER = 'onde_ver'.freeze

  # O Guia escreveu "mudei" sem saber que a antiga já tinha sido confirmada. -> a frase que vale no lugar, com o convite
  # para responder a outra, se houver; nil quando nenhuma chegou parada.
  def self.fala(acao)
    acao = acao.to_h.with_indifferent_access
    proximas = Array(acao.dig(:fila, :proximas))
    # A parada vem depois das que perguntam: com ela na frente, todas são.
    return I18n.t("autonomia.guide.#{proximas.empty? ? 'ja_foi' : 'ja_foram'}") if acao[JA_FOI]

    I18n.t('autonomia.guide.ja_foi_e_segue') if proximas.pluck(JA_FOI).any?
  end

  # -> a ação e o texto com que a resposta fica gravada.
  def self.no_desfecho(turno, dados)
    acao = new(turno, dados[:acao]).perform
    { acao: acao, text: fala(acao) || dados[:text] }
  end

  # `turno`: o da pergunta de agora, travado. `acao`: a proposta dele, com as próximas.
  def initialize(turno, acao)
    @turno = turno
    @acao = acao
  end

  # -> o `acao` que vale: o mesmo, ou com as que esperavam na fila antiga. Se a corrigida ainda pede algo, elas vêm antes.
  def perform
    return @acao if @acao.blank?

    travar
    # A tela já tinha guardado o "Não" da antiga, para a próxima da fila aparecer: o toque nela também não vale mais.
    recusadas.each { |turno| turno.update!(diagnostico: turno.diagnostico.to_h.merge(CORRIGIDA => @turno.pedido_id)) }
    acao = [saiu, antigas, recusadas, voltaram].all?(&:empty?) ? @acao : trocar
    tirar_das_outras(acao)
    acao
  end

  # As frases das que vão entrar na fila desta proposta, para o Guia falar do que a tela vai mostrar. Só lê. A que também
  # pede algo fica de fora, porque não passa na frente da corrigida; a adiada, não.
  def esperam
    return [] if @acao.blank?

    [*levadas.reject { |acao| pede_algo?(acao) }, *adiadas.map(&:acao)].map { |acao| acao.dig('descricao', 'frase') }
  end

  # Os cartões prontos e sem resposta da mesma campanha: a pessoa pode estar mudando um deles, ou pedindo mais um envio. Só lê.
  # Vazio quando não há o que escolher: a campanha que já existe na conta é uma só, e a igual é ela de novo.
  def a_escolher = nova_na_conta?(@acao) && !ja_aberta?(@acao) ? prontas_da_mesma(@acao) : []

  private

  def trocar
    acao = montar
    tirar(acao)
    acao = acao.except('pedido_id')
    sairam = antigas + voltaram.keys
    sairam.empty? ? acao : acao.merge('no_lugar_de' => sairam.map(&:pedido_id))
  end

  # Sempre na mesma ordem, e já relidos: o toque que chegou primeiro aparece aqui, e o que chegou depois espera.
  def travar
    (anteriores.select { |turno| turno.acao_aberta? || recusada?(turno) } + outras.a_travar).sort_by(&:id).each(&:lock!)
  end

  # As propostas que a pessoa já confirmou, e onde: a antiga delas, enquanto o Guia as preparava, ou o mesmo pedido em outra
  # conversa.
  def saiu
    @saiu ||= novas.index_with do |nova|
      (confirmada_antes(nova) if corrigem.include?(nova)) || outras.ja_confirmada(nova)
    end.compact
  end

  # A que ainda pergunta não é a confirmada: ela só guarda que o pedido já saiu por outra (`contar_aos_antigos`), e sai também.
  def confirmadas_aqui = saiu.select { |_, antiga| anteriores.include?(antiga) && antiga.acao_estado }.keys

  # A proposta igual a uma que ainda está aberta é ela de novo, e não a correção de outra de mesmo nome.
  def corrigem = (@corrigem ||= novas.reject { |nova| ja_aberta?(nova) })
  def ja_aberta?(nova) = abertas.any? { |turno| igual?(turno.acao, nova) }

  # As que estavam à vista e voltaram.
  def antigas = trocas.values

  # Cada proposta e a antiga de que ela toma o lugar: a do pedido que já saiu, a igual, a que pedia algo na mesma caixa, a que mudou de caixa, ou
  # a pronta que a pessoa mudou.
  def trocas
    @trocas ||= %i[a_que_ja_saiu a_igual a_da_caixa a_de_outra_caixa a_que_mudou].each_with_object({}) do |qual, pares|
      (novas - confirmadas_aqui).each do |nova|
        next if pares.key?(nova)

        antiga = send(qual, a_vista - pares.values, nova).max_by(&:id)
        pares[nova] = antiga if antiga
      end
    end
  end

  def a_que_ja_saiu(livres, nova) = livres & [saiu[nova]]
  def a_igual(livres, nova) = livres.select { |turno| igual?(turno.acao, nova) }
  def a_da_caixa(livres, nova) = na_caixa(livres, nova).select { |turno| pedia_esta?(turno, nova) }

  def a_de_outra_caixa(livres, nova)
    return [] if na_caixa(esperando, nova).any?

    livres.select { |turno| mesma?(turno.acao, nova) && pedia_esta?(turno, nova) }
  end

  def na_caixa(turnos, nova) = turnos.select { |turno| a_mesma_na_caixa?(turno.acao, nova) }
  def esperando = anteriores.select { |turno| fila.espera_a_vez?(turno) }

  def recusadas
    @recusadas ||= anteriores.select do |turno|
      recusada?(turno) && (voltou?(turno) || corrigem.any? { |nova| a_mesma_na_caixa?(turno.acao, nova) && !outra_campanha?(turno, nova) })
    end
  end

  # Depois do "Não", o cartão ainda tem o botão de fazer: a que voltou, igual ou corrigida, não pode sair por ele também.
  def recusada?(turno)
    turno.acao_estado == ::Autonomia::Guide::Turno::ACAO_CANCELADA && !turno.corrigida? && !turno.trocada? &&
      (pede_algo?(turno.acao) || voltou?(turno))
  end

  # Só as propostas do Guia: `travar` pergunta antes de reler, e as adiadas ainda podem mudar.
  def voltou?(turno)
    propostas.any? { |nova| igual?(turno.acao, nova) || (mesma_campanha?(turno, nova) && !ja_aberta?(nova)) }
  end

  def abertas = anteriores.select { |turno| turno.acao_estado.nil? }
  def a_vista = abertas.reject { |turno| fila.espera_a_vez?(turno) }

  # As que esperavam atrás das antigas e não voltaram: entram na fila desta proposta.
  def levadas
    antigas.flat_map { |antiga| fila.proximas(antiga) }.reject { |acao| voltaram.key?(turno_de(acao)) }
  end

  # A que já foi fica por último: ela não pergunta, e na frente seguraria as outras.
  def montar
    ::Autonomia::Guide::FilaDeAcoes.montar([*perguntam, *levadas.map(&:with_indifferent_access)],
                                           saiu.map { |nova, antiga| nova.merge(JA_FOI => true, ONDE_VER => onde_ver(antiga, nova)) })
  end

  def perguntam = novas - saiu.keys

  def onde_ver(turno, nova)
    campanha = turno.campanha_que_ficou(identidade.de(nova)) || turno.onde_esta_a_campanha
    return campanha.tela if campanha.de_campanha?

    ::Autonomia::Guide::ConferenciaDaAcao.new(account: turno.conversa.account, user: turno.conversa.user, acao: turno.acao['nome'],
                                              dados: turno.acao['dados'].to_h.deep_symbolize_keys, turno: turno).tela
  end

  # As que esperavam e voltaram, com a proposta de cada uma: as iguais de fato, ou uma só que pedia algo e voltou completa. Outra
  # campanha de mesmo nome fica, e a proposta que corrige a que estava à vista não é também a completa da que esperava.
  def voltaram
    @voltaram ||= perguntam.each_with_object(iguais) do |nova, pares|
      next if trocas.key?(nova) || pares.value?(nova)

      completa = a_completada(esperando - pares.keys, nova)
      pares[completa] = nova if completa
    end
  end

  def a_completada(livres, nova) = na_caixa(livres, nova).find { |turno| pedia_esta?(turno, nova) } || a_que_mudou(livres, nova).first
  def iguais = esperando.index_with { |turno| saiu.key(turno) || perguntam.find { |nova| igual?(nova, turno.acao) } }.compact

  # A primeira mora no turno da pergunta: se ela esperava, o turno que era dela sai, como o da que voltou nesta proposta.
  def tirar(acao)
    trocas.each { |nova, antiga| sair(antiga, CORRIGIDA => pedido_da(nova, acao)) }
    sair(turno_de(acao), CHAVE => @turno.pedido_id) if acao['pedido_id'] && turno_de(acao)
    voltaram.each { |turno, nova| sair(turno, destino_da(turno, nova, acao)) }
  end

  # As das outras conversas. A que esperava a vez lá a pessoa nunca viu: some da tela. O toque na que ela viu leva à nova.
  def tirar_das_outras(acao)
    outras.trocas.map { |turno, nova| [turno, nova, espera_la?(turno)] }.each do |turno, nova, esperava|
      pedido = pedido_da(nova, acao)
      destino = { CORRIGIDA => pedido, CHAVE => (pedido if esperava) }.compact
      next sair(turno, destino) if turno.acao_estado.nil?

      turno.update!(diagnostico: turno.diagnostico.to_h.merge(destino))
    end
  end

  def espera_la?(turno)
    ::Autonomia::Guide::FilaDeAcoes.new(turno.conversa.turnos.da_mesma_pergunta(turno).to_a).espera_a_vez?(turno)
  end

  def sair(turno, destino)
    turno.update!(acao_estado: ::Autonomia::Guide::Turno::ACAO_CANCELADA, diagnostico: turno.diagnostico.to_h.merge(destino))
  end

  # A que voltou completa não é o mesmo pedido: o toque na antiga leva à nova, sem executar.
  def destino_da(turno, nova, acao)
    pedido = pedido_da(nova, acao)
    { CHAVE => pedido, CORRIGIDA => (pedido unless igual?(turno.acao, nova)) }.compact
  end

  # O pedido do cartão em que esta proposta ficou.
  def pedido_da(nova, acao)
    proxima = Array(acao.dig('fila', 'proximas')).find { |outra| igual?(outra, nova) } unless igual?(acao, nova)
    proxima ? proxima['pedido_id'] : @turno.pedido_id
  end

  def turno_de(acao) = anteriores.find { |turno| turno.pedido_id == acao['pedido_id'] }

  # O que saiu com um acesso que a pessoa perdeu não volta para a tela dela.
  def anteriores
    @anteriores ||= begin
      acesso = ::Autonomia::Guide::AcessoDoTurno.de(@turno.conversa.account, @turno.conversa.user)
      @turno.conversa.turnos.where.not(acao: nil).where.not(id: @turno.id).reject { |turno| acesso.esconde?(turno) }
    end
  end

  def outras = (@outras ||= ::Autonomia::Guide::OutrasConversas.new(@turno, propostas))
  def fila = (@fila ||= ::Autonomia::Guide::FilaDeAcoes.new(anteriores))
  def propostas = (@propostas ||= [@acao, *Array(@acao.dig('fila', 'proximas'))].map { |nova| nova.except('fila') })

  # As propostas e, atrás delas, as adiadas, como se o Guia as propusesse de novo.
  def novas = (@novas ||= propostas + adiadas.map { |turno| turno.acao.except('fila', 'no_lugar_de').with_indifferent_access })

  # A pessoa disse "Sim", a hora já tinha passado, e ela pediu a mesma campanha para outras pessoas. A primeira vem depois da
  # nova: no lugar dela, lá em cima, ninguém mais a veria. Se já esperava atrás de outra, passa para trás da mais nova.
  # Se a nova ainda pede algo, espera ela ficar pronta: atrás de um conserto, a primeira sairia da vista.
  def adiadas
    return [] if propostas.any? { |nova| pede_algo?(nova) }

    abertas.select do |turno|
      dela = propostas.select { |nova| mesma?(turno.acao, nova) }
      dela.any? && dela.all? { |nova| outra_campanha?(turno, nova) }
    end
  end

  # As que a pessoa confirmou depois de pedir a correção.
  def confirmadas
    @confirmadas ||= anteriores.select do |turno|
      [::Autonomia::Guide::Turno::ACAO_COMECOU, ::Autonomia::Guide::Turno::ACAO_FEITA].include?(turno.acao_estado) &&
        ::Autonomia::Guide::OutrasConversas.cria_ou_manda?(turno.acao) && turno.confirmada_depois_de?(@turno)
    end
  end

  # O mesmo nome, para outras pessoas, não é ela: a pessoa pediu as duas. Nem a que o Guia já disse que é outro envio.
  def confirmada_antes(nova)
    confirmadas.find do |turno|
      next if Array(nova[::Autonomia::Guide::OutrasConversas::AS_DUAS]).include?(turno.pedido_id)

      (a_mesma_na_caixa?(turno.acao, nova) && !para_outros?(turno, nova)) || com_outro_nome?(turno, nova)
    end
  end

  # Pela mesma rota: por outra, o nome igual pode ser outro texto, para uma lista que não se compara com etiqueta.
  def com_outro_nome?(turno, nova) = nova_na_conta?(nova) && turno.acao['nome'] == nova['nome'] && mesma_campanha?(turno, nova)

  # A antiga só pedia outra hora, e a nova é para outras pessoas: não é a correção dela. É, se faltava o público, ou se a pessoa
  # tocou em "Escolher outra hora". A mesma regra na tela (`consertoRespondido`).
  def outra_campanha?(turno, nova)
    conserto = turno.acao.dig('descricao', 'conserto').to_h
    return false unless conserto['agora'] && para_outros?(turno, nova)

    @turno.conversa.turnos.where('autonomia_guide_turns.id > ?', turno.id).where(pergunta: conserto['pedido']).none?
  end

  def pedia_esta?(turno, nova) = pede_algo?(turno.acao) && !outra_campanha?(turno, nova)
  def pronta?(turno) = !pede_algo?(turno.acao) && propostas.none? { |nova| igual?(turno.acao, nova) }
  def para_outros?(turno, nova) = identidade.de(turno.acao)&.outro_publico?(identidade.de(nova))
end
