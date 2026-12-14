# Os valores da receita que são número (id, quantidade, valor em R$). Saiu de `Valores`, que segue sendo a porta dos
# caminhos. Um deles comparado a um texto que não é número nunca casa, e a automação falharia em silêncio (#3471): o salvar
# e o ligar recusam (Receita::Condicoes), e o editor só aceita número neles (`numerico` no catálogo).
module Autonomia::Automacao::Valores::Numericos
  CAMINHOS = %w[
    conversa.id conversa.caixa_id conversa.responsavel_id conversa.time_id
    contato.id contato.empresa_id contato.fidelidade_saldo contato.fidelidade_faltam
    card.id card.etapa_id card.funil_id card.valor card.responsavel_id card.time_id card.dias_na_etapa
  ].freeze

  module_function

  def caminho?(caminho) = CAMINHOS.include?(caminho.to_s)
end
