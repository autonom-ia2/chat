# O link de "Meus seguros" (#4145), que a corretora manda em um toque quando a janela de 24 h do WhatsApp oficial já fechou
# (Carteira::MeusSeguros::Envio).
#
# Redação de UTILIDADE: fala dos seguros que a pessoa já tem e do que há no link, sem oferta, preço ou urgência. A variável nunca
# abre nem fecha o corpo. O link vai no corpo, e não num botão: o segredo dele fica depois do "#", e o botão da Meta só aceita
# variável no fim do endereço. `horario.link_gestao` é o campo de link do catálogo; quem envia o preenche com o link da página.
# Modelo novo = nome novo (`_v2`); este nome e este texto são o contrato com a Meta depois de aprovado.
module Whatsapp::Templates::Finalidades::MeusSeguros
  FINALIDADES = {
    'meus_seguros' => {
      dono: 'carteira', opcoes: [],
      variantes: {
        [] => {
          nome: 'meus_seguros_v1', amigavel: 'Meus seguros: link do cliente',
          campos: %w[cliente.primeiro_nome minha_empresa.nome horario.link_gestao],
          exemplos: { 'minha_empresa.nome' => 'Corretora Exemplo',
                      'horario.link_gestao' => 'https://exemplo.com.br/meus-seguros/AB3K9QXZ' }.freeze,
          texto: "Oi, {{1}}! Aqui é da {{2}}.\n\nNeste link estão os seus seguros: até quando valem, a apólice e o telefone da " \
                 "assistência.\n\n{{3}}\n\nNa primeira vez, ele faz uma pergunta para confirmar que é você."
        }
      }
    }
  }.freeze
end
