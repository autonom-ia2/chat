# #3570 — a base que o próprio sistema semeia: a do agente contratado (`Contratados::Base`) e a do Guia da Plataforma
# (`Guide::Seed`, `guide_scope`). O trecho dela chega inteiro ao modelo (`PromptBuilder.conteudo_do_trecho`); o material
# do cliente não, e ele não consegue marcar a própria fonte (`metadata` fica fora dos strong params).
module Autonomia::Agents::BaseDoSistema
  def self.da_fonte?(source)
    metadata = source&.metadata || {}
    metadata[::Autonomia::Agents::Contratados::Base::MARCA_DA_FONTE] == true || metadata['guide_scope'] == 'product'
  end
end
