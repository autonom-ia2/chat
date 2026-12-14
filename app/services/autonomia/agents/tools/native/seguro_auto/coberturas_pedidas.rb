# AS COBERTURAS QUE O CLIENTE PEDIU, no Seguro Auto Justos (#3273): o modelo entende o pedido e preenche campos
# estruturados (`coberturas.danos_materiais = "300"`, `colisao = "reduzida"`, `vidros = true`); aqui o servidor só
# escolhe, entre as opções DESTA cotação, a mais próxima. Nenhuma interpretação de texto: os slugs são dados da API e a
# comparação é por igualdade.
#
# Regras (plano técnico, contratos comuns do PR2):
# - valor em mil reais (danos, morte e invalidez) e dias de carro reserva: o maior disponível que não passa do pedido;
#   pedido abaixo da menor opção usa a menor; `maximo` usa a maior;
# - colisão e incêndio têm ordem de cobertura: pedido indisponível usa o maior disponível abaixo dele (sem nenhum
#   abaixo, o menor disponível); `maximo` usa o de maior ordem;
# - assistências: true põe a opção da cotação, false tira;
# - roubo e furto e assistência 24h estão sempre (são a base de todos os planos);
# - o que não foi pedido segue o plano base;
# - valor fora do formato (texto, negativo, acima de `MAXIMO_EM_MIL`/`MAXIMO_DE_DIAS`) e peril cujas opções nenhuma
#   está nas nossas tabelas (opção nova da Justos: a cobertura existe, só não sabemos medi-la) mantêm o da base.
#
# Todo pedido que não saiu igual vira um ajuste `{ 'cobertura', 'pedido' (como veio), 'usado' (rótulo) }`, para o
# agente dizer o que trocou. Pedido entre duas opções (15 dias, com 7 e 21): o preço sai com a de baixo e o ajuste
# leva também `opcao_acima` (rótulo da de cima), para o agente mostrar as duas e perguntar (#3287, decisão do Rodrigo).
# Opção que a cotação não tem, ou que ficou a da base: `usado` nil e `motivo`. `maximo`
# atendido não é ajuste.
# A seleção devolvida não tem peril sem opção (chave fora), na forma de `plans[].coverages_selected` da própria API.
module Autonomia::Agents::Tools::Native::SeguroAuto::CoberturasPedidas
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto

  VALORES = { 'danos_materiais' => 'danos-materiais', 'danos_corporais' => 'danos-corporais',
              'danos_morais' => 'danos-morais', 'morte_e_invalidez' => 'morte-e-invalidez' }.freeze
  MIL = 1000
  # Teto do pedido em mil reais (R$ 10 milhões) e em dias: acima disso é campo preenchido na unidade errada ("100000"
  # para 100 mil), não pedido de verdade; vira fora do formato em vez de escolher a maior opção.
  MAXIMO_EM_MIL = 10_000
  MAXIMO_DE_DIAS = 365

  PERIL_DA_COLISAO = 'colisao-e-desastres-naturais'.freeze
  COLISAO = { 'perda_total' => 'collision-total-loss', 'majorada' => 'franquia-10', 'basica' => 'franquia-7.5',
              'reduzida' => 'franquia-5' }.freeze
  # Ordem de cobertura (na cotação real o dedutível cai de 22.826 na majorada para 7.596 na reduzida).
  FRANQUIAS = { 'collision-total-loss' => 1, 'franquia-10' => 2, 'franquia-7.5' => 3, 'franquia-5' => 4 }.freeze

  PERIL_DO_INCENDIO = 'incendio'.freeze
  INCENDIO = { 'perda_total' => 'fire-total-loss', 'total_e_parcial' => 'fire-partial-loss' }.freeze
  ORDEM_DO_INCENDIO = { 'fire-total-loss' => 1, 'fire-partial-loss' => 2 }.freeze

  PERIL_DO_CARRO_RESERVA = 'backup-car'.freeze
  DIAS = { 'backup-car-7days' => 7, 'backup-car-21days' => 21, 'backup-car-30days' => 30 }.freeze

  ASSISTENCIAS = { 'vidros' => 'assistencia-vidros', 'lataria' => 'assistencia-lataria-e-pintura',
                   'buracos' => 'assistencia-contra-buracos', 'residencial' => 'home-assistance' }.freeze
  SEMPRE = %w[roubo-e-furto assistencia-24h].freeze
  # O nome do campo da ferramenta (`coberturas.<campo>`) de cada peril que ela sabe pedir: o ajuste fala a língua do
  # campo, nunca o peril da API (T12 correção 1, `PlanoMantido`).
  CAMPOS = VALORES.merge('carro_reserva' => PERIL_DO_CARRO_RESERVA, 'colisao' => PERIL_DA_COLISAO,
                         'incendio' => PERIL_DO_INCENDIO).merge(ASSISTENCIAS).invert.freeze

  MAXIMO = 'maximo'.freeze
  SIM = [true, 'true'].freeze
  NAO = [false, 'false'].freeze
  INDISPONIVEL = 'não disponível para este carro'.freeze
  FORA_DO_FORMATO = 'pedido fora do formato da ferramenta'.freeze
  OPCAO_NOVA = 'opção nova da Justos, mantida a do plano'.freeze

  module_function

  # -> [selecao (Hash peril => slug), ajustes (Array)]. `opcoes` na forma achatada da cotação
  # (`{ peril => [{ 'slug', 'coverage_amount', 'deductible' }] }`); `base` é a seleção do plano de partida; `pedidos` é
  # o objeto `coberturas` da ferramenta (nil = nada pedido). Nada de fora é alterado.
  def aplicar(opcoes:, base:, pedidos:)
    base = base.to_h
    pedidos = pedidos.to_h.transform_keys(&:to_s)
    escolhas = escolhas_de(opcoes.to_h, base, pedidos)
    selecao = base.merge(sempre(opcoes.to_h)).merge(escolhas.to_h { |escolha| escolha.values_at(:peril, :slug) })
    [selecao.compact, escolhas.filter_map { |escolha| escolha[:ajuste] }]
  end

  def escolhas_de(opcoes, base, pedidos)
    regras = VALORES.map { |campo, peril| [campo, peril, :por_valor] } +
             [['carro_reserva', PERIL_DO_CARRO_RESERVA, :por_dias], ['colisao', PERIL_DA_COLISAO, :por_colisao],
              ['incendio', PERIL_DO_INCENDIO, :por_incendio]] +
             ASSISTENCIAS.map { |campo, peril| [campo, peril, :por_assistencia] }
    regras.filter_map do |campo, peril, regra|
      next if pedidos[campo].nil?

      Pedido.new(campo, peril, pedidos[campo], Array(opcoes[peril]), base[peril]).public_send(regra)
    end
  end

  # A opção da cotação para roubo e furto e assistência 24h, mesmo que o plano base não as tenha.
  def sempre(opcoes)
    SEMPRE.filter_map do |peril|
      slug = Array(opcoes[peril]).first&.dig('slug')
      [peril, slug] if slug
    end.to_h
  end

  # Um campo pedido contra as opções de um peril. Cada regra devolve `{ peril:, slug:, ajuste: }`.
  Pedido = Struct.new(:campo, :peril, :pedido, :opcoes, :da_base) do
    def por_valor
      medida = ->(opcao) { BigDecimal(opcao['coverage_amount'].to_s, exception: false) || 0 }
      por_medida(opcoes, medida) { quantidade_pedida(MIL, MAXIMO_EM_MIL) }
    end

    def por_dias
      por_tabela(DIAS) { quantidade_pedida(1, MAXIMO_DE_DIAS) }
    end

    def por_colisao
      por_ordem(COLISAO, FRANQUIAS)
    end

    def por_incendio
      por_ordem(INCENDIO, ORDEM_DO_INCENDIO)
    end

    def por_assistencia
      return escolha(nil) if NAO.include?(pedido)
      return fora_do_formato unless SIM.include?(pedido)

      opcoes.empty? ? indisponivel : escolha(opcoes.first)
    end

    private

    # A regra única: `medida` lê cada opção (mil reais, dias ou ordem de cobertura) e o bloco devolve o pedido na mesma
    # medida (nil = fora do formato). Usa a maior opção que não passa do pedido; sem nenhuma, a menor. Abaixo do pedido,
    # a menor opção acima dele vai junto como `opcao_acima` (nunca no preço).
    def por_medida(disponiveis, medida)
      return indisponivel if disponiveis.empty?

      ordenadas = disponiveis.sort_by(&medida)
      return escolha(ordenadas.last) if pedido == MAXIMO

      alvo = yield
      return fora_do_formato if alvo.nil?

      perto_do(ordenadas, medida, alvo)
    end

    # A maior opção que não passa do `alvo` (sem nenhuma, a menor) e, se ela ficou abaixo, a menor acima dele.
    def perto_do(ordenadas, medida, alvo)
      usada = ordenadas.reverse.find { |opcao| medida.call(opcao) <= alvo } || ordenadas.first
      acima = ordenadas.find { |opcao| medida.call(opcao) > alvo } if medida.call(usada) < alvo
      escolha(usada, ajustada: medida.call(usada) != alvo, acima: acima)
    end

    # O pedido vem em mil reais (danos: `unidade` MIL) ou em dias (carro reserva: `unidade` 1); acima do `maximo`, nil.
    def quantidade_pedida(unidade, maximo)
      numero = Integer(pedido.to_s, 10, exception: false)
      numero * unidade unless numero.nil? || numero.negative? || numero > maximo
    end

    # Colisão e incêndio: o pedido é uma chave da tabela (`perda_total`, `reduzida`...), medida pela ordem de cobertura.
    def por_ordem(slugs_pedidos, ordem)
      por_tabela(ordem) { ordem[slugs_pedidos[pedido.to_s]] }
    end

    # Só as opções cujo slug está na `tabela` (slug => medida). Peril com opções, mas nenhuma conhecida, é opção nova da
    # Justos: fica a da base (a cobertura existe), nunca "não disponível".
    def por_tabela(tabela, &)
      disponiveis = opcoes.select { |opcao| tabela.key?(opcao['slug']) }
      return fora_do_formato(OPCAO_NOVA) if disponiveis.empty? && opcoes.any?

      por_medida(disponiveis, ->(opcao) { tabela.fetch(opcao['slug']) }, &)
    end

    def escolha(opcao, ajustada: false, acima: nil)
      ajuste = ({ 'cobertura' => campo, 'pedido' => pedido, 'usado' => rotulo(opcao) } if ajustada)
      ajuste['opcao_acima'] = rotulo(acima) if ajuste && acima
      { peril: peril, slug: opcao&.dig('slug'), ajuste: ajuste }
    end

    def rotulo(opcao)
      SeguroAuto::RotulosDoAuto.da_opcao(peril, opcao)
    end

    def indisponivel
      { peril: peril, slug: nil, ajuste: { 'cobertura' => campo, 'pedido' => pedido, 'usado' => nil, 'motivo' => INDISPONIVEL } }
    end

    # Valor que a ferramenta não aceita (o esquema da ferramenta já barra; aqui não some em silêncio) ou opção que não
    # sabemos medir: fica o da base.
    def fora_do_formato(motivo = FORA_DO_FORMATO)
      { peril: peril, slug: da_base, ajuste: { 'cobertura' => campo, 'pedido' => pedido, 'usado' => nil, 'motivo' => motivo } }
    end
  end
end
