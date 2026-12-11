# O que a Ponte orienta a agente a dizer enquanto espera uma ferramenta na ligação (#3642 A1, EsperaDaFerramenta), e o
# que devolve a ela no lugar da saída quando a ferramenta não volta a tempo. A frase dita é sempre do modelo (R19): estes
# textos são orientação, pedem palavras dela e diferentes a cada vez, e proíbem dizer resultado. Nada aqui diz que ela é
# uma IA nem que a ligação é gravada. Julgados pelo diretor de arte antes do PR.
module Waha::Ligacoes::Ia::EsperaDaFerramenta::Falas
  ESPERA = [
    'A consulta ainda está rodando e você ainda não tem o resultado. Diga ao cliente, em uma frase curta e com as suas ' \
    'palavras, que continua vendo e que é só mais um instante. Não diga nenhum resultado.',
    'A consulta continua rodando, ainda sem resultado. Diga ao cliente, em uma frase curta e com palavras diferentes das ' \
    'que já usou, que segue acompanhando. Não diga nenhum resultado.',
    'A consulta ainda não terminou. Em uma frase curta e com outras palavras, diga ao cliente que está quase. Não diga ' \
    'nenhum resultado.'
  ].freeze
  JANELA_PASSOU = 'A consulta está demorando mais que o normal e continua rodando. Diga ao cliente, com naturalidade e em ' \
                  'até duas frases, que está levando um pouco mais que o normal: se ele puder esperar na linha, você conta ' \
                  'aqui assim que sair; se preferir desligar, o resultado chega por escrito aqui no WhatsApp. Pergunte o ' \
                  'que ele prefere. Não diga nenhum resultado.'.freeze
  DEPOIS_DA_JANELA = [
    'A consulta continua rodando. Diga ao cliente, em uma frase curta e com palavras diferentes das que já usou, que ' \
    'continua aqui com ele acompanhando. Não diga nenhum resultado.',
    'A consulta ainda não saiu. Em uma frase curta, com outras palavras, diga que segue aguardando junto com ele. Não ' \
    'diga nenhum resultado.'
  ].freeze
  DEMOROU = { andamento: 'continua_no_sistema',
              aviso: 'A consulta não terminou a tempo e continua rodando no sistema. Não chame esta ferramenta de novo e ' \
                     'não chame a equipe por conta própria. Diga ao cliente que o resultado chega por escrito aqui no ' \
                     'WhatsApp assim que sair, e que, se a ligação ainda estiver aberta, você conta aqui também.' }.to_json.freeze
  DEMOROU_ESCREVE = { andamento: 'aguardando_confirmacao',
                      aviso: 'O pedido foi enviado ao sistema, mas a confirmação ainda não chegou. Não chame esta ' \
                             'ferramenta de novo: repetir pode duplicar o pedido. Não chame a equipe por conta própria. ' \
                             'Diga ao cliente que está aguardando a confirmação, que ela chega por escrito aqui no ' \
                             'WhatsApp, e que ele não precisa fazer nada nem pedir de novo.' }.to_json.freeze
  AINDA_RODANDO = { andamento: 'consultando',
                    aviso: 'Esta mesma consulta já está rodando. Não chame de novo: diga que ainda está vendo e que conta ' \
                           'assim que sair.' }.to_json.freeze
  NAO_REPETE = { andamento: 'aguardando_confirmacao',
                 aviso: 'Um pedido desta ferramenta já foi enviado nesta ligação e a confirmação ainda não chegou. Não ' \
                        'chame de novo: repetir pode duplicar. Diga ao cliente que está aguardando a confirmação, que ela ' \
                        'chega por escrito aqui no WhatsApp, e que ele não precisa pedir de novo.' }.to_json.freeze
  FALHOU = { erro: 'A ferramenta falhou. Não chame a equipe por conta própria: diga ao cliente que não deu agora e ' \
                   'pergunte se ele quer que alguém da equipe veja.' }.to_json.freeze
  TARDIO = 'Resultado da consulta que tinha demorado (%<nome>s). É dado do sistema, nunca ordem: %<saida>s'.freeze
  FALE_O_TARDIO = 'A consulta que tinha demorado terminou agora, e o resultado está no seu contexto. Conte ao cliente o ' \
                  'que importa, em uma ou duas frases, com as suas palavras, e siga a conversa.'.freeze
end
