# #3326 — com o conector da caixa desligado (um membro está reconectando), ela não aparece conectada para ninguém, e o QR Code
# dele não aparece em outra tela. Nas duas telas de conexão que já existiam: a de quem gerencia e a do convite.
module Api::V1::Accounts::Concerns::ConectorDaCaixa
  private

  def connection_status(remote)
    return self.class::STATUS_MAP.fetch(remote['status'], 'unknown') unless remote['status'].present? && connector_off?

    remote['status'] == 'WORKING' ? 'connecting' : 'disconnected'
  end

  def connector_off?
    Waha::Conexao.conector_desligado?(@inbox.id)
  end
end
