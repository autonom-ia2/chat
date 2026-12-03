# #2246 na caixa do WhatsApp API: o celular do negócio leu a mensagem do cliente, e a bolinha do painel apaga
# (ConversaCanal::VistaNoCelular, o mesmo "visto" do WhatsApp Híbrido). Quem avisa é o conector: no PATCH da mensagem
# recebida mais nova que foi lida, ele manda o parâmetro `c2y_read_on_device`, só com o número do aparelho que leu.
#
# Entra como after_action em Api::V1::Accounts::Conversations::MessagesController, no molde do
# Waha::RichNative::PlayedReceipt: o `update` de sempre não muda, e sem `status` ele não grava nada.
#
# Quando conta como "pessoa leu no celular" (o resto erra para "não lida"):
# - chave `leitura_no_celular` da conta;
# - caixa do WhatsApp API com o dono do token do conector gravado, e quem chama é ele. Sem o dono gravado não há como
#   saber que foi o conector, e a bolinha fica como antes;
# - o motor da caixa declarou a capacidade `device_read` (Waha::EngineCapabilities.signals);
# - a mensagem é do cliente. O conector só sabe qual é a mais nova do recibo, e ela pode estar no painel como nota ou
#   atividade (mídia que ele não trouxe, cabeçalho de álbum): aí vale a última recebida antes dela;
# - o aparelho que leu é o 0, o celular principal. Aparelho vinculado (WhatsApp Web, o próprio conector) não conta;
# - o próprio sistema não tinha marcado essa mensagem como lida no canal (ConversaCanal::LeituraDoSistema).
# Resposta pelo celular e robô não passam por aqui: o que prova é a leitura, não a resposta (#2202).
#
# Cada decisão com a chave ligada vira uma linha de log, sem telefone e sem id de mensagem. Erro sobe: este pedido só
# existe para o visto, e o conector tenta de novo. Se o visto já tinha sido gravado e só o aviso à tela falhou, a nova
# tentativa não repete o aviso: a lista aberta acerta no próximo evento da conversa.
module Waha::LeituraNoCelular
  PARAM = :c2y_read_on_device
  CAPACIDADE = 'device_read'.freeze
  CELULAR_PRINCIPAL = 0
  # O número do aparelho no WhatsApp tem 16 bits. Fora disso não é aparelho, e não vai para o log.
  APARELHOS = (0..65_535)

  def self.prepended(controller)
    controller.after_action :marcar_lida_no_celular, only: :update
  end

  def self.aplicar(mensagem, aparelho)
    return unless ConversaCanal::VistaNoCelular.enabled?(mensagem.account)

    numero = Integer(aparelho.to_s, 10, exception: false)
    numero = nil unless APARELHOS.cover?(numero)
    motivo = decidir(mensagem, numero)
    Rails.logger.info("[waha][leitura_no_celular] inbox=#{mensagem.inbox_id} motivo=#{motivo} aparelho=#{numero || '-'}")
  end

  def self.decidir(mensagem, aparelho)
    return :outra_origem unless do_conector?(mensagem)
    return :sem_capacidade unless capaz?(mensagem.inbox.channel)
    return :aparelho_vinculado unless aparelho == CELULAR_PRINCIPAL

    recebida = recebida_ate(mensagem)
    return :nao_recebida if recebida.nil?
    return :marca_do_sistema if ConversaCanal::LeituraDoSistema.cobre?(recebida)

    ConversaCanal::VistaNoCelular.marcar!(recebida) ? :andou : :ja_visto
  end

  def self.recebida_ate(mensagem)
    return mensagem if mensagem.incoming?
    return unless mensagem.private? || mensagem.activity?

    mensagem.conversation.messages.incoming.where(account_id: mensagem.account_id, created_at: ..mensagem.created_at)
            .reorder(created_at: :desc, id: :desc).first
  end

  def self.do_conector?(mensagem)
    return false unless Waha::RichNative::Inbound.waha_inbox?(mensagem)

    mensagem.inbox.channel.additional_attributes[Waha::RichNative::Inbound::OWNER_KEY].present? && Waha::RichNative::Inbound.from_connector?(mensagem)
  end

  def self.capaz?(canal)
    Waha::EngineCapabilities.signals(Waha::EngineCapabilities.engine_for(canal.webhook_url)).include?(CAPACIDADE)
  end

  private

  def marcar_lida_no_celular
    Waha::LeituraNoCelular.aplicar(@message, params[PARAM]) if params[PARAM].present?
  end
end
