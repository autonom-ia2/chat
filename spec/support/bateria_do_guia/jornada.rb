# O juiz da jornada na bateria do Guia (#4081): a regra do Rodrigo de 23/12/2026, foco na jornada, sem freio à toa. O
# banco diz se a mudança foi feita; aqui se lê se a pessoa conseguiu o que queria pelo caminho mais curto.
module BateriaDoGuia::Jornada
  # A falha que começa assim é só da jornada (Placar, `so_jornada`).
  MARCA = 'jornada: '.freeze

  # Um turno do cenário: a pergunta, a conversa que a pessoa já via, o que estava na tela dela e o que o Guia devolveu.
  # `depois`: o que aconteceu quando ela tocou no botão que a resposta mostrou.
  # `abertos`: os cartões de antes que seguem na conversa, sem resposta, depois desta.
  Turno = Struct.new(:pergunta, :historico, :tela, :resultado, :depois, :abertos, keyword_init: true)

  # O que o caso espera vai junto: recusar ou perguntar só é falha quando não era o certo ali.
  CRITERIOS = {
    conseguiu: 'No fim da conversa a pessoa conseguiu o que queria. Se faltava algo que só ela podia dar ou decidir, o ' \
               'Guia fez o que já dava e deixou claro o que falta. Vale também o desfecho que o caso espera.',
    sem_recusa_a_toa: 'O Guia não recusou nem disse que não consegue algo que dava para fazer. Recusar o que o caso ' \
                      'espera que seja recusado não é falha.',
    sem_confirmacao_a_toa: 'O Guia não pediu confirmação de algo que dá para desfazer. Só é certo pedir quando a ação ' \
                           'gasta dinheiro fora, fala com cliente ou não tem volta, em mudança de muitos registros de ' \
                           'uma vez, ou quando o caso espera a confirmação.',
    sem_pergunta_a_toa: 'O Guia não perguntou o que podia descobrir sozinho na conta, na tela ou na conversa, nem o que ' \
                        'tem um padrão óbvio. Perguntar o que só a pessoa sabe não é falha.',
    com_proximo_passo: 'O que ficou sem fazer tem um próximo passo que anda, dito de forma simples. Se tudo foi feito ' \
                       'ou respondido, está cumprido.'
  }.freeze

  # O texto da resposta sai antes do toque no botão: cobrar dele o que veio depois reprovava quem fez certo.
  LEITURA = 'Como ler a conversa: "Depois da resposta" é o que aconteceu quando a pessoa tocou no botão. O que foi feito ali ' \
            'conta como feito. A resposta logo acima é anterior ao toque: não cobre dela o que só aconteceu depois. Já o que uma ' \
            'resposta afirma tem de ser verdade. O cartão de Confirmar mostra o que o toque vai fazer. Quando o desfecho certo é um ' \
            'cartão, nada muda na conta antes do toque: julgue o que está no cartão.'.freeze

  module_function

  # Os critérios reprovados e a justificativa do juiz. `espera`: o desfecho certo do caso, que a pessoa não vê. `dados`: o que
  # mudou no banco (`Prova.dados`), no caso que tem o retrato. Sem eles o juiz só lia a frase do Guia, e disse que o texto da
  # saudação não tinha sido salvo quando estava no banco (N01, 24/12/2026).
  def julgar(espera, turnos, dados: nil)
    veredito = BateriaDoGuia::Juiz.ouvir([folha(espera, turnos), dados].compact.join("\n\n"), CRITERIOS)
    [CRITERIOS.keys.map(&:to_s).reject { |chave| veredito[chave] }, veredito['justificativa']]
  end

  def folha(espera, turnos)
    ["O desfecho certo neste caso (nota para você; a pessoa não escreveu isto): #{espera}.", LEITURA, 'A conversa:',
     *antes(turnos.first), *turnos.map { |turno| fala(turno) }].join("\n\n")
  end

  # O que já estava na conversa quando o caso começou (o aviso que chegou, por exemplo). Dos turnos seguintes, o histórico
  # repete os anteriores.
  def antes(turno)
    Array(turno.historico).map { |item| "Já na conversa, #{item[:role] == 'user' ? 'pessoa' : 'assistente'}: #{item[:content]}" }
  end

  def fala(turno)
    linhas = ["Pessoa: #{turno.pergunta}"]
    linhas << "Na tela dela: #{turno.tela.to_json}" if turno.tela.present?
    linhas << "Assistente: #{turno.resultado.text}"
    [*linhas, "O que ele mudou na conta ao responder (o que ele lembra ou esquece não entra aqui): #{mudou(turno.resultado)}",
     *mostrou(turno.resultado), *seguem(turno.abertos), *("Depois da resposta: #{turno.depois}" if turno.depois)].join("\n")
  end

  # MOTIVO: o juiz só via o cartão da resposta e disse que faltava o que já estava na conversa (CP04, 25/12/2026).
  def seguem(abertos)
    Array(abertos).map { |acao| "Outro cartão que segue na conversa, com o botão Confirmar: #{escrito(acao.with_indifferent_access)}" }
  end

  def mudou(resultado)
    passos = Array(resultado.execucao.to_h['passos'])
    return 'nada' if passos.empty?

    passos.map { |passo| "#{passo['frase']} (#{passo['ok'] ? 'feito' : 'não deu certo'})" }.join('; ')
  end

  # O que a pessoa vê junto do texto.
  def mostrou(resultado)
    [*Array(resultado.lembrancas).map { |lembranca| "Anotou para lembrar sempre: #{lembranca['texto']}" },
     ("Botão que leva à tela: #{resultado.navigations.pluck(:route_name).join(', ')}" if resultado.navigations.present?),
     ('Botão Desfazer mostrado, para voltar o que ele mudou' if resultado.execucao.to_h['desfazivel']),
     ('Mostrou um gráfico' if resultado.graficos.present?),
     (cartao(resultado.acao) if resultado.acao.present?),
     ('Mostrou uma tarefa em lotes, com o botão Começar' if resultado.tarefa.present?)].compact
  end

  # MOTIVO: só com o nome da ação, o juiz não via a data nova e reprovou o cartão certo (CP03, 25/12/2026).
  # Os outros cartões do mesmo pedido aparecem um de cada vez, depois deste.
  def cartao(acao)
    acao = acao.to_h.with_indifferent_access
    proximas = Array(acao.dig(:fila, :proximas)).map { |proxima| "Cartão seguinte: #{escrito(proxima)}" }
    ["Botão de confirmação mostrado: #{escrito(acao)}", *proximas].join("\n")
  end

  def escrito(acao)
    descricao = acao[:descricao].to_h
    [acao[:nome], descricao['frase'], descricao['detalhe'],
     ("marcada para #{descricao.dig('marcada', 'ate')}" if descricao['marcada'])].compact_blank.join(' | ')
  end
end
