# "Meu WhatsApp caiu" (#4253): uma chamada resolve. O servidor olha o estado, escolhe a rota que a pessoa pode usar e põe o QR
# Code na conversa (`Autonomia::Guide::NaConversa::Whatsapp`).
class Autonomia::Agents::Tools::Native::GuiaReconectarWhatsapp < Autonomia::Agents::Tools::Native::Base
  class << self
    # Não muda nada na conta: quem conecta é a pessoa, lendo o código do cartão.
    def escreve? = false

    def slug
      'reconectar_whatsapp'
    end

    def args_registraveis
      %w[caixa_id]
    end

    def description
      'Reconecta o WhatsApp ligado por QR Code ("meu WhatsApp caiu", "parou de chegar mensagem"). Olha o estado agora: conectado, ' \
        'diz isso e não mexe; caiu, mostra o QR Code na própria conversa. O WhatsApp oficial não usa QR Code.'
    end

    def params
      [{ 'name' => 'caixa_id', 'type' => 'string', 'required' => false,
         'description' => 'O id da caixa que a pessoa disse. Sem valor, acha a que caiu.' }]
    end
  end

  def call
    return 'Não sei quem está pedindo. Explique como a pessoa reconecta na tela.' if @operador.nil? || @operador.user.nil?

    ::Autonomia::Guide::NaConversa::Whatsapp
      .new(account: @operador.account, user: @operador.user, account_user: @operador.account_user)
      .pedir(@operador, @params['caixa_id'].presence).tap { |texto| @operador.lido(texto) }
  rescue StandardError => e
    Rails.logger.warn("[autonomia][guide][reconectar_whatsapp] account=#{@operador&.account&.id} #{e.class}")
    'Não consegui ver a conexão agora.'
  end
end
