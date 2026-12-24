# "Meus seguros" (#4145): a página que o segurado abre pelo link recebido no WhatsApp, com os seguros dele, até quando
# valem, o PDF e o telefone da assistência. Nada para instalar, nenhuma senha.
#
# - Carteira::LinkDosSeguros: o link, com o segredo guardado só como resumo;
# - Carteira::MeusSeguros::Entrada: o único passo, uma pergunta por aparelho;
# - Carteira::MeusSeguros::Seguros: quais seguros da ficha entram, e o que sai de cada um;
# - Carteira::MeusSeguros::Marca: a cara da corretora e o WhatsApp dela;
# - Carteira::MeusSeguros::Mandar e Caminho: o toque da corretora e por onde o link sai;
# - Carteira::MeusSeguros::Modelo: o modelo da Meta para fora das 24 horas;
# - Carteira::MeusSeguros::LinkNovo: o link que não abre mais vira outro, pelo WhatsApp do próprio segurado.
module Carteira::MeusSeguros
  # Mandar mensagem a um cliente é da pessoa: o Guia mostra onde, e não faz.
  SO_NA_TELA_DO_GUIA = {
    'POST relacionamentos/pessoas/:id/meus_seguros' => 'meus_seguros',
    'DELETE relacionamentos/pessoas/:id/meus_seguros' => 'meus_seguros'
  }.freeze

  # nil quando o nome da ficha é só o telefone.
  def self.primeiro_nome(contato) = TemplateFields::ContactResolver.first_name(contato)

  def self.texto(account, chave, **valores)
    I18n.t("carteira.meus_seguros.#{chave}", locale: Carteira::Palavras.locale(account), **valores)
  end
end
