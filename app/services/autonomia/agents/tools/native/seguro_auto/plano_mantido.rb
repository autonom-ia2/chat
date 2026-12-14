# O PLANO QUE O CLIENTE JÁ ESCOLHEU, levado para a cotação nova do Seguro Auto Justos (#3273, T12; R-C3 e contrato T12
# `manter_plano` do ledger). Recotar por dado novo ou cotação vencida grava e manda o PDF do plano que o cliente
# escolheu, nunca volta ao Completo.
#
# Lê a SELEÇÃO (peril => slug) guardada na última cotação deste agente na conversa, vencida ou não, e nunca os rótulos
# do retorno (remontar slug a partir de rótulo trocaria franquia ou limite em silêncio, aceite 8):
# - plano pronto da Justos (`roubo_e_furto`, `terceiros`, `completo`) que a cotação nova também tem: vale o pronto da
#   cotação nova (a Justos o monta para este carro);
# - personalizado, ajuste ou pronto que a cotação nova não tem: os mesmos slugs, por igualdade (`==`) contra as opções
#   novas; slug que sumiu vira ajuste com `usado: nil` ("não disponível para este carro"), como em `CoberturasPedidas`.
# Chave que a última cotação não tem, ou nenhuma cotação anterior: `Falta('plano_auto_inexistente')` com as chaves que
# existem (lista vazia sem cotação), sem chamar a Justos. Nada é ignorado em silêncio.
module Autonomia::Agents::Tools::Native::SeguroAuto::PlanoMantido
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto

  TEXTO = 'A última cotação desta conversa não tem o plano pedido em `manter_plano`. As chaves que existem estão em ' \
          '`planos`; chame de novo com uma delas, ou sem `manter_plano` se o cliente não escolheu plano ainda.'.freeze

  module_function

  # -> [{ 'chave', 'selecao', 'opcoes' }, nil] ou [nil, Falta('plano_auto_inexistente')].
  def buscar(conversation_id:, agent_id:, chave:)
    anterior = Autonomia::Agents::CotacaoDeAuto.ultima_da_conversa(conversation_id, agent_id)
    plano = anterior&.plano(chave)
    return [{ 'chave' => chave, 'selecao' => plano['selecao'].to_h, 'opcoes' => anterior.opcoes.to_h }, nil] if plano

    chaves = Array(anterior&.planos).pluck('chave')
    [nil, SeguroAuto::Falta.new(codigo: 'plano_auto_inexistente', texto: TEXTO, faltando: %w[manter_plano],
                                extra: { 'planos' => chaves })]
  end

  # -> [seleção de partida, ajustes, chave do pronto ou nil]. `prontos`: os planos prontos da cotação nova
  # (`PlanosDoAuto.prontos`); `opcoes`: as opções dela, na forma achatada.
  def aplicar(mantido, opcoes:, prontos:)
    pronto = prontos.find { |plano| plano['chave'] == mantido['chave'] } if pronto?(mantido['chave'])
    return [pronto['selecao'], [], pronto['chave']] if pronto

    [*mesma_selecao(mantido, opcoes.to_h), nil]
  end

  def pronto?(chave)
    SeguroAuto::PlanosDoAuto::CHAVES.value?(chave)
  end

  # Os slugs da seleção mantida que a cotação nova oferece ficam; os outros viram ajuste. -> [seleção, ajustes].
  def mesma_selecao(mantido, opcoes)
    ficam, saem = mantido['selecao'].partition do |peril, slug|
      Array(opcoes[peril]).any? { |opcao| opcao['slug'] == slug }
    end
    [ficam.to_h, saem.map { |peril, slug| sumiu(peril, slug, mantido['opcoes']) }]
  end

  # A cobertura pelo nome do campo (`carro_reserva`, `colisao`...); peril que nenhum campo pede (opção nova da Justos)
  # vai pelo próprio peril, que é o único nome que existe para ele.
  def sumiu(peril, slug, opcoes_anteriores)
    { 'cobertura' => SeguroAuto::CoberturasPedidas::CAMPOS.fetch(peril, peril),
      'pedido' => SeguroAuto::RotulosDoAuto.rotulo(peril, slug, opcoes_anteriores) || slug,
      'usado' => nil, 'motivo' => SeguroAuto::CoberturasPedidas::INDISPONIVEL }
  end
end
