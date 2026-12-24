# Cria o link de "Meus seguros" e manda (#4145). Cada envio é um link novo: do antigo só se guarda o resumo.
class Carteira::MeusSeguros::Envio
  # user: quem tocou no botão; nil no link que o próprio segurado pediu.
  def initialize(contato, user:)
    @contato = contato
    @user = user
  end

  def na_conversa(conversa)
    mandar(conversa) { |link| { content: mensagem(link) } }
  end

  # Fora das 24 horas. pronto: o modelo aprovado (Whatsapp::Templates::Garantir).
  def pelo_modelo(conversa, pronto)
    mandar(conversa) do |link|
      corpo = { '1' => nome || Carteira::MeusSeguros.texto(@contato.account, 'cliente'), '2' => @contato.account.name, '3' => link.endereco }
      { content: Carteira::MeusSeguros::Modelo.escrito(corpo),
        template_params: { name: pronto[:nome], language: pronto[:idioma], processed_params: { body: corpo } } }
    end
  end

  # -> o endereço que abre o WhatsApp de quem atende com a mensagem pronta.
  def pelo_meu_whatsapp
    link = Carteira::LinkDosSeguros.criar!(@contato, user: @user)
    numero = @contato.phone_number.delete(Carteira::MeusSeguros::Marca::DIGITOS)
    "https://wa.me/#{numero}?#{{ text: mensagem(link) }.to_query}"
  end

  private

  def mandar(conversa)
    Carteira::LinkDosSeguros.transaction do
      link = Carteira::LinkDosSeguros.criar!(@contato, inbox: conversa.inbox, user: @user)
      params = yield(link)
      Autonomia::LiteralMessageBuilder.new(@user, conversa, ActionController::Parameters.new(params.merge(private: false)),
                                           literal_content: true, literal_template_params: params.key?(:template_params)).perform
      link.update!(enviado_em: Time.current)
    end
  end

  def mensagem(link)
    conta = @contato.account
    oi = nome ? Carteira::MeusSeguros.texto(conta, 'oi', nome: nome) : Carteira::MeusSeguros.texto(conta, 'oi_sem_nome')
    pergunta = Carteira::MeusSeguros::Entrada.new(link).pergunta&.fetch(:tipo)
    [Carteira::MeusSeguros.texto(conta, 'abertura', oi: oi, corretora: conta.name), Carteira::MeusSeguros.texto(conta, 'o_que_tem'), link.endereco,
     (Carteira::MeusSeguros.texto(conta, "pergunta.#{pergunta}") if pergunta)].compact.join("\n\n")
  end

  def nome = Carteira::MeusSeguros.primeiro_nome(@contato)
end
