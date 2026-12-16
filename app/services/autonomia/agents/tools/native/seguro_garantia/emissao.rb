# A EMISSÃO DO SEGURO GARANTIA (#3967): o passo que não se desfaz. Emitir cria a apólice e a dívida do boleto, e a Akad não
# documenta cancelamento. Por isso cada garantia é emitida no máximo uma vez na conta.
#
# A TRAVA é do banco: o índice único parcial de `autonomia_cotacoes_de_garantia` só deixa UMA cotação da mesma garantia
# (`chave_da_garantia`) ter `emissao_estado`. Cada mudança de estado é um UPDATE que só vale se a linha ainda está no estado
# anterior E com a `tentativa` desta chamada. Nenhuma rede roda dentro de transação.
#
# AS ETAPAS:
# 1. Confere sem chamar a Akad: validade, pendência e parcelas.
# 2. `preparando`: toma a vez. Outra chamada da mesma garantia, nesta cotação ou noutra, para aqui.
# 3. A proposta, que ainda não contrata nada. Preço diferente do que o cliente aceitou, pendência ou erro: devolve a vez.
# 4. `emitindo`, e só então o pedido de emissão, uma vez.
# 5. Certificado: `emitida`. Recusa clara da Akad: devolve a vez. Qualquer dúvida: `incerta`, e fica assim até a equipe conferir.
#
# SE O PROCESSO MORRER: em `preparando`, nada foi emitido, e passado `EM_CURSO` a vez é retomada. Em `emitindo`, pode ter
# emitido, e passado `EM_CURSO` vale como incerta. `EM_CURSO` cobre o pior caso de uma etapa: login (12 s), chamada, outro
# login e a repetição da proposta, cerca de 72 s; a emissão, cerca de 76 s.
#
# Não monta texto: devolve o `Resultado`, e a ferramenta decide o que dizer.
class Autonomia::Agents::Tools::Native::SeguroGarantia::Emissao
  Cotacao = Autonomia::Agents::CotacaoDeGarantia
  Akad = Autonomia::Seguradoras::Akad
  EM_CURSO = 3.minutes

  # `estado`: `:emitida`, `:ja_emitida`, `:em_andamento`, `:em_conferencia`, `:vencida`, `:pendente`, `:parcelas_invalidas`,
  # `:preco_mudou` ou `:recusada` (`erro`: o `Akad::Erro`). `cotacao`: a que tem a emissão (pode ser outra da mesma garantia).
  Resultado = Struct.new(:estado, :cotacao, :erro, keyword_init: true)

  def initialize(cotacao:, cliente:)
    @cotacao = cotacao
    @cliente = cliente
    @tentativa = SecureRandom.uuid
  end

  # `parcelas`: em quantas vezes. `email`: quem a Akad avisa.
  def emitir(parcelas:, email:)
    raise ArgumentError, 'a emissão roda fora de transação' if ActiveRecord::Base.connection.current_transaction.joinable?

    impedida = com_emissao || impedimento(parcelas) || tomar_a_vez(parcelas) || propor(email)
    return impedida if impedida
    return resultado(:em_andamento) unless mudar(Cotacao::PREPARANDO, Cotacao::EMITINDO)

    contratar(parcelas)
  end

  private

  # A garantia que já tem emissão (nesta cotação ou noutra) responde antes da validade: emitida ontem, a cotação já venceu.
  def com_emissao
    liberar_abandonadas
    outra = da_mesma_garantia.where.not(emissao_estado: nil).first
    outra && Resultado.new(estado: situacao(outra), cotacao: outra)
  end

  def impedimento(parcelas)
    return resultado(:vencida) if @cotacao.vencida?
    return resultado(:pendente) if @cotacao.cotacao['pendente']

    resultado(:parcelas_invalidas) unless @cotacao.parcela?(parcelas)
  end

  # -> nil com a vez tomada. A transação própria deixa o erro do índice único sem derrubar a de fora (a dos specs).
  def tomar_a_vez(parcelas)
    tomou = Cotacao.transaction(requires_new: true) do
      gravar(Cotacao.where(id: @cotacao.id, emissao_estado: nil), Cotacao::PREPARANDO,
             { 'tentativa' => @tentativa, 'parcelas' => parcelas })
    end
    tomou == 1 ? nil : perdeu_a_vez
  rescue ActiveRecord::RecordNotUnique
    perdeu_a_vez
  end

  # Outra chamada passou na frente; se ela já devolveu a vez, o cliente tenta de novo.
  def perdeu_a_vez
    com_emissao || resultado(:em_andamento)
  end

  def propor(email)
    proposta = @cliente.propor(@cotacao.para_emitir, email: email)
    return if !proposta['pendente'] && proposta['preco'] == @cotacao.cotacao['preco']

    devolver_a_vez(Cotacao::PREPARANDO)
    resultado(proposta['pendente'] ? :pendente : :preco_mudou)
  rescue Akad::Erro => e
    devolver_a_vez(Cotacao::PREPARANDO)
    resultado(:recusada, e)
  end

  # Só o erro da Akad é tratado. Qualquer outro sobe com a linha em `emitindo`, que depois vale como incerta.
  def contratar(parcelas)
    registrar(@cliente.emitir(@cotacao.para_emitir, parcelas: parcelas))
  rescue Akad::Erro => e
    if e.pode_ter_feito? || e.codigo == Akad::Codigos::JA_EMITIDA
      mudar(Cotacao::EMITINDO, Cotacao::INCERTA)
      return resultado(:em_conferencia, e)
    end

    devolver_a_vez(Cotacao::EMITINDO)
    resultado(:recusada, e)
  end

  # O banco que falha depois de a Akad emitir não apaga o que ela fez: o certificado vai ao log para a equipe achar, e a linha
  # fica em `emitindo`.
  def registrar(certificado)
    gravou = mudar(Cotacao::EMITINDO, Cotacao::EMITIDA, 'certificado' => certificado)
    return resultado(:emitida) if gravou

    sem_registro(certificado, 'estado_mudou')
  rescue ActiveRecord::ActiveRecordError => e
    sem_registro(certificado, e.class)
  end

  def sem_registro(certificado, motivo)
    Rails.logger.error("[autonomia][seguro_garantia] emitida_sem_registro conv=#{@cotacao.conversation_id} cotacao=#{@cotacao.id} " \
                       "certificado=#{certificado} motivo=#{motivo}")
    resultado(:em_conferencia)
  end

  # -> a linha mudou? Só muda a que está no estado `atual` com a tentativa desta chamada.
  def mudar(atual, novo, dados = {})
    gravar(minha(atual), novo, @cotacao.reload.emissao.merge(dados)) == 1
  end

  def devolver_a_vez(atual)
    gravar(minha(atual), nil, {})
  end

  def minha(estado)
    Cotacao.where(id: @cotacao.id, emissao_estado: estado).where("emissao ->> 'tentativa' = ?", @tentativa)
  end

  def liberar_abandonadas
    gravar(da_mesma_garantia.where(emissao_estado: Cotacao::PREPARANDO, emissao_em: ...EM_CURSO.ago), nil, {})
  end

  def da_mesma_garantia
    Cotacao.where(account_id: @cotacao.account_id, chave_da_garantia: @cotacao.chave_da_garantia)
  end

  # Um UPDATE só, condicionado ao que a linha é agora: é o que impede duas chamadas de mudarem a mesma linha. -> quantas mudou.
  def gravar(linhas, novo, emissao)
    agora = Time.current
    linhas.update_all(emissao_estado: novo, emissao_em: novo && agora, emissao: emissao, updated_at: agora) # rubocop:disable Rails/SkipsModelValidations
  end

  def situacao(cotacao)
    return :ja_emitida if cotacao.emissao_estado == Cotacao::EMITIDA
    return :em_conferencia if cotacao.emissao_estado == Cotacao::INCERTA

    cotacao.emissao_em > EM_CURSO.ago ? :em_andamento : :em_conferencia
  end

  def resultado(estado, erro = nil)
    Resultado.new(estado: estado, cotacao: @cotacao.reload, erro: erro)
  end
end
