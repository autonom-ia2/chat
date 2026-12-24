# AS CHAVES do seguro garantia (#3967), HMAC como as do Seguro Auto (`SeguroAuto::Chaves.hmac`): o mesmo pedido na mesma conversa
# não cota de novo, e a mesma garantia na conta não é emitida duas vezes, nem por outra conversa.
#
# `outra_garantia` é texto do modelo. Por isso a chave da outra garantia do mesmo documento começa com a da primeira: a emissão acha
# as irmãs pelo começo da chave, e nenhuma sai enquanto a Akad não confirmar a que está em dúvida.
module Autonomia::Agents::Tools::Native::SeguroGarantia::ChavesDaGarantia
  Chaves = Autonomia::Agents::Tools::Native::SeguroAuto::Chaves
  DOMINIO_DO_PEDIDO = 'seguro_garantia/pedido'.freeze
  DOMINIO_DA_GARANTIA = 'seguro_garantia/garantia'.freeze
  SEPARADOR = ':'.freeze

  module_function

  def do_pedido(conversation_id, pedido)
    Chaves.hmac(DOMINIO_DO_PEDIDO, { 'conversa' => conversation_id, 'pedido' => pedido.canonico })
  end

  def da_garantia(identidade)
    outra = identidade['outra']
    documento = Chaves.hmac(DOMINIO_DA_GARANTIA, identidade.except('outra'))
    outra.present? ? [documento, Chaves.hmac(DOMINIO_DA_GARANTIA, outra)].join(SEPARADOR) : documento
  end

  # A chave do documento, comum a todas as garantias dele.
  def do_documento(chave_da_garantia)
    chave_da_garantia.split(SEPARADOR).first
  end

  # As cotações ou emissões de todas as garantias do documento desta chave.
  def do_mesmo_documento(registros, chave_da_garantia)
    documento = do_documento(chave_da_garantia)
    outras = ActiveRecord::Base.sanitize_sql_like("#{documento}#{SEPARADOR}")
    registros.where('chave_da_garantia = ? OR chave_da_garantia LIKE ?', documento, "#{outras}%")
  end
end
