# O rastro de uma consulta feita durante a ligação, numa lista do meta dela: a da base (#3630, Voz::Ferramentas) e a do
# histórico do cliente (#3824, Tools::Native::ConsultarHistorico). Acrescenta no banco, sem ler o meta: só a chave da
# lista muda, e o que outro processo grava na ligação ao mesmo tempo (o combinado, a espera, a passagem) fica. Passando
# de `maximo`, as novas ficam só no log. Espera o lock da ligação até ESPERA_DO_LOCK: o fim, a espera e a passagem
# gravam sob `with_lock`, e a fala não pode ficar parada por isso.
module Autonomia::Agents::Voz::RastroNaLigacao
  ESPERA_DO_LOCK = '300ms'.freeze

  module_function

  def anotar(call, chave, item, maximo:)
    return if call.nil?

    lista = "COALESCE(meta -> '#{chave}', '[]'::jsonb)"
    novo = "jsonb_set(COALESCE(meta, '{}'::jsonb), '{#{chave}}', #{lista} || jsonb_build_array(?::jsonb))"
    escopo = call.class.where(id: call.id).where("jsonb_array_length(#{lista}) < ?", maximo)
    call.class.transaction do
      call.class.connection.execute("SET LOCAL lock_timeout = '#{ESPERA_DO_LOCK}'")
      escopo.update_all(["meta = #{novo}", item.to_json]) # rubocop:disable Rails/SkipsModelValidations
    end
  end
end
