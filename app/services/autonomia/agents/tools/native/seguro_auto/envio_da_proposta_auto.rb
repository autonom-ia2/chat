# O CONVERT DA PROPOSTA DO SEGURO AUTO JUSTOS (#3273, T14): o passo que não se desfaz. A Justos não cancela nem consulta
# proposta pela API, e não há chave de idempotência do lado dela: um segundo convert pode virar uma segunda proposta.
# Por isso o convert sai no máximo uma vez por cotação, protegido por um MARCADOR commitado antes da chamada (contrato
# T14 do ledger, T10 correção 3).
#
# TRÊS PASSOS, nenhum com rede dentro de transação (R-P20):
# 1. Lock curto numa cópia lida do banco (D4-31): relê a proposta (outra chamada pode ter gerado ou marcado), confere que
#    a gravação do plano ainda é a do PUT feito antes do lock (`Gravacao.gravar!`, R-C4; outra gravação no meio é
#    indisponível, sem convert) e grava o marcador `{ chave, estado: 'enviando', tentada_em }`. O lock termina e o
#    marcador fica commitado. A espera pelo lock que passa do tempo do banco vira `:em_andamento` (nada saiu ainda).
# 2. O convert, fora de transação.
# 3. O resultado: 2xx grava a proposta gerada (sem link; o link vem depois, e a falha dele não perde a proposta). Falha
#    em que a Justos respondeu que NÃO aceitou (4xx, acesso recusado, carro modificado) tira o marcador. Qualquer outra
#    (rede, tempo de leitura, 5xx, token do parceiro fora) deixa o marcador: a proposta pode ter saído, e a chamada
#    seguinte vira `proposta_auto_incerta` sem convert.
#
# Enquanto o marcador está lá, ninguém mais escreve na `proposta` desta cotação (toda chamada o vê no passo 1 e para):
# os passos 3 gravam sem lock, numa cópia lida do banco. Não registra recusa nem monta texto ao modelo: devolve o
# `Resultado` e a ferramenta decide.
class Autonomia::Agents::Tools::Native::SeguroAuto::EnvioDaPropostaAuto
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  Justos = Autonomia::Seguradoras::Justos
  # O `SELECT … FOR UPDATE` do lock que passou do `statement_timeout` (ou do `lock_timeout`) do banco.
  ESPERA_DO_LOCK = [ActiveRecord::QueryCanceled, ActiveRecord::LockWaitTimeout].freeze
  # As falhas do convert em que a proposta certamente não saiu: o marcador sai.
  NAO_SAIU = [Justos::Codigos::PEDIDO_INVALIDO, *SeguroAuto::FalhasDoAuto::SEM_PROPOSTA].freeze

  # `estado`: `:gerada` (a cópia com a proposta em `cotacao`), `:ja_tinha` (outra chamada gerou ou marcou antes:
  # `com_proposta` é a cotação com a proposta deste carro), `:gravacao_mudou`, `:em_andamento` ou `:falhou` (`erro` é o
  # do convert).
  Resultado = Struct.new(:estado, :cotacao, :com_proposta, :erro, keyword_init: true)

  def initialize(cliente:)
    @cliente = cliente
  end

  # `gravada`: a cópia devolvida pelo `Gravacao.gravar!` desta chamada; `proposta`: a `SeguroAuto::Proposta` conferida.
  def enviar(gravada, proposta)
    marcado = marcar(gravada, proposta)
    return marcado if marcado

    erro = converter(proposta.corpo)
    erro ? falhou(gravada, erro) : gerada(gravada, proposta)
  end

  # O link do app guardado na proposta gerada (sem lock: só a chamada com a proposta gerada chega aqui). -> a cópia.
  def guardar_link(cotacao, link)
    lida = Autonomia::Agents::CotacaoDeAuto.find(cotacao.id)
    lida.update!(proposta: lida.proposta.to_h.merge('link' => link))
    lida
  end

  private

  # -> nil com o marcador gravado, ou o `Resultado` que impede o convert.
  def marcar(gravada, proposta)
    travada = Autonomia::Agents::CotacaoDeAuto.find(gravada.id)
    resultado = nil
    travada.with_lock { resultado = conferir_e_marcar(travada, gravada, proposta) }
    resultado
  rescue *ESPERA_DO_LOCK
    Resultado.new(estado: :em_andamento)
  end

  def conferir_e_marcar(travada, gravada, proposta)
    com_proposta = SeguroAuto::PropostaNoMesmoCarro.da(travada)
    return Resultado.new(estado: :ja_tinha, cotacao: travada, com_proposta: com_proposta) if com_proposta
    return Resultado.new(estado: :gravacao_mudou) unless mesma_gravacao?(travada, gravada)

    travada.update!(proposta: proposta.marcador)
    nil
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

  def gerada(gravada, proposta)
    lida = Autonomia::Agents::CotacaoDeAuto.find(gravada.id)
    lida.update!(proposta: proposta.gerada)
    Resultado.new(estado: :gerada, cotacao: lida)
  end

  def falhou(gravada, erro)
    Autonomia::Agents::CotacaoDeAuto.find(gravada.id).update!(proposta: nil) if NAO_SAIU.include?(erro.codigo)
    Resultado.new(estado: :falhou, erro: erro)
  end
end
