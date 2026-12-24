# "Me manda a apólice" (#4146), na consulta dos seguros: marca o PDF para sair e diz ao agente o que falar dele.
#
# No texto, ele sai junto com a resposta (Operate::CartoesAntesDaFala). Na ligação, sai no WhatsApp assim que a consulta termina
# (Voz::CartoesNaLigacao), que põe na saída se saiu ou não: a agente só diz que mandou o que saiu.
module Autonomia::Agents::Tools::Native::SegurosDoCliente::PdfPedido
  MANDAR_DE_NOVO = 'mandar_de_novo'.freeze
  PDFS = ['mandar', MANDAR_DE_NOVO].freeze
  PDF_VAI_JUNTO = 'o PDF deste seguro%<bem>s vai agora, junto com a sua resposta: diga isso numa frase curta'.freeze
  # No Instagram, no Messenger, no site e no e-mail (#4147). Curto: a saída da consulta tem teto (Carteira::SegurosParaOAgente).
  PDF_NO_WHATSAPP = 'o PDF deste seguro%<bem>s vai agora ao WhatsApp do cadastro dele: diga isso, sem o número'.freeze
  PDF_NA_LIGACAO = 'é o deste seguro%<bem>s: `enviado_na_ligacao` ou `nao_enviado`, aqui, diz se ele saiu no WhatsApp dele'.freeze
  PDF_ACABOU_DE_IR = 'o PDF já foi nesta conversa há poucos minutos: diga que está logo acima'.freeze
  PDF_ACABOU_DE_IR_NO_WHATSAPP = 'o PDF já foi para o WhatsApp do cadastro dele há poucos minutos: diga isso'.freeze
  SE_NAO_CHEGOU = '. Se ele já disse que não chegou, consulte de novo com `pdf` "mandar_de_novo"'.freeze
  PDF_JA_FOI = (PDF_ACABOU_DE_IR + SE_NAO_CHEGOU).freeze
  PDF_JA_FOI_NO_WHATSAPP = (PDF_ACABOU_DE_IR_NO_WHATSAPP + SE_NAO_CHEGOU).freeze
  PDF_NO_TESTE = 'neste teste o arquivo não sai: diga que manda o PDF, como diria ao cliente no WhatsApp'.freeze

  private

  def pediu_o_pdf? = params['pdf'].present?

  # -> o que o agente diz.
  def o_pdf(seguros)
    apolice = seguros.pdf
    return apolice if apolice.is_a?(String)

    entrega = Autonomia::Agents::Tools::Native::SegurosDoCliente::EntregaDaApolice
    de_novo = params['pdf'] == MANDAR_DE_NOVO && (pedido_escrito || true)
    destino = entrega.onde(apolice, conversa)
    return Carteira::SegurosParaOAgente::PDF_COM_A_EQUIPE if destino.nil?
    return ja_foi(entrega, de_novo) if entrega.enviada_ha_pouco?(conversa, apolice, de_novo: de_novo, destino: destino)

    cartao = entrega.cartao(apolice, de_novo: de_novo)
    delivery.na_ligacao? ? na_ligacao(apolice, cartao) : junto_da_resposta(apolice, cartao, entrega)
  end

  # Quem já pediu o reenvio não ouve de novo como pedir.
  def ja_foi(entrega, de_novo)
    return de_novo ? PDF_ACABOU_DE_IR : PDF_JA_FOI if entrega.vai_nesta_conversa?(conversa)

    de_novo ? PDF_ACABOU_DE_IR_NO_WHATSAPP : PDF_JA_FOI_NO_WHATSAPP
  end

  # O id da mensagem mais nova do cliente que este turno leu. Na ligação ele pede falando.
  def pedido_escrito
    return if delivery.na_ligacao?

    conversa.messages.incoming.where(id: [delivery.origin_message_id, *delivery.lidas_no_turno, *delivery.janela]).maximum(:id)
  end

  def junto_da_resposta(apolice, cartao, entrega)
    delivery.marcar_cartao(cartao) unless entrega.marcada?(delivery, apolice)
    ja_lida(apolice, Carteira::Coberturas::PDF)
    deste_seguro(entrega.vai_nesta_conversa?(conversa) ? PDF_VAI_JUNTO : PDF_NO_WHATSAPP, apolice)
  end

  # A ligação inteira é um turno só, e o mesmo cartão não sai duas vezes nela: quem diz de novo que não chegou fica com a equipe. A
  # volta que estava prometida cala pelo PDF que saiu (EventoDaCobertura#respondida?).
  def na_ligacao(apolice, cartao)
    este = cartao.slice('tipo', 'chave')
    return Carteira::SegurosParaOAgente::PDF_COM_A_EQUIPE if delivery.cartoes.any? { |outro| outro.slice('tipo', 'chave') == este }

    delivery.marcar_cartao(cartao)
    deste_seguro(PDF_NA_LIGACAO, apolice)
  end

  def deste_seguro(texto, apolice)
    bem = Carteira::BemSemPlaca.new(apolice).texto&.truncate(Carteira::SegurosParaOAgente::BEM_MAXIMO)
    format(texto, bem: (" (#{bem})" if bem))
  end
end
