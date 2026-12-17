# DEPOIS DE EMITIR (#3967): a Akad gera o PDF da apólice em minutos e o dos boletos depois, sem avisar. Cada chamada de `conferir`
# faz uma passada:
# 1. A emissão que a Akad não confirmou é procurada pelo identificador da cotação. Achou a apólice: vale como emitida. Não achou:
#    continua como está. A trava da emissão nunca é solta aqui.
# 2. Na emitida, o que já tem PDF e ainda não saiu vai para a conversa (`EntregaDosDocumentos`).
# 3. Passou `PRAZO` e ainda falta alguma coisa: um aviso à equipe, uma vez (`AvisoAEquipe`).
#
# A falha da Akad não fala com ninguém: a próxima passada tenta de novo, e a nota do `PRAZO` cobre a que não volta. Qualquer outro erro
# sobe, depois da nota.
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
  ensure
    avisar_a_equipe if @conversa && @emissao.concluida_em.nil? && @emissao.tentada_em < PRAZO.ago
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
    certificado = procurar(proposta)
    return if certificado.nil?

    Registro.where(id: @emissao.id, estado: [Registro::EMITINDO, Registro::INCERTA])
            .update_all(estado: Registro::EMITIDA, certificado: certificado, erro: nil, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    @emissao.reload
  end

  # Primeiro no dia da emissão. Quem aceitou dias depois de cotar pode estar na lista pelo dia da cotação.
  def procurar(proposta)
    emitida_em = @emissao.tentada_em.to_date
    cotada_em = @emissao.cotacao.created_at.to_date
    [emitida_em, cotada_em].uniq.each do |desde|
      certificado = cliente.certificado_da_cotacao(proposta['identificador'], operacao: proposta['operacao'], desde: desde, ate: emitida_em)
      return certificado if certificado
    end
    nil
  end

  # `avisada_em` só depois de a nota existir: se ela falhar, a próxima passada tenta de novo. A nota não se repete (`NotaNaHora`).
  def avisar_a_equipe
    return if @emissao.avisada_em

    feita = if @emissao.estado == Registro::EMITIDA
              avisar('documentos_nao_sairam', certificado: @emissao.certificado)
            else
              avisar('emissao_sem_confirmacao', numero: @emissao.proposta['numero'])
            end
    @emissao.update!(avisada_em: Time.current) if feita
  end

  def avisar(falha, **dados)
    SeguroGarantia::AvisoAEquipe.avisar(@conversa, falha, @emissao.id, **dados)
  end

  def cliente
    @cliente ||= Cliente.do_acesso(@agente.acesso_da_seguradora)
  end
end
