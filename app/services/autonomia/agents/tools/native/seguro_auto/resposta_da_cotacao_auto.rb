# A RESPOSTA DE `cotar_seguro_auto` (#3273, T12; extraída da ferramenta na correção 1): o plano inicial ao cliente, com o
# PDF (`EntregaDoPlanoAuto`, a mesma peça da escolha do plano, T13), e o resumo ao modelo (`ResumoDaCotacaoAuto`). Não
# registra recusa (as recusas são da ferramenta, por código literal); o `Justos::Cliente::Erro` sobe para a ferramenta
# tratar.
#
# REPETIÇÃO (R-P23; T11 correções 2 e 3, requisitos do T11 aprovado, T12 correção 1). O contato que veio e faltava é
# guardado antes (`FichaDaCotacaoAuto.completar_contato!`). Plano gravado firme: é ele que se entrega de novo (o PDF já
# saiu → nada; o PDF guardado vale → remarca; o PDF não existe mais → grava com PDF). Sem plano gravado (o PUT falhou)
# ou com a gravação incerta (conflito): o plano inicial, só a gravação, sem cotar de novo. Cotação que já tem proposta
# (ou o marcador do convert) nunca recebe outro PUT nem PDF novo: o efeito na Justos de regravar uma cotação convertida
# é desconhecido (contrato T13 do ledger); o cartão que ainda vale continua sendo remarcado. A proposta deste carro numa
# OUTRA cotação, ou a reservada no meio, impede o PUT sob a trava (T14 correção 2): o mesmo caminho, sem PUT nem PDF novo.
class Autonomia::Agents::Tools::Native::SeguroAuto::RespostaDaCotacaoAuto
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  Carro = Autonomia::Agents::Tools::Native::SeguroAuto::PropostaNoMesmoCarro
  # O aviso `proposta_do_carro` (T14 correção 3), pela situação da proposta que impediu o PUT: sem ele, o modelo
  # ofereceria o plano e só tropeçaria na proposta.
  INSTRUCOES_DA_PROPOSTA = {
    'ja_gerada' => 'A proposta deste carro já foi gerada, e a Justos não troca nem cancela proposta pela API: não ofereça ' \
                   'plano nem proposta. Diga ao cliente em uma frase que a equipe vai ver com ele e passe a conversa para ' \
                   'a equipe. A nota para a equipe já foi deixada.',
    'incerta' => 'A proposta deste carro pode ter saído na Justos, e a equipe confere no portal: não ofereça plano nem ' \
                 'proposta. Diga ao cliente em uma frase que a equipe vai conferir e passe a conversa para a equipe.',
    'em_curso' => 'A proposta deste carro está sendo gerada agora: não ofereça outra. Diga ao cliente em uma frase que ela ' \
                  'está saindo e espere a próxima mensagem dele.'
  }.freeze
  SITUACOES = { em_curso: 'em_curso', incerta: 'incerta', gerada: 'ja_gerada' }.freeze
  # O plano pedido pelo nome (`plano`) que esta cotação não tem: a cotação vai pelo plano de `plano_do_pdf` (o Completo,
  # ou o personalizado montado em cima dele), e o modelo diz isso.
  AVISO_PLANO = 'o plano pedido em `plano` não veio nesta cotação; ela foi pelo plano que está em `plano_do_pdf`, e o ' \
                'PDF é dele. Diga isso ao cliente e mostre os planos que vieram.'.freeze

  # Os avisos desta resposta que vão ao `ResumoDaCotacaoAuto.json` em `extra:`. Públicos para o spec dos nomes da
  # instrução tirar as chaves daqui: renomear uma chave aqui quebra aquele spec.
  def self.extra(proposta_do_carro:, aviso_plano:)
    { proposta_do_carro: proposta_do_carro, aviso_plano: aviso_plano }
  end

  # O aviso `proposta_do_carro` de uma situação (`SITUACOES`).
  def self.aviso_da_situacao(situacao)
    { situacao: situacao, instrucao: INSTRUCOES_DA_PROPOSTA.fetch(situacao) }
  end

  def initialize(cliente:, pedido:, delivery:, conversa:)
    @pedido = pedido
    @conversa = conversa
    @plano = SeguroAuto::EntregaDoPlanoAuto.new(cliente: cliente, delivery: delivery, conversa: conversa)
  end

  # A cotação acabou de ser aberta: grava o plano inicial (`Cotacao.chave_inicial`) com PDF.
  def nova(cotacao)
    responder(entregue(cotacao, chave_inicial(cotacao)))
  end

  # O mesmo pedido de novo, com a cotação ainda na validade (R6).
  def repetida(cotacao)
    cotacao = SeguroAuto::FichaDaCotacaoAuto.completar_contato!(cotacao, @pedido)
    gravado = cotacao.gravado.to_h
    chave = SeguroAuto::EntregaDoPlanoAuto.firme?(gravado) ? gravado['chave'] : chave_inicial(cotacao)
    responder(entregue(cotacao, chave, gravar: !Carro.com_proposta?(cotacao)))
  end

  private

  # A proposta deste carro (nesta cotação ou noutra) que impede o PUT sob a trava (`ReservaDaGravacao`, T14 correção 2):
  # a cotação vai como a que já tem proposta, sem PUT nem PDF novo (o cartão que ainda vale é remarcado), com o aviso
  # `proposta_do_carro` (correção 3). -> [entrega, aviso ou nil].
  def entregue(cotacao, chave, gravar: true)
    [@plano.entregar(cotacao, chave, gravar: gravar), nil]
  rescue SeguroAuto::ReservaDaGravacao::Impedida => e
    [@plano.entregar(cotacao, chave, gravar: false), aviso_da_proposta(e.com_proposta)]
  end

  # A proposta gerada pede a nota "mudança depois da proposta" (uma por cotação com proposta); a incerta já tem a dela,
  # do convert; a em curso não pede nota.
  def aviso_da_proposta(com_proposta)
    situacao = SITUACOES.fetch(Carro.situacao(com_proposta.proposta))
    Carro.avisar_equipe(conversation: @conversa, com_proposta: com_proposta) if situacao == 'ja_gerada'
    self.class.aviso_da_situacao(situacao)
  end

  def chave_inicial(cotacao)
    SeguroAuto::Cotacao.chave_inicial(cotacao, @pedido.manter_plano, @pedido.plano)
  end

  # Só quando o pedido trouxe `plano` e a cotação não o tem como pronto.
  def aviso_plano(cotacao)
    AVISO_PLANO if @pedido.plano.present? && !SeguroAuto::Cotacao.pronto_da_cotacao?(cotacao, @pedido.plano)
  end

  def responder((entrega, proposta_do_carro))
    SeguroAuto::ResumoDaCotacaoAuto.json(entrega.cotacao, pdf_vai_junto: entrega.pdf_vai_junto, ja_enviado: entrega.ja_enviado,
                                                          aviso_renovacao: @pedido.sem_apolice?,
                                                          extra: self.class.extra(proposta_do_carro: proposta_do_carro,
                                                                                  aviso_plano: aviso_plano(entrega.cotacao)))
  end
end
