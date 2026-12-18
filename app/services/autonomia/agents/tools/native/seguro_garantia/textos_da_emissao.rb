# O QUE O MODELO LÊ quando a emissão não sai (#3967), e o que ele faz com isso. Nenhum destes textos vai ao cliente.
module Autonomia::Agents::Tools::Native::SeguroGarantia::TextosDaEmissao
  TEXTO_SEM_COTACAO = 'Não há cotação com esse número de minuta nesta conversa, ou já existe uma mais nova desta garantia. Use o ' \
                      'numero_da_minuta da última cotação. Se não houver, cote primeiro.'.freeze
  TEXTO_TURNO_DE_EVENTO = 'Nada foi emitido. Este turno é um aviso do sistema, não um pedido do cliente: não emita agora. Se o ' \
                          'cliente quiser emitir, ele vai dizer na próxima mensagem.'.freeze
  TEXTO_SEM_SIM = 'Nada foi emitido. Antes, diga ao cliente o resumo (empresa, quem pede, valor garantido, datas, parcelas e ' \
                  'preço), espere o sim e chame de novo com resumo_confirmado true.'.freeze
  TEXTO_SUPOSTOS = 'Nada foi emitido: esta cotação usou o que o cliente não soube dizer (%<supostos>s). Diga o que você usou em cada ' \
                   'um, pergunte se está certo e, com o sim que ele der depois disso, chame de novo com supostos_confirmados true. Algum ' \
                   'mudou: cote de novo ' \
                   'com o dado certo. Ele ainda não sabe: não emita; o preço e a minuta continuam com ele.'.freeze
  TEXTO_OUTRO_VALOR = 'Nada foi emitido: o valor garantido não é o desta minuta. Confira qual das garantias o cliente aceitou, e use o ' \
                      'numero_da_minuta e o valor dela. Na dúvida, diga o resumo de novo e espere o sim.'.freeze
  TEXTO_SEM_MINUTA = 'Nada foi emitido: a minuta desta cotação ainda não chegou ao cliente, e está saindo agora. Peça para ele ' \
                     'conferir e, com o sim, chame de novo.'.freeze
  TEXTO_CLIENTE_ESCREVEU = 'O cliente escreveu de novo antes de a emissão sair, e nada foi emitido. Se a mensagem dele vier a seguir, ' \
                           'leia, e só chame de novo se ele ainda quiser emitir. Se não vier, não responda por este turno.'.freeze
  TEXTO_MINUTA_FALHOU = 'Nada foi emitido: a minuta não saiu da seguradora, e sem ela o cliente não tem como conferir. Diga que a ' \
                        'equipe manda a minuta e conclui, e passe a conversa. A nota para a equipe já foi deixada.'.freeze
  TEXTO_DOS_DADOS = 'Nada foi emitido. Falta, ou não vale: %<campos>s. As parcelas são uma das opções da cotação. Peça só isso e ' \
                    'chame de novo.'.freeze
  TEXTO_DA_EQUIPE = 'situacao: precisa_da_equipe. Nada foi emitido agora. Diga ao cliente em uma frase que a equipe conclui essa ' \
                    'parte com ele e passe a conversa. Não diga o motivo. A nota para a equipe já foi deixada.'.freeze
  TEXTO_VENCIDA = 'Nada foi emitido: a cotação venceu ou o preço mudou. Cote de novo com os mesmos dados, diga o preço novo e peça ' \
                  'o sim de novo.'.freeze
  TEXTO_EM_ANDAMENTO = 'A emissão desta garantia já está em andamento. Não chame de novo neste turno. Diga ao cliente que está ' \
                       'saindo e que você avisa.'.freeze
  TEXTO_INCERTA = 'situacao: em_conferencia. A seguradora não confirmou a emissão, e ela pode ter saído. NÃO chame de novo e não ' \
                  'diga que emitiu nem que falhou. Diga ao cliente que a seguradora está confirmando e que ele recebe por aqui. A ' \
                  'nota para a equipe já foi deixada.'.freeze
  TEXTO_RECUSADA = 'A seguradora não concluiu a emissão, e nada foi emitido. Não tente de novo. Diga ao cliente em uma frase que a ' \
                   'equipe conclui com ele e passe a conversa. A nota para a equipe já foi deixada.'.freeze
end
