# O formato de cada ação de escrita do Guia, gerado do código (#900).
#
# O Guia opera a conta chamando a API como a pessoa, mas não sabia o que cada
# ação aceita: chutava nome de campo, e em produção a chave que o `permit` não
# conhece é descartada em silêncio — a resposta é 200 e nada muda. A recusa de
# validação também não ajuda: "Permissions is not included in the list" não
# diz qual lista.
#
# O formato sai do próprio código — strong params, `wrap_parameters` e
# validações do modelo — por um gerador no build (`Gerador`), e fica
# versionado em `lib/operator_guide/formatos-das-acoes.json`, revisável no PR.
# Em execução o Guia só LÊ esse arquivo: nada de Prism nem de instanciar
# controller numa requisição.
#
# Mexeu em controller, strong params ou validação de um recurso que o Guia
# alcança? `bundle exec rails autonomia:guia:formatos` e envie o resultado; o
# spec do formato falha no CI quando o versionado fica fora de dia.
module Autonomia::Guide::Formatos
  ARQUIVO = Rails.root.join('lib/operator_guide/formatos-das-acoes.json')
  RELATORIO = Rails.root.join('lib/operator_guide/formatos-das-acoes-cobertura.md')
  # Os parâmetros que cada leitura (`ler_da_conta`) lê, pelo mesmo gerador (#942).
  LEITURAS = Rails.root.join('lib/operator_guide/parametros-das-leituras.json')

  module_function

  # O formato de uma ação do catálogo ('POST custom_roles'), ou nil.
  def para(acao)
    todos[acao.to_s]
  end

  # O formato em texto curto, para o modelo montar o corpo certo de primeira. Com `campo:`, só aquele
  # campo, ou o ramo do esquema dele ("actions.send_email_to_team"). Com `conta:`, também as chaves da ficha (#4082).
  def resumo_para_o_modelo(acao, campo: nil, conta: nil)
    formato = para(acao)
    return unless formato

    resumo = Resumo.new(acao.to_s, formato)
    da_ficha = ChavesDaFicha.new(acao, conta)
    return [resumo.texto, da_ficha.texto].compact.join("\n") if campo.blank?

    [resumo.do_campo(campo), (da_ficha.texto if da_ficha.livres.include?(campo.to_s.split('.').first))].compact.join("\n")
  end

  # O que `formato_da_acao` devolve. A ação que leva a receita da Automação livre vai com a receita inteira (#4082), em vez
  # da dica de descer pedaço por pedaço; o resto, e o pedaço pedido por `campo`, segue o resumo, com a `conta` dele.
  def para_montar(acao, campo: nil, conta: nil)
    formato = para(acao)
    nome, receita = formato && formato['campos'].to_h.find { |_nome, item| item['esquema_de'] == ReceitaInteira::ESQUEMA_DE }
    return resumo_para_o_modelo(acao, campo: campo, conta: conta) unless receita && [nil, nome].include?(campo.presence)

    por_fora = formato.merge('campos' => formato['campos'].merge(nome => receita.except('esquema')))
    [Resumo.new(acao.to_s, por_fora).texto, ReceitaInteira.new(receita['esquema'], ::Autonomia::Automacao::Catalogo.todos).texto].join("\n")
  end

  def todos
    @todos ||= Esquemas.resolver_referencias(JSON.parse(ARQUIVO.read)).freeze
  end

  def leituras
    @leituras ||= JSON.parse(LEITURAS.read).freeze
  end

  # A recusa de parâmetro que a leitura não lê, com os que ela lê (#942); nil quando segue. Leitura
  # sem lista conhecida (`motivos` no arquivo) não recusa nada: lá o gerador não teve certeza.
  def recusa_da_leitura(recurso, nomes)
    aceitos = leituras.dig(recurso.to_s, 'parametros')
    fora = aceitos && (nomes.map(&:to_s) - aceitos)
    return if fora.blank?

    aceitam = aceitos.any? ? "os que ela lê são: #{aceitos.join(', ')}" : 'ela não lê nenhum'
    "#{recurso} não lê #{fora.join(', ')} (a plataforma ignoraria sem avisar); #{aceitam}."
  end

  # O que o código diz agora, nos arquivos versionados.
  def gerados
    gerador = Gerador.new
    formatos = gerador.formatos
    leituras = gerador.leituras
    { ARQUIVO => json(formatos), LEITURAS => json(leituras), RELATORIO => Relatorio.new(formatos, leituras).texto }
  end

  def escrever!
    gerados.each { |arquivo, conteudo| File.write(arquivo, conteudo) }
    @todos = nil
    @leituras = nil
  end

  # Os arquivos versionados que não batem com o código.
  def fora_de_dia
    gerados.reject { |arquivo, conteudo| File.exist?(arquivo) && File.read(arquivo) == conteudo }.keys
  end

  # Onde o versionado e o código divergem, ação por ação, com o primeiro trecho
  # diferente. Sem isso, o CI só dizia "fora de dia" — e um gerador que dá um
  # resultado no Mac e outro no Linux não tinha como ser diagnosticado.
  def diferencas(limite: 10)
    versionado = ARQUIVO.exist? ? JSON.parse(ARQUIVO.read) : {}
    atual = JSON.parse(json(Gerador.new.formatos))
    acoes = (versionado.keys | atual.keys).sort.reject { |acao| versionado[acao] == atual[acao] }
    acoes.first(limite).map { |acao| "#{acao}: #{primeira_divergencia(versionado[acao], atual[acao])}" }
  end

  def primeira_divergencia(antes, depois, caminho = [])
    unless antes.is_a?(Hash) && depois.is_a?(Hash)
      return "#{caminho.join('.')} versionado=#{antes.to_json.first(160)} código=#{depois.to_json.first(160)}"
    end

    chave = (antes.keys | depois.keys).sort.find { |nome| antes[nome] != depois[nome] }
    primeira_divergencia(antes[chave], depois[chave], caminho + [chave])
  end

  def json(formatos)
    "#{JSON.pretty_generate(ordenado(formatos))}\n"
  end

  # Chaves sempre em ordem: a mesma entrada gera o mesmo arquivo, e o diff do
  # PR mostra só o que mudou de verdade.
  def ordenado(valor)
    case valor
    when Hash then valor.sort_by { |chave, _| chave.to_s }.to_h { |chave, item| [chave.to_s, ordenado(item)] }
    when Array then valor.map { |item| ordenado(item) }
    else valor
    end
  end
end
