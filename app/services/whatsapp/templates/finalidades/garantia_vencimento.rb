# O lembrete de vencimento do seguro garantia (#3991): 30 dias antes de a garantia emitida pelo agente contratado vencer, o aviso na
# mesma conversa, quando a janela de 24 h do WhatsApp oficial já fechou (`SeguroGarantia::LembreteDeVencimento`). Dentro da janela vai
# o mesmo texto, livre.
#
# Redação de UTILIDADE: fala da garantia que a empresa já tem e do próximo passo, sem oferta, preço ou urgência. A variável nunca abre
# nem fecha o corpo. `negocio.titulo` é a garantia ("do contrato 45/2026") e `negocio.prazo` o último dia dela: quem envia preenche os
# dois da emissão, sem card. Modelo novo = nome novo (`_v2`); este nome e este texto são o contrato com a Meta depois de aprovado.
module Whatsapp::Templates::Finalidades::GarantiaVencimento
  FINALIDADES = {
    'garantia_vencimento' => {
      dono: 'garantia', opcoes: [],
      variantes: {
        [] => {
          nome: 'garantia_vencimento_v1', amigavel: 'Seguro garantia: vencimento',
          campos: %w[cliente.primeiro_nome negocio.titulo negocio.prazo],
          exemplos: { 'negocio.titulo' => 'do contrato 45/2026', 'negocio.prazo' => '20/01/2027' }.freeze,
          texto: 'Olá, {{1}}! O seguro garantia {{2}} vale até {{3}}. O contrato foi prorrogado ou mudou alguma coisa, como ' \
                 'valor, prazo ou aditivo? Responda por aqui que a gente cuida da atualização. Se não mudou nada, é só avisar.'
        }
      }
    }
  }.freeze
end
