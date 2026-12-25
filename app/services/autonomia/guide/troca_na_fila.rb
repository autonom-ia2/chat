# A pessoa respondeu ao conserto do cartão escrevendo ou falando, e o Guia propôs a mesma ação de novo, em outra pergunta
# (#4212). A corrigida toma o lugar da antiga e leva as que esperavam atrás dela. Sem isto a antiga, sem resposta, segurava
# a fila (`FilaDeAcoes`), e o resto do pedido nunca aparecia.
#
# Só troca a que estava à vista e pedia conserto. A tela sabe quais saíram por `no_lugar_de`: a pessoa não disse "Não".
#
# O toque pode vir no mesmo instante, ou depois, de uma aba que ainda mostra a antiga. Os turnos ficam travados até a
# proposta ser gravada, e quem sai aponta para quem ficou (`CORRIGIDA`, `CHAVE`): o toque atrasado não executa a hora velha
# (`AcaoConfirmada`). Se o toque veio antes, a corrigida chega parada (`JA_FOI`).
class Autonomia::Guide::TrocaNaFila
  # A que esperava e deu lugar a outro turno com a mesma ação: fica fora da tela, a pessoa nunca a viu. O valor é o pedido dele.
  CHAVE = 'trocada'.freeze
  # A antiga que deu lugar à corrigida: o pedido da pergunta que a trouxe.
  CORRIGIDA = 'corrigida_em'.freeze
  # No `acao` da corrigida, para a tela dizer por que ela não pergunta: a antiga foi confirmada enquanto o Guia preparava esta.
  JA_FOI = 'ja_foi'.freeze

  # O Guia escreveu "mudei" sem saber que a antiga já tinha sido confirmada. -> a frase que vale no lugar, com o convite
  # para responder a outra, se houver; nil quando nenhuma chegou parada.
  def self.fala(acao)
    acao = acao.to_h.with_indifferent_access
    return I18n.t('autonomia.guide.ja_foi') if acao[JA_FOI]

    I18n.t('autonomia.guide.ja_foi_e_segue') if Array(acao.dig(:fila, :proximas)).pluck(JA_FOI).any?
  end

  # -> a ação e o texto com que a resposta fica gravada.
  def self.no_desfecho(turno, dados)
    acao = new(turno, dados[:acao]).perform.presence
    { acao: acao, text: fala(acao) || dados[:text] }
  end

  # `turno`: o da pergunta de agora, travado. `acao`: a proposta dele, com as próximas.
  def initialize(turno, acao)
    @turno = turno
    @acao = acao
  end

  # -> o `acao` que vale: o mesmo, ou com as que esperavam na fila antiga. Se a corrigida ainda pede algo, elas vêm antes. Nil
  # quando tudo o que o Guia propôs já tem cartão na tela.
  def perform
    return @acao if @acao.blank?

    travar
    # A tela já tinha guardado o "Não" da antiga, para a próxima da fila aparecer: o toque nela também não vale mais.
    recusadas.each { |turno| turno.update!(diagnostico: turno.diagnostico.to_h.merge(CORRIGIDA => @turno.pedido_id)) }
    [novas - perguntam, antigas, recusadas, voltaram].all?(&:empty?) ? @acao : trocar
  end

  # As frases das que vão entrar na fila desta proposta, para o Guia falar do que a tela vai mostrar. Só lê. A que também
  # pede algo fica de fora: ela não passa na frente da corrigida.
  def esperam
    return [] if @acao.blank?

    prontas = levadas.reject { |acao| pede_algo?(acao) }
    prontas.map { |acao| acao.dig('descricao', 'frase') }
  end

  private

  def trocar
    acao = montar
    return if acao.nil?

    tirar(acao)
    acao = acao.except('pedido_id')
    sairam = antigas + voltaram.keys
    sairam.empty? ? acao : acao.merge('no_lugar_de' => sairam.map(&:pedido_id))
  end

  # Sempre na mesma ordem, e já relidos: o toque que chegou primeiro aparece aqui, e o que chegou depois espera.
  def travar = anteriores.select { |turno| turno.acao_aberta? || recusada?(turno) }.sort_by(&:id).each(&:lock!)

  # As propostas cuja antiga foi confirmada enquanto o Guia as preparava.
  def saiu = (@saiu ||= novas.select { |nova| confirmadas.any? { |turno| a_mesma_na_caixa?(turno.acao, nova) } })

  # As que pediam conserto, estavam à vista e voltaram.
  def antigas = trocas.values

  # Cada proposta e a antiga de que ela toma o lugar. Primeiro as da mesma caixa: a que sobra pode ter mudado de caixa.
  def trocas
    @trocas ||= (novas - saiu).partition { |nova| na_caixa(a_vista_pedindo_algo, nova).any? }.flatten(1).each_with_object({}) do |nova, pares|
      antiga = antiga_de(nova, a_vista_pedindo_algo - pares.values)
      pares[nova] = antiga if antiga
    end
  end

  def antiga_de(nova, livres)
    na_caixa(livres, nova).max_by(&:id) || livres.select { |turno| mesma?(turno.acao, nova) && na_caixa(esperando, nova).empty? }.max_by(&:id)
  end

  def na_caixa(turnos, nova) = turnos.select { |turno| a_mesma_na_caixa?(turno.acao, nova) }
  def esperando = anteriores.select { |turno| fila.espera_a_vez?(turno) }

  # Só as que uma proposta corrige: a que voltou igual e já tem cartão na fila não é a correção de ninguém.
  def recusadas
    @recusadas ||= anteriores.select { |turno| recusada?(turno) && (perguntam + saiu).any? { |nova| a_mesma_na_caixa?(turno.acao, nova) } }
  end

  def recusada?(turno) = turno.acao_estado == ::Autonomia::Guide::Turno::ACAO_CANCELADA && pede_algo?(turno.acao) && !turno.corrigida?

  def a_vista_pedindo_algo
    anteriores.select { |turno| turno.acao_estado.nil? && pede_algo?(turno.acao) && !fila.espera_a_vez?(turno) }
  end

  # As que esperavam atrás das antigas e não voltaram: entram na fila desta proposta.
  def levadas
    antigas.flat_map { |antiga| fila.proximas(antiga) }.reject { |acao| voltaram.key?(turno_de(acao)) }
  end

  # A que já foi fica por último: ela não pergunta, e na frente seguraria as outras.
  def montar
    ::Autonomia::Guide::FilaDeAcoes.montar([*perguntam, *levadas.map(&:with_indifferent_access)],
                                           saiu.map { |nova| nova.merge(JA_FOI => true) })
  end

  def perguntam = (@perguntam ||= (novas - saiu).reject { |nova| ja_na_fila?(nova) })

  # As que esperavam e voltaram, com a proposta de cada uma: as iguais de fato, ou uma só que pedia algo e voltou completa. Outra
  # campanha de mesmo nome fica, e a proposta que corrige a que estava à vista não é também a completa da que esperava.
  def voltaram
    @voltaram ||= perguntam.each_with_object(iguais) do |nova, pares|
      next if trocas.key?(nova) || pares.value?(nova)

      completa = na_caixa(esperando - pares.keys, nova).find { |turno| pede_algo?(turno.acao) }
      pares[completa] = nova if completa
    end
  end

  def iguais
    esperando.index_with { |turno| perguntam.find { |nova| igual?(nova, turno.acao) } }.compact
  end

  # A fila da que já foi, ou que a tela recusou, segue onde está: o que voltou igual já tem cartão lá.
  def ja_na_fila?(nova)
    filas = (confirmadas + anteriores.select { |turno| recusada?(turno) }).map(&:da_pergunta)
    (anteriores - antigas).any? { |turno| turno.acao_estado.nil? && filas.include?(turno.da_pergunta) && igual?(turno.acao, nova) }
  end

  # A primeira mora no turno da pergunta: se ela esperava, o turno que era dela sai, como o da que voltou nesta proposta.
  def tirar(acao)
    antigas.each { |antiga| sair(antiga, CORRIGIDA => @turno.pedido_id) }
    sair(turno_de(acao), CHAVE => @turno.pedido_id) if acao['pedido_id'] && turno_de(acao)
    voltaram.each { |turno, nova| sair(turno, destino_da(turno, nova, acao)) }
  end

  def sair(turno, destino)
    turno.update!(acao_estado: ::Autonomia::Guide::Turno::ACAO_CANCELADA, diagnostico: turno.diagnostico.to_h.merge(destino))
  end

  # A que voltou completa não é o mesmo pedido: o toque na antiga leva à nova, sem executar.
  def destino_da(turno, nova, acao)
    proxima = Array(acao.dig('fila', 'proximas')).find { |outra| igual?(outra, nova) } unless igual?(acao, nova)
    pedido = proxima ? proxima['pedido_id'] : @turno.pedido_id
    { CHAVE => pedido, CORRIGIDA => (pedido unless igual?(turno.acao, nova)) }.compact
  end

  def turno_de(acao) = anteriores.find { |turno| turno.pedido_id == acao['pedido_id'] }

  # O que saiu com um acesso que a pessoa perdeu não volta para a tela dela.
  def anteriores
    @anteriores ||= begin
      acesso = ::Autonomia::Guide::AcessoDoTurno.de(@turno.conversa.account, @turno.conversa.user)
      @turno.conversa.turnos.where.not(acao: nil).where.not(id: @turno.id).reject { |turno| acesso.esconde?(turno) }
    end
  end

  def fila = (@fila ||= ::Autonomia::Guide::FilaDeAcoes.new(anteriores))
  def novas = (@novas ||= [@acao, *Array(@acao.dig('fila', 'proximas'))].map { |nova| nova.except('fila') })

  # As que a pessoa confirmou depois de pedir a correção. Só as que criam ou mandam: mudar de novo o mesmo registro não faz
  # nada duas vezes.
  def confirmadas
    @confirmadas ||= anteriores.select do |turno|
      [::Autonomia::Guide::Turno::ACAO_COMECOU, ::Autonomia::Guide::Turno::ACAO_FEITA].include?(turno.acao_estado) &&
        turno.acao['nome'].start_with?('POST ') && confirmada_agora?(turno)
    end
  end

  def confirmada_agora?(turno)
    comecou = turno.diagnostico.to_h[::Autonomia::Guide::ConferenciaDaAcao::COMECOU_EM]
    comecou.present? && Time.zone.parse(comecou) > @turno.created_at
  end

  def pede_algo?(acao) = acao.dig('descricao', 'conserto').present?
  def mesma?(antiga, nova) = qual(antiga).present? && qual(antiga) == qual(nova)
  def a_mesma_na_caixa?(antiga, nova) = mesma?(antiga, nova) && caixa(antiga) == caixa(nova)

  # A frase é do modelo e muda de uma pergunta para outra: o que vale é o que vai no pedido.
  def igual?(uma, outra) = o_pedido(uma) == o_pedido(outra)

  def o_pedido(acao)
    [acao['nome'].to_s, acao.dig('dados', 'caminho').to_h.to_h { |campo, valor| [campo.to_s, valor.to_s] }, acao.dig('dados', 'corpo').to_h.as_json]
  end

  # Qual ação é, como na tela (`qualAcao`): o registro diz qual é a campanha; a nova, sem ele, é o nome.
  def qual(acao)
    alvo = acao.dig('dados', 'caminho', 'id').presence || campos(acao)['title'].presence
    [acao['nome'], alvo.to_s] if alvo
  end

  def caixa(acao) = campos(acao)['inbox_id'].to_s

  def campos(acao)
    corpo = acao.dig('dados', 'corpo').to_h
    corpo['campaign'].is_a?(Hash) ? corpo['campaign'] : corpo
  end
end
