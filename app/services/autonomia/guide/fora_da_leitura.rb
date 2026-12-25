# O que o Guia não lê (#4082). A regra é do Rodrigo: o que a pessoa vê na tela, o Guia vê, com a permissão dela, que quem
# confere é a própria plataforma. Por isso a lista é curta, e o motivo de cada linha é um destes:
# - endereço assinado de um arquivo ou de uma prévia: vale como uma chave, e quem o tiver abre sem senha;
# - recurso que esta instalação não usa e não tem tela: `RotasDoUpgradeFora` e a volta das conversas da caixa.
#
# As listas de `Acoes` (o que só a pessoa faz, na tela) valem para FAZER, não para ler: o plano, a busca dentro da
# conversa e o andamento de uma leitura de PDF aparecem na tela, e o Guia também os vê.
module Autonomia::Guide::ForaDaLeitura
  ENDERECOS_ASSINADOS = %w[
    relacionamentos/seguros/:id/pdf
    autonomia/agents/:agent_id/sources/:source_id/file
  ].freeze
  LER = 'GET '.freeze
  SEM_TELA = [*::Autonomia::Guide::RotasDoUpgradeFora::ACOES, *::Waha::Trazidas::FORA_DO_GUIA]
             .select { |acao| acao.start_with?(LER) }.map { |acao| acao.delete_prefix(LER) }.freeze
  RECURSOS = Set.new(ENDERECOS_ASSINADOS + SEM_TELA).freeze

  def self.include?(recurso) = RECURSOS.include?(recurso.to_s)
end
