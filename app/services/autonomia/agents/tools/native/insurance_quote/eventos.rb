# OS EVENTOS DA COTAÇÃO E OS FATOS QUE O MODELO LÊ SOBRE CADA UM (PR C).
#
# Até aqui esta ferramenta publicava, pelo motor, as frases que o cliente lia: a constante nossa ou a frase que
# o especialista escrevia no pedido (o nó `frases_ao_cliente`). Agora ela diz o QUE aconteceu e o motor dispara
# o evento (`Tools::Evento`); quem fala é a Lia, num turno de modelo, com a voz dela. Nada daqui chega ao cliente
# como está: é texto para o MODELO.
#
# OS FATOS SÃO DE CLASSE e saem da LINHA (`run.handle`): o evento de falha sai mesmo com o agente apagado. Nunca
# levam dado pessoal: nomes de campo, o motivo que o adapter escreveu, a lista de ramos, o fato da renovação sem
# bônus. O que a busca do segurado achou não entra (ela só roda na conferência, e não deixa nada no handle).
module Autonomia::Agents::Tools::Native::InsuranceQuote::Eventos
  extend ActiveSupport::Concern

  # O motivo da recusa do envio -> o tipo do evento. Formulário indisponível não é dado que a pessoa deve: o evento é
  # `falhou`, com fatos próprios (`SEM_FORMULARIO`), porque pedir de novo daria a mesma recusa. Motivo fora da tabela
  # também é `falhou`.
  EVENTO_DA_RECUSA = {
    'faltam_dados' => 'falta_dado', 'json_invalido' => 'falta_dado', 'sem_veiculo' => 'falta_dado',
    'ramo_desconhecido' => 'ramo_desconhecido', 'formulario_indisponivel' => 'falhou',
    # Conversa 7150: o ramo sem especialista vai para a equipe, como a falha (`RamoSemEspecialista`).
    'ramo_sem_especialista' => 'falhou'
  }.freeze

  # Dito ao modelo junto de todo fato que fala de arquivo enviado: a ordem entre o arquivo e a mensagem, no canal, não
  # é a ordem em que foram gravados.
  ORDEM_DO_ARQUIVO = 'O arquivo pode chegar à pessoa antes ou depois da sua mensagem: não diga em que ponto da conversa ' \
                     'ele está.'.freeze

  FATOS = {
    'cotacao_comecou' => 'A cotação pedida nesta conversa foi recebida e está sendo feita agora. Ainda não se sabe o que as ' \
                         'seguradoras vão responder, e o resultado chega nesta conversa quando ficar pronto.',
    # A ORDEM DO ARQUIVO NÃO É GARANTIDA (chat#641, 25/09/2026). O comparativo é gravado antes da fala da Lia, mas no
    # WhatsApp o upload do PDF atrasa a entrega, e ele chega depois do texto. "Logo acima" aqui virou "está no PDF
    # acima" na fala, e a fala mentia. O fato diz que o arquivo foi enviado, e não onde ele aparece.
    #
    # DADO SECO, NÃO PROSA (item 6 da auditoria de voz, 26/09/2026). "O comparativo em PDF com as opções acabou de ser
    # enviado" era uma frase pronta, e a Lia a devolvia quase igual a cada cotação. Agora são fatos rotulados, e o que
    # só vale para esta cotação (quantas trouxeram preço, o pedido, as outras do mesmo pedido) vem de `fatos_do_resultado`.
    'concluida' => "Situação: terminou. Arquivo enviado nesta conversa: o comparativo em PDF das seguradoras. #{ORDEM_DO_ARQUIVO} " \
                   'Valores de cada seguradora: com o especialista, que os lê sem cotar de novo.',
    # A LIA RESOLVE SOZINHA (conversa 7057, 24/09/2026): sem o PDF ela mandava a pessoa pedir os valores, e a pessoa
    # ficava sem o que pediu. O turno de evento pode consultar o especialista (`ResponderAoEvento`), e é isso que ela faz.
    # Vale quando NÃO há nova tentativa do arquivo; com ela, os fatos são os de `ARQUIVO_A_CAMINHO`.
    'valores_guardados' => 'A cotação terminou com preços, mas o comparativo em PDF não pôde ser enviado. Consulte agora o ' \
                           'especialista do ramo, que lê os valores sem cotar de novo, e mande à pessoa nesta resposta as ' \
                           'opções com seguradora e preço, como ele devolver. Não fale do PDF nem peça que ela peça. Se a ' \
                           'pessoa pedir as opções em arquivo, diga que manda assim que ficar pronto, sem dar prazo.',
    # O QUE DEU ERRADO VAI PARA A EQUIPE (decisão do CEO, 23/09/2026). A passagem é do CRM: o gatilho do funil é a
    # própria fala da Lia de que vai encaminhar para alguém da equipe, e aí o CRM atribui a conversa. O prazo esgotado
    # com o comparativo entregue não é erro: a pessoa tem as opções de quem respondeu.
    'falhou' => 'A cotação não pôde ser concluída agora, e nenhuma opção chegou à pessoa. Diga que vai encaminhar para ' \
                'alguém da equipe continuar, sem prazo e sem narrar o que falhou.',
    # A INCERTA NÃO OFERECE REFAZER (revisão da chat#608): a cotação pode existir e já ter sido paga no portal, e o
    # pedido novo não é barrado como repetido (a execução fecha sem entrega). Não se sabe se deu: não se diz que não deu.
    'incerta' => 'Não foi possível confirmar se o pedido chegou às seguradoras, e nenhuma opção chegou à pessoa até ' \
                 'agora. Diga que não conseguiu confirmar e que vai encaminhar para alguém da equipe conferir, sem afirmar ' \
                 'que não deu, sem oferecer cotar de novo e sem prazo.',
    # NINGUÉM TROUXE PROPOSTA (chat#612, decisão do CEO de 23/09/2026): a Lia não fala de recusa nem de motivo com o
    # cliente. O que as seguradoras escreveram vai para a equipe numa nota interna (`NotaDaEquipe`), e a fala dela de
    # que vai encaminhar é o gatilho da passagem no CRM, como em `falhou`.
    'sem_aceitacao' => 'A cotação terminou, e nenhuma seguradora trouxe proposta desta vez. Não fale de recusa, de risco, ' \
                       'de aceitação nem de motivo, e não ofereça cotar de novo. Diga que vai encaminhar para alguém da ' \
                       'equipe olhar a melhor alternativa, sem prazo.',
    'encerrada_por_prazo' => 'Situação: terminou. Arquivo enviado nesta conversa: o comparativo em PDF das seguradoras. ' \
                             "#{ORDEM_DO_ARQUIVO} Valores de cada seguradora: com o especialista, que os lê sem cotar de novo.",
    # O PDF QUE CHEGA DEPOIS NÃO CHEGA MUDO (#3478). No fecho a Lia em geral disse que mandaria o arquivo
    # (`ARQUIVO_A_CAMINHO`), mas não sempre (fecho antes do deploy, nota ao atendente): quem confere é ela, na conversa.
    'comparativo_tardio' => 'Situação: a cotação já tinha terminado. Arquivo enviado agora nesta conversa: o PDF com a ' \
                            "comparação das seguradoras. #{ORDEM_DO_ARQUIVO} Diga numa frase curta que mandou o " \
                            'arquivo com as opções da cotação: se na conversa você já tinha dito que mandaria, é essa ' \
                            'promessa que se cumpre; se não, é para ela guardar ou olhar com calma. Não diga que atrasou ' \
                            'ou que houve falha. Se as opções com preço já estão na conversa, não repita os preços. Se a ' \
                            'pessoa já se despediu, uma frase basta.',
    # O ARQUIVO PROMETIDO NÃO SAIU DE VEZ (#3478): as três tentativas do `EntregaTardiaJob` falharam. A pessoa espera o
    # arquivo; sem esta fala, ela fica sem as opções. A Lia manda em texto, como no fecho sem nova tentativa.
    'comparativo_nao_saiu' => 'Situação: a cotação já tinha terminado, e o arquivo com a comparação não pôde ser gerado. ' \
                              'Se as opções com preço já estão na conversa, não as repita: se você tinha dito que mandaria ' \
                              'o arquivo, diga numa frase curta que ele não ficou pronto e que as opções são as que já ' \
                              'mandou; se não, não diga nada sobre arquivo. Se as opções ainda não estão na conversa, ' \
                              'consulte agora o especialista do ramo, que lê os valores sem cotar de novo, e mande à ' \
                              'pessoa nesta resposta as opções com seguradora e preço; se você tinha dito que mandaria o ' \
                              'arquivo, diga numa frase curta que ele não ficou pronto e que as opções seguem aqui mesmo. ' \
                              'Não narre o que falhou e não dê prazo.'
  }.freeze
  # O PDF É O PRINCIPAL (decisão do Rodrigo, 08/12/2026, conversa 13 da conta 53). Com a nova tentativa do arquivo
  # agendada (`Encerramento::ENTREGA_TARDIA_KEY`), a Lia não despeja os preços no fecho: diz que o arquivo vem em
  # seguida, e só passa os preços em texto se a pessoa pedir. Se o arquivo não sair de vez, `comparativo_nao_saiu`.
  ARQUIVO_A_CAMINHO = 'A cotação terminou com preços. O comparativo em PDF ainda está sendo gerado e vai ser enviado ' \
                      'nesta conversa sozinho, quando ficar pronto. Diga numa frase curta que a cotação ficou pronta e ' \
                      'que você manda o arquivo com as opções assim que ele ficar pronto, sem dar prazo. Não mande ' \
                      'preços nesta resposta. Se a pessoa pedir os valores antes do arquivo, consulte o especialista do ' \
                      'ramo, que os lê sem cotar de novo, e mande as opções com seguradora e preço.'.freeze
  # QUEM FICOU SEM PROPOSTA NÃO É ASSUNTO DO CLIENTE (chat#638, decisão do CEO de 24/09/2026): nem recusa, nem prazo, nem
  # instabilidade. A frase "não responderam a tempo, não foi recusa do risco" que estava nos fatos chegava ao cliente
  # quase igual. Quem fica sabendo é a equipe, pela nota interna (`NotaDaEquipe`).
  SEM_QUEM_FICOU_DE_FORA = 'Não fale de seguradora que ficou sem proposta, nem de prazo, recusa ou motivo.'.freeze
  COM_RESULTADO = %w[concluida valores_guardados encerrada_por_prazo comparativo_nao_saiu].freeze
  PEDIDO_AS_SEGURADORAS = 'Pedido às seguradoras, a partir do que a pessoa pediu:'.freeze
  NEM_SEMPRE_COTADO = 'O que cada seguradora cotou pode ser diferente do pedido, e está com o especialista.'.freeze

  # FORMULÁRIO INDISPONÍVEL (revisão da chat#608): pedir de novo daria a mesma recusa, então não se oferece.
  SEM_FORMULARIO = 'A cotação não pôde ser aberta agora: o formulário deste tipo de seguro não está disponível. Nenhuma ' \
                   'opção chegou à pessoa. Não ofereça cotar de novo agora: diga que vai encaminhar para alguém da ' \
                   'equipe continuar, sem prazo.'.freeze

  # Só em renovação de auto cotada sem a classe de bônus. Sem número e sem promessa de desconto: o quanto o bônus
  # abate é decisão de cada seguradora.
  SEM_BONUS = 'Esta renovação foi cotada sem a classe de bônus da apólice atual: os preços são os de quem faz o primeiro ' \
              'seguro. Com a classe de bônus, que está na apólice, a cotação pode ser refeita, e costuma sair melhor.'.freeze

  # RAMO SEM ESPECIALISTA NO ENVIO (conversa 7150, 26/09/2026): a conferência não rodou e o envio recusou. Quem cuida
  # do seguro é a equipe, e a fala da Lia de que vai encaminhar é o gatilho da passagem no CRM.
  FATOS_SEM_ESPECIALISTA = 'A cotação não foi aberta: este tipo de seguro não é cotado pela IA nesta conta, e quem ' \
                           'cuida dele é a equipe da corretora. Nenhuma opção chegou à pessoa. Não peça dados e não ' \
                           'ofereça cotar: diga que vai encaminhar para alguém da equipe, sem prazo.'.freeze
  # A recusa do envio que vira `falhou` e tem fatos próprios. O resto usa os de `falhou`.
  FATOS_DA_FALHA = { 'formulario_indisponivel' => SEM_FORMULARIO, 'ramo_sem_especialista' => FATOS_SEM_ESPECIALISTA }.freeze

  FALTA_JSON = 'A cotação não foi aberta: os dados do ramo que o especialista mandou não puderam ser lidos. Confira com o ' \
               'especialista o que falta e pergunte à pessoa só o que ninguém disse ainda.'.freeze
  FALTA_PREFIXO = 'A cotação não foi aberta: falta dado que a pessoa precisa dar. O que a conferência apontou:'.freeze

  # `module ClassMethods` em vez de `class_methods do`, como em `Declaracao`: mesmo efeito no concern, e um módulo não
  # tem o teto de linhas de bloco (os fatos do resultado, item 6 da auditoria de voz, passaram dele).
  module ClassMethods
    # -> os fatos do evento `tipo` desta execução, para o modelo (`Native::Base.fatos_do_evento`), começando pelo
    # seguro e pelo bem (chat#612): com vários bens cotados na conversa, a Lia precisa saber de qual é a notícia. O
    # identificador do bem é nosso, e a frase que segue diz como chamá-lo (item 5A, `Faixa::NOME_NA_CONVERSA`).
    def fatos_do_evento(tipo, run)
      faixa = ::Autonomia::Insurance::Faixa
      ["Cotação de #{faixa.descricao(run)}.", (faixa::NOME_NA_CONVERSA if faixa.item(run)),
       fatos_do_tipo(tipo.to_s, run)].compact.join(' ')
    end

    private

    def fatos_do_tipo(tipo, run)
      handle = run.handle.to_h
      case tipo
      when 'falta_dado' then fatos_da_falta(handle)
      when 'ramo_desconhecido' then "A cotação não foi aberta. #{self::RAMO_DESCONHECIDO}"
      when 'falhou' then fatos_da_falha(handle)
      else COM_RESULTADO.include?(tipo) ? fatos_com_resultado(tipo, run) : FATOS[tipo].to_s
      end
    end

    # O desfecho com resultado: o fato do tipo, o que só vale para esta cotação, o aviso sem bônus quando houver, e por
    # último o que a Lia não diz de quem ficou sem proposta.
    def fatos_com_resultado(tipo, run)
      sem_bonus = run.handle.to_h[self::SEM_BONUS_KEY].present?
      [fato_principal(tipo, run), *fatos_do_resultado(run), (SEM_BONUS if sem_bonus), SEM_QUEM_FICOU_DE_FORA].compact.join(' ')
    end

    # O fecho sem PDF com a nova tentativa agendada promete o arquivo (`ARQUIVO_A_CAMINHO`); sem ela, manda os preços.
    def fato_principal(tipo, run)
      arquivo_a_caminho = tipo == 'valores_guardados' &&
                          run.handle.to_h[::Autonomia::Agents::Tools::Encerramento::ENTREGA_TARDIA_KEY].present?
      arquivo_a_caminho ? ARQUIVO_A_CAMINHO : FATOS[tipo]
    end

    # O QUE SÓ VALE PARA ESTA COTAÇÃO (item 6 da auditoria de voz, 26/09/2026): quantas seguradoras trouxeram preço
    # (`DELIVERED_KEY`, a união das consultas), o que a pessoa pediu para este bem e entrou ou não coube (os parâmetros
    # `pedido_que_entrou` e `pedido_que_nao_coube`, gravados na execução) e as outras cotações do mesmo pedido.
    # O PEDIDO NÃO É O QUE FOI COTADO (revisão adversarial, 26/09/2026): o especialista o escreve antes de o adapter
    # transformar a entrada e antes de as seguradoras responderem. O fato diz o que foi pedido, e que o cotado de cada
    # uma pode ser outro e está com o especialista.
    def fatos_do_resultado(run)
      com_preco = Array(run.handle.to_h[self::DELIVERED_KEY]).size
      pedido = run.arguments.to_h.stringify_keys
      [("Seguradoras que trouxeram preço: #{com_preco}." if com_preco.positive?),
       fato_do_pedido(PEDIDO_AS_SEGURADORAS, pedido['pedido_que_entrou']),
       (NEM_SEMPRE_COTADO if pedido['pedido_que_entrou'].present?),
       fato_do_pedido('Do pedido da pessoa, não coube:', pedido['pedido_que_nao_coube']),
       ::Autonomia::Insurance::CotacoesDoMesmoPedido.fatos(run)]
    end

    def fato_do_pedido(rotulo, texto)
      texto = texto.to_s.squish
      texto.empty? ? nil : "#{rotulo} #{texto.delete_suffix('.')}."
    end

    # Formulário indisponível recusaria de novo: não se oferece pedir outra vez.
    def fatos_da_falha(handle)
      FATOS_DA_FALHA.fetch((handle['recusa'] || handle['motivo']).to_s, FATOS['falhou'])
    end

    # A recusa desta versão traz os `problemas` (campo e motivo, como a conferência os produz); a da versão
    # anterior à PR C só traz os nomes em `faltando`, e o texto velho em `pedido`, que não é reaproveitado.
    def fatos_da_falta(handle)
      motivo = (handle['recusa'] || handle['motivo']).to_s
      return FALTA_JSON if motivo == 'json_invalido'
      return "#{FALTA_PREFIXO} #{self::SEM_VEICULO}" if motivo == 'sem_veiculo'

      "#{FALTA_PREFIXO} #{itens_da_falta(handle).join('; ').presence || 'o adapter não disse qual campo'}."
    end

    def itens_da_falta(handle)
      problemas = Array(handle['problemas']).select { |item| item.is_a?(Hash) }
      return problemas.map { |item| "#{campo_com_rotulo(item['campo'])}: #{item['motivo']}" } if problemas.any?

      Array(handle['faltando']).map { |campo| campo_com_rotulo(campo) }
    end

    def campo_com_rotulo(campo)
      self::ROTULOS[campo.to_s] ? "#{campo} (#{self::ROTULOS[campo.to_s]})" : campo.to_s
    end
  end

  private

  # O handle desta execução é o de uma recusa do envio? A versão anterior à PR C gravava o texto em `pedido`.
  def recusa?(handle)
    handle['recusa'].present? || handle['pedido'].present?
  end

  def evento_da_recusa(handle)
    EVENTO_DA_RECUSA.fetch((handle['recusa'] || handle['motivo']).to_s, 'falhou')
  end
end
