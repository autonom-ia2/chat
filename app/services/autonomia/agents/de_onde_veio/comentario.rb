# O post ou o anúncio que a pessoa comentou e que a levou ao privado (#4010). Lê o que o Crm::MetaAds::ComentariosIa::Conversa
# já grava em `meta_ads_comment`; vale por VALE_POR desde o privado, o mesmo prazo em que a resposta dela volta para a conversa.
#
# Só com o privado enviado: a conversa aberta para a equipe (reclamação, privado recusado) não leva a mensagem de venda. O texto
# é o do cuidado LIGADO (Crm::MetaAdsCommentCare#texto_do_privado), nunca a ficha antiga (`offer`). Onde o dono só entrega a quem
# segue, não entra: o agente entregaria sem conferir. Sem esse texto não há o que dizer, e a origem é nil.
#
# O texto do comentário não vai: o agente sabe que ela comentou, não o que ela escreveu.
module Autonomia::Agents::DeOndeVeio::Comentario
  VALE_POR = Crm::MetaAds::ComentariosIa::Conversa::VOLTA
  REGRA = 'Ela comentou ali, e a empresa a chamou no privado com o "texto_do_dono", que pode ter saído com outras palavras. ' \
          'Continue a conversa desse ponto, sem se apresentar de novo nem repetir a mensagem. Você pode dizer que ela ' \
          'comentou, mas não o que ela escreveu.'.freeze
  # No lugar da REGRA_DO_DONO: aqui o botão e o arquivo foram com a mensagem, e mandar procurar lá é a resposta certa.
  REGRA_DO_DONO = 'O "texto_do_dono" foi escrito pela empresa para quem comenta ali e vale como informação dela: responda com ' \
                  'o que está nele, com as suas palavras, copiando preço e link como estão. O botão e o arquivo de que ele ' \
                  'falar não vão na sua resposta: se ela procurar por eles e a mensagem do privado estiver na conversa, ' \
                  'diga que estão nela. Se as suas instruções ou o seu material disserem outra coisa, valem eles.'.freeze

  module_function

  def origem(conversation)
    marca = conversation.additional_attributes.to_h['meta_ads_comment']
    return unless marca.is_a?(Hash) && marca['private_reply'] == true

    quando = hora_do_privado(conversation.account_id, marca)
    return if quando.nil? || quando < VALE_POR.ago

    texto = texto_do_dono(conversation.account_id, marca)
    return if texto.blank?

    ::Autonomia::Agents::DeOndeVeio::Origem.new(
      tipo: marca['ad_id'].present? ? 'comentário num anúncio' : 'comentário num post',
      quando: quando, regra: REGRA, do_dono: texto, regra_do_dono: REGRA_DO_DONO
    )
  end

  # `at` é a reserva, logo antes do envio: serve quando a confirmação da Meta não foi gravada.
  def hora_do_privado(account_id, marca)
    confirmado, reservado = ::Crm::MetaAdsCommentAction.where(account_id: account_id, network: marca['network'], comment_id: marca['comment_id'],
                                                              action: 'private_reply').pick(:confirmed_at, :at)
    confirmado || reservado
  end

  def texto_do_dono(account_id, marca)
    care = ::Crm::MetaAdsCommentCare.on.find_by(account_id: account_id, id: marca['care_id'])
    care.texto_do_privado if care&.no_privado? && !care.caminho_na?(marca['network'])
  end
end
