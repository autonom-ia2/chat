# GRAVA O PLANO DE UM AGENTE NA CONTA (#3719, decisão 1). Um caminho só para quem começa um plano: a contratação de um
# modelo, a liberação marcada pelo super admin, a tarefa das contas atuais e, no PR 3, a oferta do Agente de Cotação.
#
# Conta que ainda não tem plano daquele agente: a linha nasce com o preço, a moeda e os dias de `preco` (o da
# instalação, se ninguém disser outro), a liberação e a origem. Conta que já tem: nada do que foi gravado muda; só o
# começo dos dias grátis, se ainda estava vazio (o plano liberado antes de o agente existir), recebe a data agora.
# Dois pedidos ao mesmo tempo dão uma linha só (índice único de conta e agente).
module Autonomia::PlanosDeAgente
  module_function

  # -> o plano da conta para o agente, novo ou o que já existia (`previously_new_record?` diz qual).
  def comecar!(account:, agente:, origem:, gratis_desde:, liberado: false, preco: Autonomia::PrecosDosAgentes.de(agente)) # rubocop:disable Metrics/ParameterLists
    plano = Autonomia::PlanoDeAgente.create_or_find_by!(account_id: account.id, agente: agente.to_s) do |novo|
      novo.assign_attributes(preco_mensal_centavos: preco.preco_mensal_centavos, moeda: preco.moeda,
                             dias_gratis: preco.dias_gratis, gratis_desde: gratis_desde, liberado: liberado, origem: origem)
    end
    plano.update!(gratis_desde: gratis_desde) if plano.gratis_desde.nil? && gratis_desde.present?
    plano
  end
end
