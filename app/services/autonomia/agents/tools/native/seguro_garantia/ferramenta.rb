# O que as três ferramentas do Seguro Garantia têm em comum (#3967): a conversa, o turno que já foi superado, o cliente da Akad, o
# fuso da conta e a nota à equipe. Incluído na instância de cada uma.
module Autonomia::Agents::Tools::Native::SeguroGarantia::Ferramenta
  SeguroGarantia = Autonomia::Agents::Tools::Native::SeguroGarantia
  TURNO_SUPERADO = 'O cliente escreveu de novo enquanto isto rodava. Nada foi feito. Não responda por este turno.'.freeze

  private

  def conversa
    delivery.try(:conversation)
  end

  # O turno que já não vai responder não chama a seguradora (cópia de `CotarSeguroAuto#turno_superado?`).
  def turno_superado?
    mensagem = delivery.origin_message_id
    return false if mensagem.blank?

    delivery.leitura&.ler_agora
    ::Autonomia::Agents::Operate::ReplyJob.turno_superado?(Conversation.find(conversa.id), mensagem, agent, lidas: delivery.lidas_no_turno)
  end

  def cliente
    @cliente ||= Autonomia::Seguradoras::Akad::Cliente.do_acesso(agent.acesso_da_seguradora)
  end

  def empresa(cnpj)
    @empresa ||= SeguroGarantia::EmpresaDaGarantia.new(cliente: cliente, acesso: agent.acesso_da_seguradora, cnpj: cnpj)
  end

  def fuso
    @fuso ||= Crm::Timezone::Resolver.new(account: account).zone_or_default
  end

  def nota(falha, assunto = self.class.slug, **dados)
    SeguroGarantia::FalhasDaGarantia.nota(conversa, falha, assunto, **dados)
  end

  # O motivo da recusa é da equipe, nunca do modelo.
  def nota_da_empresa(conferida)
    falha = conferida.balanco_ajuda? ? 'empresa_pede_balanco' : "empresa_#{conferida.situacao}"
    nota(falha, conferida.dados['cnpj'], empresa: conferida.dados['nome'], cnpj: conferida.dados['cnpj'])
  end

  def falhou(erro)
    SeguroGarantia::FalhasDaGarantia.tratar(erro, acao: self.class.slug, agent: agent, conversation: conversa)
  end
end
