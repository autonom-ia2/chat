# A EMISSÃO DO SEGURO GARANTIA (#3967): o passo que não se desfaz. Emitir cria a apólice e a dívida do boleto, e a Akad só
# cancela por e-mail, com análise. Por isso cada garantia é emitida no máximo uma vez na conta.
#
# A TRAVA é do banco: `autonomia_emissoes_de_garantia` tem uma linha por garantia (`chave_da_garantia`) na conta. Quem insere a
# linha tem a vez; devolver a vez é apagá-la. Cada mudança de estado é um UPDATE que só vale se a linha ainda está no estado
# anterior E com a `tentativa` desta chamada. Nenhuma rede roda dentro de transação nem segura conexão do banco.
#
# AS ETAPAS:
# 1. Confere sem chamar a Akad: validade, pendência e parcelas.
# 2. `preparando`: toma a vez. Outra chamada da mesma garantia, nesta cotação ou noutra, para aqui. Outra garantia do MESMO documento
#    também, se houver uma ainda sem confirmação: pode ser a mesma, com outro nome. Num processo judicial, também a já emitida: duas
#    garantias do mesmo processo não convivem (#4061).
# 3. A proposta, que ainda não contrata nada. Preço ou parcela diferente do que o cliente aceitou, pendência, erro ou a
#    cotação que venceu nesse meio-tempo: devolve a vez.
# 4. Pergunta a quem chamou se o cliente ainda quer (`ainda_quer`): a proposta leva segundos, e ele pode ter escrito "espere".
#    Mudou: devolve a vez.
# 5. `emitindo`, e só então o pedido de emissão, uma vez.
# 6. Certificado: `emitida`. Recusa clara da Akad: devolve a vez. Qualquer dúvida: `incerta`, e fica assim até a equipe conferir.
#
# SE O PROCESSO MORRER: em `preparando`, nada foi emitido, e passado `EM_CURSO` a vez é retomada. Em `emitindo`, pode ter
# emitido, e passado `EM_CURSO` vale como incerta. `EM_CURSO` cobre o pior caso de uma etapa: login (12 s), chamada, outro
# login e a repetição da proposta, cerca de 72 s; a emissão, cerca de 76 s.
#
# Não monta texto: devolve o `Resultado`, e a ferramenta decide o que dizer.
class Autonomia::Agents::Tools::Native::SeguroGarantia::Emissao
  SeguroGarantia = Autonomia::Agents::Tools::Native::SeguroGarantia
  Registro = Autonomia::Agents::EmissaoDeGarantia
  Akad = Autonomia::Seguradoras::Akad
  EM_CURSO = 3.minutes
  # As esperas, em segundos, entre as tentativas de guardar o que a Akad respondeu.
  ESPERAS = [0, 1, 3].freeze

  # O que a equipe usa para achar a emissão no portal da Akad, e nós, na consulta. Fica na linha porque a cotação pode sumir.
  DA_PROPOSTA = %w[numero identificador operacao].freeze
  JUDICIAIS = Akad::PedidoDeCotacao::JUDICIAIS.keys.freeze

  # `estado`: `:emitida`, `:ja_emitida`, `:de_outra_conversa`, `:irma_em_duvida`, `:cliente_mudou`, `:em_andamento`, `:em_conferencia`, `:vencida`,
  # `:pendente`, `:parcelas_invalidas`, `:preco_mudou` ou `:recusada` (`erro`: o `Akad::Erro`). `certificado`: na emitida e na
  # já emitida DESTA conversa. `cotacao`: na já emitida e na em conferência, a que foi à emissão, que pode não ser a de agora (nil se foi apagada).
  # O CNPJ e o número do edital são públicos: quem os informa noutra conversa não fica sabendo em que pé a emissão está.
  Resultado = Struct.new(:estado, :certificado, :cotacao, :erro, keyword_init: true)

  def initialize(cotacao:, cliente:)
    @cotacao = cotacao
    @cliente = cliente
    @tentativa = SecureRandom.uuid
  end

  # `parcelas`: em quantas vezes. `email`: quem a Akad avisa. `telefone`: o de quem conversa, para o segurado que não tem o dele.
  # `aceite`: o registro do "sim" do cliente, sem dado pessoal.
  # `ainda_quer`: responde se esse "sim" continua valendo.
  def emitir(parcelas:, email:, telefone:, aceite: {}, ainda_quer: -> { true })
    raise ArgumentError, 'a emissão roda fora de transação' if em_transacao?

    @aceite = aceite
    @contato = { email: email, telefone: telefone }
    @ainda_quer = ainda_quer
    impedida = ja_existente || impedimento(parcelas) || tomar_a_vez(parcelas) || propor(parcelas)
    return impedida if impedida
    return resultado(:em_andamento) unless mudar(Registro::PREPARANDO, estado: Registro::EMITINDO)

    contratar(parcelas)
  end

  private

  # A garantia que já tem emissão (desta cotação ou de outra) responde antes da validade: emitida ontem, a cotação já venceu.
  def ja_existente
    da_garantia.where(estado: Registro::PREPARANDO, tentada_em: ...EM_CURSO.ago).delete_all
    registro = da_garantia.first
    registro && da_linha(registro)
  end

  def impedimento(parcelas)
    return resultado(:vencida) if @cotacao.vencida?
    return resultado(:pendente) if @cotacao.cotacao['pendente']

    resultado(:parcelas_invalidas) unless @cotacao.parcela?(parcelas)
  end

  # -> nil com a vez tomada e nenhuma irmã em dúvida. A trava do documento faz duas garantias dele tomarem a vez uma depois da outra: sem
  # ela, nenhuma veria a outra, ainda não gravada, e as duas sairiam. A transação própria deixa o erro do índice único sem derrubar a de
  # fora (a dos specs). Outra chamada passou na frente e já devolveu a vez: o cliente tenta de novo.
  def tomar_a_vez(parcelas)
    Registro.transaction(requires_new: true) do
      travar_o_documento
      da_garantia.create!(estado: Registro::PREPARANDO, tentativa: @tentativa, tentada_em: Time.current, parcelas: parcelas,
                          conversation_id: @cotacao.conversation_id, cotacao_id: @cotacao.id,
                          proposta: @cotacao.cotacao.slice(*DA_PROPOSTA), aceite: @aceite,
                          vence_em: @cotacao.cotacao.dig('garantia', 'fim').presence)
      irma_em_duvida
    end
  rescue ActiveRecord::RecordNotUnique
    ja_existente || resultado(:em_andamento)
  end

  # Sai sozinha no fim da transação, como em `ToolRun.travar!`.
  def travar_o_documento
    documento = "#{@cotacao.account_id}:#{SeguroGarantia::ChavesDaGarantia.do_documento(@cotacao.chave_da_garantia)}"
    chave = Digest::SHA256.digest(documento)[0, 8].unpack1('q>')
    Registro.connection.execute(Registro.sanitize_sql_array(['SELECT pg_advisory_xact_lock(?)', chave]))
  end

  # Depois de tomar a vez, e só as de antes dela: de duas ao mesmo tempo, uma passa.
  def irma_em_duvida
    irmas = do_documento.where(id: ...da_garantia.pick(:id))
    irmas = irmas.where.not(estado: Registro::EMITIDA) unless JUDICIAIS.include?(@cotacao.cotacao.dig('garantia', 'modalidade'))
    irma = irmas.reject { |registro| registro.estado == Registro::PREPARANDO && !registro.em_curso?(EM_CURSO) }.first
    return if irma.nil?

    devolver_a_vez(Registro::PREPARANDO)
    resultado(irma.em_curso?(EM_CURSO) && irma.conversation_id == @cotacao.conversation_id ? :em_andamento : :irma_em_duvida)
  end

  # Pergunta antes e depois: quem assumiu a conversa pode sair dela enquanto a proposta vai.
  def propor(parcelas)
    return desistir(:cliente_mudou) unless ainda_quer?

    proposta = sem_banco { @cliente.propor(@cotacao.para_emitir, **@contato) }
    impedida = motivo_da_proposta(proposta, parcelas) || (:cliente_mudou unless ainda_quer?)
    desistir(impedida) if impedida
  rescue Akad::Erro => e
    devolver_a_vez(Registro::PREPARANDO)
    resultado(:recusada, erro: e)
  end

  # Sem o cache de consultas do job: ele devolveria, depois da proposta, o que o banco respondeu antes dela.
  def ainda_quer?
    Registro.uncached { @ainda_quer.call }
  end

  def desistir(motivo)
    devolver_a_vez(Registro::PREPARANDO)
    resultado(motivo)
  end

  def motivo_da_proposta(proposta, parcelas)
    return :pendente if proposta['pendente']
    return :preco_mudou unless proposta['preco'] == @cotacao.cotacao['preco'] && condicao(proposta, parcelas) == condicao(@cotacao.cotacao, parcelas)

    :vencida if @cotacao.vencida?
  end

  # A parcela aceita: quantas vezes, o valor de cada uma e o total.
  def condicao(origem, parcelas)
    origem['parcelas'].to_a.find { |parcela| parcela['vezes'] == parcelas }
  end

  # Só o erro da Akad é tratado. Qualquer outro sobe com a linha em `emitindo`, que depois vale como incerta.
  def contratar(parcelas)
    guardar(sem_banco { @cliente.emitir(@cotacao.para_emitir, parcelas: parcelas, **@contato) })
  rescue Akad::Erro => e
    if e.pode_ter_feito? || e.codigo == Akad::Codigos::JA_EMITIDA
      insistir { mudar(Registro::EMITINDO, estado: Registro::INCERTA, erro: e.codigo) }
      return resultado(:em_conferencia, erro: e)
    end

    insistir { devolver_a_vez(Registro::EMITINDO) }
    resultado(:recusada, erro: e)
  end

  # A apólice já existe. Se o banco não gravar, a linha fica em `emitindo`, que não emite de novo, e tem o número da proposta
  # para achar a apólice na Akad. Aceita a linha já `emitida`: a resposta do banco pode se perder depois de ele gravar.
  def guardar(certificado)
    gravou = insistir { mudar([Registro::EMITINDO, Registro::EMITIDA], estado: Registro::EMITIDA, certificado: certificado) }
    return resultado(:emitida, certificado: certificado) if gravou

    Rails.logger.error("[autonomia][seguro_garantia] emitida_sem_registro conv=#{@cotacao.conversation_id} cotacao=#{@cotacao.id}")
    resultado(:em_conferencia)
  end

  # A chamada à Akad leva até um minuto: a conexão do banco volta para o pool antes dela.
  def sem_banco
    Autonomia::Agents::Tools::ConexaoDoBanco.soltar
    yield
  end

  def em_transacao?
    conexao = ActiveRecord::Base.connection_pool.active_connection?
    conexao.present? && conexao.current_transaction.joinable?
  end

  # Depois do pedido de emissão, o banco que falha não pode virar erro para quem chamou: repete, e desiste com `false`.
  def insistir
    ESPERAS.each do |espera|
      sleep(espera)
      return yield
    rescue ActiveRecord::ActiveRecordError => e
      Rails.logger.warn("[autonomia][seguro_garantia] banco_falhou cotacao=#{@cotacao.id} #{e.class}")
    end
    false
  end

  # Um UPDATE só, condicionado ao que a linha é agora: é o que impede duas chamadas de mudarem a mesma linha. -> mudou?
  def mudar(atual, **novo)
    minha(atual).update_all(**novo, tentada_em: Time.current, updated_at: Time.current) == 1 # rubocop:disable Rails/SkipsModelValidations
  end

  def devolver_a_vez(atual)
    minha(atual).delete_all
  end

  def minha(estado)
    da_garantia.where(estado: estado, tentativa: @tentativa)
  end

  def da_garantia
    Registro.where(account_id: @cotacao.account_id, chave_da_garantia: @cotacao.chave_da_garantia)
  end

  def do_documento
    documento = SeguroGarantia::ChavesDaGarantia.do_documento(@cotacao.chave_da_garantia)
    outras = Registro.sanitize_sql_like("#{documento}#{SeguroGarantia::ChavesDaGarantia::SEPARADOR}")
    Registro.where(account_id: @cotacao.account_id).where('chave_da_garantia = ? OR chave_da_garantia LIKE ?', documento, "#{outras}%")
  end

  def da_linha(registro)
    return resultado(:de_outra_conversa) if registro.conversation_id != @cotacao.conversation_id
    return resultado(:em_andamento) if registro.em_curso?(EM_CURSO)
    return resultado(:em_conferencia, cotacao: registro.cotacao) unless registro.estado == Registro::EMITIDA

    resultado(:ja_emitida, certificado: registro.certificado, cotacao: registro.cotacao)
  end

  def resultado(estado, **dados)
    Resultado.new(estado: estado, **dados)
  end
end
