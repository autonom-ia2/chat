# O aparelho que já respondeu à pergunta de um link (#4145). A marca é um cookie cifrado que o JavaScript da página não lê,
# vai só para o endereço daquele link e perde o efeito na hora em que a corretora cancela: quem decide é o link, relido em
# cada pedido.
class Carteira::MeusSeguros::Aparelho
  def initialize(link, cookies, seguro:)
    @link = link
    @cookies = cookies
    @seguro = seguro
  end

  # -> os resumos de quem respondeu (Carteira::MeusSeguros::Entrada), ou nil.
  def donos
    guardado = @cookies.encrypted[nome].to_h
    guardado['donos'] if guardado['link'] == @link.id
  end

  def lembrar(donos)
    @cookies.encrypted[nome] = {
      value: { 'link' => @link.id, 'donos' => donos }, expires: Carteira::LinkDosSeguros::VALIDADE.from_now, httponly: true,
      secure: @seguro, same_site: :lax, path: "#{Carteira::LinkDosSeguros::CAMINHO}/#{@link.publico}"
    }
  end

  private

  def nome = "meus_seguros_#{@link.publico}"
end
