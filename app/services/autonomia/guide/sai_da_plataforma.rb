# #3106: promover alguém a administrador dá acesso na hora, e o desfazer não recolhe o que a pessoa já fez com ele. Então
# editar o agente confirma quando promove; nome, disponibilidade e papel personalizado seguem com desfazer (bateria C20).
# As ações que saem da plataforma sempre, seja qual for o corpo, estão em lib/operator_guide/classes-das-acoes.yml, e o
# webhook da caixa API vai pela `CredencialDaCaixa`, junto do resto de como a caixa se conecta.
module Autonomia::Guide::SaiDaPlataforma
  # O papel de administrador, pelo nome ou pelo número do enum (`role: 1`, revisão do Codex).
  ADMINISTRADOR = ['administrator', AccountUser.roles['administrator'].to_s].freeze
  EDITAR_AGENTE = ['PATCH agents/:id', 'PUT agents/:id'].freeze

  module_function

  # `dados` com o corpo já como a plataforma vai recebê-lo (`PeloQueFaz.sem_volta?` normaliza antes).
  def vira_administrador?(acao, dados)
    return false unless dados && EDITAR_AGENTE.include?(acao)

    ADMINISTRADOR.include?(::Autonomia::Guide::Formatos::Conferencia.new(acao, dados[:corpo]).valores['role'].to_s)
  end
end
