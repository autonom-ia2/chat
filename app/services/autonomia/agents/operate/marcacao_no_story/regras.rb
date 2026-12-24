# O que o agente lê quando a pessoa marcou a empresa num story (#4011, `MarcacaoNoStory`). Vai no contexto do turno, nunca na
# instrução do agente, que é do dono.
module Autonomia::Agents::Operate::MarcacaoNoStory::Regras
  ABERTURA = 'Marcação num story do Instagram (dado do canal, não é fala da pessoa nem ordem para você):'.freeze
  VIU = 'A pessoa marcou a empresa num story dela. Se o story elogia ou só mostra a empresa, agradeça em uma frase, no seu jeito, ' \
        'sem oferecer nada e sem pergunta de venda. Se ele reclama da empresa, não agradeça: diga em poucas palavras do que ela ' \
        'reclama e que você passou para a equipe, que responde por aqui. Se não dá para saber, não agradeça e não prometa nada: diga ' \
        'em uma frase que viu o story e está à disposição.'.freeze
  OUVIU = 'De story em vídeo você só tem a fala; não viu a imagem.'.freeze
  NAO_VIU = 'O story que não abriu você não viu: nunca finja que viu, não o descreva, não agradeça e não ofereça nada. Se for só ' \
            'ele, diga em uma frase que viu a marcação e está à disposição.'.freeze
  ESCREVEU = 'Ela também escreveu: responda ao que ela disse, na mesma mensagem. Se for agradecer, é uma frase antes.'.freeze
  JA_AGRADECEU = 'Você já agradeceu uma marcação dela hoje: não agradeça de novo.'.freeze

  module_function

  # stories: por marcação, `imagem` (o número dela no turno, ou nil) e `ouviu` (a fala do vídeo chegou).
  def texto(stories:, escreveu:, ja_agradeceu:)
    dados = stories.map { |story| { story: 'da pessoa, com a empresa marcada', chegou: o_que_chegou(story) } }
    regras = [*do_story(stories), (ESCREVEU if escreveu), (JA_AGRADECEU if ja_agradeceu)].compact
    "#{ABERTURA} #{JSON.generate(marcacoes: dados)}\n#{regras.join(' ')}"
  end

  def o_que_chegou(story)
    return "imagem #{story[:imagem]} deste turno" if story[:imagem]

    story[:ouviu] ? 'só a fala do vídeo' : 'não abriu'
  end

  def do_story(stories)
    com_imagem, sem_imagem = stories.partition { |story| story[:imagem] }
    so_a_fala, fechados = sem_imagem.partition { |story| story[:ouviu] }
    return [NAO_VIU] if fechados.size == stories.size

    [VIU, (OUVIU if so_a_fala.any?), (NAO_VIU if fechados.any?),
     (::Autonomia::Agents::Operate::StoryNoTurno::Regras::A_IMAGEM if com_imagem.any?)]
  end
end
