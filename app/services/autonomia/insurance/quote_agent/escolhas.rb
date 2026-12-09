# AS ESCOLHAS DA CORRETORA NA LIA (#380; #3518): o que a corretora decide (o nome do agente, o nome e a apresentação
# dela, o horário da equipe e o jeito de atender), conferido na criação e na troca, guardado em
# `config[Builder::ESCOLHAS_DA_CORRETORA]` e trocado pelos marcadores do `principal.md` a cada turno. Sem regex: a troca
# lê o texto de um `$` ao seguinte. Saiu do `QuoteAgent::Builder`, que monta o agente, quando a conferência cresceu.
module Autonomia::Insurance::QuoteAgent::Escolhas
  # Marcador no arquivo -> campo das escolhas. `$sobreCorretora` (#3518) é o único que pode ficar vazio.
  VARIAVEIS = { '$nomeAgente' => 'nome_agente', '$nomeCorretora' => 'nome_corretora',
                '$sobreCorretora' => 'sobre_corretora',
                '$horarioAtendimento' => 'horario', '$comportamento' => 'comportamento' }.freeze
  OBRIGATORIAS = (VARIAVEIS.values - ['sobre_corretora']).freeze
  # A apresentação da corretora: o mesmo teto do agente contratado.
  MAX_SOBRE = ::Autonomia::Agents::Contratados::Instrucao::MAX_SOBRE
  # Depois dos marcadores: o Builder lê `VARIAVEIS` daqui ao carregar.
  B = ::Autonomia::Insurance::QuoteAgent::Builder

  # UMA PASSADA SÓ, e sem regex (#3518): o texto é lido de um `$` ao seguinte, e cada marcador que começa ali troca
  # pela escolha dele. O valor inserido nunca é relido — uma passada por marcador (`reduce`, até a rodada 6) relia o
  # que a anterior tinha inserido, e `nome_corretora: '$horarioAtendimento'` virava o horário. O valor entra como
  # string literal: `\\0` num nome de corretora não é interpretado. `fetch`: marcador sem escolha para alto
  # (`KeyError` com o nome do campo), em vez de virar texto vazio.
  #
  # `escolhas` chega conferida (`conferir!` no runtime, `conferir_dados!` na criação e na troca).
  def self.substituir(texto, escolhas)
    saida = +''
    pos = 0
    while (achado = texto.index('$', pos))
      saida << texto[pos...achado]
      marcador = marcador_em(texto, achado)
      saida << (marcador ? escolhas.fetch(VARIAVEIS.fetch(marcador)).to_s : '$')
      pos = achado + (marcador ? marcador.length : 1)
    end
    saida << texto[pos..].to_s
  end

  # O marcador que começa em `posicao`, inteiro: `$nomeAgente,` é marcador; `$nomeAgentes` não. -> o marcador ou nil.
  def self.marcador_em(texto, posicao)
    VARIAVEIS.keys.find do |marcador|
      texto[posicao, marcador.length] == marcador && !letra_de_palavra?(texto[posicao + marcador.length])
    end
  end

  # Letra (de qualquer alfabeto), algarismo ou `_`: o que continuaria o nome de um marcador.
  def self.letra_de_palavra?(caractere)
    return false if caractere.nil?

    caractere == '_' || ('0'..'9').cover?(caractere) || caractere.downcase != caractere.upcase
  end

  # -> true quando o valor tem um marcador da instrução dentro (ele mudaria o texto que o modelo lê).
  def self.marcador_dentro?(valor)
    texto = valor.to_s
    (0...texto.length).any? { |posicao| texto[posicao] == '$' && marcador_em(texto, posicao) }
  end

  # As escolhas guardadas, conferidas ANTES de entrar no texto: as quatro obrigatórias presentes, nenhuma em branco,
  # e nenhuma (a apresentação da corretora inclusive) com marcador reservado dentro — `nome_corretora: '$nomeAgente'`
  # chegaria ao modelo como o marcador literal (termo 6). Só o nome do campo na mensagem, nunca o valor: o erro vai
  # para log e para a API.
  # -> as mesmas escolhas, quando passam.
  def self.conferir!(escolhas)
    VARIAVEIS.each_value do |campo|
      valor = escolhas[campo] if escolhas.is_a?(Hash)
      raise B::EscolhasIncompletas, campo if (OBRIGATORIAS.include?(campo) && valor.blank?) || marcador_dentro?(valor)
    end
    escolhas
  end

  # AS ESCOLHAS DA CORRETORA CONFERIDAS, na criação (`call`) e na troca (`DadosDaCorretora`). -> o Hash que vai para
  # `config[B::ESCOLHAS_DA_CORRETORA]`. Recusa o primeiro campo errado, com o campo da tela (`EscolhaInvalidaError#campo`) e, na
  # mensagem, só o campo e o motivo, nunca o valor. `horario_equipe` (#3518): os 7 dias no formato do `working_hours`
  # (`HorarioDaEquipe.conferir`); com eles, o `horario` em texto passa a ser o deles, por extenso. Sem eles, o texto
  # que veio, ou o padrão.
  # #3574 `ja_aceitos`: os textos que a troca não mandou e que vêm do guardado. O tamanho deles não é conferido de novo:
  # uma Lia renomeada antes da regra, com 130 caracteres, travava todas as gavetas (a do horário recusava o nome, que
  # ela nem mostra). Vazio e marcador continuam recusados: o guardado que falta não vira escolha, e um marcador gravado
  # antes da regra quebraria o turno seguinte (`conferir!` no Builder), em vez de voltar recusado aqui.
  def self.conferir_dados!(account:, nome_agente:, nome_corretora:, sobre_corretora: nil, horario: nil, # rubocop:disable Metrics/ParameterLists
                           horario_equipe: nil, comportamento: nil, ja_aceitos: [])
    comportamento = (comportamento.presence || B::COMPORTAMENTO_PADRAO).to_s
    raise B::ComportamentoInvalido.new('comportamento', campo: 'comportamento') unless B::COMPORTAMENTOS.include?(comportamento)

    escolhas = { 'nome_agente' => nome_agente.to_s.strip, 'nome_corretora' => nome_corretora.to_s.strip,
                 'sobre_corretora' => sobre_corretora.to_s.strip }
    conferir_textos!(escolhas, ja_aceitos)
    escolhas.merge(conferir_horario!(account, horario, horario_equipe)).merge('comportamento' => comportamento)
  end

  def self.conferir_textos!(escolhas, ja_aceitos)
    { 'nome_agente' => 'nome do agente', 'nome_corretora' => 'nome da corretora' }.each do |campo, nome|
      conferir_nome!(campo, nome, escolhas[campo], tamanho: ja_aceitos.exclude?(campo))
    end
    sobre = escolhas['sobre_corretora']
    if ja_aceitos.exclude?('sobre_corretora') && sobre.length > MAX_SOBRE
      raise B::SobreInvalido.new("apresentação acima de #{MAX_SOBRE} caracteres", campo: 'sobre_corretora')
    end
    raise B::SobreInvalido.new('apresentação contém um marcador reservado', campo: 'sobre_corretora', codigo: 'marcador') if marcador_dentro?(sobre)
  end

  def self.conferir_nome!(campo, nome, valor, tamanho:)
    raise B::NomeInvalido.new("#{nome} vazio", campo: campo) if valor.blank?
    raise B::NomeInvalido.new("#{nome} acima de #{B::MAX_NOME} caracteres", campo: campo) if tamanho && valor.length > B::MAX_NOME
    raise B::NomeInvalido.new("#{nome} contém um marcador reservado", campo: campo, codigo: 'marcador') if marcador_dentro?(valor)
  end

  def self.conferir_horario!(account, horario, horario_equipe)
    unless horario_equipe.nil?
      dias = ::Autonomia::Agents::HorarioDaEquipe.conferir(horario_equipe)
      raise B::HorarioInvalido.new('horário da equipe inválido', campo: 'horario_equipe') if dias.nil?

      texto = ::Autonomia::Agents::HorarioDaEquipe.de(dias, account).texto_para_a_instrucao
      return { 'horario' => texto, ::Autonomia::Agents::HorarioDaEquipe::CHAVE => dias }
    end
    texto = horario.presence || B::HORARIO_PADRAO
    raise B::HorarioInvalido.new('horário contém um marcador reservado', campo: 'horario', codigo: 'marcador') if marcador_dentro?(texto)

    { 'horario' => texto }
  end
  private_class_method :conferir_textos!, :conferir_nome!, :conferir_horario!

  # #3518 — o que muda entre o guardado e o texto: a apresentação da corretora vazia na Lia que não tem uma, e o
  # horário da equipe escrito por extenso quando a corretora escolheu os dias (`HorarioDaEquipe`); sem os dias, o
  # horário em texto de sempre. O texto do horário só muda quando ela muda os dias: a situação de agora (no horário ou
  # quando volta) vai no contexto do turno (`HorarioDaEquipe.contexto_do_turno`), e não aqui.
  def self.do_turno(agent, escolhas)
    da_equipe = ::Autonomia::Agents::HorarioDaEquipe.de(escolhas['horario_equipe'], agent.account)
    escolhas.merge('sobre_corretora' => escolhas['sobre_corretora'].to_s,
                   'horario' => da_equipe&.texto_para_a_instrucao || escolhas['horario'])
  end

  # -> as escolhas guardadas da Lia (Hash), ou nil: outro agente, ou a Lia de antes de #380.
  def self.da_lia(agent)
    return nil unless agent&.agent_type == 'insurance_quote'

    escolhas = agent.config.to_h[B::ESCOLHAS_DA_CORRETORA]
    escolhas.is_a?(Hash) ? escolhas : nil
  end

  # -> o que a tela mostra e altera das escolhas (#3518): o nome da corretora, a apresentação, o jeito de atender e os
  # dias da equipe (ausentes = ainda não escolhidos; a Lia de antes usa o `horario` em texto). nil fora da Lia.
  # #3504 PR 4: e as perguntas de cada ramo, com as fixas e as que a corretora ligou (`Perguntas.para_a_tela`).
  def self.para_a_tela(agent)
    escolhas = da_lia(agent)
    escolhas&.slice('nome_corretora', 'sobre_corretora', 'comportamento', 'horario', ::Autonomia::Agents::HorarioDaEquipe::CHAVE)
            &.merge('perguntas' => ::Autonomia::Insurance::QuoteAgent::Perguntas.para_a_tela(agent))
  end
end
