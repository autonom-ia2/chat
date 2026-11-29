# O CONVERT DA PROPOSTA DO SEGURO AUTO JUSTOS (#3273, T14 e correção 1): o passo que não se desfaz. A Justos não cancela
# nem consulta proposta pela API, e não há chave de idempotência do lado dela: um segundo convert pode virar uma segunda
# proposta. Por isso o convert sai no máximo uma vez por carro na conversa, e nenhuma rede roda em transação (R-P20).
#
# AS ETAPAS (quem chama faz o PUT entre a 1 e a 2):
# 1. `reservar`, sob a `TravaDaProposta` (conversa + agente, comum a todas as cotações deste agente na conversa) e com a
#    linha da cotação travada: a proposta deste carro (`PropostaNoMesmoCarro`, nesta cotação ou noutra), um PUT desta
#    cotação na rede (a reserva de gravação recente de outra chamada, `ReservaDaGravacao`, correção 2: em andamento) e,
#    sem os dois, a RESERVA `{ chave, estado: 'reservada', tentada_em }` e o e-mail e o telefone que a cotação ainda não
#    tem. Commit. O PUT desta chamada passa pela mesma trava, com a chave da reserva (é a única proposta que o deixa sair).
#    Outra chamada, nesta cotação ou noutra do mesmo carro, vê a reserva e para, sem PUT (`gerar_proposta` e `escolher`).
# 2. `enviar`, de novo sob a trava e a linha: a reserva ainda é desta chamada e a gravação é a do PUT dela (R-C4; outra
#    gravação no meio retira a reserva: indisponível, sem convert); troca para `enviando`. Commit. O convert sai fora de
#    transação.
# 3. O resultado, sem trava (enquanto a proposta está em `enviando` ninguém mais escreve nela): 2xx grava a gerada (sem
#    link; o link vem depois). A Justos respondeu que não aceitou (4xx, menos o 409; acesso recusado; carro modificado):
#    a proposta volta a nil (no `cpf_does_not_match`, o e-mail recusado também sai da ficha, correção 3). O resto (rede,
#    tempo de leitura, 5xx, 409, token do parceiro fora) é incerto: `incerta`.
#
# O 409 DO CONVERT É INCERTO (só aqui; nas outras chamadas segue pedido inválido): num convert, conflito costuma dizer
# que a cotação já foi convertida. A falha de banco ao gravar a gerada depois do 2xx deixa `enviando` e devolve
# `:gerada_sem_registro` (a proposta existe na Justos; a equipe confere). A espera pela trava que passa do tempo do banco
# é `:em_andamento`: na etapa 1 nada saiu; na 2, a reserva é retirada antes. Não registra recusa nem monta texto ao
# modelo: devolve o `Resultado` e a ferramenta decide.
class Autonomia::Agents::Tools::Native::SeguroAuto::EnvioDaPropostaAuto
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  Justos = Autonomia::Seguradoras::Justos
  Carro = Autonomia::Agents::Tools::Native::SeguroAuto::PropostaNoMesmoCarro
  # O `SELECT … FOR UPDATE`/`pg_advisory_xact_lock` que passou do `statement_timeout` (ou do `lock_timeout`) do banco.
  ESPERA_DO_LOCK = [ActiveRecord::QueryCanceled, ActiveRecord::LockWaitTimeout].freeze

  # `estado`: `:gerada` (`cotacao`: a cópia com a proposta), `:ja_tinha` (a proposta deste carro já existe ou está em
  # curso: `cotacao` é a relida, `com_proposta` a que tem a proposta), `:gravacao_mudou`, `:em_andamento`, `:falhou`
  # (`erro`: o do convert) ou `:gerada_sem_registro`.
  Resultado = Struct.new(:estado, :cotacao, :com_proposta, :erro, keyword_init: true)

  def initialize(cliente:)
    @cliente = cliente
  end

  # Etapa 1. -> nil com a reserva commitada, ou o `Resultado` que impede o PUT.
  def reservar(cotacao, proposta)
    com_trava(cotacao) { |travada| reservar_sob_trava(travada, proposta) }
  rescue *ESPERA_DO_LOCK
    Resultado.new(estado: :em_andamento)
  end

  # A reserva sai quando o PUT falhou (nada foi à Justos além dele). Sem trava: só esta chamada escreve na reserva dela.
  def retirar_reserva(cotacao, proposta)
    lida = Autonomia::Agents::CotacaoDeAuto.find(cotacao.id)
    lida.update!(proposta: nil) if minha?(lida, proposta, Carro::RESERVADA)
  end

  # Etapas 2 e 3. `gravada`: a cópia devolvida pelo `Gravacao.gravar!` desta chamada.
  def enviar(gravada, proposta)
    raise ArgumentError, 'EnvioDaPropostaAuto roda fora de transação (R-P20)' if ActiveRecord::Base.connection.current_transaction.joinable?

    impedido = marcar(gravada, proposta)
    return impedido if impedido

    erro = converter(proposta.corpo)
    erro ? falhou(gravada, erro, proposta) : gerada(gravada, proposta)
  end

  # O link do app guardado na proposta gerada (sem trava: só a chamada com a proposta gerada chega aqui). -> a cópia.
  def guardar_link(cotacao, link)
    lida = Autonomia::Agents::CotacaoDeAuto.find(cotacao.id)
    lida.update!(proposta: lida.proposta.to_h.merge('link' => link))
    lida
  end

  private

  # O bloco recebe a cotação relida com a linha travada (`FOR UPDATE`, a mesma trava do `Gravacao`).
  def com_trava(cotacao, &)
    SeguroAuto::TravaDaProposta.com_cotacao(cotacao, &)
  end

  # Um PUT desta cotação na rede agora (a reserva de gravação recente de outra chamada, correção 2): sem reserva, sem PUT.
  def reservar_sob_trava(travada, proposta)
    retirar_abandonadas(travada)
    com_proposta = Carro.da(travada)
    return Resultado.new(estado: :ja_tinha, cotacao: travada, com_proposta: com_proposta) if com_proposta
    return Resultado.new(estado: :em_andamento) if SeguroAuto::ReservaDaGravacao.ocupada?(travada)

    travada.update!(proposta: proposta.reserva, dados_pessoais: com_contato(travada.dados_pessoais.to_h, proposta.contato))
    nil
  end

  # A reserva velha deste carro (a chamada morreu antes do `enviando`; nada saiu, correção 3) sai sob a trava.
  def retirar_abandonadas(travada)
    Carro.abandonadas(travada).each { |abandonada| abandonada.update!(proposta: nil) }
  end

  # Como o `FichaDaCotacaoAuto.completar_contato!`: só os que a cotação ainda não tem; nunca troca um valor guardado.
  def com_contato(dados, contato)
    dados.merge(contato.compact_blank.reject { |campo, _valor| dados[campo].present? })
  end

  # Etapa 2. -> nil com `enviando` commitado, ou o `Resultado` que impede o convert.
  def marcar(gravada, proposta)
    com_trava(gravada) { |travada| marcar_sob_trava(travada, gravada, proposta) }
  rescue *ESPERA_DO_LOCK
    retirar_reserva(gravada, proposta)
    Resultado.new(estado: :em_andamento)
  end

  def marcar_sob_trava(travada, gravada, proposta)
    return Resultado.new(estado: :em_andamento) unless minha?(travada, proposta, Carro::RESERVADA)

    unless mesma_gravacao?(travada, gravada)
      travada.update!(proposta: nil)
      return Resultado.new(estado: :gravacao_mudou)
    end

    travada.update!(proposta: proposta.marcador)
    nil
  end

  def minha?(cotacao, proposta, estado)
    cotacao.proposta.to_h.values_at('estado', 'chave') == [estado, proposta.chave]
  end

  def mesma_gravacao?(travada, gravada)
    travada.gravado.to_h['gravacao'] == gravada.gravado.to_h['gravacao']
  end

  # -> nil quando a Justos aceitou, ou o `Justos::Cliente::Erro` do convert. Só o erro do convert é capturado.
  def converter(corpo)
    @cliente.propor(corpo)
    nil
  rescue Justos::Cliente::Erro => e
    e
  end

  # O banco que falha depois do 2xx não apaga o que a Justos fez: `enviando` fica, e a ferramenta avisa como incerta.
  def gerada(gravada, proposta)
    lida = Autonomia::Agents::CotacaoDeAuto.find(gravada.id)
    lida.update!(proposta: proposta.gerada)
    Resultado.new(estado: :gerada, cotacao: lida)
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.warn("[autonomia][seguro_auto] proposta_sem_registro conv=#{gravada.conversation_id} cotacao=#{gravada.id} #{e.class}")
    Resultado.new(estado: :gerada_sem_registro, cotacao: gravada)
  end

  def falhou(gravada, erro, proposta)
    lida = Autonomia::Agents::CotacaoDeAuto.find(gravada.id)
    nao_saiu = SeguroAuto::FalhasDoAuto.proposta_nao_saiu?(erro)
    lida.update!(proposta: nao_saiu ? nil : lida.proposta.to_h.merge('estado' => Carro::INCERTA),
                 **sem_email_recusado(lida, erro, proposta.corpo['email']))
    Resultado.new(estado: :falhou, erro: erro)
  end

  # O e-mail que a Justos diz ser de outro CPF (correção 3) sai da ficha: guardado, ele voltaria numa chamada com
  # `email: null`, e a chave da proposta gerada com o e-mail novo não seria a da repetição. Só sai se é o mesmo que foi
  # no corpo do convert: um e-mail guardado diferente do recusado continua. -> os atributos a gravar.
  def sem_email_recusado(lida, erro, recusado)
    return {} unless erro.erro_da_seguradora == SeguroAuto::FalhasDoConvert::EMAIL_DE_OUTRO_CPF

    dados = lida.dados_pessoais.to_h
    return {} unless dados['email'].to_s.strip.casecmp?(recusado.to_s.strip)

    { dados_pessoais: dados.except('email') }
  end
end
