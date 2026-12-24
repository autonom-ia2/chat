# O aviso que a própria equipe recebe no WhatsApp quando alguém quer comprar no Direct (#4010, Crm::AvisoNoWhatsapp::Modelo), pelo número
# oficial da conta. Um modelo só: a variável diz o que aconteceu, e o botão abre a conversa no painel.
#
# Redação de UTILIDADE: fala da conta de quem recebe, sem oferta. A variável nunca abre nem fecha o corpo. `negocio.titulo` é a frase do
# aviso, sem ponto no fim nem dado do cliente, e o fim do botão é o endereço dentro do painel: quem envia preenche os dois, sem card.
# Modelo novo = nome novo (`_v2`); este nome e este texto são o contrato com a Meta depois de aprovado.
module Whatsapp::Templates::Finalidades::AvisoDoDirect
  FINALIDADES = {
    'aviso_do_direct' => {
      dono: 'anuncios', opcoes: [],
      variantes: {
        [] => {
          nome: 'aviso_do_direct_v1', amigavel: 'Aviso do Direct para a equipe',
          campos: %w[negocio.titulo],
          exemplos: { 'negocio.titulo' => 'Alguém quer comprar no seu Instagram' }.freeze,
          texto: 'Aviso do seu atendimento: {{1}}. Toque no botão abaixo para abrir no painel.',
          botoes: [
            { tipo: 'url', texto: 'Abrir', url: { base: :painel, caminho: '/app/accounts/{{1}}' }.freeze,
              campo: 'horario.link_codigo', exemplo: '1/conversations/25' }.freeze
          ].freeze
        }
      }
    }
  }.freeze
end
