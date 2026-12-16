# AS CHAVES do seguro garantia (#3967), HMAC como as do Seguro Auto (`SeguroAuto::Chaves.hmac`): o mesmo pedido na mesma conversa
# não cota de novo, e a mesma garantia na conta não é emitida duas vezes, nem por outra conversa.
module Autonomia::Agents::Tools::Native::SeguroGarantia::ChavesDaGarantia
  Chaves = Autonomia::Agents::Tools::Native::SeguroAuto::Chaves
  DOMINIO_DO_PEDIDO = 'seguro_garantia/pedido'.freeze
  DOMINIO_DA_GARANTIA = 'seguro_garantia/garantia'.freeze

  module_function

  def do_pedido(conversation_id, pedido)
    Chaves.hmac(DOMINIO_DO_PEDIDO, { 'conversa' => conversation_id, 'pedido' => pedido.canonico })
  end

  def da_garantia(pedido)
    Chaves.hmac(DOMINIO_DA_GARANTIA, pedido.identidade)
  end
end
