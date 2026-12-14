# Um número atende ligações por uma caixa só da conta (#3748, D3). A caixa WAHA comum e a caixa oficial com o WhatsApp
# Híbrido podem estar no mesmo celular (duas sessões no mesmo aparelho): com as duas chaves ligadas, a ligação tocaria
# e seria escrita duas vezes. A chave grava o número que atende ao ligar (`c2y_calls_numero`, sem o nono dígito antigo);
# a caixa ligada antes disso responde pelo nome da sessão (a WAHA comum nasce com o nome igual ao número), pelo
# aparelho conectado na sessão dela (a caixa migrada pode ter outro nome) ou, no Híbrido, pelo número da caixa oficial.
module Waha::Ligacoes::DonoDoNumero
  CHAVE = "#{Waha::Ligacoes::Caixa::CHAVE}_numero".freeze
  # 55 + DDD + 8 dígitos, o menor número brasileiro; o nome de sessão com poucos dígitos não é número.
  MENOR_NUMERO = 10
  # A pergunta ao motor da outra caixa (só a ligada antes do número gravado e com sessão sem número no nome).
  LEITURA = 5

  module_function

  # A outra caixa da conta que atende ligações neste número, ou nil.
  def outra(inbox, numero)
    return if numero.nil?

    ligadas(inbox.account_id).find { |caixa| caixa.id != inbox.id && numero_de(caixa) == numero }
  end

  # O número que a sessão atende: o do aparelho conectado (`me`), senão o que a caixa já diz.
  def da_sessao(inbox, sessao)
    canonico(WhatsappHybrid::Connection.phone_of(sessao.to_h['me'])) || do_cadastro(inbox)
  end

  def numero_de(inbox)
    Waha::Ligacoes::Caixa.atributos(inbox)[CHAVE].presence || do_cadastro(inbox) || do_aparelho(inbox)
  end

  # Motor fora: o número fica sem resposta e a troca segue (nunca uma dona inventada).
  def do_aparelho(inbox)
    motor = Waha::Ligacoes::Motor.new(inbox)
    canonico(WhatsappHybrid::Connection.phone_of(motor.client.get_session(motor.sessao, timeout: LEITURA).to_h['me']))
  rescue Waha::Client::Error => e
    Rails.logger.warn("[waha calls] número da caixa #{inbox.id} sem resposta do motor: #{e.class}")
    nil
  end

  def do_cadastro(inbox)
    canonico(Waha::Ligacoes::Caixa.waha?(inbox) ? Waha::Ligacoes::Caixa.sessao(inbox) : inbox.channel.try(:phone_number))
  end

  def canonico(numero)
    digitos = WhatsappHybrid::SameNumberInboxes.canonical(numero)
    digitos if digitos.length >= MENOR_NUMERO
  end

  # As caixas da conta com a chave ligada (poucas: só as que atendem ligações pelo painel).
  def ligadas(account_id)
    marcada = "-> '#{Waha::Ligacoes::Caixa::CHAVE}' = 'true'::jsonb"
    waha = Channel::Api.where(account_id: account_id).where("additional_attributes ->> 'provider' = 'waha'")
                       .where("additional_attributes #{marcada}").includes(:inbox)
    oficiais = Channel::Whatsapp.where(account_id: account_id).where("provider_config #{marcada}").includes(:inbox)
    (waha.to_a + oficiais.to_a).filter_map(&:inbox).select { |caixa| Waha::Ligacoes::Caixa.ligada?(caixa) }
  end
end
