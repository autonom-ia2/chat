# A LIGAÇÃO RETOMA O QUE JÁ ACONTECEU (#3759). Régua do Rodrigo: "texto é um canal e voz é outro e o agente precisa
# saber navegar e lembrar do cliente que está em contato. Não importa o canal". Na call 7 (12/12/2026) o cliente tinha a
# cotação por escrito, ligou dizendo "quero uma cotação", e a agente cotou de novo do zero.
#
# A peça da ligação que vem depois da memória (`Voz::Instrucao.partes`, `retomada`), montada pelo código, sem ler a
# fala do cliente:
# - com cotação do agente na conversa: os dados dela (`Contratados.contexto_da_cotacao`, os mesmos do texto) e a ordem
#   da primeira resposta, com a frase que retoma (`Contratados.abertura_da_voz`, quando o modelo a monta);
# - sem cotação, com uma ligação anterior que deixou combinado: a ordem de retomar por ele, com o combinado junto (o
#   bloco das ligações pode ter saído no orçamento).
# O backend recebe só os dados (`dados`): a ordem é de fala, não dele. A saudação gravada não muda (cache do clipe e
# prazo de atender): a retomada vem na primeira resposta, depois que a pessoa fala.
module Autonomia::Agents::Voz::Retomada
  # Diretor de arte: a frase pronta não passa na frente do que o cliente já disse; o que mudou fica no bloco da cotação.
  # Retomar não é empurrar (coordenação): quem liga por outro assunto tem o assunto dele respondido.
  COM_FRASE = 'Primeira resposta desta ligação. Se o cliente já disse o que quer (uma dúvida do plano, o pagamento, outra ' \
              'viagem), responda isso primeiro, mostrando que você lembra da cotação. Se ele ligou por outro assunto, ' \
              'responda ao assunto dele e cite a cotação só se couber. Se ele só cumprimentou ou pediu "uma cotação", ' \
              'comece por esta frase, com as suas palavras, sem tirar onde ele recebeu, as datas nem a pergunta do fim: ' \
              '"%<frase>s"'.freeze
  COM_COTACAO = 'Primeira resposta desta ligação. Se o cliente já disse o que quer (uma dúvida, o pagamento, outra ' \
                'cotação), responda isso primeiro, mostrando que você lembra da cotação acima. Se ele ligou por outro ' \
                'assunto, responda ao assunto dele e cite a cotação só se couber. Se ele só cumprimentou ou pediu "uma ' \
                'cotação", não comece do zero: retome a cotação acima numa frase sua e termine perguntando se é sobre ' \
                'ela ou se é uma nova. Diga que mandou pelo WhatsApp só se a cotação acima mostrar que foi enviado. ' \
                'Não pergunte de novo o que está nela.'.freeze
  COM_LIGACAO = 'Primeira resposta desta ligação: vocês já se falaram por telefone nesta conversa, e ficou combinado: ' \
                '%<combinado>s. Se o cliente já disse o que quer, responda isso primeiro e cite o combinado só se ' \
                'couber. Se ele só cumprimentou, retome pelo combinado numa frase sua, terminando numa pergunta. Se a ' \
                'conversa mostra que o combinado já aconteceu, não o cobre: mostre que você lembra e pergunte no que ' \
                'pode ajudar agora. Não pergunte de novo o que já foi dito.'.freeze

  module_function

  # -> { dados:, bloco: }: os dados da cotação (para o backend) e o bloco inteiro da voz; os dois nil sem cotação nem
  # combinado de ligação anterior.
  def da_ligacao(agent:, conversation:)
    dados = Autonomia::Agents::Contratados.contexto_da_cotacao(agent, conversation)
    return { dados: dados, bloco: [dados, ordem(agent, conversation)].join("\n\n") } if dados

    combinado = ultimo_combinado(conversation)
    { dados: nil, bloco: combinado && format(COM_LIGACAO, combinado: combinado) }
  end

  def bloco(agent:, conversation:)
    da_ligacao(agent: agent, conversation: conversation)[:bloco]
  end

  def ordem(agent, conversation)
    frase = Autonomia::Agents::Contratados.abertura_da_voz(agent, conversation)
    frase ? format(COM_FRASE, frase: frase) : COM_COTACAO
  end

  # O combinado da última ligação encerrada desta conversa em que alguém falou com o cliente (a regra da LinhaDoTempo):
  # o do resumo pronto ou, sem ele, o que a agente registrou. nil sem combinado: não se retoma o que não houve.
  def ultimo_combinado(conversation)
    return unless conversation.respond_to?(:calls)

    encerradas = Call.where(account_id: conversation.account_id, conversation_id: conversation.id, status: Call::TERMINAL_STATUSES)
    call = Carteira::CorteDoHistorico.nesta(encerradas, conversation).reorder(created_at: :desc, id: :desc)
                                     .limit(Autonomia::Agents::LinhaDoTempo::JANELA_DE_LIGACOES)
                                     .find { |uma| Autonomia::Agents::LinhaDoTempo.conversou?(uma) }
    call && combinado(call)
  end

  # Entre aspas (JSON), como na LinhaDoTempo: é texto guardado, não ordem.
  def combinado(call)
    meta = call.meta.to_h
    pronto = meta['resumo'].to_h
    texto = pronto['estado'] == 'pronto' ? pronto['combinado'] : meta[Autonomia::Agents::Voz::Ferramentas::COMBINADO]
    limpo = texto.to_s.squish.delete_suffix('.')
    JSON.generate(limpo) if limpo.present?
  end
end
