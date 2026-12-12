# A LIGAÇÃO RETOMA O QUE JÁ ACONTECEU (#3759). Régua do Rodrigo: "texto é um canal e voz é outro e o agente precisa
# saber navegar e lembrar do cliente que está em contato. Não importa o canal". Na call 7 (12/12/2026) o cliente tinha a
# cotação por escrito, ligou dizendo "quero uma cotação", e a agente cotou de novo do zero.
#
# A peça que fecha a memória da ligação (`Voz::Instrucao.memoria`), montada pelo código, sem ler a fala do cliente:
# - com cotação do agente na conversa: os dados dela (`Contratados.contexto_da_cotacao`, os mesmos do texto) e a frase
#   com que a primeira resposta começa (`Contratados.abertura_da_voz`, quando o modelo a monta);
# - sem cotação, com ligação anterior em que alguém conversou com o cliente: a ordem de retomar pelo combinado, que
#   está no bloco das ligações (LinhaDoTempo).
# A saudação gravada não muda (cache do clipe e prazo de atender): a retomada vem na primeira resposta, depois que a
# pessoa fala.
module Autonomia::Agents::Voz::Retomada
  # Diretor de arte: a frase pronta não passa na frente do que o cliente já disse.
  COM_FRASE = 'Primeira resposta desta ligação. Se o cliente já disse o que quer (uma dúvida sobre o plano, o pagamento, ' \
              'outra viagem), responda isso primeiro, de um jeito que mostre que você lembra da cotação. Se ele só ' \
              'cumprimentou ou pediu "uma cotação", comece por esta frase, com as suas palavras: "%<frase>s" Não pergunte ' \
              'de novo o que está na cotação. Mudou a data, o destino ou quem vai: pergunte só o que mudou e cote de novo. ' \
              'Outra viagem: cote do zero, mas confirme o que já sabe ("são vocês dois de novo?") em vez de perguntar.'.freeze
  COM_COTACAO = 'Primeira resposta desta ligação. Se o cliente já disse o que quer, responda isso primeiro, mostrando que ' \
                'você lembra da cotação acima. Se não, retome a cotação numa frase sua, dizendo o que ele já recebeu e ' \
                'onde (o WhatsApp), e siga dali. Não pergunte de novo o que está nela.'.freeze
  COM_LIGACAO = 'Primeira resposta desta ligação: vocês já se falaram por telefone nesta conversa. Retome pelo que ficou ' \
                'combinado (no bloco das ligações), numa frase sua, e siga dali. Não pergunte de novo o que já foi dito. ' \
                'Se o combinado já aconteceu ou ele ligou por outro assunto, vá direto ao assunto dele.'.freeze
  JANELA = 10

  module_function

  # -> o bloco, ou nil sem cotação nem ligação anterior com conversa.
  def bloco(agent:, conversation:)
    cotacao = Autonomia::Agents::Contratados.contexto_da_cotacao(agent, conversation)
    return [cotacao, ordem(agent, conversation)].join("\n\n") if cotacao

    COM_LIGACAO if ja_conversaram?(conversation)
  end

  def ordem(agent, conversation)
    frase = Autonomia::Agents::Contratados.abertura_da_voz(agent, conversation)
    frase ? format(COM_FRASE, frase: frase) : COM_COTACAO
  end

  # Uma ligação já encerrada desta conversa em que alguém falou com o cliente (a regra da LinhaDoTempo).
  def ja_conversaram?(conversation)
    return false unless conversation.respond_to?(:calls)

    Call.where(account_id: conversation.account_id, conversation_id: conversation.id, status: Call::TERMINAL_STATUSES)
        .reorder(created_at: :desc).limit(JANELA).any? { |call| Autonomia::Agents::LinhaDoTempo.conversou?(call) }
  end
end
