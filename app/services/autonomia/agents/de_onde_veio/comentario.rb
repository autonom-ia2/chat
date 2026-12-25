# O post ou o anúncio que a pessoa comentou e que a levou ao privado (#4010). Lê o que o Crm::MetaAds::ComentariosIa::Conversa
# já grava em `meta_ads_comment`; vale por VALE_POR desde o privado, o mesmo prazo em que a resposta dela volta para a conversa.
#
# Só com o privado enviado: a conversa aberta para a equipe (reclamação, privado recusado) não leva a mensagem de venda. O texto
# é o do cuidado LIGADO (Crm::MetaAdsCommentCare#texto_do_privado), nunca a ficha antiga (`offer`). Onde o dono só entrega a quem
# segue, não entra: o agente entregaria sem conferir. Nem para quem só recebeu o botão desse caminho, mesmo que o dono tenha
# trocado o jeito de entregar depois. Sem esse texto não há o que dizer, e a origem é nil.
#
# O texto do comentário não vai: o agente sabe que ela comentou, não o que ela escreveu.
module Autonomia::Agents::DeOndeVeio::Comentario
  VALE_POR = Crm::MetaAds::ComentariosIa::Conversa::VOLTA
  REGRA = 'Ela comentou ali, e a empresa a chamou no privado. O que já foi dito a ela é o que está na conversa: continue ' \
          'desse ponto, sem se apresentar de novo nem repetir a mensagem. Você pode dizer que ela comentou, mas não o que ' \
          'ela escreveu.'.freeze
  # No lugar da REGRA_DO_DONO. O texto é o de hoje, e o dono pode tê-lo mudado depois do privado: o que a pessoa recebeu é o que a
  # conversa mostra, inclusive o botão, que a Meta pode ter recusado.
  REGRA_DO_DONO = 'O "texto_do_dono" é o que a empresa diz hoje a quem comenta ali e vale como informação dela: responda com ' \
                  'o que está nele, com as suas palavras, copiando preço e link como estão. Ele pode ter mudado depois do ' \
                  'privado: não diga que ela o recebeu. Se um preço ou condição dele for diferente do que a conversa mostra, ' \
                  'reconheça a diferença e diga qual vale hoje. Se só a pessoa citou outro preço ou condição, e a conversa não ' \
                  'mostra isso, diga com gentileza o que vale hoje e siga daí, sem tratar o que ela citou como possível. O ' \
                  'botão e o arquivo de que ele falar não vão na sua resposta: só diga que estão na mensagem do privado se ' \
                  'ela, na conversa, mostrar o botão, o arquivo ou o endereço. Se as suas instruções ou o seu material ' \
                  'disserem outra coisa, valem eles.'.freeze

  module_function

  def origem(conversation)
    marca = conversation.additional_attributes.to_h['meta_ads_comment']
    return unless marca.is_a?(Hash) && marca['private_reply'] == true

    quando = hora_do_privado(conversation.account_id, marca)
    return if quando.nil? || quando < VALE_POR.ago

    # Com a venda na conversa, o que a empresa vende vai no contexto dela (Venda::Contexto): aqui, só que a pessoa comentou.
    return montada(marca, quando) if Crm::MetaAds::ComentariosIa::Venda::Ativa.na_conversa(conversation)

    texto = texto_do_dono(conversation.account_id, marca)
    montada(marca, quando, texto) if texto.present?
  end

  def montada(marca, quando, texto = nil)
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
    return unless care&.no_privado? && !care.caminho_na?(marca['network'])

    care.texto_do_privado unless ::Crm::MetaAdsCommentPath.exists?(account_id: account_id, comment_id: marca['comment_id'], received_at: nil)
  end
end
