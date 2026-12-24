# O que o agente faz com cada resultado da consulta dos seguros (#4030, #4066, #4146).
module Autonomia::Agents::Tools::Native::SegurosDoCliente::Orientacoes
  # Vai na frente de toda orientação em que o cliente fica sem os seguros.
  EMERGENCIA = 'Se nesta mensagem ele precisa de socorro agora (bateu, foi roubado, o carro parou), ajude já: com ' \
               '`assistencia` aqui, passe o telefone dela; sem ela, diga que com a placa do carro você procura o telefone, sem ' \
               'falar de CPF. Se já consultou com a placa e o telefone não veio, use o do site oficial ou do seu material para a ' \
               'seguradora dele. Só chame a equipe se não achar o telefone ou se ele pedir. Se ele já teve o socorro e agora ' \
               'pergunta outra coisa, siga o resto: '.freeze
  PROCURA_NO_TESTE = 'neste teste não há o PDF: diga que, com o cliente, você procura isso no texto da apólice dele'.freeze
  ORIENTACOES = {
    outro_canal: 'Por este canal não dá para saber quem é o cliente. Não peça documento: passe para a equipe, com o que ele quer ' \
                 'saber. Se ele precisa de socorro agora, ajude antes e ache o telefone de assistência da seguradora que ele disser.',
    precisa_confirmar: "#{EMERGENCIA}ainda não sabemos quem escreve deste número. Peça, numa mensagem só e com naturalidade, " \
                       'o CPF (escrito ou em foto do documento) e a data de nascimento ou a placa do carro. O que ele já mandou ' \
                       'nesta ou em outra conversa vale: não peça de novo, consulte com isso e peça só o que falta. Se o ' \
                       'seguro é de uma empresa, não peça nada: passe para a equipe.',
    falta_cpf: "#{EMERGENCIA}falta o CPF. Se ele já mandou o CPF, não peça: consulte de novo com o CPF e este dado. Se não " \
               'mandou, peça só o CPF, escrito ou em foto do documento.',
    empresa: "#{EMERGENCIA}este número não está na ficha do seguro dessa empresa. Não peça outro documento: passe para a equipe, " \
             'com o que o cliente quer saber.',
    cpf_invalido: "#{EMERGENCIA}esse CPF tem um número errado. Peça para o cliente conferir e mandar de novo.",
    cpf_nao_escrito: "#{EMERGENCIA}não achamos esse CPF no que este número mandou. Peça para o cliente escrever o CPF dele; se ele " \
                     'mandou foto, diga que não deu para ler bem. O outro dado que ele já mandou, não peça de novo.',
    falta_dado: "#{EMERGENCIA}falta a data de nascimento ou a placa do carro. Se ele já mandou uma das duas, consulte de novo com ela " \
                'e o CPF. Se não, peça uma das duas, sem pedir o CPF de novo.',
    dado_invalido: "#{EMERGENCIA}a data de nascimento ou a placa veio incompleta ou com um caractere errado. Peça para ele " \
                   'conferir só esse dado, sem pedir o CPF de novo.',
    nao_bateu: "#{EMERGENCIA}os dados não bateram. Peça para ele conferir o CPF e o outro dado, sem escrever os números dele; ele " \
               'também pode mandar o dado que faltou (nascimento ou placa). Só consulte de novo com dado diferente. Se ele já ' \
               'conferiu e disse que está certo, passe para a equipe com o que ele quer saber. Não diga que ele não tem seguro ' \
               'nem que o CPF não existe.',
    muitas_tentativas: "#{EMERGENCIA}os dados não bateram várias vezes. Não peça de novo: diga que a equipe vai olhar e passe " \
                       'para ela, com o que o cliente quer saber.',
    sem_seguro: "#{EMERGENCIA}sabemos quem é o cliente, e a corretora não tem seguro atual guardado para ele aqui. Diga que a " \
                'equipe vai conferir e passe para ela, com o que ele quer saber.',
    a_conferir: "#{EMERGENCIA}há seguro na ficha dele, e a equipe precisa conferir antes de responder. Não peça documento nem placa e " \
                'não diga que ele não tem seguro: diga que a equipe já vai responder e passe para ela, com o que ele quer saber.',
    lendo: 'Deu certo, e a resposta já está a caminho: a apólice está sendo lida, e em um ou dois minutos você volta a falar com ele, ' \
           'sozinho, com o que está "a caminho" aqui. Por isso, agora, não consulte de novo e não chame a equipe. Diga só, numa frase, ' \
           'que está olhando a apólice dele e já responde por aqui. Não diga que não achou nem que não conseguiu confirmar. Se ele ' \
           'perguntou outra coisa que está aqui (até quando vale, preço, seguradora, `pdf`), responda. Se ele precisa de socorro agora, ' \
           'passe o telefone de `assistencia` ou, sem ele, o do site oficial da seguradora.',
    seguros: 'Responda a ele ("você", "seu marido") só o que perguntou, com estes dados e em palavras simples, dizendo de qual carro ' \
             'ou bem é o seguro. ' \
             'Se ele falou de um carro ou bem que não está aqui, diga qual você achou e pergunte, uma vez só, ' \
             'se é esse: se for, responda; se for outro, não peça mais dados e passe para a equipe. Placa que não bate ' \
             'costuma ser engano: se foi só ela, há um carro só aqui e ele não disser que é outro, responda por ele, ' \
             'sem voltar na placa nem chamar a equipe. Com mais de um carro e sem saber de qual ele fala, ' \
             'pergunte. Com `ha_mais`, há outros seguros fora daqui: aí a placa que não bate vai para a equipe. ' \
             'Batida, roubo ou guincho agora: ajude e passe nesta resposta o telefone da assistência, o de `assistencia` (é o do carro da ' \
             'placa que ele mandou) ou o de `coberturas`, sem procurar mais nada antes. Não veio nenhum: procure o telefone com ' \
             '`procurar` e, sem achar, use o do seu material ou o do site oficial da seguradora. Só chame a equipe se não achar (não ' \
             'invente) ou se ele pedir. Alguém se machucou: SAMU, 192. ' \
             'Cobertura e franquia: responda por `coberturas`, com o limite e a franquia quando houver, e também a pergunta que você ' \
             'disse que já respondia. A peça está lá: é a resposta, sem procurar mais. ' \
             'O que a lista não responde (peça ou serviço fora dela, situação, regra ou prazo, como ' \
             'enchente ou quem pode dirigir), ou só traz com um nome geral, como "Vidros", pode estar no texto: antes de responder, ' \
             'consulte de novo com `procurar` e responda pelo que vier em `procura`. O que é "regra geral" só vale para quem tem aquela ' \
             'cobertura: diga assim. Só diga que não aparece na apólice dele quando `procura` disser isso; aí não chame a equipe. ' \
             'Para consultar de novo, mande o número do `seguro` de que ele fala; se não souber, pergunte. ' \
             'Perguntou se cobre algo que já aconteceu: diga o que a apólice cobre, a franquia e, se vierem aqui, a exclusão e o telefone ' \
             'para acionar. ' \
             'Não prometa pagamento. Que quem decide é a seguradora, diga só se ele perguntar se vão pagar. ' \
             'Parcela: responda por `pagamento` (`proxima` é a que vem) e diga que por aqui você não vê se ela já foi paga. Falta a data ' \
             'ou o valor: `procurar`; se `procura` disser que não está escrito, diga quantas são, quanto é cada uma e que a data não ' \
             'aparece na apólice. Não calcule nem invente. Boleto, atraso ou mudar o pagamento: diga o que há na apólice e chame a equipe. ' \
             'Ele pediu a apólice ou o PDF: consulte com `pdf` e faça o que vier em `pdf`.'
  }.freeze
end
