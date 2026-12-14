require 'rails_helper'

# O MANUAL DO ESPECIALISTA DE AUTO — entrega 3 do Agente de Cotação, termos 2 a 6.
#
# O texto é aprovado pelo PO e vive em `instrucoes/especialista_auto.md`. O que esta spec guarda não
# é o texto: é que ele NÃO PROMETE O QUE O CÓDIGO NÃO TEM. Duas mentiras já rodaram em produção: o
# manual mandava refazer a cotação com outra franquia quando a franquia não tinha por onde viajar, e
# listava valores de cobertura que não batiam com o pacote enviado. Cada promessa do texto está
# amarrada, pela frase exata, ao que a sustenta — a frase some do texto, a tabela reprova; a
# capacidade some do código, a tabela reprova. E o manual que vale é o do DEPLOY: um agente já
# criado o recebe sem ser recriado (termo 5), e um criado do zero nasce com o mesmo (termo 6).
#
# PROVA POR MUTAÇÃO (`mutacoes_e3.py`): promessa falsa acrescentada ao texto, valor de cobertura de
# volta, ferramenta tirada do especialista, `coverage` fora da entrada, runtime lendo a coluna —
# cada uma reprova um exemplo daqui.
# O FORMULÁRIO E A ENTRADA, que é o que as promessas consultam. Mora separado da tabela porque são
# duas coisas: ler o que o adapter expõe ao modelo, e escrever a promessa que depende disso. A tabela
# só cresce, e misturar as duas fazia o módulo passar de 100 linhas a cada entrega.
module FormularioDoEspecialista
  SCHEMA = Autonomia::Insurance::Connector::Mock::SCHEMA_AUTO

  def campos
    @campos ||= SCHEMA['campos'].index_by { |c| c['campo'] }
  end

  # Só conta o que o MODELO RECEBE: campo presente no schema mas fora do formulário (`NAO_EXPOSTOS`)
  # é promessa sem capacidade do mesmo jeito.
  def expostos
    @expostos ||= Autonomia::Insurance::Parametros.new(SCHEMA).caminhos
  end

  def garagem_de_casa
    campo('vehicle.garageAtHome')
  end

  def portoes_no_dominio?
    garagem_de_casa['valores'].values_at('1', '2').all? { |v| v.match?(/portão/i) }
  end

  def campo(nome)
    raise "o formulário do especialista não expõe #{nome}" unless expostos.include?(nome)

    campos.fetch(nome) { raise "o schema do adapter não tem #{nome}" }
  end

  # Os campos de LISTA FECHADA que o modelo enxerga — a classe inteira de que fala a regra do
  # assunto pela metade (#525), não um campo escolhido a dedo.
  def de_lista_fechada
    @de_lista_fechada ||= expostos.filter_map { |nome| campos[nome] }.select { |c| c['valores'].present? }
  end

  # A descrição COMO O MODELO A RECEBE (`Parametros`), não como ela está no schema: é nela que as
  # opções da lista viajam, e é o que sustenta "as opções vêm sempre da própria ferramenta".
  def descricao_no_formulario(nome)
    grupo, folha = nome.split('.', 2)
    Autonomia::Insurance::Parametros.de_auto(SCHEMA)
                                    .find { |g| g['name'] == grupo }['properties']
                                    .find { |p| p['name'] == folha }['description']
  end

  def valores(nome)
    campo(nome)['valores'].to_h
  end

  def cotacao
    Autonomia::Agents::Tools::Native::InsuranceQuote
  end

  def grupos_da_entrada
    Autonomia::Insurance::QuoteInput::GRUPOS_DE_AUTO
  end

  # A entrada como o `QuoteInput` a monta para auto — é ela que chega ao adapter.
  def entrada_de_auto(params)
    Autonomia::Insurance::QuoteInput.new(produto: 'auto', params: params, dados: {}, commission_percent: nil).to_h
  end
end

# DOIS ARQUIVOS, UM MANUAL (#525). O que o especialista lê é o bloco comum e, depois, o manual do
# ramo — e é sobre esse TEXTO MONTADO que as âncoras valem. Ancorar só no arquivo de auto bastava
# enquanto tudo morava nele; com a regra comum em outro arquivo, a mesma tabela passaria verde com o
# bloco comum vazio, e a garantia se perderia justamente na mudança. O nome do arquivo do ramo vem
# do `ESPECIALISTAS`, não repetido aqui: é a mesma entrada que o deploy entrega ao especialista.
module ArquivosDoEspecialista
  BUILDER = Autonomia::Insurance::QuoteAgent::Builder
  DO_RAMO = BUILDER::ESPECIALISTAS.find { |e| e[:slug] == 'cotacao_auto' }.fetch(:arquivo)
  RAMO = BUILDER::INSTRUCOES.join(DO_RAMO)
  COMUM = BUILDER::INSTRUCOES.join(BUILDER::ARQUIVO_COMUM_DO_ESPECIALISTA)
end

module ManualDoEspecialistaDeAuto
  extend FormularioDoEspecialista

  ARQUIVO = ArquivosDoEspecialista::RAMO
  BLOCO_COMUM = ArquivosDoEspecialista::COMUM
  SCHEMA = FormularioDoEspecialista::SCHEMA

  # CADA PROMESSA, PELA FRASE EXATA, E O QUE A SUSTENTA. A frase é a âncora: se o texto mudar e a
  # frase sumir, o exemplo reprova — a tabela não pode envelhecer em silêncio.
  PROMESSAS = {
    'consulte-a' => lambda {
      Autonomia::Insurance::QuoteAgent::Builder::TOOLS_DO_ESPECIALISTA.include?('consultar_placa') &&
        Autonomia::Agents::Tools::Registry.find('consultar_placa').present?
    },
    "a cotação consulta a\nplaca sozinha" => -> { cotacao.private_instance_methods.include?(:com_veiculo) },
    'A conferência é grátis e a cotação é paga' => lambda {
      cotacao.instance_methods.include?(:precheck) &&
        Autonomia::Insurance::Connector::Mock.instance_methods.include?(:quote_validate)
    },
    # A RECUSA DE VALOR É CORRIGIDA NO TURNO (#585): só é cumprível se o texto que volta ao modelo traz
    # os aceitos que o adapter escreveu, e se ele volta DENTRO do turno (a conferência, não o `start`).
    '**Valor fora da lista, com os aceitos na própria recusa, é você quem troca:**' => lambda {
      motivo = '2000 não existe nesta cobertura. Os aceitos são: 1 (completa), 4 (básica).'
      texto = cotacao.allocate.send(:conferencia_para_o_modelo, [{ 'campo' => 'coverage.assistance24h', 'motivo' => motivo }])
      texto.include?(motivo) && cotacao.instance_methods.include?(:precheck)
    },
    # QUEM DIZ SE A COTAÇÃO ABRIU É O SISTEMA (#585): a frase que o `Runner` acrescenta ao principal.
    '**Enquanto a cotação não abrir, não diga que está cuidando dela.**' => lambda {
      Autonomia::Agents::Specialists::Runner::COTACAO_NAO_ABERTA.include?('Não diga ao cliente que vai cotar')
    },
    'basta mandar o PDF, que você tira tudo de lá' => -> { Autonomia::Agents::Specialists::Materia::MAX_DOCUMENTOS.positive? },
    'Cada parâmetro da ferramenta de cotação traz, escrito nele' => lambda {
      folhas = Autonomia::Insurance::Parametros.de_auto(SCHEMA).flat_map { |g| g['properties'] || [g] }
      folhas.any? && folhas.all? { |f| f['description'].present? }
    },
    'quer franquia maior' => -> { campo('coverage.deductibleType') && grupos_da_entrada.include?('coverage') },
    'mais cobertura de terceiros' => -> { campo('coverage.propertyDamage') && campo('coverage.bodilyInjury') },
    'incluir a filha que dirige' => -> { %w[vehicle.youngDriver vehicle.youngDriverAge vehicle.youngDriverGender].all? { |n| campo(n) } },
    'lembrou que tem rastreador' => -> { valores('vehicle.trackerCode').any? },
    'Antifurto tem a mesma armadilha' => -> { valores('vehicle.antiTheftCode').any? },
    # APÓLICE EM NOME DE TERCEIRO (#400). A regra manda separar o que é do VEÍCULO, que serve, do que
    # é do DONO, que não se transfere. Cada metade tem a sua âncora: sumiu a de cima, o formulário
    # não tem mais onde escrever o que se aproveita; sumiu a de baixo, a cotação seria marcada como
    # renovação com bônus alheio — e o preço não se sustenta na emissão.
    'placa, CEP, modelo, ano' => lambda {
      %w[vehicle.plate vehicle.overnightZipCode vehicle.fipeCode vehicle.modelYear].all? { |n| campo(n) }
    },
    # OS SINISTROS DA APÓLICE (#514). Em 11/09/2026, execução 8, a mesma apólice HDI em PDF trouxe
    # `previousClaimsCount=1` — o especialista leu e mandou. Em 12/09 a #411 FECHOU a lista do que se
    # extrai do documento ("os três dados da apólice e os do veículo"), para impedir a cópia das
    # coberturas; os sinistros, que nunca tinham estado em lista nenhuma, saíram junto com elas. Em
    # 19/09/2026, execução 38, mesma apólice ("Qtde Sinistros :1"), mesma renovação: companhia 657,
    # bônus 9, número e vigência vieram, e `quotation.previousClaimsCount` saiu vazio. A lista volta a
    # nomeá-los, nas duas frases em que ela aparece.
    #
    # AS DUAS ÂNCORAS DOS SINISTROS: há onde escrevê-los, o campo VIAJA na entrada, e continua OPCIONAL.
    # A EXCEÇÃO DO PORTÃO (CEO, 19/09/2026): campo opcional, e os dois valores da pergunta são os do domínio.
    'o portão é eletrônico ou manual' => -> { garagem_de_casa['obrigatorio'] == false && portoes_no_dominio? },
    "a quantidade de\nsinistros da vigência anterior" => lambda {
      campo('quotation.previousClaimsCount')['obrigatorio'] == false && grupos_da_entrada.include?('quotation') &&
        entrada_de_auto('quotation' => { 'previousClaimsCount' => 1 }).dig('quotation', 'previousClaimsCount') == 1
    },
    "os três dados da apólice, o\nbônus, os sinistros, os do veículo e as coberturas dela" => lambda {
      %w[quotation.previousInsurerCode quotation.previousPolicyNumber quotation.previousPolicyEndDate
         quotation.bonusClass quotation.previousClaimsCount].all? { |n| campo(n) } && grupos_da_entrada.include?('coverage')
    },
    # E a descrição de cada um diz o mesmo (revisão da #624): "true quando o cliente JÁ TEM seguro", sozinho, com a
    # apólice em nome da esposa, marcava renovação e mandava o bônus dela.
    'sem marcar renovação, sem bônus e sem histórico de sinistros' => lambda {
      %w[quotation.isRenewal quotation.bonusClass quotation.previousClaimsCount].all? do |n|
        campo(n)['obrigatorio'] == false && campo(n)['descricao'].to_s.include?('em nome de outra pessoa')
      end
    },
    # O AVISO SÓ É VERDADE SE A AUSÊNCIA FOR AUSÊNCIA: não marcar renovação e não mandar bônus tem de
    # significar seguro novo sem bônus, não um padrão preenchido em silêncio. O aviso automático da
    # ferramenta (`AVISO_SEM_BONUS`) não cobre este caso — ele exige `sem_bonus?`, que é renovação
    # marcada —, então quem avisa é este texto.
    'a cotação saiu sem bônus porque a apólice está em outro nome' => lambda {
      vazia = Autonomia::Insurance::AutoRenewal.new({})
      !vazia.renovacao? && vazia.bonus.nil? && !vazia.sem_bonus?
    },
    # O CAMINHO LEGÍTIMO É EXPRESSÁVEL — e é isso que impede a regra de virar recusa. Cotar no nome
    # de quem o cliente indicou, com o bônus DELA e a apólice DELA, tem de caber no MESMO pedido: o
    # CPF que o especialista escreve é o único que decide o segurado, e o bloco de renovação viaja
    # junto e intacto. `QuoteInput` recebe produto, params, dados e comissão — nada da conversa, nada
    # do contato —, então não há por onde o interlocutor sobrescrever o segurado. Se essa assinatura
    # ganhasse o contato, ou se a renovação deixasse de acompanhar um segurado diferente de quem
    # digita, o texto estaria mandando recusar o caso legítimo.
    # (chat#591: `grupos_do_ramo` entrou na assinatura. São os nomes de grupo do schema do adapter,
    # guardado na conexão; também não vem da conversa nem do contato.)
    'Compare o titular da apólice com o SEGURADO DESTA COTAÇÃO' => lambda {
      renovacao = { 'isRenewal' => true, 'bonusClass' => 9, 'previousInsurerCode' => '4',
                    'previousPolicyNumber' => '01.142.431.056070' }
      entrada = entrada_de_auto('cpf' => '318.472.905-11', 'nome' => 'Ana Paula Ribeiro',
                                'quotation' => renovacao)

      Autonomia::Insurance::QuoteInput.instance_method(:initialize).parameters.map(&:last) ==
        %i[produto params dados commission_percent grupos_do_ramo] &&
        entrada.dig('insured', 'document') == '31847290511' &&
        entrada.dig('insured', 'name') == 'Ana Paula Ribeiro' &&
        entrada['quotation'] == renovacao &&
        Autonomia::Insurance::AutoRenewal.new('quotation' => renovacao).bonus == 9
    },
    # POR QUE ELE ESTÁ NA LISTA DAS QUE PASSAM, e não na das que voltam vazias: nada neste
    # repositório confere de quem é o CPF. A entrada leva o que o modelo escreveu, seja de quem for,
    # e o `quotation` do titular — bônus e sinistros — viaja no mesmo pedido. A recusa, quando vem, é
    # na emissão, longe daqui. É a mesma capacidade que sustenta o caso legítimo acima: o código não
    # distingue os dois, e por isso quem distingue é o texto.
    'Segurado trocado pelo titular do documento.' => lambda {
      entrada = entrada_de_auto('cpf' => '296.562.576-34',
                                'quotation' => { 'isRenewal' => true, 'bonusClass' => 9 })

      grupos_da_entrada.include?('quotation') &&
        entrada.dig('insured', 'document') == '29656257634' &&
        entrada.dig('quotation', 'bonusClass') == 9
    },
    # O CAMINHO CERTO EXISTE E É LEGAL. Alguém tem de ser escrito no segurado — `insured.document` é
    # obrigatório no formulário, e o erro é o DOCUMENTO escolher quem —, mas levar o bônus e o
    # histórico do titular não é obrigatório: os dois campos são opcionais. Se virassem exigência,
    # este item proibiria a única saída que sobrou para a apólice de terceiro.
    'Deixa o documento escolher o segurado: cota em nome de quem o cliente não indicou.' => lambda {
      campo('insured.document')['obrigatorio'] == true && expostos.include?('insured.name') &&
        %w[quotation.bonusClass quotation.previousClaimsCount].all? { |n| campo(n)['obrigatorio'] == false }
    },
    # COBERTURA COPIADA DA APÓLICE (#410). Em 12/09/2026 o documento trouxe o quadro de coberturas e
    # o pedido saiu com ele: dezessete seguradoras acionadas, nenhum preço; minutos depois, com as
    # coberturas padrão, nove preços. A regra nova tem duas metades, e cada uma é uma capacidade.
    # NÃO MANDAR precisa ser legal: todo campo de cobertura exposto — e o percentual da tabela de
    # referência, que é escolha de cobertura morando no grupo do veículo — é opcional. Se um deles
    # virar obrigatório, "a cotação sai com as coberturas padrão" deixa de ser verdade.
    #
    # O QUE ESTA ÂNCORA PROVA, E O QUE NÃO PROVA (P2 do Codex na #411). Ela lê o RETRATO local do
    # formulário (`Connector::Mock::SCHEMA_AUTO`, o arquivo `mock/schema_auto.json`), não o contrato
    # que roda: em produção o formulário vem de `Connection#quote_schema`, o schema que o adapter
    # devolveu na sincronização da conexão. Torne uma cobertura obrigatória lá e deixe o retrato como
    # está — esta âncora continua verde. Ela prova que NO RETRATO as coberturas são opcionais, e que
    # ninguém as torna obrigatórias aqui dentro sem passar por esta tabela; ela NÃO detecta o dia em
    # que o contrato real exigir cobertura, que é justamente quando a promessa do manual viraria
    # mentira. Nada neste repositório compara os dois — o `http_contrato_real_spec` guarda só a
    # tradução camelCase da fronteira, com resposta simulada, e não lê schema nenhum.
    #
    # O contrato vive no outro repositório e o CI deste não o tem. O que dá para reproduzir sem tocar
    # no portal (`quoteSchema` do adapter é estático: sem sessão, sem rede, sem custo) é comparar os
    # dois à mão, e foi feito em 12/09/2026:
    #   (em autonomia-adapters, main) npx tsx src/cli/main.ts agger quote schema auto
    # Os 17 campos que a lambda confere — 16 `coverage.*` e o `vehicle.referencedValuePercent` —
    # saem de lá com `obrigatorio: false`, iguais ao retrato. A lacuna (ninguém refaz essa comparação
    # sozinho, e o retrato já está velho em dois campos de outro grupo) está registrada na #412.
    # OS TRÊS NÍVEIS DA COBERTURA (CEO, 21/09/2026): o pedido do cliente, a apólice anterior dele na
    # renovação, o pacote. Até aqui esta âncora sustentava o contrário, "Documento não é pedido" (#411,
    # 12/09), tirado de uma cotação que zerou por VALOR fora da lista e foi lida como "copiar zera". O
    # que a regra nova exige: os campos de cobertura continuam opcionais (senão não haveria pacote para
    # o que ninguém disse) e os que o portal restringe PUBLICAM a lista (a assistência é o que zerou
    # 12/09), senão "o que não existir na ferramenta você pergunta" seria impossível de cumprir. Prova o
    # retrato do adapter (`mock/schema_auto.json`), regenerado nesta PR a partir de adapters#71.
    # A APÓLICE EM OUTRO NOME TAMBÉM DÁ AS COBERTURAS (Rodrigo, 23/09/2026, #624): o Nivus com a apólice em nome de
    # outra pessoa saiu com o pacote, não com os 200 mil de danos da apólice. A frase e a descrição dos campos mudam
    # juntas (adapters, mesma regra): uma sem a outra é a contradição que o modelo resolve pelo lado errado.
    '**A apólice anterior do bem desta cotação, mesmo que ela esteja em nome de outra pessoa.**' => lambda {
      cobertura = expostos.select { |nome| nome.start_with?('coverage.') } + ['vehicle.referencedValuePercent']
      com_lista = %w[coverage.assistance24h coverage.glassCoverage coverage.rentalCarType coverage.deductibleType]
      # A descrição do parâmetro é a instrução mais perto da ação: "Só preencha se ele pediu" nos limites
      # de terceiros e no APP desmentia esta regra e deixava a apólice de fora (revisão da #584).
      copiaveis = %w[coverage.propertyDamage coverage.bodilyInjury coverage.moralDamage coverage.deathAccident
                     coverage.disabilityAccident vehicle.referencedValuePercent]
      cobertura.size > 1 && cobertura.all? { |n| campo(n)['obrigatorio'] == false } && com_lista.all? { |n| valores(n).any? } &&
        copiaveis.all? { |n| campo(n)['descricao'].to_s.include?('mesmo que ela esteja em nome de outra pessoa') }
    },
    # MEXER DEPOIS precisa existir: o grupo `coverage` chega ao envio. Fora da entrada, o pedido de
    # cobertura que o cliente já fez não teria por onde viajar na primeira cotação — e o ajuste que
    # ele pedir depois do primeiro preço seria adiado para nunca.
    'O que o cliente já pediu entra na primeira cotação' => -> { grupos_da_entrada.include?('coverage') },
    # A ASSISTÊNCIA QUE FICOU PARA TRÁS (conversa 5045, 21/09/2026): a apólice tinha o plano premium de
    # 2.000 km e a cotação saiu com o básico, porque o campo ficou em branco. "Leve o plano para o nível"
    # só é cumprível se a ferramenta publica os níveis.
    '**Todas as coberturas da apólice, inclusive as que não são valor em reais' => lambda {
      %w[coverage.assistance24h coverage.glassCoverage coverage.rentalCarType].all? { |n| valores(n).any? }
    },
    # SUBIR PARA A OPÇÃO QUE COBRE (regra do CEO, 21/09/2026, #585): "a primeira acima" e "a maior" só se
    # cumprem se a ferramenta publica as opções de cada cobertura de lista, com o rótulo que diz o tamanho.
    '**Todo valor tem de existir na sua ferramenta, e quem já tem seguro quer no mínimo o que tem.**' => lambda {
      %w[coverage.assistance24h coverage.glassCoverage coverage.rentalCarType coverage.deductibleType]
        .all? { |n| valores(n).any? && valores(n).values.all?(&:present?) }
    },
    "plano acima de todos os níveis (premium, VIP, um\nreboque mais longo do que os níveis dizem) vai para o maior" => lambda {
      valores('coverage.assistance24h').size > 1
    },
    'Renovação garantida' => -> { campo('quotation.isGuaranteedRenewal') },
    'Nunca chute a seguradora anterior' => -> { valores('quotation.previousInsurerCode').any? },
    'A mesma seguradora tem dois códigos' => -> { campo('quotation.previousInsurerCode')['descricao'].include?('DIFERENTE') },
    'associado a entidade de classe' => -> { campo('vehicle.isAssociate') },
    'com que frequência a moto é usada' => -> { campo('vehicle.usagePeriod') },
    'carroceria, tipo de carga e área de circulação' => lambda {
      %w[truck.bodyType truck.cargoType truck.circulationArea].all? { |n| campo(n) } && grupos_da_entrada.include?('truck')
    },
    'Empresa exige condutor, e exige o vínculo dele' => -> { campo('driver.document') && valores('driver.relationshipToInsured').any? },
    # O ERRO QUE A FRASE EVITA (20/09/2026, conversa 6982): o cliente deu nome, CPF, nascimento e sexo de
    # quem dirige, o especialista os escreveu no SEGURADO e deixou o condutor vazio, e a trava do adapter
    # recusou com "empresa não dirige". A âncora prova que os campos do condutor existem, separados dos
    # do segurado, e que a razão social não precisa ser perguntada (o nome do segurado é opcional).
    'O MOTORISTA vai nos campos do condutor' => lambda {
      %w[driver.name driver.document driver.birthDate driver.gender].all? { |n| campo(n) }
    },
    # A razão social não é perguntada porque o campo é `derivado` — quem o preenche é a busca por CNPJ
    # do adapter (adapters#68), e a conferência não cobra campo derivado.
    'A razão social você não pergunta e não inventa' => -> { campo('insured.name')['origem'] == 'derivado' },
    'Zero-quilômetro tem campo próprio' => -> { campo('vehicle.isZeroKm') },
    'Estado civil não tem "não informado"' => -> { valores('insured.maritalStatus').values.none? { |v| v.match?(/não informado/i) } },
    'FLEX não é GASOLINA' => -> { (valores('vehicle.fuelType').values & %w[FLEX GASOLINA]).size == 2 },
    'Garagem em casa não tem opção "0"' => -> { valores('vehicle.garageAtHome').any? && !valores('vehicle.garageAtHome').key?('0') },
    'Quilometragem é faixa, não número livre' => -> { valores('vehicle.monthlyMileageBand').any? },
    'manda o comparativo em PDF' => -> { cotacao.private_instance_methods.include?(:gerar_comparativo) },
    'a resposta está nas condições gerais: ferramenta dele' => lambda {
      Autonomia::Insurance::QuoteAgent::Builder::TOOLS_DO_PRINCIPAL.include?('consultar_condicoes_gerais')
    }
  }.freeze
end

# A REGRA DA LISTA FECHADA (#525, decisão do CEO de 20/09/2026), em módulo próprio pelo mesmo motivo
# que as frases: a tabela de cima só cresce, e engordá-la de novo a faria passar do teto de linhas.
#
# O PORTÃO ERA UM CASO; A REGRA É A CLASSE DELE, e por isso mora no bloco comum. Medido em
# 20/09/2026: 31 dos 84 campos do formulário de auto têm lista fechada. Quando o cliente levanta o
# assunto e a fala dele não determina a opção, o campo ia vazio e o preço saía sem um dado que ele
# deu — provado na conversa 6980, em que "o carro fica na garagem" virou `vehicle.garageAtHome`
# vazio.
module PromessaDaListaFechada
  extend FormularioDoEspecialista

  # AS CAPACIDADES QUE A REGRA SUPÕE, conferidas no campo do caso de produção:
  #   perguntar a opção só faz sentido se houver LISTA, com mais de uma opção nela;
  #   "sem resposta, o campo vai em branco" só é legal enquanto o campo for OPCIONAL;
  #   "as opções vêm sempre da própria ferramenta" só é verdade se elas chegarem ao modelo — e elas
  #   chegam dentro da DESCRIÇÃO que o `Parametros` monta, não no `valores` cru, que ele não expõe.
  # E a classe existe: mais de um campo exposto tem lista fechada. Se o formulário passasse a
  # entregar as listas de outro jeito, ou se este campo virasse obrigatório, a regra precisaria ser
  # reescrita — e este exemplo reprova antes.
  PROMESSAS = {
    'pergunte a opção antes de cotar' => lambda {
      opcoes = garagem_de_casa['valores'].values

      de_lista_fechada.size > 1 && opcoes.size > 1 && garagem_de_casa['obrigatorio'] == false &&
        opcoes.all? { |opcao| descricao_no_formulario('vehicle.garageAtHome').include?(opcao) }
    }
  }.freeze
end

# QUEM É O SEGURADO VALE EM TODO RAMO (paridade da jornada, 25/09/2026). A regra morava no manual de auto, com uma
# cópia parcial no de residencial e nada no de empresarial; agora mora no bloco comum (§D.1), e a promessa veio com
# ela. A âncora é o ARQUIVO do bloco comum, e não o texto montado de auto: tirada a regra do comum, este exemplo
# reprova mesmo que um manual de ramo ainda tenha uma cópia. A capacidade é a mesma de antes, a de auto, e mais a
# de que todo ramo tem onde escrever o documento do segurado: o parâmetro comum da ferramenta e o campo do
# formulário de residencial e de empresarial.
module PromessaDoSegurado
  extend FormularioDoEspecialista

  RAMOS = %w[cotacao_auto cotacao_residencial cotacao_empresarial].freeze

  module_function

  def documento_do_segurado_em_todo_ramo?
    cpf = Autonomia::Agents::Tools::Native::InsuranceQuote::Declaracao::COMUNS.find { |p| p['name'] == 'cpf' }
    mock = Autonomia::Insurance::Connector::Mock
    cpf['description'].include?('CPF ou CNPJ do segurado') &&
      [mock::SCHEMA_RESIDENCIAL, mock::SCHEMA_EMPRESARIAL].all? do |schema|
        schema['campos'].any? { |c| c['campo'] == 'segurado.cpfCnpj' && c['obrigatorio'] }
      end
  end

  # O texto que cada especialista de ramo lê, montado como em runtime.
  def manuais_montados
    RAMOS.map do |slug|
      arquivo = Autonomia::Insurance::QuoteAgent::Builder::ESPECIALISTAS.find { |e| e[:slug] == slug }.fetch(:arquivo)
      Autonomia::Insurance::QuoteAgent::Builder.instrucao_do_especialista(arquivo)
    end
  end

  PROMESSAS = {
    # SEGURADO TROCADO PELO TITULAR DO DOCUMENTO (#415). Em 12/09/2026, execução 20 da conversa 5045:
    # o cliente pediu "usa a apólice que te mandei, do William" e a cotação saiu no nome, no CPF, no
    # nascimento e no telefone do William, marcada como renovação, com a classe de bônus 9 e um
    # sinistro dele. A §4 dava precedência absoluta ao pedido do cliente e só excepcionava cobertura:
    # "usa a apólice do fulano" era lido como ORDEM, não como documento de terceiro, e a §6.2 nunca
    # disparava. Medido no caso de produção (`~/ops/agente-cotacao/teste-especialista/
    # caso-producao-5045/`): sem o parágrafo, 13 defeitos em 16 no bilhete que só repassa as palavras
    # do cliente; com ele, 0.
    #
    # A FRONTEIRA É REFERÊNCIA × INDICAÇÃO (P1 do Codex, 12/09). A primeira escrita desta regra dizia
    # que o segurado é SEMPRE a pessoa da conversa — e isso quebra caso legítimo e previsto no
    # próprio manual: cotar para a esposa com o CPF dela, cotar para empresa (§3), o "CPF do titular
    # ou CNPJ" da §4. O que o documento não pode é DECIDIR sozinho; quem o cliente indica de forma
    # explícita continua valendo.
    #
    # QUEM É O SEGURADO É O QUE O ESPECIALISTA ESCREVE, e chega assim ao portal: o `cpf` e o `nome`
    # que ele manda viram `insured.document` e `insured.name` na entrada, e o grupo `insured` viaja.
    # Se o grupo saísse da entrada, ou se o CPF deixasse de decidir quem é o segurado, a regra
    # perderia objeto. As SEIS coisas pessoais que ela proíbe copiar do documento são conferidas uma
    # a uma — proibir o que não existe no formulário seria texto sem alvo — e são as mesmas que o
    # contador da medição confere (`caso-producao-5045/medir.py`, `CAMPOS_PESSOAIS`). O ENDEREÇO são
    # três campos, não um: o CEP, o número e o complemento. Conferir só o CEP deixava o endereço do
    # titular entrar pelo número, e o `numero` solto ainda funde em `address.number` na entrada.
    'Para QUEM CONTRATA a ordem é outra: quem decide é o cliente, nunca o documento.' => lambda {
      entrada = entrada_de_auto('cpf' => '042.979.126-78', 'nome' => 'Rodrigo Silva',
                                'numero' => '294')

      grupos_da_entrada.include?('insured') &&
        entrada.dig('insured', 'document') == '04297912678' &&
        entrada.dig('insured', 'name') == 'Rodrigo Silva' &&
        entrada.dig('address', 'number') == '294' &&
        %w[insured.name insured.document insured.birthDate insured.maritalStatus insured.phone
           address.zipCode address.number address.complement].all? { |n| campo(n) } &&
        documento_do_segurado_em_todo_ramo?
    }
  }.freeze
end

RSpec.describe Autonomia::Insurance::QuoteAgent::Builder do
  # O TEXTO QUE O MODELO LÊ, montado como em runtime (#525): bloco comum + manual do ramo.
  let(:texto) { described_class.instrucao_do_especialista(ArquivosDoEspecialista::DO_RAMO) }
  let(:comum) { ManualDoEspecialistaDeAuto::BLOCO_COMUM.read }
  let(:do_ramo) { ManualDoEspecialistaDeAuto::ARQUIVO.read }
  let(:account) { create(:account) }

  def construir
    described_class.new(account: account, nome_agente: 'Clara', nome_corretora: 'Seguros do Vale').call
  end

  def especialista_de_auto
    construir.specialists.find_by!(slug: 'cotacao_auto')
  end

  describe 'promessa e capacidade (termos 2 e 4)' do
    ManualDoEspecialistaDeAuto::PROMESSAS
      .merge(PromessaDaListaFechada::PROMESSAS).each do |frase, sustenta|
      it "«#{frase.tr("\n", ' ')}» tem o que a sustenta" do
        expect(texto).to include(frase)
        expect(sustenta.call).to be_truthy
      end
    end

    # AS FRASES AO CLIENTE NÃO SÃO MAIS DELE (PR C). O manual pedia doze frases num bloco da ferramenta, e o
    # motor as publicava; agora quem fala nos eventos da cotação é a Lia. Nem o manual pede o bloco, nem a
    # ferramenta o recebe: uma metade sem a outra seria ordem impossível ou campo que ninguém preenche.
    it 'não pede frases ao cliente, e a ferramenta não tem onde recebê-las' do
      expect(texto).not_to include('frases do bloco')
      expect(texto).not_to include('bloco de frases')
      expect(Autonomia::Agents::Tools::Native::InsuranceQuote.params.pluck('name')).not_to include('frases_ao_cliente')
    end

    # O especialista só cita, como sua, ferramenta que tem. Qualquer outro slug do catálogo no texto
    # é promessa de capacidade alheia — foi assim que a v5 mandava consultar o que era do principal.
    it 'não cita ferramenta que não é dele' do
      alheias = Autonomia::Agents::Tools::Registry.slugs - described_class::TOOLS_DO_ESPECIALISTA
      citadas = alheias.select { |slug| texto.include?(slug) }

      expect(citadas).to be_empty
    end
  end

  # QUEM TEM O NÚMERO É UM LUGAR SÓ: o pacote e os seus valores vivem no adapter e chegam ao modelo
  # pela descrição dos parâmetros. No texto, nem valor em reais nem nome de pacote.
  describe 'nenhum valor de cobertura no texto (termo 3)' do
    it 'não escreve valor em reais' do
      expect(texto).not_to include('R$')
    end

    it 'não escreve nome de pacote' do
      nomes = ManualDoEspecialistaDeAuto.valores('coverage.packageCode').values

      expect(nomes).not_to be_empty
      expect(nomes.select { |nome| texto.include?(nome) }).to be_empty
    end
  end

  # O ARQUIVO É LIDO CRU em runtime (`Builder.instrucao_mantida`): variável aqui chegaria ao modelo
  # como `$nomeAgente`.
  it 'não tem variável para substituir' do
    expect(texto.scan(/\$[a-zA-Z]+/)).to be_empty
  end

  describe 'quem é o segurado, no bloco comum (§D.1)' do
    PromessaDoSegurado::PROMESSAS.each do |frase, sustenta|
      it "«#{frase}» está no bloco comum e tem o que a sustenta" do
        expect(comum).to include(frase)
        expect(sustenta.call).to be_truthy
      end
    end

    it 'chega aos três ramos, e nenhum manual de ramo repete a regra' do
      frase = PromessaDoSegurado::PROMESSAS.keys.first

      expect(PromessaDoSegurado.manuais_montados).to all(include(frase))
      expect(PromessaDoSegurado.manuais_montados.map { |manual| manual.scan(frase).size }).to all(eq(1))
    end
  end

  # A VOZ DO MANUAL VIRA A VOZ DO WHATSAPP (regra do Rodrigo): o modelo copia o travessão e a crase que lê. Os
  # manuais de residencial e de empresarial já tinham esta guarda; o bloco comum e o de auto passam a ter.
  it 'o bloco comum e o manual de auto não escrevem travessão nem crase' do
    expect(comum).not_to include('—', '–', '`')
    expect(do_ramo).not_to include('—', '–', '`')
  end

  # PROSA NÃO SE VERIFICA POR MÁQUINA: uma promessa nova escrita com outras palavras ("emita a apólice")
  # passaria pela tabela. O que a máquina faz é NÃO DEIXAR O TEXTO MUDAR SEM REVISÃO: mudou uma letra,
  # este exemplo reprova, e quem o atualiza revisa `PROMESSAS` junto — o md5 é a assinatura da revisão.
  #
  # SÃO DOIS ARQUIVOS E DUAS ASSINATURAS (#525). Assinar só o do ramo deixaria o bloco comum — onde
  # agora moram a metade das promessas da tabela — livre para mudar sem revisão nenhuma.
  #
  # MUDOU EM 21/09/2026 (`61a9ff68…` -> `03e9adf4…`), #569: o "Faltam dados" do §B passou a mandar
  # procurar na conversa antes de pedir — ele já a recebe, e pedia o que estava na frente dele.
  # E de novo no mesmo dia (`03e9adf4…` -> `968d3dc4…`, e o do ramo `dd220156…` -> `3862b9ab…`): a §F
  # passou aos três níveis da cobertura (pedido, apólice da renovação, pacote), e o bônus a ser a
  # classe da apólice sem recalcular. As duas âncoras da tabela foram trocadas junto. Reassinado na mesma
  # PR depois da medição que isolou a assistência "600" como a causa de 12/09 (`7d77d86d…`, `5e14b86b…`), e
  # com a regra de que a assistência também vem da apólice, traduzida para o nível. E de novo depois da
  # revisão (`a9164a59…`, `514aaa3b…`): a §D deixa de dizer que documento não é pedido, a conferência
  # promete só a assistência, e "renovação dele" vira "do segurado desta cotação". E na segunda revisão
  # (`0aa8a0bd…`): a abertura da §F deixa de dizer que sem pedido sai o pacote, quando há apólice a renovar.
  # E pela #585 (`48cdeaf4…`, `3f9cee18…`): a renovação sobe para a opção que cobre em vez de
  # perguntar, a recusa de valor fora da lista é corrigida no turno, e sem cotação aberta não se diz que cuida dela.
  # Pela #585 do resultado (`16d1790a…`): a §J recebe o resultado da cotação, que era da Lia; §G, §H e §I deixam
  # de contradizê-la (quem conta a recusa, o que é dúvida de contrato, recusa da conferência não é falha).
  # Na revisão (`e30d3715…`): o item 8 do que nunca se faz deixa de mandar perguntar, e campo ≠ valor.
  # Pela PR C (`9bb27e67…` -> `e944f162…`): sai a §B.1 (as doze frases que o especialista escrevia para o motor
  # publicar), e a pontuação passa a ser a §B.1; quem fala nos eventos da cotação é a Lia.
  # Pela fase 5 de residencial, chat#323 (`15ba5701…` -> `3a1773de…`, `e944f162…` -> `c1edd6ad…`): o comparativo
  # (§4.5) e a escolha (§4.7) saem do manual de auto para o bloco comum (§K e §L), para valerem em todo ramo. A
  # âncora "manda o comparativo em PDF" segue no texto montado, agora na §K.
  # E a §J passa a contar a instabilidade como motivo (`c1edd6ad…` -> `3f5fbd6b…`), chat#323.
  # Pelo teste em produção de 23/09/2026 (`3a1773de…` -> `090cf8d4…`, `3f5fbd6b…` -> `14864776…`): o veículo que o cliente
  # aponta vence a cotação anterior (§4.2 de auto); no bloco comum, a cotação aberta devolve só o que o principal não
  # sabe (sem repetir os dados nem frase ao cliente), mudança só conta como feita depois de cotada, e CPF é de um só.
  # Na revisão da chat#608 (`14864776…` -> `6c645afa…`): o parágrafo do CPF nomeia os papéis (quem escreve, o titular).
  # Pela chat#612 (`6c645afa…` -> `aaf46ad0…`): cada bem é uma cotação, em paralelo, com o nome dele em `item`.
  # Pela chat#624 (`090cf8d4…` -> `bd633e21…`, `aaf46ad0…` -> `8947b30d…`): a apólice em nome de outra pessoa dá as
  # coberturas (não o bônus, os sinistros nem a renovação), e quem renova trocando de bem mantém as da própria; regra do Rodrigo, 23/09/2026.
  # Pela chat#638 (`bd633e21…` -> `e14321b7…`): a pessoa vem do cliente; do documento sai só o CPF dela, pelo nome que ele
  # disse, antes de ser pedido.
  # Pela chat#641 (`e14321b7…` -> `6af397c7…`): pedido de outro ramo volta ao principal com o nome do ramo, e não
  # como caso para uma pessoa; com três ramos no ar, o principal leva a quem cota.
  # Pela paridade da jornada (`6af397c7…` -> `cec07ea1…`, 25/09/2026): quem é o segurado sai da §3 e vai para a §D.1
  # do bloco comum, e aqui fica só o que é de auto (o bônus na renovação, o CPF entre os quatro mínimos); "cote
  # direto" deixa de afirmar uma rodada de ferramentas por resposta (o Runner tem seis); e os 41 travessões saem, trocados por
  # vírgula, dois pontos ou ponto, sem mudar o sentido. "Frota" continua como estava, só sem o travessão.
  # Decisão do Rodrigo, 25/09/2026 (`cec07ea1…` -> `2d1558ba…`): frota é três veículos ou mais para o mesmo segurado;
  # um ou dois veículos são itens, cotados em paralelo pelo §B do comum.
  # Decisão do Rodrigo, 02/11/2026, chat#2466 (`2d1558ba…` -> `376906d7…`): moto cota igual ao carro, sem perguntar
  # associado nem frequência; os dois vão com padrão (não associado, até duas vezes por semana) no adapter.
  it 'o manual do ramo é o texto revisado — mudou? revise PROMESSAS e assine aqui' do
    expect(Digest::MD5.hexdigest(ManualDoEspecialistaDeAuto::ARQUIVO.binread)).to eq('376906d79cc07e74bd46bca5c285fb4a')
  end

  # chat#612 (23/09/2026): a §G e a §J não contam recusa nem motivo ao cliente; só a instabilidade.
  # chat#638 (24/09/2026, `1fface70…` -> `40eeb5e3…`): nem a instabilidade nem o prazo; o motivo fica com a equipe; e
  # "nenhuma cotou" não fala mais de "perfil que precisa de análise".
  # Pela paridade da jornada (`40eeb5e3…` -> `2139e030…`, 25/09/2026): entra a §D.1, quem é o segurado, em forma
  # neutra de ramo (CPF ou CNPJ, pessoa ou empresa), que antes só auto tinha inteira; os 15 travessões viram
  # vírgula, dois pontos, parênteses ou ponto; e as crases de item e de ver_resultado_da_cotacao saem, com os
  # nomes intactos.
  # Pela renovação dos ramos de imóvel (`2139e030…` -> `ee215322…`, 25/09/2026): entra a §D.2, a renovação em
  # residencial e empresarial (os dados saem da apólice, nada se pergunta fora da conferência, nulo é seguro novo,
  # seguradora sem tradução cota como novo), com a ressalva de que auto segue a seção dele. As promessas dela estão em
  # `builder_instrucao_da_renovacao_dos_ramos_spec` (`PromessaDaRenovacaoDosRamos`).
  # Paridade com a §4.2 de auto, no mesmo dia (`ee215322…` -> `15a304f8…`): a descrição dos campos no adapter mandava
  # "leia da apólice ou pergunte ao cliente", contra a §D.2; e "quero renovar" sem apólice saía como seguro novo sem
  # ninguém dizer. Agora a §D.2 oferece ler a apólice, tira tudo dela em silêncio, pede só o que a conferência cobrar,
  # nunca chuta a seguradora, e sem apólice cota como seguro novo e avisa uma vez. E, por decisão do Rodrigo, sem a
  # classe de bônus (nem na apólice nem com o cliente) também é seguro novo, nunca bônus 0, com o mesmo aviso.
  # Âncoras trocadas na mesma tabela.
  # Pelas guardas da receita v3, R17 (`15a304f8…` -> `547e5b95…`, 25/09/2026): a §I ganha as seis rodadas de ferramenta
  # para corrigir a recusa grátis da conferência, e a recusa paga de seguradora, que chega fora do turno e não se corrige
  # nelas. As promessas estão em `receita/rodadas_no_manual_spec` (`RodadasNoManual`), ligadas à constante do Runner.
  # Pelas decisões 1 e 4 do Rodrigo, chat#718 (`547e5b95…` -> `e3894e56…`, 25/09/2026): na §J o campo seguradoras leva
  # cada nome como a cotação o escreve, e o nome fora dela volta com a lista (promessas em
  # `builder_instrucao_do_principal_promessas_spec`, `ManualDoPrincipalResultado::PROMESSAS`); na §I, "a conferência é
  # grátis" vira o que é verdade: a recusa não abre cotação, e conferir de novo com o mesmo documento não repete a
  # busca paga do segurado (`RodadasNoManual::PROMESSAS_DO_COMUM`, sustentada por `Insurance::BuscaDoSeguradoGuardada`).
  # Revisão da chat#718 (`e3894e56…` -> `e468a7e3…`, 25/09/2026): a busca que falhou (`lookup_failed`, adapters#107)
  # sai de novo, e a §I passa a dizer só o que é verdade: "com o mesmo documento, a busca paga do segurado que já teve
  # resposta não se repete".
  # chat#641 (`15a304f8…` -> `9691f6c3…`, 25/09/2026): a §K diz que o PDF pode chegar antes ou depois de qualquer
  # mensagem, e que não se diz em que ponto da conversa ele está. A guarda é `builder_posicao_do_anexo_spec`.
  # Integração de chat#716 com chat#718 no release de 25/09/2026: os dois textos juntos, sem mudança de frase.
  # Voz da Lia, item 9 (`6d253522…` -> `3f28fcc0…`, 26/09/2026): o especialista devolve FATOS nas partes do retorno
  # (`QuoteAgent::RetornoDoEspecialista`), e não mais "texto pronto, que ele vai parafrasear"; as ordens de dizer ao
  # cliente, aqui e no manual do ramo, vão nessas partes. Promessas em `builder_voz_da_lia_promessas_spec`. Os manuais
  # de ramo não mudaram. Revisão adversarial no mesmo dia (`3f28fcc0…` -> `19980fb3…`): o pedido vira "o que foi pedido
  # às seguradoras" (o cotado de cada uma pode ser outro), e §H, §I e §L mandam dúvida, falha e escolha no que fez.
  # Preço do dia, chat#3294 (`19980fb3…` -> `eff54f59…`, 01/12/2026, decisão do Rodrigo): na §J, pedir os preços não é
  # pedir outra cotação, menos quando a cotação venceu. Promessa em `ManualDoPrincipalResultado::PROMESSAS`.
  it 'o bloco comum é o texto revisado — mudou? revise PROMESSAS e assine aqui' do
    expect(Digest::MD5.hexdigest(ManualDoEspecialistaDeAuto::BLOCO_COMUM.binread)).to eq('eff54f59689a2dabeb60fa158481e294')
  end

  # O BLOCO COMUM E O MANUAL DO RAMO (#525). A decisão do CEO foi que a regra que vale em qualquer
  # ramo mora num arquivo só, colado no começo do manual de cada ramo, para nascer certa nos dez
  # ramos que vêm. O que estes exemplos guardam é a montagem: a ordem, a ausência de duplicata, o
  # teto da coluna e as referências internas.
  describe 'a montagem do manual' do
    it 'é o bloco comum e depois o do ramo, nessa ordem' do
      expect(texto).to start_with(comum)
      expect(texto).to end_with(do_ramo)
      expect(texto.index(comum)).to be < texto.index(do_ramo)
    end

    # O QUE MUDOU DE ARQUIVO SAIU DO OUTRO. Regra escrita nos dois lugares é regra que diverge na
    # primeira correção — e, pior, ocupa o contexto do modelo duas vezes.
    it 'não deixa nada do bloco comum duplicado no manual do ramo' do
      paragrafos = comum.split(/\n{2,}/).map(&:strip).reject(&:empty?)
      repetidos = paragrafos.select { |paragrafo| do_ramo.include?(paragrafo) }

      expect(repetidos).to be_empty
    end

    # O TETO É DA COLUNA, e a criação falha com um erro de validação que não explica nada a quem
    # clicou. Dois arquivos somados passam mais perto dele que um.
    it 'cabe no teto do campo instruction' do
      expect(texto.length).to be < Autonomia::Agents::Specialist::MAX_INSTRUCTION_LENGTH
    end

    # REFERÊNCIA QUEBRADA É INSTRUÇÃO QUEBRADA. Os dois textos se citam por seção (o comum por
    # letra, o do ramo por número), e uma seção renumerada de um lado deixa o outro apontando para
    # lugar nenhum — o modelo lê "§7" e não acha §7.
    it 'não tem referência de seção sem destino' do
      titulos = texto.scan(/^\#{2,3} ([A-Z0-9]+(?:\.\d+)?)\.? /).flatten
      orfas = texto.scan(/§([A-Z0-9]+(?:\.\d+)?)/).flatten.uniq - titulos

      expect(titulos).not_to be_empty
      expect(orfas).to be_empty
    end
  end

  describe 'quem roda lê o manual do deploy (termos 5 e 6)' do
    # É POR AQUI QUE O AGENTE 24 DA CONTA 16 RECEBE O BLOCO COMUM (#525): sem recriar, sem escrever
    # no banco, sem rollout — a coluna continua sendo o retrato do nascimento, e quem monta o turno
    # lê os dois arquivos do deploy.
    it 'o agente já criado recebe o texto novo sem ser recriado' do
      especialista = especialista_de_auto
      especialista.update!(instruction: 'manual velho, gravado no nascimento')

      expect(especialista.reload.effective_instruction).to eq(texto)
      expect(especialista.effective_instruction).to start_with(comum)
    end

    it 'um agente criado do zero nasce com o mesmo texto, na coluna e no que roda' do
      especialista = especialista_de_auto

      expect(especialista.instruction).to eq(texto)
      expect(especialista.effective_instruction).to eq(texto)
    end

    it 'o que a corretora acrescenta entra depois do manual do deploy' do
      especialista = especialista_de_auto
      especialista.update!(custom_instruction: 'Fale como a Seguros do Vale.')

      expect(especialista.effective_instruction).to eq("#{texto}\n\nFale como a Seguros do Vale.")
    end

    it 'a descrição que o principal lê na função também é a do deploy' do
      especialista = especialista_de_auto
      especialista.update!(description: 'só pessoa física')

      expect(especialista.reload.openai_schema[:description]).to include('para empresa')
      expect(especialista.descricao_do_sistema).to eq(described_class::ESPECIALISTAS.first[:descricao])
    end

    it 'especialista que a corretora criou, fora do agente de cotação, continua lendo a própria instrução' do
      agente = Autonomia::Agents::Agent.create!(account: account, name: 'Bot', agent_type: 'custom', status: :active,
                                                enabled: true, instruction: 'Atenda.')
      proprio = Autonomia::Agents::Specialist.create!(agent: agente, account: account, slug: 'cotacao_auto', name: 'Auto',
                                                      description: 'cota auto do jeito da corretora', instruction: 'Cote como eu mando.')

      expect(proprio.effective_instruction).to eq('Cote como eu mando.')
    end
  end
end
