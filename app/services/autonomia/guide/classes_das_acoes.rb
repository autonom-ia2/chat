# A classe de cada ação de escrita do Guia (#4085), lida de lib/operator_guide/classes-das-acoes.yml, com o motivo ao lado.
# Ação nova que gasta fora, fala com gente ou não volta entra lá, e não numa lista espalhada no código.
module Autonomia::Guide::ClassesDasAcoes
  ARQUIVO = Rails.root.join('lib/operator_guide/classes-das-acoes.yml')
  POR_CLASSE = YAML.safe_load(ARQUIVO.read).transform_values { |grupos| grupos.flat_map { |grupo| grupo['acoes'] }.freeze }.freeze
  # O desfazer não alcança. Nos apps conectados, espera o sim da pessoa.
  CONFIRMA = POR_CLASSE.fetch('confirma')
  # Faz na hora, mas o desfazer não devolve tudo: ação => o que fica.
  O_QUE_FICA = YAML.safe_load(ARQUIVO.read).fetch('parcial')
                   .flat_map { |grupo| grupo['acoes'].map { |acao| [acao, grupo['motivo']] } }.to_h.freeze
end
