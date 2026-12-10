# #3606: a versão neutra que o job grava na nota da equipe (Autonomia::Agents::NotaParaOAgente), sem chamar o modelo.
# `fato: nil` é o "nada a usar"; `origem:` diferente do conteúdo simula a nota editada depois.
module NotaParaOAgenteHelper
  def nota_neutralizada!(nota, fato, origem: Autonomia::Agents::NotaParaOAgente.origem(nota))
    dados = { 'fato' => fato, 'origem' => origem, 'modelo' => Autonomia::Agents::NotaParaOAgente::MODELO }
    atributos = nota.content_attributes.to_h.merge(Autonomia::Agents::NotaParaOAgente::CHAVE => dados)
    nota.update_columns(content_attributes: atributos) # rubocop:disable Rails/SkipsModelValidations
    nota
  end
end

RSpec.configure { |config| config.include NotaParaOAgenteHelper }
