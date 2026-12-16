# DEPOIS DE EMITIR (#3967): a Akad gera o PDF da apólice em minutos e o dos boletos depois, sem avisar. Cada chamada de `conferir`
# faz uma passada:
# 1. A emissão que a Akad não confirmou é procurada pelo identificador da cotação. Achou a apólice: vale como emitida. Não achou:
#    continua como está. A trava da emissão nunca é solta aqui.
# 2. Na emitida, o que já tem PDF e ainda não saiu vai para a conversa (`EntregaDosDocumentos`).
# 3. Passou `PRAZO` e ainda falta alguma coisa: uma nota à equipe, uma vez.
#
# A falha da Akad não fala com ninguém: a próxima passada tenta de novo, e a nota do `PRAZO` cobre a que não volta.
class Autonomia::Agents::Tools::Native::SeguroGarantia::Acompanhamento
  SeguroGarantia = Autonomia::Agents::Tools::Native::SeguroGarantia
  Registro = Autonomia::Agents::EmissaoDeGarantia
  Cliente = Autonomia::Seguradoras::Akad::Cliente
  PRAZO = 24.hours

  def initialize(emissao)
    @emissao = emissao
    @conversa = emissao.conversation
    @agente = emissao.cotacao&.agent
  end

  def conferir
    return if @conversa.nil? || @emissao.concluida_em

    consultar if acesso_conferido?
    avisar_a_equipe if @emissao.concluida_em.nil? && @emissao.tentada_em < PRAZO.ago
  end

  private

  # Sem o agente (apagado) ou com o acesso recusado não há como consultar: só a nota do `PRAZO` sai.
  def acesso_conferido?
    @agente&.acesso_da_seguradora&.ok?
  end

  def consultar
    confirmar if @emissao.sem_confirmacao?(SeguroGarantia::Emissao::EM_CURSO)
    SeguroGarantia::EntregaDosDocumentos.new(emissao: @emissao, agente: @agente, cliente: cliente).entregar if @emissao.estado == Registro::EMITIDA
  rescue Autonomia::Seguradoras::Akad::Erro => e
    Rails.logger.warn("[autonomia][seguro_garantia] acompanhamento_falhou emissao=#{@emissao.id} codigo=#{e.codigo}")
  end

  # Um UPDATE condicionado ao estado: a emissão que respondeu nesse meio-tempo não é sobrescrita.
  def confirmar
    proposta = @emissao.proposta
    certificado = cliente.certificado_da_cotacao(proposta['identificador'], operacao: proposta['operacao'], dia: @emissao.tentada_em.to_date)
    return if certificado.nil?

    Registro.where(id: @emissao.id, estado: [Registro::EMITINDO, Registro::INCERTA])
            .update_all(estado: Registro::EMITIDA, certificado: certificado, erro: nil, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    @emissao.reload
  end

  # `avisada_em` é gravado antes da nota: duas passadas ao mesmo tempo não a repetem.
  def avisar_a_equipe
    return unless Registro.where(id: @emissao.id, avisada_em: nil).update_all(avisada_em: Time.current) == 1 # rubocop:disable Rails/SkipsModelValidations

    if @emissao.estado == Registro::EMITIDA
      nota('documentos_nao_sairam', certificado: @emissao.certificado)
    else
      nota('emissao_sem_confirmacao', numero: @emissao.proposta['numero'])
    end
  end

  def nota(falha, **dados)
    SeguroGarantia::FalhasDaGarantia.nota(@conversa, falha, @emissao.id, **dados)
  end

  def cliente
    @cliente ||= Cliente.do_acesso(@agente.acesso_da_seguradora)
  end
end
