# O lembrete da renovação do seguro ao cliente (#4143): 30, 15 e 7 dias antes do fim, um modelo por momento. Sai sozinho
# (Carteira::Renovacao::AvisoAoCliente) pela caixa que a corretora escolheu. O mesmo texto vale dentro da conversa aberta e
# no WhatsApp conectado pelo celular, sem os botões.
#
# Redação de UTILIDADE: fala do seguro que a pessoa já tem e de quando ele acaba, sem preço, desconto nem oferta. Diz quem
# fala, porque o cliente pode não ter o número salvo. Nenhum dos três diz quantos dias faltam: o que atrasou um dia continua
# verdadeiro, e o momento que a Meta ainda não aprovou pode sair com o texto de outro. A resposta é lida por gente ou pelo
# agente da caixa; o `payload` dos botões só identifica o toque.
module Whatsapp::Templates::Finalidades::RenovacaoAviso
  CAMPOS = %w[cliente.primeiro_nome minha_empresa.nome negocio.titulo negocio.prazo].freeze
  EXEMPLOS = { 'minha_empresa.nome' => 'Corretora Exemplo', 'negocio.titulo' => 'seguro auto da Porto', 'negocio.prazo' => '20/01/2027' }.freeze
  BOTOES = [
    { tipo: 'quick_reply', texto: 'Quero renovar', payload: 'renovacao_quero' }.freeze,
    { tipo: 'quick_reply', texto: 'Não quero', payload: 'renovacao_nao_quero' }.freeze
  ].freeze
  TEXTOS = {
    30 => 'Olá, {{1}}! Aqui é da equipe {{2}}. O seu {{3}} vale até {{4}}. Quer renovar? Responda por aqui que a gente cuida.',
    15 => 'Olá, {{1}}! Aqui é da equipe {{2}}. O seu {{3}} vale até {{4}}. Quer que a gente cuide da renovação? É só responder. ' \
          'Se já renovou, está tudo certo.',
    7 => 'Olá, {{1}}! Aqui é da equipe {{2}}. Falta pouco: o seu {{3}} vale até {{4}}. Quer renovar? Responda por aqui. ' \
         'Se já renovou, está tudo certo.'
  }.freeze

  FINALIDADES = {
    'renovacao_aviso' => {
      dono: 'carteira', opcoes: [:momento],
      variantes: TEXTOS.to_h do |dias, texto|
        [[dias], { nome: "renovacao_aviso_#{dias}_dias_v1", amigavel: "Renovação: lembrete de #{dias} dias", texto: texto,
                   campos: CAMPOS, botoes: BOTOES, exemplos: EXEMPLOS }.freeze]
      end.freeze
    }
  }.freeze
end
