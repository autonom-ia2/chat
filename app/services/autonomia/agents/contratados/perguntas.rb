# O QUE O AGENTE CONTRATADO PERGUNTA PARA COTAR (#3505, épico #3504): as perguntas de cada modelo, escritas por nós,
# que a corretora vê na tela "O que {nome} pergunta" (o mesmo `PerguntasEmBlocos` dos modelos, #3020, no modo de
# catálogo travado: sem "Suas perguntas" nem pergunta nova).
#
# - `fixa`: o mínimo de hoje para cotar. Sempre ligada; a instrução do modelo já a pede.
# - as outras, desligadas por padrão: a corretora liga as que quer. Só entra aqui pergunta cuja resposta a ferramenta
#   de cotação do fornecedor já recebe (Justos: `ParametrosDaCotacaoAuto`; Universal: `CotarSeguroViagem`), para a
#   resposta ir na cotação. `instrucao` é o que o agente lê: como perguntar e em que campo a resposta vai.
#
# Guardado em `config['contratado']['perguntas']`: os ids ligados. Sem a chave (o contratado de antes), nenhuma ligada,
# e a instrução diz "nenhuma": o agente pergunta só o mínimo, como sempre. O texto que a corretora vê vem do i18n
# (`autonomia.contratados.perguntas.<modelo>`); o do agente, daqui, em português, como a instrução.
module Autonomia::Agents::Contratados::Perguntas
  CHAVE = 'perguntas'.freeze
  NENHUMA = 'nenhuma'.freeze
  I18N = 'autonomia.contratados.perguntas'.freeze

  CATALOGO = {
    'seguro_auto_justos' => [
      { 'id' => 'placa', 'bloco' => 'carro', 'fixa' => true },
      { 'id' => 'cep_pernoite', 'bloco' => 'carro', 'fixa' => true },
      { 'id' => 'cpf', 'bloco' => 'cliente', 'fixa' => true },
      { 'id' => 'ja_tem_seguro', 'bloco' => 'cliente', 'fixa' => true },
      { 'id' => 'cep_residencia', 'bloco' => 'cliente',
        'instrucao' => 'Se ele mora no mesmo CEP onde o carro dorme. Mora em outro: peça o CEP de casa e mande em ' \
                       '`cep_residencia`.' },
      { 'id' => 'menor_de_24', 'bloco' => 'quem_dirige',
        'instrucao' => 'Se alguém com menos de 24 anos dirige o carro. Sim: `alguem_menor_de_24_dirige: true`; não: ' \
                       '`alguem_menor_de_24_dirige: false`.' },
      { 'id' => 'condutor_principal', 'bloco' => 'quem_dirige',
        'instrucao' => 'Se outra pessoa dirige o carro mais que o segurado. Sim: peça o CPF dessa pessoa e o que ela é ' \
                       'do segurado, e mande em `condutor_principal`; não: siga sem ele.' },
      { 'id' => 'leilao', 'bloco' => 'carro',
        'instrucao' => 'Se o carro veio de leilão ou já teve perda total. Sim: `leilao: true`, e diga o limite de 70% ' \
                       'da FIPE (4); não: siga.' },
      { 'id' => 'modificado', 'bloco' => 'carro',
        'instrucao' => 'Se o carro tem alguma modificação fora do original de fábrica. Sim: `modificado: true` e siga a ' \
                       '7.6; não: siga.' },
      { 'id' => 'uso', 'bloco' => 'carro',
        'instrucao' => 'Se o carro é usado em aplicativo ou táxi, ou se é elétrico, blindado ou tem kit gás. Sim: ' \
                       '`fora_do_perfil` com o caso dele e siga a 7.6; não: siga.' }
    ],
    'seguro_viagem_universal' => [
      { 'id' => 'destinos', 'bloco' => 'viagem', 'fixa' => true },
      { 'id' => 'datas', 'bloco' => 'viagem', 'fixa' => true },
      { 'id' => 'idades', 'bloco' => 'viajantes', 'fixa' => true },
      { 'id' => 'motivo', 'bloco' => 'viagem',
        'instrucao' => 'O motivo da viagem: passeio, estudo, trabalho ou cruzeiro, e se alguma viajante está grávida. ' \
                       'Grávida: `motivo: gestante`; estudo, curso ou intercâmbio: `estudo`; trabalho: `negocios`; ' \
                       'cruzeiro: `cruzeiro`; passeio: sem `motivo`.' },
      { 'id' => 'anuais', 'bloco' => 'viajantes',
        'instrucao' => 'Se ele viaja várias vezes no ano. Sim: `incluir_anuais: true` (a cotação traz também os planos ' \
                       'anuais); não: siga sem.' }
    ]
  }.transform_values { |itens| itens.map(&:freeze).freeze }.freeze

  module_function

  # -> as perguntas do modelo, ou nil (quem não é contratado, ou modelo sem catálogo).
  def do_modelo(modelo)
    CATALOGO[modelo.to_s]
  end

  # -> os ids que a corretora pode ligar (as que não são fixas).
  def ligaveis(modelo)
    Array(do_modelo(modelo)).reject { |item| item['fixa'] }.pluck('id')
  end

  # -> os ids ligados guardados no agente, na ordem do catálogo (um id que o catálogo não tem mais fica de fora).
  def ligadas(agent)
    marca = ::Autonomia::Agents::Contratados.marca(agent)
    guardadas = Array(marca&.dig(CHAVE)).map(&:to_s)
    ligaveis(marca&.dig('modelo')) & guardadas
  end

  # A escolha que veio da tela -> os ids limpos, na ordem do catálogo, ou nil quando não vale (não é lista, ou traz um
  # id que não se liga neste modelo: fixa, de outro modelo ou inventado).
  def conferir(modelo, ids)
    return unless ids.is_a?(Array)

    pedidas = ids.map(&:to_s)
    possiveis = ligaveis(modelo)
    return unless (pedidas - possiveis).empty?

    possiveis & pedidas
  end

  # A lista da tela, no contrato do `PerguntasEmBlocos` em modo de catálogo: { id, texto, bloco, fixa, tirada }.
  def para_tela(agent)
    modelo = ::Autonomia::Agents::Contratados.marca(agent)&.dig('modelo')
    itens = do_modelo(modelo)
    return if itens.nil?

    ligadas = ligadas(agent)
    itens.map do |item|
      { 'id' => item['id'], 'texto' => I18n.t("#{I18N}.#{modelo}.#{item['id']}"),
        'bloco' => I18n.t("#{I18N}.blocos.#{item['bloco']}"), 'fixa' => item['fixa'] == true,
        'tirada' => !(item['fixa'] || ligadas.include?(item['id'])) }
    end
  end

  # O texto da variável `$perguntasLigadas` da instrução: uma linha por pergunta ligada, ou "nenhuma".
  def texto_do_agente(agent)
    ligadas = ligadas(agent)
    return NENHUMA if ligadas.empty?

    modelo = ::Autonomia::Agents::Contratados.marca(agent)['modelo']
    do_modelo(modelo).select { |item| ligadas.include?(item['id']) }
                     .each_with_index.map { |item, indice| "#{indice + 1}. #{item['instrucao']}" }.join("\n")
  end
end
